import 'dart:io';
import 'dart:typed_data';
import '../../core/constants.dart';
import '../../domain/models/dependency_info.dart';
import '../../domain/models/release_info.dart';
import '../../domain/models/suite_app.dart';
import '../services/app_installer_service.dart';
import '../services/app_runner_service.dart';
import '../services/dependency_service.dart';
import '../services/github_service.dart';
import '../services/linux_desktop_entry_service.dart';
import '../services/local_app_registry.dart';

class SuiteRepository {
  final GitHubService _gitHubService;
  final LocalAppRegistry _registry;
  final AppInstallerService _installerService;
  final AppRunnerService _runnerService;
  final DependencyService _dependencyService;
  final LinuxDesktopEntryService _desktopEntryService;

  SuiteRepository({
    GitHubService? gitHubService,
    LocalAppRegistry? registry,
    AppInstallerService? installerService,
    AppRunnerService? runnerService,
    DependencyService? dependencyService,
    LinuxDesktopEntryService? desktopEntryService,
  })  : _gitHubService = gitHubService ?? GitHubService(),
        _registry = registry ?? LocalAppRegistry(),
        _installerService = installerService ?? AppInstallerService(),
        _runnerService = runnerService ?? AppRunnerService(),
        _dependencyService = dependencyService ?? DependencyService(),
        _desktopEntryService = desktopEntryService ?? LinuxDesktopEntryService();

  bool get isRateLimited => _gitHubService.isRateLimited;
  DateTime? get rateLimitResetTime => _gitHubService.rateLimitResetTime;

  /// Checks whether a newer release of the Launcher itself is published on GitHub.
  /// Checks [SuiteConstants.launcherRepoName] first, falling back to
  /// [SuiteConstants.legacyLauncherRepoName] during the repository rename transition.
  Future<ReleaseInfo?> checkLauncherSelfUpdate({bool forceRefresh = false}) async {
    try {
      var release = await _gitHubService.fetchLatestRelease(
        SuiteConstants.launcherRepoName,
        forceRefresh: forceRefresh,
      );
      release ??= await _gitHubService.fetchLatestRelease(
        SuiteConstants.legacyLauncherRepoName,
        forceRefresh: forceRefresh,
      );
      if (release != null &&
          release.tagName.isNotEmpty &&
          release.isNewerThan(SuiteConstants.currentVersion)) {
        return release;
      }
    } catch (_) {}
    return null;
  }

  /// Loads suite applications, discovering which ones are publicly released on GitHub
  /// or installed locally.
  ///
  /// Per design, catalog apps returning 404 (private or unreleased) are hidden
  /// unless [includeUnreleased] is explicitly true.
  Future<List<SuiteApp>> loadSuiteApps({
    bool includeUnreleased = false,
    bool forceRefresh = false,
  }) async {
    final catalog = SuiteConstants.catalog;
    final installedMap = _registry.loadRegistry();

    // Query GitHub releases (leveraging caching & ETag conditional requests)
    final releases = await _gitHubService.fetchAllPublicReleases(
      catalog,
      forceRefresh: forceRefresh,
    );

    // Check external CLI dependencies in parallel (L2)
    final depFutures = catalog.map((def) async {
      if (def.dependencyId != null && def.dependencyName != null) {
        return _dependencyService.checkDependency(
          id: def.dependencyId!,
          name: def.dependencyName!,
          installCommand: def.dependencyInstallCmd ?? '',
          forceRefresh: forceRefresh,
        );
      }
      return null;
    }).toList();
    final depResults = await Future.wait(depFutures);

    final apps = <SuiteApp>[];

    for (var i = 0; i < catalog.length; i++) {
      final def = catalog[i];
      final release = releases[def.repoName] ??
          releases[def.id] ??
          (def.legacyRepoName != null ? releases[def.legacyRepoName!] : null);
      final installed = installedMap[def.id] ??
          (def.legacyId != null ? installedMap[def.legacyId!] : null);
      final isPublic = release != null;
      final DependencyInfo? depInfo = depResults[i];

      // Determine executable path
      String? exePath = installed?.executablePath;
      if (!LocalAppRegistry.executableExists(exePath) && installed != null) {
        exePath = _registry.findExecutableInDirectoryCandidates(
          installed.installPath,
          def.candidateExecutableNames,
        );
      }

      // Check if binary or .app bundle actually exists on disk
      final isInstalledLocally = LocalAppRegistry.executableExists(exePath);

      // Determine installation & update status using semantic version comparison
      AppStatus status = AppStatus.notInstalled;
      if (isInstalledLocally) {
        if (release != null && release.isNewerThan(installed?.version)) {
          status = AppStatus.updateAvailable;
        } else {
          status = AppStatus.installed;
        }
      } else if (isPublic) {
        status = AppStatus.notInstalled;
      }

      final isRunning = _runnerService.isAppRunning(def.id);

      final app = SuiteApp(
        definition: def,
        status: status,
        isPublic: isPublic,
        installedVersion: isInstalledLocally ? installed?.version : null,
        latestRelease: release,
        executablePath: isInstalledLocally ? exePath : null,
        dependencyInfo: depInfo,
        isRunning: isRunning,
      );

      // Only display tools that are publicly released or locally installed
      if (isPublic || isInstalledLocally || includeUnreleased) {
        apps.add(app);
      }
    }

    if (apps.isNotEmpty) {
      final manualUrls = await Future.wait(
        apps.map(
          (app) => _gitHubService.resolveManualPdfUrl(
            app.definition,
            release: app.latestRelease,
            forceRefresh: forceRefresh,
          ),
        ),
      );
      for (var i = 0; i < apps.length; i++) {
        final manualUrl = manualUrls[i];
        if (manualUrl != null) {
          apps[i] = apps[i].copyWith(manualPdfUrl: manualUrl);
        }
      }
    }

    return apps;
  }

