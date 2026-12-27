import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:network_suite_shared/network_suite_shared.dart';
import 'package:provider/provider.dart';

import 'core/app_theme.dart';
import 'core/constants.dart';
import 'data/services/local_app_registry.dart';
import 'ui/view_models/device_manager_view_model.dart';
import 'ui/view_models/fixture_power_library_view_model.dart';
import 'ui/view_models/launcher_view_model.dart';
import 'ui/views/launcher_main_screen.dart';

/// Parsed startup control flags for Scout Launcher GUI (`SuiteControlServer`).
class LauncherStartupOptions {
  final int controlPort;
  final String controlHost;
  final String? controlToken;
  final bool disableControlServer;
  final String? dataDir;

  const LauncherStartupOptions({
    this.controlPort = SuiteControlPorts.scoutLauncher,
    this.controlHost = '127.0.0.1',
    this.controlToken,
    this.disableControlServer = false,
    this.dataDir,
  });

  factory LauncherStartupOptions.parse(
    List<String> args, {
    Map<String, String>? environment,
  }) {
    var port = SuiteControlPorts.scoutLauncher;
    var host = '127.0.0.1';
    String? token;
    var disable = false;
    String? dataDir;

    for (var i = 0; i < args.length; i++) {
      final arg = args[i];
      if (arg == '--no-control-server') {
        disable = true;
      } else if (arg == '--control-port' && i + 1 < args.length) {
        port = int.tryParse(args[++i]) ?? port;
      } else if (arg == '--control-host' && i + 1 < args.length) {
        host = args[++i].trim();
      } else if (arg == '--control-token' && i + 1 < args.length) {
        token = args[++i].trim();
      } else if (arg == '--data-dir' && i + 1 < args.length) {
        dataDir = args[++i].trim();
      }
    }

    final env = environment ?? Platform.environment;
    token ??= env['SCOUT_CONTROL_TOKEN']?.trim();
    if (token != null && token.isEmpty) token = null;

    return LauncherStartupOptions(
      controlPort: port,
      controlHost: host.isEmpty ? '127.0.0.1' : host,
      controlToken: token,
      disableControlServer: disable,
      dataDir: (dataDir != null && dataDir.isNotEmpty) ? dataDir : null,
    );
  }
}

/// Creates a [SuiteControlServer] bound to Scout Launcher's shared databases
/// and catalog metadata (port `44107` by default).
SuiteControlServer createLauncherControlServer({
  required LauncherStartupOptions options,
  required SharedDeviceDatabase deviceDb,
  required SharedFixturePowerDatabase powerDb,
  LocalAppRegistry? appRegistry,
  SuiteRuntimeRegistry? runtimeRegistry,
  FutureOr<void> Function()? onShutdown,
}) {
  final reg = appRegistry ?? LocalAppRegistry();
  return SuiteControlServer(
    appId: SuiteMetadataConstants.appId,
    version: SuiteConstants.currentVersion,
    port: options.controlPort,
    host: options.controlHost,
    mode: 'gui',
    authToken: options.controlToken,
    runtimeRegistry: runtimeRegistry ?? SuiteRuntimeRegistry(),
    onStatus: () => {
      'appId': SuiteMetadataConstants.appId,
      'version': SuiteConstants.currentVersion,
      'isRunning': true,
      'mode': 'gui',
      'dataDir': SuitePaths.rootDataDir(),
      'counts': {
        'catalogApps': SuiteCatalogMetadata.catalog.length,
        'installedApps': reg.loadRegistry().length,
        'devices': deviceDb.isInitialized ? deviceDb.getDeviceCount() : 0,
        'fixtures': powerDb.isInitialized ? powerDb.getFixtureCount() : 0,
      },
    },
    onCapabilities: () => {
      'appId': SuiteMetadataConstants.appId,
      'appName': SuiteConstants.appTitle,
      'version': SuiteConstants.currentVersion,
      'defaultControlPort': SuiteControlPorts.scoutLauncher,
      'supportedModes': const ['gui', 'connect'],
      'actions': const [
        {'name': 'list-apps', 'description': 'Return installed app records.'},
        {'name': 'list-devices', 'description': 'Return shared_devices.db rows.'},
        {'name': 'list-fixtures', 'description': 'Return fixture_power.db rows.'},
        {'name': 'set-theme', 'description': 'Switch suite theme (dark|light).'},
      ],
    },
    onResults: () => {
      'themeMode': AppTheme.themeMode,
      'installedApps': reg
          .loadRegistry()
          .values
          .map((r) => r.toJson())
          .toList(growable: false),
      'deviceCount': deviceDb.isInitialized ? deviceDb.getDeviceCount() : 0,
      'fixtureCount': powerDb.isInitialized ? powerDb.getFixtureCount() : 0,
    },
    onAction: (actionName, params) async {
      switch (actionName) {
        case 'list-apps':
          return {
            'apps': reg
                .loadRegistry()
                .values
                .map((r) => r.toJson())
                .toList(growable: false),
          };
        case 'list-devices':
          final devices = deviceDb.isInitialized
              ? deviceDb.getAllDevices()
              : const <SharedDevice>[];
          return {
            'count': devices.length,
            'devices': devices.map((d) => d.toMap()).toList(growable: false),
          };
        case 'list-fixtures':
          final fixtures = powerDb.isInitialized
              ? powerDb.getFixtures()
              : const <FixturePowerRecord>[];
          return {
            'count': fixtures.length,
            'fixtures': fixtures
                .map((f) => {'id': f.id, 'manufacturer': f.manufacturer, 'model': f.model, 'voltageBand': f.voltageBand.key})
                .toList(growable: false),
          };
        case 'set-theme':
          final mode = (params['mode'] as String?)?.trim().toLowerCase();
          if (mode != 'dark' && mode != 'light') {
            throw ArgumentError('Invalid theme mode "$mode". Expected dark or light.');
          }
          if (deviceDb.isInitialized) {
            await deviceDb.setThemeMode(mode!);
          }
          return {'themeMode': mode};
        default:
          throw UnsupportedError('Unknown action "$actionName".');
      }
    },
    onShutdown: onShutdown,
  );
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final options = LauncherStartupOptions.parse(args);
  if (options.dataDir != null) {
    SuitePaths.setDataDirOverride(options.dataDir);
  }

  // Initialize the cross-process SQLite databases in standard (or sandboxed) location
  await SharedDeviceDatabase.instance.init(
    dbPath: SuitePaths.sharedDevicesDbPath(),
  );
  try {
    await SharedFixturePowerDatabase.instance.init(
      dbPath: SuitePaths.fixturePowerDbPath(),
    );
  } catch (_) {
    // Handled gracefully with a banner inside FixturePowerLibraryViewModel.
  }

  // Apply the suite-wide theme before the first frame to avoid a flash.
  AppTheme.applyThemeMode(await SharedDeviceDatabase.instance.getThemeMode());

  SuiteControlServer? controlServer;
  if (!options.disableControlServer) {
    final server = createLauncherControlServer(
      options: options,
      deviceDb: SharedDeviceDatabase.instance,
      powerDb: SharedFixturePowerDatabase.instance,
      onShutdown: () async {
        await controlServer?.stop();
        exit(0);
      },
    );
    try {
      await server.start();
      controlServer = server;
    } catch (_) {
      // Non-fatal: e.g. port 44107 already bound by another instance.
    }
  }

  runApp(NetworkSuiteLauncherApp(controlServer: controlServer));
}

