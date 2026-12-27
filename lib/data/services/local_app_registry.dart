import 'dart:convert';
import 'dart:io';
import 'package:network_suite_shared/network_suite_shared_core.dart';
import 'package:path/path.dart' as p;
import '../../core/app_catalog_metadata.dart';

class InstalledAppRecord {
  final String appId;
  final String version;
  final String installPath;
  final String? executablePath;
  final String? cliExecutablePath;
  final DateTime installedAt;

  const InstalledAppRecord({
    required this.appId,
    required this.version,
    required this.installPath,
    this.executablePath,
    this.cliExecutablePath,
    required this.installedAt,
  });

  Map<String, dynamic> toJson() => {
        'app_id': appId,
        'version': version,
        'install_path': installPath,
        'executable_path': executablePath,
        if (cliExecutablePath != null) 'cli_executable_path': cliExecutablePath,
        'installed_at': installedAt.toIso8601String(),
      };

  factory InstalledAppRecord.fromJson(Map<String, dynamic> json) => InstalledAppRecord(
        appId: json['app_id'] as String? ?? '',
        version: json['version'] as String? ?? '',
        installPath: json['install_path'] as String? ?? '',
        executablePath: json['executable_path'] as String?,
        cliExecutablePath: json['cli_executable_path'] as String?,
        installedAt: DateTime.tryParse(json['installed_at'] as String? ?? '') ?? DateTime.now(),
      );
}

class LocalAppRegistry {
  static const Set<String> _ignoredWindowsBinaries = {
    'unins000.exe',
    'uninstall.exe',
    'crashpad_handler.exe',
    'vc_redist.x64.exe',
    'vc_redist.x86.exe',
  };

  static const Set<String> _ignoredLinuxFiles = {
    'license',
    'readme',
    'changelog',
    'authors',
    'notice',
    'copying',
    'makefile',
    'dockerfile',
    'version',
    'patents',
  };

  final String? _customBaseDir;

  LocalAppRegistry({String? customBaseDir}) : _customBaseDir = customBaseDir;

  String get _baseDir => _customBaseDir ?? SuitePaths.rootDataDir();

  String get appsDirectory => p.join(_baseDir, 'apps');
  String get registryFilePath => _customBaseDir != null
      ? p.join(_customBaseDir, 'installed_apps.json')
      : SuitePaths.installedAppsRegistryPath();

  /// Validates and returns the install folder for a specific [appId].
  String getAppInstallPath(String appId) {
    final sanitizedId = p.basename(appId.trim());
    if (sanitizedId.isEmpty || sanitizedId != appId.trim() || sanitizedId.contains('..')) {
      throw ArgumentError.value(appId, 'appId', 'Invalid application identifier');
    }
    return p.join(appsDirectory, sanitizedId);
  }

  /// Checks whether an executable file or macOS `.app` bundle exists on disk.
  static bool executableExists(String? executablePath) {
    if (executablePath == null || executablePath.trim().isEmpty) return false;
    if (File(executablePath).existsSync()) return true;
    if (Platform.isMacOS &&
        executablePath.toLowerCase().endsWith('.app') &&
        Directory(executablePath).existsSync()) {
      return true;
    }
    return false;
  }

