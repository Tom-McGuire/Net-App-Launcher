import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scout_launcher/core/app_theme.dart';
import 'package:scout_launcher/core/constants.dart';
import 'package:scout_launcher/data/repositories/device_repository.dart';
import 'package:scout_launcher/data/repositories/fixture_power_repository.dart';
import 'package:scout_launcher/domain/models/release_info.dart';
import 'package:scout_launcher/domain/models/suite_app.dart';
import 'package:scout_launcher/main.dart';
import 'package:scout_launcher/ui/view_models/device_manager_view_model.dart';
import 'package:scout_launcher/ui/view_models/fixture_power_library_view_model.dart';
import 'package:scout_launcher/ui/view_models/launcher_view_model.dart';
import 'package:scout_launcher/ui/views/apps/app_card_item.dart';
import 'package:scout_launcher/ui/views/apps/app_details_dialog.dart';
import 'package:scout_launcher/ui/views/devices/add_device_dialog.dart';
import 'package:scout_launcher/ui/views/devices/create_category_dialog.dart';
import 'package:scout_launcher/ui/views/devices/device_manager_view.dart';
import 'package:scout_launcher/ui/views/devices/edit_device_dialog.dart';
import 'package:scout_launcher/ui/views/launcher_self_update_dialog.dart';
import 'package:scout_launcher/ui/views/power/fixture_import_preview_dialog.dart';
import 'package:scout_launcher/ui/views/power/power_library_view.dart';
import 'package:network_suite_shared/network_suite_shared.dart';
import 'package:provider/provider.dart';
import 'package:sqlite3/sqlite3.dart';

class MockLauncherViewModel extends LauncherViewModel {
  MockLauncherViewModel() : super();

  @override
  Future<void> loadApps({bool forceRefresh = false}) async {
    // Provide fast deterministic mock data for widget test
  }
}

