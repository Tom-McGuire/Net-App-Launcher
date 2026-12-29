import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../../domain/models/release_info.dart';
import 'app_installer_service.dart';

enum SelfUpdateLaunchAction {
  windowsInstallerStarted,
  macOsDiskImageOpened,
  linuxPackageOpened,
  downloadedOnly,
}

class SelfUpdateLaunchResult {
  final String filePath;
  final SelfUpdateLaunchAction action;
  final String statusMessage;

  const SelfUpdateLaunchResult({
    required this.filePath,
    required this.action,
    required this.statusMessage,
  });
}

typedef DetachedProcessStarter = Future<void> Function(
  String executable,
  List<String> arguments,
);
typedef ForegroundProcessRunner = Future<void> Function(
  String executable,
  List<String> arguments,
);

/// Handles downloading, verifying (URL allow-list, size, and SHA-256 digest),
/// and launching self-update installers for the Network Suite Launcher.
class LauncherSelfUpdateService {
  static const String tempDirPrefix = 'launcher_update_';

  final http.Client? _injectedClient;
  final Directory? _tempRootDir;
  final Duration connectTimeout;
  final Duration idleTimeout;
  final bool allowUntrustedHosts;
  final bool requireDigest;
  final DetachedProcessStarter _startDetached;
  final ForegroundProcessRunner _runProcess;
  final void Function(int code) _exitProcess;

  LauncherSelfUpdateService({
    http.Client? client,
    Directory? tempRootDir,
    this.connectTimeout = AppInstallerService.defaultConnectTimeout,
    this.idleTimeout = AppInstallerService.defaultIdleTimeout,
    this.allowUntrustedHosts = false,
    this.requireDigest = true,
    DetachedProcessStarter? startDetached,
    ForegroundProcessRunner? runProcess,
    void Function(int code)? exitProcess,
  })  : _injectedClient = client,
        _tempRootDir = tempRootDir,
        _startDetached = startDetached ?? _defaultStartDetached,
        _runProcess = runProcess ?? _defaultRunProcess,
        _exitProcess = exitProcess ?? exit;

  static Future<void> _defaultStartDetached(
    String executable,
    List<String> arguments,
  ) async {
    await Process.start(
      executable,
      arguments,
      mode: ProcessStartMode.detached,
    );
  }

  static Future<void> _defaultRunProcess(
    String executable,
    List<String> arguments,
  ) async {
    await Process.run(executable, arguments);
  }

