import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import '../../core/constants.dart';
import '../../data/repositories/suite_repository.dart';
import '../../data/services/app_installer_service.dart';
import '../../data/services/local_app_registry.dart';
import '../../domain/models/dependency_info.dart';
import '../../domain/models/network_adapter_option.dart';
import '../../domain/models/release_info.dart';
import '../../domain/models/suite_app.dart';

class LauncherViewModel extends ChangeNotifier {
  final SuiteRepository _repository;
  bool _disposed = false;
  DownloadCancelToken? _activeCancelToken;

  LauncherViewModel({SuiteRepository? repository})
      : _repository = repository ?? SuiteRepository() {
    loadApps();
    refreshAdapters();
  }

  List<SuiteApp> _apps = [];
  bool _isLoading = false;
  String _searchQuery = '';
  String? _selectedCategory;
  bool _showUnreleased = false;
  String? _activeDownloadingAppId;
  double _activeDownloadProgress = 0.0;
  String? _activeStatusMessage;
  String? _errorMessage;
  int _selectedTabIndex = 0;
  ReleaseInfo? _launcherSelfUpdate;
  List<NetworkAdapterOption> _adapters = [];
  NetworkAdapterOption? _selectedAdapter;
  bool _hasUserSelectedAdapter = false;
  bool _isDemoMode = false;
  List<SuiteApp>? _preDemoApps;
  List<NetworkAdapterOption>? _preDemoAdapters;
  NetworkAdapterOption? _preDemoSelectedAdapter;
  bool _preDemoShowUnreleased = false;
  int _preDemoTabIndex = 0;

  List<SuiteApp> get apps => _apps;
  bool get isDemoMode => _isDemoMode;
  bool get isLoading => _isLoading;
  String get searchQuery => _searchQuery;
  String? get selectedCategory => _selectedCategory;
  bool get showUnreleased => _showUnreleased;
  String? get activeDownloadingAppId => _activeDownloadingAppId;
  bool get isDownloading => _activeDownloadingAppId != null;
  double get activeDownloadProgress => _activeDownloadProgress;
  String? get activeStatusMessage => _activeStatusMessage;
  String? get errorMessage => _errorMessage;
  bool get isRateLimited => _repository.isRateLimited;
  DateTime? get rateLimitResetTime => _repository.rateLimitResetTime;
  List<NetworkAdapterOption> get adapters => _adapters;
  NetworkAdapterOption? get selectedAdapter => _selectedAdapter;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  bool _updateAppById(String appId, SuiteApp Function(SuiteApp current) updater) {
    final idx = _apps.indexWhere((a) => a.id == appId);
    if (idx == -1) return false;
    _apps[idx] = updater(_apps[idx]);
    return true;
  }

  SuiteApp? findAppById(String appId) {
    for (final app in _apps) {
      if (app.id == appId) return app;
    }
    return null;
  }

  void cancelActiveDownload() {
    _activeCancelToken?.cancel();
  }

  String? get rateLimitResetDescription {
    final reset = _repository.rateLimitResetTime;
    if (reset == null) return null;
    final diff = reset.difference(DateTime.now());
    final timeStr = DateFormat('h:mm a').format(reset);
    if (diff.isNegative) {
      return 'Resets momentarily';
    } else if (diff.inMinutes > 0) {
      return 'Resets in ${diff.inMinutes + 1}m (at $timeStr)';
    } else {
      return 'Resets in ${diff.inSeconds}s (at $timeStr)';
    }
  }
  int get selectedTabIndex => _selectedTabIndex;
  ReleaseInfo? get launcherSelfUpdate => _launcherSelfUpdate;
  bool get isLauncherUpdateAvailable => _launcherSelfUpdate != null;

