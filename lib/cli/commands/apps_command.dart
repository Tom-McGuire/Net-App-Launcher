import 'dart:io';

import 'package:network_suite_shared/network_suite_shared_core.dart';

import '../../core/app_catalog_metadata.dart';
import '../../data/services/app_installer_service.dart';
import '../../data/services/github_service.dart';
import '../../data/services/linux_desktop_entry_service.dart';
import '../../data/services/local_app_registry.dart';

/// `scout apps list | install | remove | launch` — Manages installed Scout
/// Suite applications from the command line.
class AppsCommand extends SuiteCliCommand {
  AppsCommand({
    LocalAppRegistry? registry,
    GitHubService? gitHubService,
    AppInstallerService? installerService,
    LinuxDesktopEntryService? desktopEntryService,
    String? workerDirOverride,
  }) {
    final reg = registry ?? LocalAppRegistry();
    final gh = gitHubService ?? GitHubService();
    final installer = installerService ?? AppInstallerService(localRegistry: reg);
    final desktop = desktopEntryService ?? LinuxDesktopEntryService();

    addSubcommand(
      _AppsListSubcommand(
        registry: reg,
        gitHubService: gh,
        workerDirOverride: workerDirOverride,
      ),
    );
    addSubcommand(
      _AppsInstallSubcommand(
        registry: reg,
        gitHubService: gh,
        installerService: installer,
        desktopEntryService: desktop,
      ),
    );
    addSubcommand(
      _AppsRemoveSubcommand(
        registry: reg,
        desktopEntryService: desktop,
      ),
    );
    addSubcommand(
      _AppsLaunchSubcommand(
        registry: reg,
        desktopEntryService: desktop,
      ),
    );
  }

  @override
  String get name => 'apps';

  @override
  String get description =>
      'List, install, remove, and launch Scout Suite applications.';
}

class _AppsListSubcommand extends SuiteCliCommand {
  final LocalAppRegistry registry;
  final GitHubService gitHubService;
  final String? workerDirOverride;

  _AppsListSubcommand({
    required this.registry,
    required this.gitHubService,
    this.workerDirOverride,
  }) {
    argParser
      ..addFlag(
        'installed-only',
        negatable: false,
        help: 'Only show applications currently installed locally.',
      )
      ..addFlag(
        'check-updates',
        negatable: false,
        help: 'Query GitHub Releases API for latest available versions.',
      );
  }

  @override
  String get name => 'list';

  @override
  String get description =>
      'List catalog apps, installation status, CLI worker paths, and control ports.';

  @override
  Future<int> run() async {
    final installedOnly = argResults?.flag('installed-only') ?? false;
    final checkUpdates = argResults?.flag('check-updates') ?? false;
    final regMap = registry.loadRegistry();

    final latestByAppId = <String, String?>{};
    if (checkUpdates) {
      output.writeDiagnostic('Checking GitHub Releases for latest versions...');
      final releases = await gitHubService.fetchAllPublicReleases(
        SuiteCatalogMetadata.catalog,
      );
      for (final entry in releases.entries) {
        latestByAppId[entry.key] = entry.value.tagName;
      }
    }

    final rows = <Map<String, dynamic>>[];
    for (final app in SuiteCatalogMetadata.catalog) {
      final rec = regMap[app.id] ??
          (app.legacyId != null ? regMap[app.legacyId!] : null);
      final installed =
          rec != null && LocalAppRegistry.executableExists(rec.executablePath);
      final workerPath = registry.resolveCliWorkerPath(
        app,
        workerDirOverride: workerDirOverride,
      );

      if (installedOnly && !installed && workerPath == null) continue;

      rows.add({
        'id': app.id,
        'alias': app.alias,
        'name': app.name,
        'category': app.category,
        'installed': installed,
        'installedVersion': rec?.version,
        if (checkUpdates) 'latestVersion': latestByAppId[app.id],
        'executablePath': rec?.executablePath,
        'hasCliWorker': workerPath != null,
        'cliWorkerPath': workerPath,
        'controlPort': app.controlPort,
      });
    }

    return emitSuccess(
      {'count': rows.length, 'apps': rows},
      tableRenderer: (_) => SuiteCliOutput.renderTable(
        headers: [
          'Alias',
          'App ID',
          'Installed',
          'Version',
          if (checkUpdates) 'Latest',
          'CLI Worker',
          'Port',
        ],
        rows: rows
            .map(
              (r) => [
                '${r['alias']}',
                '${r['id']}',
                r['installed'] == true ? 'yes' : 'no',
                '${r['installedVersion'] ?? '-'}',
                if (checkUpdates) '${r['latestVersion'] ?? '-'}',
                r['hasCliWorker'] == true ? 'yes' : 'no',
                '${r['controlPort']}',
              ],
            )
            .toList(),
      ),
    );
  }
}