  /// Removes stale `launcher_update_*` temp folders older than [maxAge].
  static void pruneStaleTempDirectories({
    Directory? tempRootDir,
    Duration maxAge = const Duration(hours: 1),
  }) {
    final root = tempRootDir ?? Directory.systemTemp;
    if (!root.existsSync()) return;
    final cutoff = DateTime.now().subtract(maxAge);
    try {
      for (final entity in root.listSync(followLinks: false)) {
        if (entity is Directory && p.basename(entity.path).startsWith(tempDirPrefix)) {
          try {
            final stat = entity.statSync();
            if (stat.modified.isBefore(cutoff)) {
              entity.deleteSync(recursive: true);
            }
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// Downloads [asset] to a temporary directory, verifies its byte size and
  /// SHA-256 digest (failing closed when [requireDigest] is true and no digest
  /// is present), and returns the verified local file path.
  ///
  /// Any failure or cancellation deletes the temporary directory so unverified
  /// or partial installers are never left behind.
  Future<String> downloadAndVerifyAsset({
    required ReleaseAsset asset,
    required DownloadProgressCallback onProgress,
    void Function(String status)? onStatusUpdate,
    DownloadCancelToken? cancelToken,
  }) async {
    if (!AppInstallerService.isTrustedDownloadUrl(
      asset.downloadUrl,
      allowUntrustedHosts: allowUntrustedHosts,
    )) {
      throw SecurityException(
        'Blocked download from untrusted or non-HTTPS URL: ${asset.downloadUrl}',
      );
    }

    final safeName = p.basename(asset.name.trim());
    if (safeName.isEmpty || safeName == '.' || safeName == '..') {
      throw SecurityException('Invalid release asset filename: ${asset.name}');
    }

    final expectedDigest = asset.digest?.trim();
    if (requireDigest && (expectedDigest == null || expectedDigest.isEmpty)) {
      throw const SecurityException(
        'Self-update blocked: release asset does not include a SHA-256 digest.',
      );
    }

    pruneStaleTempDirectories(tempRootDir: _tempRootDir);

    final root = _tempRootDir ?? Directory.systemTemp;
    final tempDir = root.createTempSync(tempDirPrefix);
    final targetPath = p.join(tempDir.path, safeName);

    final ownsClient = _injectedClient == null;
    final client = _injectedClient ?? http.Client();

    try {
      onStatusUpdate?.call('Downloading $safeName...');
      final result = await AppInstallerService.downloadStreamToFile(
        client: client,
        url: asset.downloadUrl,
        savePath: targetPath,
        onProgress: onProgress,
        connectTimeout: connectTimeout,
        idleTimeout: idleTimeout,
        cancelToken: cancelToken,
      );

      cancelToken?.throwIfCancelled();

      final actualSize = File(targetPath).lengthSync();
      if (result.contentLength > 0 && actualSize != result.contentLength) {
        throw SecurityException(
          'Download incomplete: expected ${result.contentLength} bytes, got $actualSize bytes.',
        );
      }
      if (asset.sizeBytes > 0 && actualSize != asset.sizeBytes) {
        throw SecurityException(
          'Downloaded file size mismatch (expected ${asset.sizeBytes} bytes, got $actualSize bytes).',
        );
      }

      if (expectedDigest != null && expectedDigest.isNotEmpty) {
        onStatusUpdate?.call('Verifying SHA-256 checksum...');
        final isValid = await Isolate.run(
          () => AppInstallerService.verifyFileSha256(targetPath, expectedDigest),
        );
        if (!isValid) {
          throw SecurityException(
            'SHA-256 checksum verification failed for $safeName.',
          );
        }
      }

      cancelToken?.throwIfCancelled();
      return targetPath;
    } catch (_) {
      try {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      } catch (_) {}
      rethrow;
    } finally {
      if (ownsClient) {
        client.close();
      }
    }
  }

  /// Builds the `/bin/sh` argument vector for the detached Linux `.deb`
  /// self-updater.
  ///
  /// Uses positional parameters (`$1` = verified `.deb` path, `$2` = relaunch
  /// binary) so paths are never interpolated into shell code.
  /// - Runs `pkexec dpkg -i "$1"` for a native desktop authentication prompt.
  /// - On exit `0`, relaunches `"$2"` (`nohup ... &`) automatically.
  /// - On exit `126` (user cancelled authentication), exits cleanly without
  ///   opening a redundant package manager window.
  /// - If `pkexec` is unavailable or fails (e.g. polkit error `127` or dpkg
  ///   error), falls back to `xdg-open "$1"`.
  static List<String> buildLinuxDebUpdaterArgs(
    String filePath, {
    String relaunchCommand = '/usr/bin/scout-launcher',
  }) {
    return [
      '-c',
      r'''
pkg="$1"
app="$2"
if command -v pkexec >/dev/null 2>&1; then
  pkexec dpkg -i "$pkg"
  rc=$?
  if [ "$rc" -eq 0 ]; then
    nohup "$app" >/dev/null 2>&1 &
    exit 0
  elif [ "$rc" -eq 126 ]; then
    exit 0
  fi
fi
xdg-open "$pkg" >/dev/null 2>&1 &
''',
      'scout-updater',
      filePath,
      relaunchCommand,
    ];
  }

  /// Launches a previously downloaded and verified self-update package for the
  /// current platform.
  Future<SelfUpdateLaunchResult> launchVerifiedUpdate(
    String filePath, {
    void Function(String status)? onStatusUpdate,
  }) async {
    final lowerName = filePath.toLowerCase();

    if (Platform.isWindows && lowerName.endsWith('.exe')) {
      onStatusUpdate?.call('Launching installer and updating application...');
      await _startDetached(
        filePath,
        const [
          '/SILENT',
          '/CLOSEAPPLICATIONS',
          '/RESTARTAPPLICATIONS',
          '/RELAUNCH=1',
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 600));
      _exitProcess(0);
      return SelfUpdateLaunchResult(
        filePath: filePath,
        action: SelfUpdateLaunchAction.windowsInstallerStarted,
        statusMessage: 'Installer launched.',
      );
    } else if (Platform.isMacOS && lowerName.endsWith('.dmg')) {
      onStatusUpdate?.call('Opening installer disk image...');
      await _runProcess('open', [filePath]);
      return SelfUpdateLaunchResult(
        filePath: filePath,
        action: SelfUpdateLaunchAction.macOsDiskImageOpened,
        statusMessage:
            'Disk image mounted. Drag Scout Launcher to your Applications folder.',
      );
    } else if (Platform.isLinux && lowerName.endsWith('.deb')) {
      onStatusUpdate?.call('Launching package installer and updating application...');
      await _startDetached('/bin/sh', buildLinuxDebUpdaterArgs(filePath));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      _exitProcess(0);
      return SelfUpdateLaunchResult(
        filePath: filePath,
        action: SelfUpdateLaunchAction.linuxPackageOpened,
        statusMessage:
            'Installer launched. Approve the system prompt to install and relaunch.',
      );
    } else {
      return SelfUpdateLaunchResult(
        filePath: filePath,
        action: SelfUpdateLaunchAction.downloadedOnly,
        statusMessage: 'Package downloaded to: $filePath',
      );
    }
  }
}