  /// Returns filtered list of applications based on search and category filter.
  List<SuiteApp> get filteredApps {
    return _apps.where((app) {
      if (_selectedCategory != null &&
          _selectedCategory != 'All' &&
          app.category != _selectedCategory) {
        return false;
      }

      if (_searchQuery.trim().isNotEmpty) {
        final q = _searchQuery.trim().toLowerCase();
        final matchesName = app.name.toLowerCase().contains(q);
        final matchesSummary = app.summary.toLowerCase().contains(q);
        final matchesCategory = app.category.toLowerCase().contains(q);
        if (!matchesName && !matchesSummary && !matchesCategory) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  /// Available categories derived from the catalog.
  List<String> get availableCategories {
    final categories = {'All'};
    for (final def in SuiteConstants.catalog) {
      categories.add(def.category);
    }
    return categories.toList();
  }

  void switchTab(int index) {
    if (_selectedTabIndex != index) {
      _selectedTabIndex = index;
      notifyListeners();
    }
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    notifyListeners();
  }

  void setSelectedCategory(String? category) {
    _selectedCategory = category;
    notifyListeners();
  }

  void setSelectedAdapter(NetworkAdapterOption? adapter) {
    _selectedAdapter = adapter;
    _hasUserSelectedAdapter = true;
    notifyListeners();
  }

  Future<void> refreshAdapters({
    Future<List<NetworkAdapterOption>> Function()? discoverFn,
  }) async {
    final list = await (discoverFn != null
        ? discoverFn()
        : NetworkAdapterOption.discoverAdapters());
    if (_disposed) return;
    if (_disposed || _isDemoMode) return;
    _adapters = list;
    if (_selectedAdapter != null) {
      if (!_adapters.contains(_selectedAdapter)) {
        _selectedAdapter = _adapters.firstOrNull;
      }
    } else if (!_hasUserSelectedAdapter) {
      _selectedAdapter = _adapters.firstOrNull;
    }
    _safeNotify();
  }

  /// Populates realistic in-memory demo apps and adapters without touching disk.
  void startDemoMode() {
    if (_isDemoMode || isDownloading) return;
    _preDemoApps = List<SuiteApp>.from(_apps);
    _preDemoAdapters = List<NetworkAdapterOption>.from(_adapters);
    _preDemoSelectedAdapter = _selectedAdapter;
    _preDemoShowUnreleased = _showUnreleased;
    _preDemoTabIndex = _selectedTabIndex;

    _isDemoMode = true;
    _isLoading = false;
    _errorMessage = null;
    _searchQuery = '';
    _selectedCategory = null;
    _selectedTabIndex = 0;

    final now = DateTime.now();
    ReleaseInfo demoRelease(String tag) => ReleaseInfo(
          tagName: tag,
          name: tag,
          publishedAt: now,
          body: 'Demo release notes',
          assets: const [],
        );

    final demoApps = <SuiteApp>[];
    for (final def in SuiteConstants.catalog) {
      switch (def.id) {
        case 'show-scout':
          demoApps.add(
            SuiteApp(
              definition: def,
              status: AppStatus.installed,
              isPublic: true,
              installedVersion: 'v0.6.0.Beta',
              latestRelease: demoRelease('v0.6.0.Beta'),
              executablePath: '/demo/show_scout',
              isRunning: true,
              manualPdfUrl: def.defaultManualUrl,
            ),
          );
          break;
        case 'arp-scout':
          demoApps.add(
            SuiteApp(
              definition: def,
              status: AppStatus.updateAvailable,
              isPublic: true,
              installedVersion: 'v0.8.2.Beta',
              latestRelease: demoRelease('v0.9.0.Beta'),
              executablePath: '/demo/arp_scout',
              manualPdfUrl: def.defaultManualUrl,
            ),
          );
          break;
        case 'design-scout':
          demoApps.add(
            SuiteApp(
              definition: def,
              status: AppStatus.installed,
              isPublic: true,
              installedVersion: 'v0.7.5.Beta',
              latestRelease: demoRelease('v0.7.5.Beta'),
              executablePath: '/demo/design_scout',
              manualPdfUrl: def.defaultManualUrl,
            ),
          );
          break;
        case 'tshark-interface':
          demoApps.add(
            SuiteApp(
              definition: def,
              status: AppStatus.notInstalled,
              isPublic: true,
              latestRelease: demoRelease('v0.7.0.Beta'),
              dependencyInfo: const DependencyInfo(
                id: 'tshark',
                name: 'Wireshark / TShark',
                isInstalled: false,
                installCommand: 'winget install -e --id WiresharkFoundation.Wireshark',
              ),
            ),
          );
          break;
        case 'packet-scout':
        case 'socket-scout':
        case 'multicast-scout':
        case 'syslog-scout':
          demoApps.add(
            SuiteApp(
              definition: def,
              status: AppStatus.installed,
              isPublic: true,
              installedVersion: 'v0.8.0.Beta',
              latestRelease: demoRelease('v0.8.0.Beta'),
              executablePath: '/demo/${def.defaultExecutableName}',
            ),
          );
          break;
        default:
          demoApps.add(
            SuiteApp(
              definition: def,
              status: AppStatus.notInstalled,
              isPublic: true,
              latestRelease: demoRelease('v0.6.5.Beta'),
            ),
          );
      }
    }

    _apps = demoApps;
    _adapters = const [
      NetworkAdapterOption(name: 'Ethernet (AV Mgmt)', ipAddress: '10.10.20.45'),
      NetworkAdapterOption(name: 'Wi-Fi (Production)', ipAddress: '192.168.50.102'),
    ];
    _selectedAdapter = _adapters.first;
    _safeNotify();
  }

  /// Exits Demo Mode and restores the real application and adapter state.
  void endDemoMode() {
    if (!_isDemoMode) return;
    _isDemoMode = false;
    _apps = _preDemoApps ?? [];
    _adapters = _preDemoAdapters ?? [];
    _selectedAdapter = _preDemoSelectedAdapter;
    _showUnreleased = _preDemoShowUnreleased;
    _selectedTabIndex = _preDemoTabIndex;
    _preDemoApps = null;
    _preDemoAdapters = null;
    _preDemoSelectedAdapter = null;
    _searchQuery = '';
    _selectedCategory = null;
    _safeNotify();
  }

  void toggleShowUnreleased() {
    if (isDownloading) return;
    _showUnreleased = !_showUnreleased;
    loadApps();
  }

  Future<void> loadApps({bool forceRefresh = false}) async {
    if (_isDemoMode) return;
    _isLoading = true;
    _errorMessage = null;
    _safeNotify();

    try {
      final results = await Future.wait([
        _repository.loadSuiteApps(
          includeUnreleased: _showUnreleased,
          forceRefresh: forceRefresh,
        ),
        _repository.checkLauncherSelfUpdate(forceRefresh: forceRefresh),
      ]);
      if (_disposed) return;

      final loadedApps = results[0] as List<SuiteApp>;
      // Preserve in-progress download state if loadApps raced with an active install
      final activeId = _activeDownloadingAppId;
      if (activeId != null) {
        final activeIdx = loadedApps.indexWhere((a) => a.id == activeId);
        if (activeIdx != -1) {
          loadedApps[activeIdx] = loadedApps[activeIdx].copyWith(
            status: AppStatus.downloading,
            downloadProgress: _activeDownloadProgress,
            statusMessage: _activeStatusMessage,
          );
        }
      }

      _apps = loadedApps;
      _launcherSelfUpdate = results[1] as ReleaseInfo?;
    } catch (e) {
      _errorMessage = 'Failed to discover suite applications: $e';
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  Future<void> installOrUpdate(SuiteApp app) async {
    if (_activeDownloadingAppId != null) return;

    final previousStatus = app.status;
    final cancelToken = DownloadCancelToken();
    _activeCancelToken = cancelToken;
    _activeDownloadingAppId = app.id;
    _activeDownloadProgress = 0.0;
    _activeStatusMessage = 'Initializing download...';
    _errorMessage = null;

    var lastNotifiedPercent = -1;
    var lastProgressNotifyTime = DateTime.fromMillisecondsSinceEpoch(0);

    // Update app status locally to downloading (always resolved by app.id)
    if (_updateAppById(
      app.id,
      (current) => current.copyWith(
        status: AppStatus.downloading,
        downloadProgress: 0.0,
        statusMessage: _activeStatusMessage,
      ),
    )) {
      _safeNotify();
    }

    try {
      final exePath = await _repository.installApp(
        app: app,
        cancelToken: cancelToken,
        onProgress: (progress, received, total) {
          _activeDownloadProgress = progress;
          final percent = (progress * 100).floor();
          final now = DateTime.now();
          final shouldNotify = percent != lastNotifiedPercent ||
              now.difference(lastProgressNotifyTime) >= const Duration(milliseconds: 100) ||
              progress >= 1.0;
          if (!shouldNotify) return;

          lastNotifiedPercent = percent;
          lastProgressNotifyTime = now;
          final msg = total > 0
              ? 'Downloading: ${(progress * 100).toStringAsFixed(0)}%'
              : 'Downloading: ${(received / (1024 * 1024)).toStringAsFixed(1)} MB';
          _activeStatusMessage = msg;

          if (_updateAppById(
            app.id,
            (current) => current.copyWith(
              status: AppStatus.downloading,
              downloadProgress: progress,
              statusMessage: msg,
            ),
          )) {
            _safeNotify();
          }
        },
        onStatusUpdate: (msg) {
          _activeStatusMessage = msg;
          if (_updateAppById(
            app.id,
            (current) => current.copyWith(
              status: AppStatus.downloading,
              statusMessage: msg,
            ),
          )) {
            _safeNotify();
          }
        },
      );

      // Successfully installed
      _updateAppById(
        app.id,
        (current) => current.copyWith(
          status: AppStatus.installed,
          installedVersion: app.latestRelease?.tagName,
          executablePath: exePath,
          downloadProgress: 1.0,
          statusMessage: 'Ready to launch',
        ),
      );
    } on DownloadCancelledException {
      _updateAppById(
        app.id,
        (current) => current.copyWith(
          status: previousStatus,
          downloadProgress: 0.0,
          statusMessage: 'Download cancelled',
        ),
      );
    } catch (e) {
      _errorMessage = 'Installation of ${app.name} failed: $e';
      _updateAppById(
        app.id,
        (current) {
          // If an existing working installation is still intact on disk, keep it
          // launchable instead of locking the card into an unlaunchable error state.
          final hasWorkingInstall = current.installedVersion != null &&
              LocalAppRegistry.executableExists(current.executablePath);
          return current.copyWith(
            status: hasWorkingInstall ? previousStatus : AppStatus.error,
            downloadProgress: 0.0,
            statusMessage: e.toString(),
          );
        },
      );
    } finally {
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
      _activeDownloadingAppId = null;
      _activeDownloadProgress = 0.0;
      _activeStatusMessage = null;
      _safeNotify();
    }
  }

  Future<void> launch(SuiteApp app) async {
    if (app.isRunning || _repository.isAppRunning(app.id)) {
      return;
    }

    _errorMessage = null;

    if (_updateAppById(app.id, (current) => current.copyWith(isRunning: true))) {
      _safeNotify();
    }

    final launchArgs = <String>[
      if (_selectedAdapter != null) ...[
        '--adapter-ip',
        _selectedAdapter!.ipAddress,
        '--adapter-name',
        _selectedAdapter!.name,
      ],
    ];

    try {
      await _repository.launchApp(
        app,
        arguments: launchArgs,
        onExited: () {
          if (_updateAppById(app.id, (current) => current.copyWith(isRunning: false))) {
            _safeNotify();
          }
        },
      );
    } catch (e) {
      _errorMessage = 'Failed to launch ${app.name}: $e';
      _updateAppById(app.id, (current) => current.copyWith(isRunning: false));
      _safeNotify();
    }
  }

  /// Terminates a currently running suite application and awaits exit.
  Future<void> stop(SuiteApp app) async {
    await _repository.terminateApp(app.id);
    if (_updateAppById(app.id, (current) => current.copyWith(isRunning: false))) {
      _safeNotify();
    }
  }

  /// Uninstalls a locally installed suite application.
  Future<void> uninstall(SuiteApp app) async {
    _errorMessage = null;
    try {
      await _repository.uninstallApp(app.id);
      final idx = _apps.indexWhere((a) => a.id == app.id);
      if (idx != -1) {
        final updated = _apps[idx];
        if (!updated.isPublic && !_showUnreleased) {
          _apps.removeAt(idx);
        } else {
          _apps[idx] = SuiteApp(
            definition: updated.definition,
            status: AppStatus.notInstalled,
            isPublic: updated.isPublic,
            installedVersion: null,
            latestRelease: updated.latestRelease,
            executablePath: null,
            dependencyInfo: updated.dependencyInfo,
            isRunning: false,
            manualPdfUrl: updated.manualPdfUrl,
          );
        }
        _safeNotify();
      }
    } catch (e) {
      _errorMessage = 'Failed to uninstall ${app.name}: $e';
      _safeNotify();
    }
  }

  /// Downloads the PDF manual bytes for [app].
  /// Returns `null` if unavailable or on error.
  Future<Uint8List?> downloadManualBytes(SuiteApp app) async {
    final url = app.manualPdfUrl;
    if (url == null || url.trim().isEmpty) return null;
    try {
      return await _repository.downloadManualBytes(url);
    } catch (e) {
      _errorMessage = 'Failed to download manual for ${app.name}: $e';
      _safeNotify();
      return null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _activeCancelToken?.cancel();
    super.dispose();
  }
}