  /// Downloads the raw PDF manual bytes from [url].
  Future<Uint8List> downloadManualBytes(String url) async {
    final bytes = await _gitHubService.downloadManualBytes(url);
    return Uint8List.fromList(bytes);
  }

  bool isAppRunning(String appId) => _runnerService.isAppRunning(appId);

  /// Installs or updates a suite application.
  Future<String> installApp({
    required SuiteApp app,
    required DownloadProgressCallback onProgress,
    void Function(String message)? onStatusUpdate,
    DownloadCancelToken? cancelToken,
  }) async {
    final release = app.latestRelease;
    if (release == null) {
      throw Exception('Cannot install ${app.name}: No release available');
    }

    if (_runnerService.isAppRunning(app.id)) {
      await _runnerService.terminateApp(app.id);
    }
    final legacyId = app.definition.legacyId;
    if (legacyId != null && _runnerService.isAppRunning(legacyId)) {
      await _runnerService.terminateApp(legacyId);
    }

    final exePath = await _installerService.installOrUpdateApp(
      appId: app.id,
      defaultExecutableName: app.definition.defaultExecutableName,
      candidateExecutableNames: app.definition.candidateExecutableNames,
      release: release,
      onProgress: onProgress,
      onStatusUpdate: onStatusUpdate,
      cancelToken: cancelToken,
    );

    // Clean up legacy installation record & directory after migrating to new app ID
    if (legacyId != null && legacyId.isNotEmpty) {
      try {
        await _registry.removeInstallation(legacyId, deleteFiles: true);
      } catch (_) {
        // Don't fail a successful install under the new ID if legacy cleanup encounters a lock
      }
    }

    // Register per-user Linux .desktop entry so Wayland/X11 Dash shows real icon
    try {
      _desktopEntryService.registerApp(
        definition: app.definition,
        executablePath: exePath,
      );
    } catch (_) {
      // Non-fatal: desktop entry registration must not fail an install
    }

    return exePath;
  }

  /// Launches a suite app.
  Future<Process> launchApp(
    SuiteApp app, {
    List<String> arguments = const [],
    void Function()? onExited,
  }) async {
    final exe = app.executablePath;
    if (!LocalAppRegistry.executableExists(exe)) {
      throw Exception('Cannot launch ${app.name}: Executable not found');
    }

    // Ensure per-user Linux .desktop entry is up to date before launch
    try {
      _desktopEntryService.registerApp(
        definition: app.definition,
        executablePath: exe!,
      );
    } catch (_) {
      // Non-fatal
    }

    return _runnerService.launchApp(
      appId: app.id,
      executablePath: exe!,
      arguments: arguments,
      onExited: onExited,
    );
  }

  /// Stops a running suite application and waits for it to exit.
  Future<void> terminateApp(String appId) {
    return _runnerService.terminateApp(appId);
  }

  /// Uninstalls an application from local disk (including any legacy installation).
  Future<void> uninstallApp(String appId) async {
    if (_runnerService.isAppRunning(appId)) {
      await _runnerService.terminateApp(appId);
    }
    await _registry.removeInstallation(appId, deleteFiles: true);

    for (final def in SuiteConstants.catalog) {
      if (def.id == appId) {
        try {
          _desktopEntryService.unregisterApp(def);
        } catch (_) {
          // Non-fatal
        }
        if (def.legacyId != null) {
          if (_runnerService.isAppRunning(def.legacyId!)) {
            await _runnerService.terminateApp(def.legacyId!);
          }
          await _registry.removeInstallation(def.legacyId!, deleteFiles: true);
        }
      }
    }
  }
}