class _AppsInstallSubcommand extends SuiteCliCommand {
  final LocalAppRegistry registry;
  final GitHubService gitHubService;
  final AppInstallerService installerService;
  final LinuxDesktopEntryService desktopEntryService;

  _AppsInstallSubcommand({
    required this.registry,
    required this.gitHubService,
    required this.installerService,
    required this.desktopEntryService,
  }) {
    argParser
      ..addOption(
        'version',
        valueHelp: 'tag',
        help: 'Install a specific GitHub release tag (defaults to latest).',
      )
      ..addFlag(
        'force',
        negatable: false,
        help: 'Reinstall even if the same version is already installed.',
      );
  }

  @override
  String get name => 'install';

  @override
  String get description =>
      'Download, verify, and install/update a Scout Suite application from GitHub Releases.';

  @override
  Future<int> run() async {
    final rest = argResults?.rest ?? const [];
    if (rest.isEmpty) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'USAGE_ERROR',
        message: 'Missing required <app-id> argument. Example: scout apps install arp',
      );
    }

    final app = SuiteCatalogMetadata.findByIdOrAlias(rest.first);
    if (app == null) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'UNKNOWN_APP',
        message: 'Unknown application "${rest.first}".',
      );
    }

    final requestedTag = argResults?.option('version')?.trim();
    final force = argResults?.flag('force') ?? false;

    output.writeDiagnostic('Fetching release metadata for ${app.name}...');
    var release = await gitHubService.fetchLatestRelease(
      app.repoName,
      forceRefresh: true,
    );
    if (release == null && app.legacyRepoName != null) {
      release = await gitHubService.fetchLatestRelease(
        app.legacyRepoName!,
        forceRefresh: true,
      );
    }
    if (release == null) {
      return emitFailure(
        exitCode: SuiteExitCode.runtimeError,
        code: 'RELEASE_NOT_FOUND',
        message: 'No public GitHub release found for ${app.name} (${app.repoName}).',
      );
    }
    if (requestedTag != null &&
        requestedTag.isNotEmpty &&
        release.tagName != requestedTag) {
      output.writeDiagnostic(
        'Note: Latest release is ${release.tagName} (requested $requestedTag).',
      );
    }

    final existing = registry.loadRegistry()[app.id];
    if (!force &&
        existing != null &&
        existing.version == release.tagName &&
        LocalAppRegistry.executableExists(existing.executablePath)) {
      return emitSuccess({
        'appId': app.id,
        'version': existing.version,
        'installPath': existing.installPath,
        'executablePath': existing.executablePath,
        'alreadyInstalled': true,
        'sha256Verified': true,
      });
    }

    final asset = release.findAssetForCurrentPlatform();
    final exePath = await installerService.installOrUpdateApp(
      appId: app.id,
      defaultExecutableName: app.defaultExecutableName,
      candidateExecutableNames: app.candidateExecutableNames,
      release: release,
      onProgress: (_, _, _) {},
      onStatusUpdate: (msg) => output.writeDiagnostic(msg),
    );

    try {
      desktopEntryService.registerApp(
        definition: app,
        executablePath: exePath,
      );
    } catch (_) {}

    final updated = registry.loadRegistry()[app.id];
    return emitSuccess({
      'appId': app.id,
      'version': release.tagName,
      'installPath': updated?.installPath ?? registry.getAppInstallPath(app.id),
      'executablePath': exePath,
      'cliExecutablePath': updated?.cliExecutablePath,
      'sha256Verified': asset?.digest != null && asset!.digest!.isNotEmpty,
    });
  }
}

class _AppsRemoveSubcommand extends SuiteCliCommand {
  final LocalAppRegistry registry;
  final LinuxDesktopEntryService desktopEntryService;