void main() {
  late SharedDeviceDatabase db;
  late SharedFixturePowerDatabase powerDb;

  setUp(() async {
    db = SharedDeviceDatabase(notifyThrottleDuration: Duration.zero);
    await db.init(dbPath: ':memory:');
    powerDb = SharedFixturePowerDatabase(notifyThrottleDuration: Duration.zero);
    await powerDb.init(dbPath: ':memory:');
  });

  tearDown(() {
    db.close();
    powerDb.close();
  });

  group('Light & dark mode sync', () {
    tearDown(() => AppTheme.isDark = true);

    testWidgets('top bar toggle persists theme and re-renders the app',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      AppTheme.isDark = true;

      await tester.pumpWidget(
        NetworkSuiteLauncherApp(
          launcherViewModel: MockLauncherViewModel(),
          deviceManagerViewModel:
              DeviceManagerViewModel(repository: DeviceRepository(database: db)),
          fixturePowerLibraryViewModel: FixturePowerLibraryViewModel(
            repository: FixturePowerRepository(database: powerDb),
          ),
          database: db,
        ),
      );
      await tester.pump();

      Color scaffoldColor() =>
          tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor!;

      expect(scaffoldColor(), const Color(0xFF141414));
      expect(tester.widget<Switch>(find.byKey(const Key('theme_toggle_button'))).value, isFalse);

      // Toggle -> light
      await tester.tap(find.byKey(const Key('theme_toggle_button')));
      await tester.pumpAndSettle();
      expect(await db.getThemeMode(), 'light');
      expect(AppTheme.isDark, isFalse);
      expect(scaffoldColor(), const Color(0xFFF3F4F6));
      expect(tester.widget<Switch>(find.byKey(const Key('theme_toggle_button'))).value, isTrue);

      // Toggle -> dark
      await tester.tap(find.byKey(const Key('theme_toggle_button')));
      await tester.pumpAndSettle();
      expect(await db.getThemeMode(), 'dark');
      expect(scaffoldColor(), const Color(0xFF141414));
    });

    testWidgets('app follows theme changes written to the shared database',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      AppTheme.isDark = true;

      await tester.pumpWidget(
        NetworkSuiteLauncherApp(
          launcherViewModel: MockLauncherViewModel(),
          deviceManagerViewModel:
              DeviceManagerViewModel(repository: DeviceRepository(database: db)),
          fixturePowerLibraryViewModel: FixturePowerLibraryViewModel(
            repository: FixturePowerRepository(database: powerDb),
          ),
          database: db,
        ),
      );
      await tester.pump();

      // Simulates another suite app (or process) changing the theme.
      await db.setThemeMode('light');
      await tester.pumpAndSettle();
      expect(AppTheme.isDark, isFalse);
      expect(tester.widget<Switch>(find.byKey(const Key('theme_toggle_button'))).value, isTrue);
    });
  });

  testWidgets('Network Suite Launcher smoke test', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final deviceVm = DeviceManagerViewModel(repository: DeviceRepository(database: db));
    final powerVm = FixturePowerLibraryViewModel(
      repository: FixturePowerRepository(database: powerDb),
    );
    final launcherVm = MockLauncherViewModel();

    await tester.pumpWidget(
      NetworkSuiteLauncherApp(
        launcherViewModel: launcherVm,
        deviceManagerViewModel: deviceVm,
        fixturePowerLibraryViewModel: powerVm,
        database: db,
      ),
    );
    await tester.pump();

    // Verify top control bar
    expect(find.text('SCOUT LAUNCHER'), findsOneWidget);
    expect(find.text('Store'), findsOneWidget);
    expect(find.text('Shared Devices'), findsOneWidget);
    expect(find.text('Power Library'), findsOneWidget);
    expect(find.text('Interface:'), findsOneWidget);
    expect(find.text('App Default (None)'), findsOneWidget);
    expect(find.byTooltip('Refresh Network Interfaces'), findsOneWidget);
    expect(find.byTooltip('User Manual (PDF)'), findsOneWidget);
    expect(find.text('Demo'), findsOneWidget);
    expect(find.text(SuiteConstants.currentVersion), findsOneWidget);

    // Switch to Shared Devices tab
    await tester.tap(find.text('Shared Devices'));
    await tester.pump();

    // Verify empty state is displayed initially
    expect(find.text('No Devices in Shared Database'), findsOneWidget);
    expect(find.text('Add Device'), findsOneWidget);

    // Add a device to database
    deviceVm.addDevice(
      rawMac: '00:1A:2B:3C:4D:5E',
      name: 'Core Cisco Switch',
      vendor: 'Cisco Systems, Inc.',
      category: 'switch',
    );
    await tester.pump();

    // Verify device row appears in table
    expect(find.text('00:1A:2B:3C:4D:5E'), findsOneWidget);
    expect(find.text('Core Cisco Switch'), findsOneWidget);

    // Update device name at any point
    deviceVm.updateDeviceName('00:1A:2B:3C:4D:5E', 'Distribution Switch A');
    await tester.pump();

    // Verify updated name
    expect(find.text('Distribution Switch A'), findsOneWidget);

    // Verify 'Hide Unnamed' toggle is on by default
    expect(find.text('Hide Unnamed'), findsOneWidget);
    expect(deviceVm.hideDefaultNamed, isTrue);

    // Add an unnamed scanned device
    deviceVm.addDevice(
      rawMac: '11:22:33:44:55:66',
      name: '', // default name 'Device 11:22:33:44:55:66'
    );
    await tester.pump();

    // Default-named device is hidden by default
    expect(find.text('11:22:33:44:55:66'), findsNothing);

    // Tap 'Hide Unnamed' toggle to show unnamed devices
    await tester.tap(find.text('Hide Unnamed'));
    await tester.pump();
    expect(deviceVm.hideDefaultNamed, isFalse);
    expect(find.text('11:22:33:44:55:66'), findsOneWidget);

    // Tap again to hide them
    await tester.tap(find.text('Hide Unnamed'));
    await tester.pump();
    expect(deviceVm.hideDefaultNamed, isTrue);
    expect(find.text('11:22:33:44:55:66'), findsNothing);

    // Update category of discovered device
    deviceVm.updateDeviceCategory('00:1A:2B:3C:4D:5E', 'server');
    await tester.pump();
    expect(find.text('Server'), findsWidgets);

    // Create custom category and assign to device
    deviceVm.createCustomCategory(
      id: 'firewall',
      label: 'Firewall / UTM',
      iconName: 'security',
    );
    await tester.pump();
    expect(find.text('Firewall / UTM'), findsOneWidget); // In filter chips

    deviceVm.updateDeviceCategory('00:1A:2B:3C:4D:5E', 'firewall');
    await tester.pump();
    expect(find.text('Firewall / UTM'), findsWidgets); // In filter chip and table row
  });

  testWidgets('Demo Spotlight Walkthrough loads isolated demo data and clears on finish', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final deviceVm = DeviceManagerViewModel(repository: DeviceRepository(database: db));
    final powerVm = FixturePowerLibraryViewModel(
      repository: FixturePowerRepository(database: powerDb),
    );
    final launcherVm = MockLauncherViewModel();

    await tester.pumpWidget(
      NetworkSuiteLauncherApp(
        launcherViewModel: launcherVm,
        deviceManagerViewModel: deviceVm,
        fixturePowerLibraryViewModel: powerVm,
        database: db,
      ),
    );
    await tester.pump();

    expect(launcherVm.isDemoMode, isFalse);
    expect(deviceVm.isDemoMode, isFalse);
    expect(powerVm.isDemoMode, isFalse);
    expect(db.getDeviceCount(), 0);
    expect(powerDb.getFixtureCount(), 0);

    // Start Demo Walkthrough
    await tester.tap(find.byKey(const Key('demo_walkthrough_button')));
    await tester.pumpAndSettle();

    expect(launcherVm.isDemoMode, isTrue);
    expect(deviceVm.isDemoMode, isTrue);
    expect(powerVm.isDemoMode, isTrue);
    expect(launcherVm.apps.isNotEmpty, isTrue);
    expect(deviceVm.devices.length, 6);
    expect(powerVm.fixtures.length, 5);
    // Strict DB isolation: real SQLite databases must remain untouched
    expect(db.getDeviceCount(), 0);
    expect(powerDb.getFixtureCount(), 0);

    // Step 1 of 5
    expect(find.text('DEMO WALKTHROUGH • STEP 1 OF 5'), findsOneWidget);
    expect(find.text('Top Navigation Tabs'), findsOneWidget);
    expect(find.text('Exit Demo'), findsOneWidget);

    // Advance through steps 2 -> 3 -> 4 -> 5
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('DEMO WALKTHROUGH • STEP 2 OF 5'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('DEMO WALKTHROUGH • STEP 3 OF 5'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('DEMO WALKTHROUGH • STEP 4 OF 5'), findsOneWidget);
    expect(launcherVm.selectedTabIndex, 1);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('DEMO WALKTHROUGH • STEP 5 OF 5'), findsOneWidget);
    expect(find.text('Finish & Clear'), findsOneWidget);
    expect(launcherVm.selectedTabIndex, 2);

    // Finish & Clear
    await tester.tap(find.text('Finish & Clear'));
    await tester.pumpAndSettle();

    expect(launcherVm.isDemoMode, isFalse);
    expect(deviceVm.isDemoMode, isFalse);
    expect(powerVm.isDemoMode, isFalse);
    expect(deviceVm.devices, isEmpty);
    expect(powerVm.fixtures, isEmpty);
    expect(db.getDeviceCount(), 0);
    expect(powerDb.getFixtureCount(), 0);
    expect(find.text('Demo'), findsOneWidget);
  });

  testWidgets('LauncherSelfUpdateDialog renders release details and update actions', (WidgetTester tester) async {
    final release = ReleaseInfo(
      tagName: 'v0.7.0.Beta',
      name: 'Network Suite Launcher v0.7.0.Beta',
      publishedAt: DateTime(2026, 11, 2, 12, 0),
      body: 'Added Windows Inno Setup installer and automated in-app updater.',
      assets: const [
        ReleaseAsset(
          name: 'NetworkSuiteLauncher_windows_x64_Setup.exe',
          downloadUrl: 'https://github.com/Tom-McGuire/Net-App-Launcher/releases/download/v0.7.0.Beta/NetworkSuiteLauncher_windows_x64_Setup.exe',
          sizeBytes: 15728640,
          contentType: 'application/octet-stream',
        ),
        ReleaseAsset(
          name: 'NetworkSuiteLauncher_linux_amd64.deb',
          downloadUrl: 'https://github.com/Tom-McGuire/Net-App-Launcher/releases/download/v0.7.0.Beta/NetworkSuiteLauncher_linux_amd64.deb',
          sizeBytes: 14680064,
          contentType: 'application/vnd.debian.binary-package',
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LauncherSelfUpdateDialog(release: release),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Scout Launcher Update'), findsOneWidget);
    expect(find.textContaining('v0.7.0.Beta'), findsWidgets);
    expect(find.textContaining('Added Windows Inno Setup installer'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    expect(find.text('View on GitHub'), findsOneWidget);
  });

  testWidgets('AppCardItem renders status, buttons, and handles interaction', (WidgetTester tester) async {
    const def = AppCatalogDefinition(
      id: 'arp-scout',
      name: 'ARP & Subnet Scout',
      repoName: 'ARP-Scout',
      defaultExecutableName: 'arp_scout',
      category: 'Discovery & L2',
      summary: 'L2/L3 active subnet discovery.',
      icon: Icons.radar,
    );

    bool installClicked = false;
    bool launchClicked = false;

    // 1. Not installed state
    final notInstalledApp = SuiteApp(
      definition: def,
      status: AppStatus.notInstalled,
      isPublic: true,
      latestRelease: ReleaseInfo(
        tagName: 'v1.0.0',
        name: 'v1.0.0',
        publishedAt: DateTime.now(),
        body: '',
        assets: const [],
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppCardItem(
            app: notInstalledApp,
            onInstallOrUpdate: () => installClicked = true,
            onLaunch: () => launchClicked = true,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('ARP & Subnet Scout'), findsOneWidget);
    expect(find.text('L2/L3 active subnet discovery.'), findsOneWidget);
    expect(find.text('Install v1.0.0'), findsOneWidget);

    await tester.tap(find.text('Install v1.0.0'));
    expect(installClicked, isTrue);

    // 2. Installed state
    const installedApp = SuiteApp(
      definition: def,
      status: AppStatus.installed,
      installedVersion: 'v1.0.0',
      executablePath: '/dummy/bin',
      isPublic: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppCardItem(
            app: installedApp,
            onInstallOrUpdate: () {},
            onLaunch: () => launchClicked = true,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Launch'), findsOneWidget);
    expect(find.text('Manual'), findsNothing);
    await tester.tap(find.text('Launch'));
    expect(launchClicked, isTrue);

    // 3. Manual PDF button visible only when manualPdfUrl is set
    bool manualClicked = false;
    final withManualApp = installedApp.copyWith(
      manualPdfUrl:
          'https://raw.githubusercontent.com/Tom-McGuire/Net-Design/main/USER_MANUAL.pdf',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppCardItem(
            app: withManualApp,
            onInstallOrUpdate: () {},
            onLaunch: () {},
            onDownloadManual: () => manualClicked = true,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Manual'), findsOneWidget);
    await tester.tap(find.text('Manual'));
    expect(manualClicked, isTrue);

    // 4. Running state disables the Running button while keeping Stop enabled (H4)
    var relaunchTapped = false;
    var stopTapped = false;
    final runningApp = installedApp.copyWith(isRunning: true);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppCardItem(
            app: runningApp,
            onInstallOrUpdate: () {},
            onLaunch: () => relaunchTapped = true,
            onStop: () => stopTapped = true,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Running'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
    await tester.tap(find.text('Running'));
    await tester.pump();
    expect(relaunchTapped, isFalse);

    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(stopTapped, isTrue);

    // 5. Downloading state
    const downloadingApp = SuiteApp(
      definition: def,
      status: AppStatus.downloading,
      downloadProgress: 0.65,
      statusMessage: 'Downloading: 65%',
      isPublic: true,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppCardItem(
            app: downloadingApp,
            onInstallOrUpdate: () {},
            onLaunch: () {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Downloading: 65%'), findsOneWidget);
  });

  testWidgets('AppDetailsDialog renders details and triggers uninstall', (WidgetTester tester) async {
    bool uninstalled = false;
    final release = ReleaseInfo(
      tagName: 'v1.2.0',
      name: 'v1.2.0 Release',
      publishedAt: DateTime(2026, 11, 1),
      body: 'Release notes body content',
      assets: const [],
    );

    final app = SuiteApp(
      definition: const AppCatalogDefinition(
        id: 'packet-inspector',
        name: 'Packet Inspector',
        repoName: 'Packet-Inspector',
        defaultExecutableName: 'packet_inspector',
        category: 'Packet Analysis',
        summary: 'Packet decoder',
        icon: Icons.analytics,
      ),
      status: AppStatus.installed,
      installedVersion: 'v1.2.0',
      executablePath: '/path/packet_inspector',
      latestRelease: release,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppDetailsDialog(
            app: app,
            onUninstall: () => uninstalled = true,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Packet Inspector'), findsOneWidget);
    expect(find.textContaining('Packet-Inspector • Packet Analysis'), findsOneWidget);
    expect(find.text('Release notes body content'), findsOneWidget);
    expect(find.text('Uninstall'), findsOneWidget);

    await tester.tap(find.text('Uninstall'));
    expect(uninstalled, isTrue);
  });

  testWidgets('AddDeviceDialog validates MAC and invokes callback', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    String? addedMac;
    String? addedName;

    final db = SharedDeviceDatabase(customDb: sqlite3.openInMemory());
    final vm = DeviceManagerViewModel(repository: DeviceRepository(database: db));

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<DeviceManagerViewModel>.value(
          value: vm,
          child: Scaffold(
            body: AddDeviceDialog(
              onAdd: ({required rawMac, required name, category, vendor, notes}) {
                addedMac = rawMac;
                addedName = name;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Register New Device'), findsOneWidget);

    // Try submitting empty -> triggers error
    await tester.tap(find.text('Add to Inventory'));
    await tester.pump();
    expect(find.textContaining('Enter a valid 12-digit hex MAC address'), findsOneWidget);

    // Enter valid MAC and Name
    await tester.enterText(find.byType(TextField).at(0), '00:1A:2B:3C:4D:5E');
    await tester.enterText(find.byType(TextField).at(1), 'Core Gateway');
    await tester.pump();

    await tester.tap(find.text('Add to Inventory'));
    await tester.pump();

    expect(addedMac, '00:1A:2B:3C:4D:5E');
    expect(addedName, 'Core Gateway');
  });

  testWidgets('EditDeviceDialog populates fields and saves changes', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    String? savedName;
    String? savedCategory;

    final now = DateTime.now();
    final device = SharedDevice(
      macAddress: '00:11:22:33:44:55',
      name: 'Server Node',
      deviceType: 'server',
      vendor: 'Dell Inc.',
      notes: 'Rack 2',
      sourceApp: 'launcher',
      createdAt: now,
      updatedAt: now,
    );

    final db = SharedDeviceDatabase(customDb: sqlite3.openInMemory());
    final vm = DeviceManagerViewModel(repository: DeviceRepository(database: db));

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<DeviceManagerViewModel>.value(
          value: vm,
          child: Scaffold(
            body: EditDeviceDialog(
              device: device,
              onSave: ({required name, required category, vendor, notes}) {
                savedName = name;
                savedCategory = category;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Edit Device Details'), findsOneWidget);
    expect(find.text('00:11:22:33:44:55'), findsOneWidget);
    expect(find.text('Server Node'), findsOneWidget);

    // Change name
    await tester.enterText(find.widgetWithText(TextField, 'Server Node'), 'Primary Server');
    await tester.pump();

    await tester.tap(find.text('Save Details'));
    await tester.pump();

    expect(savedName, 'Primary Server');
    expect(savedCategory, 'server');
  });

  testWidgets('CreateCategoryDialog creates custom category', (WidgetTester tester) async {
    String? createdId;
    String? createdLabel;
    String? createdIcon;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CreateCategoryDialog(
            onCreate: ({required id, required label, iconName = 'devices_other', colorHex}) {
              createdId = id;
              createdLabel = label;
              createdIcon = iconName;
            },
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Create Custom Category'), findsOneWidget);

    // Enter label
    await tester.enterText(find.byType(TextField).at(0), 'Access Point');
    await tester.pump();

    await tester.tap(find.text('Create Category'));
    await tester.pump();

    expect(createdId, 'access_point');
    expect(createdLabel, 'Access Point');
    expect(createdIcon, isNotNull);
  });

  testWidgets('DeviceManagerView supports multi-selection and batch delete with confirmation', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final repo = DeviceRepository(database: db);
    final vm = DeviceManagerViewModel(repository: repo);
    addTearDown(() => vm.dispose());

    vm.addDevice(rawMac: '11:22:33:44:55:66', name: 'Server Alpha');
    vm.addDevice(rawMac: '66:55:44:33:22:11', name: 'Printer Beta');

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider<DeviceManagerViewModel>.value(
          value: vm,
          child: const Scaffold(
            body: DeviceManagerView(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Server Alpha'), findsOneWidget);
    expect(find.text('Printer Beta'), findsOneWidget);

    // Initial state: no batch action bar
    expect(find.textContaining('devices selected'), findsNothing);

    // Tap master checkbox (in header)
    final masterCheckbox = find.byType(Checkbox).first;
    await tester.tap(masterCheckbox);
    await tester.pump();

    // Verify batch action bar is shown
    expect(find.text('2 devices selected'), findsOneWidget);
    expect(find.text('Delete Selected (2)'), findsOneWidget);

    // Tap "Delete Selected (2)"
    await tester.tap(find.text('Delete Selected (2)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Confirm dialog is visible
    expect(find.text('Confirm Batch Deletion'), findsOneWidget);
    expect(find.textContaining('Are you sure you want to delete 2 devices'), findsOneWidget);

    // Tap "Delete Devices"
    await tester.tap(find.widgetWithText(FilledButton, 'Delete Devices'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Verify devices were deleted
    expect(find.text('Server Alpha'), findsNothing);
    expect(find.text('Printer Beta'), findsNothing);
    expect(vm.devices.isEmpty, isTrue);
  });

  group('Fixture Power Library UI (Issue #9)', () {
    FixturePowerRecord makeFixture(
      String id, {
      String manufacturer = 'Robe',
      String model = 'Esprite Profile',
      VoltageBand band = VoltageBand.v230To240,
      bool withStates = true,
      bool withInrush = true,
    }) {
      final now = DateTime.utc(2026, 12, 10, 12, 0);
      return FixturePowerRecord(
        id: id,
        manufacturer: manufacturer,
        model: model,
        mode: 'Standard',
        category: 'LED Profile',
        voltageBand: band,
        nominalVoltageV: band.defaultNominalVoltageV,
        nominalFrequencyHz: band == VoltageBand.v110To120 ? 60.0 : 50.0,
        tags: const ['FOH'],
        createdAt: now,
        updatedAt: now,
        states: withStates
            ? FixtureStateTelemetry(
                supplyContext: FixtureStateSupplyContext(
                  recordedAt: now,
                  measuredVoltageV: band.defaultNominalVoltageV,
                ),
                fullLoad: const FixtureLoadState(
                  activePowerW: 840.0,
                  apparentPowerVa: 865.0,
                  reactivePowerVar: 198.0,
                  currentRmsA: 3.7,
                  powerFactor: 0.97,
                  displacementPf: 0.98,
                  crestFactor: 1.48,
                  thdIPercent: 8.6,
                  neutralFactorKn: 0.15,
                  harmonicsIPercent: {'H3': 6.4},
                ),
                updatedAt: now,
              )
            : null,
        inrush: withInrush
            ? FixtureInrushTelemetry(
                supplyContext: FixtureInrushSupplyContext(
                  recordedAt: now,
                  measuredVoltageV: band.defaultNominalVoltageV,
                  sourceImpedanceZsOhm: 0.24,
                  coldStartVerified: true,
                ),
                iPeakA: 46.5,
                iRmsHalfCycleA: 24.8,
                pulseWidthT50Ms: 2.4,
                i2t100msA2s: 6.84,
                envelope50msA: const [46.5, 30.0, 15.0, 6.0],
                updatedAt: now,
              )
            : null,
      );
    }

    testWidgets('PowerLibraryView filters, inspects, edits metadata, and batch deletes',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      powerDb.upsertFixture(makeFixture('robe-esprite-230v'));
      powerDb.upsertFixture(makeFixture(
        'etc-s4-120v',
        manufacturer: 'ETC',
        model: 'Source Four LED',
        band: VoltageBand.v110To120,
        withInrush: false,
      ));

      final vm = FixturePowerLibraryViewModel(
        repository: FixturePowerRepository(database: powerDb),
        searchDebounce: Duration.zero,
      );
      addTearDown(vm.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: ChangeNotifierProvider<FixturePowerLibraryViewModel>.value(
            value: vm,
            child: const Scaffold(body: PowerLibraryView()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Summary strip + rows visible
      expect(find.text('Robe Esprite Profile'), findsOneWidget);
      expect(find.text('ETC Source Four LED'), findsOneWidget);
      expect(find.textContaining('2 fixtures  •  1 complete  •  1 missing inrush'), findsOneWidget);

      // Click row to open Telemetry Inspector Dialog
      await tester.tap(find.text('Robe Esprite Profile'));
      await tester.pumpAndSettle();
      expect(find.text('Steady-State Telemetry (fixture_states)'), findsOneWidget);
      expect(find.text('Inrush Telemetry (fixture_inrush)'), findsOneWidget);
      expect(find.textContaining('50 ms Inrush Decay Envelope'), findsOneWidget);

      // Open Edit Metadata from Inspector
      await tester.tap(find.text('Edit Metadata'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Fixture Metadata'), findsOneWidget);
      expect(find.textContaining('Non-destructive edit'), findsOneWidget);
      await tester.tap(find.text('Save Metadata'));
      await tester.pumpAndSettle();

      // Multi-select all and delete
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('2 fixtures selected'), findsOneWidget);
      await tester.tap(find.text('Delete Selected'));
      await tester.pumpAndSettle();
      expect(find.text('Delete Selected Fixtures?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete Selected').last);
      await tester.pumpAndSettle();
      expect(vm.totalCount, 0);
    });

    testWidgets('FixtureImportPreviewDialog renders groups and returns decisions',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      powerDb.upsertFixture(makeFixture('merge-id', withInrush: false));
      powerDb.upsertFixture(makeFixture('conflict-id'));
      powerDb.upsertFixture(makeFixture('mismatch-id', band: VoltageBand.v230To240));

      final incoming = [
        makeFixture('brand-new-id'),
        makeFixture('merge-id', withStates: false, withInrush: true),
        makeFixture('conflict-id'),
        makeFixture('mismatch-id', band: VoltageBand.v110To120),
      ];
      final analysis = powerDb.analyzeImport(incoming);
      Map<String, FixtureImportDecision>? result;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showDialog<Map<String, FixtureImportDecision>>(
                      context: context,
                      builder: (_) => FixtureImportPreviewDialog(
                        analysis: analysis,
                        sourceLabel: 'touring.fixturepack.json',
                      ),
                    );
                  },
                  child: const Text('Open Import'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Import'));
      await tester.pumpAndSettle();

      expect(find.text('Smart Merge Import Preview'), findsOneWidget);
      expect(find.text('New Fixtures (1)'), findsOneWidget);
      expect(find.text('Auto-Fill Missing Telemetry Blocks (1)'), findsOneWidget);
      expect(find.text('Cross-Voltage Band Mismatches (1)'), findsOneWidget);
      expect(find.text('Conflicts (1)'), findsOneWidget);

      await tester.ensureVisible(find.text('All Overwrite'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All Overwrite'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Commit Import'));
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!['merge-id']?.resolution, FixtureConflictResolution.mergeMissingBlocks);
      expect(result!['conflict-id']?.resolution, FixtureConflictResolution.overwriteWithIncoming);
      expect(result!['mismatch-id']?.resolution, FixtureConflictResolution.importAsVariant);
    });
  });
}