class NetworkSuiteLauncherApp extends StatefulWidget {
  final LauncherViewModel? launcherViewModel;
  final DeviceManagerViewModel? deviceManagerViewModel;
  final FixturePowerLibraryViewModel? fixturePowerLibraryViewModel;

  /// Source of the suite-wide theme mode. Defaults to the shared database.
  final SharedDeviceDatabase? database;

  /// Active loopback [SuiteControlServer] (port 44107) to tear down on app exit.
  final SuiteControlServer? controlServer;

  const NetworkSuiteLauncherApp({
    super.key,
    this.launcherViewModel,
    this.deviceManagerViewModel,
    this.fixturePowerLibraryViewModel,
    this.database,
    this.controlServer,
  });

  @override
  State<NetworkSuiteLauncherApp> createState() =>
      _NetworkSuiteLauncherAppState();
}

class _NetworkSuiteLauncherAppState extends State<NetworkSuiteLauncherApp> {
  late final SharedDeviceDatabase _db;
  StreamSubscription<void>? _dbSub;

  @override
  void initState() {
    super.initState();
    _db = widget.database ?? SharedDeviceDatabase.instance;
    _syncTheme();
    // Fires for local writes and for writes made by other suite processes.
    _dbSub = _db.onDatabaseChanged.listen((_) => _syncTheme());
  }

  Future<void> _syncTheme() async {
    final mode = await _db.getThemeMode();
    if (!mounted || mode == AppTheme.themeMode) return;
    setState(() => AppTheme.applyThemeMode(mode));
  }

  @override
  void dispose() {
    _dbSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<SharedDeviceDatabase>.value(value: _db),
        ChangeNotifierProvider(
          create: (_) => widget.launcherViewModel ?? LauncherViewModel(),
        ),
        ChangeNotifierProvider(
          create: (_) => widget.deviceManagerViewModel ?? DeviceManagerViewModel(),
        ),
        ChangeNotifierProvider(
          create: (_) =>
              widget.fixturePowerLibraryViewModel ??
              FixturePowerLibraryViewModel(),
        ),
      ],
      child: MaterialApp(
        title: 'Scout Launcher',
        debugShowCheckedModeBanner: false,
        themeMode: AppTheme.isDark ? ThemeMode.dark : ThemeMode.light,
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        // Re-keying forces every descendant to re-resolve AppTheme.* getters.
        home: KeyedSubtree(
          key: ValueKey(AppTheme.themeMode),
          child: LauncherMainScreen(controlServer: widget.controlServer),
        ),
      ),
    );
  }
}