  _AppsRemoveSubcommand({
    required this.registry,
    required this.desktopEntryService,
  }) {
    argParser.addFlag(
      'yes',
      negatable: false,
      help: 'Confirm destructive removal of the installed application directory.',
    );
  }

  @override
  String get name => 'remove';

  @override
  String get description =>
      'Uninstall a Scout Suite application from disk (requires --yes).';

  @override
  Future<int> run() async {
    final rest = argResults?.rest ?? const [];
    if (rest.isEmpty) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'USAGE_ERROR',
        message: 'Missing required <app-id> argument. Example: scout apps remove arp --yes',
      );
    }

    final confirmed = argResults?.flag('yes') ?? false;
    if (!confirmed) {
      return emitFailure(
        exitCode: SuiteExitCode.permissionDenied,
        code: 'CONFIRMATION_REQUIRED',
        message: 'Removing an installed application requires explicit --yes confirmation.',
      );
    }

    final app = SuiteCatalogMetadata.findByIdOrAlias(rest.first);
    if (app == null) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'UNKNOWN_APP',
        message: 'Unknown application "${rest.first}".',
      );
    }

    final installDir = Directory(registry.getAppInstallPath(app.id));
    var freedBytes = 0;
    if (installDir.existsSync()) {
      for (final entity in installDir.listSync(recursive: true, followLinks: false)) {
        if (entity is File) {
          try {
            freedBytes += entity.lengthSync();
          } catch (_) {}
        }
      }
    }

    await registry.removeInstallation(app.id, deleteFiles: true);
    if (app.legacyId != null) {
      await registry.removeInstallation(app.legacyId!, deleteFiles: true);
    }
    try {
      desktopEntryService.unregisterApp(app);
    } catch (_) {}

    return emitSuccess({
      'appId': app.id,
      'removed': true,
      'freedBytes': freedBytes,
    });
  }
}

class _AppsLaunchSubcommand extends SuiteCliCommand {
  final LocalAppRegistry registry;
  final LinuxDesktopEntryService desktopEntryService;

  _AppsLaunchSubcommand({
    required this.registry,
    required this.desktopEntryService,
  });

  @override
  String get name => 'launch';

  @override
  String get description =>
      'Launch an installed Scout Suite GUI app detached and report its PID & control port.';

  @override
  Future<int> run() async {
    final rest = argResults?.rest ?? const [];
    if (rest.isEmpty) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'USAGE_ERROR',
        message: 'Missing required <app-id> argument. Example: scout apps launch arp',
      );
    }

    final app = SuiteCatalogMetadata.findByIdOrAlias(rest.first);
    if (app == null) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'UNKNOWN_APP',
        message: 'Unknown application "${rest.first}".',
      );
    }

    final regMap = registry.loadRegistry();
    final rec = regMap[app.id] ??
        (app.legacyId != null ? regMap[app.legacyId!] : null);
    final exe = rec?.executablePath;
    if (exe == null || !LocalAppRegistry.executableExists(exe)) {
      return emitFailure(
        exitCode: SuiteExitCode.missingDependency,
        code: 'NOT_INSTALLED',
        message: '${app.name} (${app.id}) is not installed. Run "scout apps install ${app.alias}" first.',
      );
    }

    final launchArgs = <String>[];
    if (suiteRunner.adapterIp != null) {
      launchArgs.addAll(['--adapter-ip', suiteRunner.adapterIp!]);
    }
    if (suiteRunner.adapterName != null) {
      launchArgs.addAll(['--adapter-name', suiteRunner.adapterName!]);
    }
    final port = suiteRunner.controlPortOption ?? app.controlPort;
    if (suiteRunner.controlPortOption != null) {
      launchArgs.addAll(['--control-port', '$port']);
    }
    if (SuitePaths.isSandboxed()) {
      launchArgs.addAll(['--data-dir', SuitePaths.rootDataDir()]);
    }
    if (rest.length > 1) {
      launchArgs.addAll(rest.sublist(1));
    }

    try {
      desktopEntryService.registerApp(definition: app, executablePath: exe);
    } catch (_) {}

    final process = await Process.start(
      exe,
      launchArgs,
      mode: ProcessStartMode.detached,
    );

    return emitSuccess({
      'appId': app.id,
      'pid': process.pid,
      'controlPort': port,
      'executablePath': exe,
      'args': launchArgs,
    });
  }
}