  /// Loads the registry of locally installed applications.
  Map<String, InstalledAppRecord> loadRegistry() {
    final file = File(registryFilePath);
    if (!file.existsSync()) return {};

    try {
      final content = file.readAsStringSync();
      final Map<String, dynamic> data = jsonDecode(content) as Map<String, dynamic>;
      final result = <String, InstalledAppRecord>{};

      for (final entry in data.entries) {
        if (entry.value is Map<String, dynamic>) {
          result[entry.key] = InstalledAppRecord.fromJson(entry.value as Map<String, dynamic>);
        }
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  /// Writes [registry] to disk atomically using a temporary file and rename
  /// so a mid-write crash cannot corrupt `installed_apps.json`.
  void _writeRegistryAtomically(Map<String, InstalledAppRecord> registry) {
    final dir = Directory(_baseDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    final data = <String, dynamic>{
      for (final e in registry.entries) e.key: e.value.toJson(),
    };
    final encoded = const JsonEncoder.withIndent('  ').convert(data);
    final tmpFile = File('$registryFilePath.tmp');
    tmpFile.writeAsStringSync(encoded, flush: true);
    tmpFile.renameSync(registryFilePath);
  }

  /// Deletes [dir] recursively, retrying on transient [FileSystemException]s
  /// (e.g. brief Windows file locks while a process finishes exiting).
  static Future<void> deleteDirectoryWithRetry(
    Directory dir, {
    int maxAttempts = 5,
    Duration initialDelay = const Duration(milliseconds: 150),
  }) async {
    if (!dir.existsSync()) return;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        if (!dir.existsSync()) return;
        dir.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        if (!dir.existsSync()) return;
        if (attempt == maxAttempts) rethrow;
        await Future<void>.delayed(initialDelay * attempt);
      }
    }
  }

  /// Saves or updates an installed application record.
  void recordInstallation(InstalledAppRecord record) {
    final registry = loadRegistry();
    registry[record.appId] = record;
    _writeRegistryAtomically(registry);
  }

  /// Removes an app record and optionally deletes its directory from disk.
  ///
  /// When [deleteFiles] is true, the directory is removed *before* updating the
  /// registry so a failed deletion never leaves untracked files on disk.
  Future<void> removeInstallation(
    String appId, {
    bool deleteFiles = true,
    Future<void> Function(Directory dir)? deleteDirectoryFn,
  }) async {
    if (deleteFiles) {
      final appDir = Directory(getAppInstallPath(appId));
      if (appDir.existsSync()) {
        await (deleteDirectoryFn ?? deleteDirectoryWithRetry)(appDir);
      }
    }

    final registry = loadRegistry();
    if (registry.remove(appId) != null || File(registryFilePath).existsSync()) {
      _writeRegistryAtomically(registry);
    }
  }

  /// Discovers the primary binary/executable inside an application directory.
  String? findExecutableInDirectory(String dirPath, String fallbackName) {
    return findExecutableInDirectoryCandidates(dirPath, [fallbackName]);
  }

  /// Discovers the primary binary/executable inside [dirPath], checking all
  /// [candidateNames] in priority order before falling back to generic binary
  /// scanning.
  String? findExecutableInDirectoryCandidates(
    String dirPath,
    List<String> candidateNames,
  ) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return null;

    final names = candidateNames
        .map((n) => n.trim())
        .where((n) => n.isNotEmpty)
        .toList();
    if (names.isEmpty) return null;

    if (Platform.isWindows) {
      // 1. Check direct match in root first for each candidate
      for (final name in names) {
        final rootCandidate = File(p.join(dirPath, '$name.exe'));
        if (rootCandidate.existsSync()) {
          return rootCandidate.path;
        }
      }

      // 2. Check recursive match for exact expected executable name
      final expectedExes = names.map((n) => '$n.exe'.toLowerCase()).toList();
      final allEntities = dir.listSync(recursive: true, followLinks: false);
      for (final expectedExe in expectedExes) {
        for (final entity in allEntities) {
          if (entity is File &&
              p.basename(entity.path).toLowerCase() == expectedExe) {
            return entity.path;
          }
        }
      }

      // 3. Fallback: Only check top-level .exe files (excluding known helper/uninstaller binaries)
      final topLevelEntities = dir.listSync(recursive: false, followLinks: false);
      for (final entity in topLevelEntities) {
        if (entity is File && p.extension(entity.path).toLowerCase() == '.exe') {
          final base = p.basename(entity.path).toLowerCase();
          if (!_ignoredWindowsBinaries.contains(base)) {
            return entity.path;
          }
        }
      }
    } else if (Platform.isMacOS) {
      final entities = dir.listSync(recursive: true, followLinks: false);
      for (final entity in entities) {
        if (entity is Directory && entity.path.endsWith('.app')) {
          for (final name in names) {
            final innerExe = File(p.join(entity.path, 'Contents', 'MacOS', name));
            if (innerExe.existsSync()) {
              return innerExe.path;
            }
          }
          final macosDir = Directory(p.join(entity.path, 'Contents', 'MacOS'));
          if (macosDir.existsSync()) {
            final bins = macosDir.listSync(followLinks: false).whereType<File>().toList();
            if (bins.length == 1) {
              return bins.first.path;
            }
          }
          return entity.path;
        }
      }
    } else {
      // Linux: Look for file matching any candidate name in root or subdirectories
      for (final name in names) {
        final rootFile = File(p.join(dirPath, name));
        if (rootFile.existsSync()) return rootFile.path;
      }

      final allEntities = dir.listSync(recursive: true, followLinks: false);
      for (final name in names) {
        for (final entity in allEntities) {
          if (entity is File && p.basename(entity.path) == name) {
            return entity.path;
          }
        }
      }

      // Fallback: top-level non-hidden file without extension that is not a known text/doc file
      final topEntities = dir.listSync(recursive: false, followLinks: false);
      for (final entity in topEntities) {
        if (entity is File) {
          final base = p.basename(entity.path);
          if (!base.startsWith('.') &&
              !base.contains('.') &&
              !_ignoredLinuxFiles.contains(base.toLowerCase())) {
            return entity.path;
          }
        }
      }
    }

      return null;
    }

    /// Discovers a pure-Dart `<app>_cli[.exe]` worker binary inside [dirPath].
    String? findCliWorkerInDirectory(String dirPath, String workerBinaryName) {
      final dir = Directory(dirPath);
      if (!dir.existsSync()) return null;
      final cleanName = workerBinaryName.trim();
      if (cleanName.isEmpty) return null;

      final expectedName = Platform.isWindows ? '$cleanName.exe' : cleanName;
      final direct = File(p.join(dirPath, expectedName));
      if (direct.existsSync()) return direct.path;

      final expectedLower = expectedName.toLowerCase();
      for (final entity in dir.listSync(recursive: true, followLinks: false)) {
        if (entity is File &&
            p.basename(entity.path).toLowerCase() == expectedLower) {
          return entity.path;
        }
      }
      return null;
    }

    /// Resolves the pure-Dart CLI worker executable for [app], honoring
    /// `SCOUT_WORKER_DIR` (when sandboxed for E2E), `installed_apps.json`, and
    /// on-disk discovery inside the app's install folder.
    String? resolveCliWorkerPath(
      AppCatalogMetadata app, {
      String? workerDirOverride,
    }) {
      final workerName = app.workerExecutableName;
      final expectedFile = Platform.isWindows ? '$workerName.exe' : workerName;

      // 1. Explicit / env SCOUT_WORKER_DIR takes highest precedence (E2E sandboxing)
      final workerDir = SuitePaths.workerSearchDir(
        workerDirOverride: workerDirOverride,
      );
      if (workerDir != null) {
        final direct = File(p.join(workerDir, expectedFile));
        if (direct.existsSync()) return direct.path;
        final nested = File(p.join(workerDir, app.id, expectedFile));
        if (nested.existsSync()) return nested.path;
      }

      // 2. Recorded cli_executable_path in installed_apps.json
      final reg = loadRegistry();
      final record = reg[app.id] ??
          (app.legacyId != null ? reg[app.legacyId!] : null);
      if (record != null) {
        if (executableExists(record.cliExecutablePath)) {
          return record.cliExecutablePath;
        }
        final fromInstall = findCliWorkerInDirectory(
          record.installPath,
          workerName,
        );
        if (fromInstall != null) return fromInstall;
      }

      // 3. Fallback scan of default app install directory
      final defaultDir = getAppInstallPath(app.id);
      return findCliWorkerInDirectory(defaultDir, workerName);
    }
  }
