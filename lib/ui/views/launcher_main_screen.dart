import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import 'package:network_suite_shared/network_suite_shared.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/app_theme.dart';
import '../../core/constants.dart';
import '../../domain/models/network_adapter_option.dart';
import '../view_models/device_manager_view_model.dart';
import '../view_models/fixture_power_library_view_model.dart';
import '../view_models/launcher_view_model.dart';
import '../widgets/guided_tour_overlay.dart';
import 'apps/apps_dashboard_view.dart';
import 'devices/device_manager_view.dart';
import 'launcher_self_update_dialog.dart';
import 'power/power_library_view.dart';

class LauncherMainScreen extends StatefulWidget {
  final SuiteControlServer? controlServer;

  const LauncherMainScreen({super.key, this.controlServer});

  @override
  State<LauncherMainScreen> createState() => _LauncherMainScreenState();
}

class _LauncherMainScreenState extends State<LauncherMainScreen>
    with WidgetsBindingObserver {
  static final Uri _userManualUri = Uri.parse(
    'https://github.com/${SuiteConstants.defaultGithubOwner}/${SuiteConstants.legacyLauncherRepoName}/blob/main/USER_MANUAL.pdf',
  );

  final GlobalKey _navTabsKey = GlobalKey();
  final GlobalKey _interfaceSelectorKey = GlobalKey();
  final GlobalKey _storeWorkspaceKey = GlobalKey();
  final GlobalKey _devicesWorkspaceKey = GlobalKey();
  final GlobalKey _powerWorkspaceKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Persists the opposite theme mode; every open suite app (including this
  /// one) re-renders via `SharedDeviceDatabase.onDatabaseChanged`.
  Future<void> _toggleTheme() async {
    final db = context.read<SharedDeviceDatabase>();
    if (!db.isInitialized) return;
    await db.setThemeMode(AppTheme.isDark ? 'light' : 'dark');
  }

  Future<void> _openUserManual(BuildContext context) async {
    try {
      final ok = await launchUrl(
        _userManualUri,
        mode: LaunchMode.externalApplication,
      );
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open $_userManualUri in browser.'),
          ),
        );
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open $_userManualUri in browser.'),
          ),
        );
      }
    }
  }

  void _startDemoWalkthrough() {
    context.read<LauncherViewModel>().startDemoMode();
    context.read<DeviceManagerViewModel>().startDemoMode();
    context.read<FixturePowerLibraryViewModel>().startDemoMode();
  }

  void _endDemoWalkthrough() {
    context.read<LauncherViewModel>().endDemoMode();
    context.read<DeviceManagerViewModel>().endDemoMode();
    context.read<FixturePowerLibraryViewModel>().endDemoMode();
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    // Graceful desktop exit handler — stop SuiteControlServer & remove run/scout-launcher.json
    try {
      await widget.controlServer?.stop();
    } catch (_) {}
    return AppExitResponse.exit;
  }

  @override
  Widget build(BuildContext context) {
    final launcherVm = context.watch<LauncherViewModel>();
    final deviceVm = context.watch<DeviceManagerViewModel>();
    final powerVm = context.watch<FixturePowerLibraryViewModel>();

    final tourSteps = [
      GuidedTourStep(
        targetKey: _navTabsKey,
        title: 'Top Navigation Tabs',
        description:
            'Switch between the Scout Store, the Shared Devices inventory, and the Fixture Power Library synchronized across all Scout apps.',
        onStepEnter: () => launcherVm.switchTab(0),
      ),
      GuidedTourStep(
        targetKey: _interfaceSelectorKey,
        title: 'Default Network Interface Selector',
        description:
            'Choose your Management or AV network interface once. Scout Launcher passes --adapter-ip and --adapter-name automatically to every app you launch.',
        onStepEnter: () => launcherVm.switchTab(0),
      ),
      GuidedTourStep(
        targetKey: _storeWorkspaceKey,
        title: 'Suite Application Cards & Dependency Checks',
        description:
            'Install, update, launch, stop, and download PDF manuals for every Scout tool. Missing external tools like Wireshark/TShark or iPerf3 are flagged automatically.',
        onStepEnter: () => launcherVm.switchTab(0),
      ),
      GuidedTourStep(
        targetKey: _devicesWorkspaceKey,
        title: 'Shared Device Inventory & Batch Management',
        description:
            'Assign friendly names, custom categories, and notes to MAC addresses once—every Scout app reads and updates this shared SQLite database live.',
        onStepEnter: () => launcherVm.switchTab(1),
      ),
      GuidedTourStep(
        targetKey: _powerWorkspaceKey,
        title: 'Shared Fixture Power Library (fixture_power.db)',
        description:
            'Browse steady-state and inrush telemetry captured by Power Scout, inspect 50 ms decay envelopes, edit metadata non-destructively, and run Smart Merge imports.',
        onStepEnter: () => launcherVm.switchTab(2),
      ),
    ];

    return GuidedTourOverlay(
      isActive: launcherVm.isDemoMode,
      steps: tourSteps,
      onFinish: _endDemoWalkthrough,
      child: Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      body: Column(
        children: [
          // 1. TOP CONTROL BAR (Tier 1)
          Container(
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              border: Border(bottom: BorderSide(color: AppTheme.border)),
            ),
            child: Row(
              children: [
                // Suite Logo / Icon
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(
                    'assets/icons/app_icon.png',
                    width: 28,
                    height: 28,
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Container(
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryAccent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Icon(
                        Icons.rocket_launch,
                        size: 16,
                        color: AppTheme.primaryAccent,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                // Title & Subtitle
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 125),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SCOUT LAUNCHER',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.4,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        'Store & Shared DBs',
                        style: TextStyle(
                          fontSize: 9.5,
                          color: AppTheme.textSecondary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),

                // Navigation Tabs
                Row(
                  key: _navTabsKey,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildNavTab(
                      index: 0,
                      label: 'Store',
                      icon: Icons.apps,
                      badgeCount:
                          launcherVm.apps.where((a) => a.hasUpdate).length,
                      badgeColor: AppTheme.warning,
                      isSelected: launcherVm.selectedTabIndex == 0,
                      onTap: () => launcherVm.switchTab(0),
                    ),
                    const SizedBox(width: 4),
                    _buildNavTab(
                      index: 1,
                      label: 'Shared Devices',
                      icon: Icons.devices,
                      badgeCount: deviceVm.totalCount,
                      badgeColor: AppTheme.primaryAccent,
                      isSelected: launcherVm.selectedTabIndex == 1,
                      onTap: () => launcherVm.switchTab(1),
                    ),
                    const SizedBox(width: 4),
                    _buildNavTab(
                      index: 2,
                      label: 'Power Library',
                      icon: Icons.bolt,
                      badgeCount: powerVm.totalCount,
                      badgeColor: AppTheme.warning,
                      isSelected: launcherVm.selectedTabIndex == 2,
                      onTap: () => launcherVm.switchTab(2),
                    ),
                  ],
                ),

                const SizedBox(width: 8),

                // Zone 2 Default Network Adapter Selector (expands smoothly up to 280px)
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final showLabel = constraints.maxWidth >= 200;
                      return Align(
                        alignment: Alignment.centerRight,
                        child: Row(
                          key: _interfaceSelectorKey,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showLabel) ...[
                              Text(
                                'Interface:',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textSecondary,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 280,
                                ),
                                child: Container(
                                  height: 32,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.inputFill,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: AppTheme.border),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<NetworkAdapterOption?>(
                                      value: (launcherVm.selectedAdapter !=
                                                  null &&
                                              launcherVm.adapters.contains(
                                                launcherVm.selectedAdapter,
                                              ))
                                          ? launcherVm.selectedAdapter
                                          : null,
                                      isDense: true,
                                      isExpanded: true,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.textPrimary,
                                      ),
                                      dropdownColor: AppTheme.inputFill,
                                      onChanged: (val) =>
                                          launcherVm.setSelectedAdapter(val),
                                      items: [
                                        DropdownMenuItem<NetworkAdapterOption?>(
                                          value: null,
                                          child: Text(
                                            'App Default (None)',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: AppTheme.textSecondary,
                                            ),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        ...launcherVm.adapters.map(
                                          (opt) => DropdownMenuItem<
                                              NetworkAdapterOption?>(
                                            value: opt,
                                            child: Text(
                                              opt.displayLabel,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                fontFamily: 'Consolas',
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            SizedBox(
                              width: 28,
                              height: 28,
                              child: IconButton(
                                icon: const Icon(Icons.refresh, size: 15),
                                padding: EdgeInsets.zero,
                                tooltip: 'Refresh Network Interfaces',
                                onPressed: launcherVm.refreshAdapters,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

                const SizedBox(width: 8),

                // Self-Update notification pill (if newer launcher release exists on GitHub)
                if (launcherVm.isLauncherUpdateAvailable) ...[
                  InkWell(
                    onTap: () {
                      showDialog(
                        context: context,
                        builder: (_) => LauncherSelfUpdateDialog(
                          release: launcherVm.launcherSelfUpdate!,
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppTheme.warning.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.5)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.arrow_circle_up, size: 13, color: AppTheme.warning),
                          const SizedBox(width: 4),
                          Text(
                            'Update ${launcherVm.launcherSelfUpdate!.tagName}',
                            style: TextStyle(
                              fontFamily: 'Consolas',
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.warning,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],

                // Suite-wide Light / Dark mode toggle (synced via shared DB)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Light',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.isDark
                            ? AppTheme.textSecondary
                            : AppTheme.primaryAccent,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Switch(
                      key: const Key('theme_toggle_button'),
                      value: !AppTheme.isDark,
                      onChanged: (_) => _toggleTheme(),
                      activeThumbColor: AppTheme.primaryAccent,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ],
                ),
                const SizedBox(width: 6),

                // Demo Spotlight Walkthrough toggle (Zone 4)
                OutlinedButton.icon(
                  key: const Key('demo_walkthrough_button'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: launcherVm.isDemoMode
                        ? const Color(0xFFF59E0B)
                        : AppTheme.textPrimary,
                    side: BorderSide(
                      color: launcherVm.isDemoMode
                          ? const Color(0xFFF59E0B)
                          : AppTheme.border,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    minimumSize: const Size(0, 32),
                  ),
                  icon: Icon(
                    launcherVm.isDemoMode
                        ? Icons.stop_circle_outlined
                        : Icons.play_circle_outline,
                    size: 15,
                    color: launcherVm.isDemoMode
                        ? const Color(0xFFF59E0B)
                        : AppTheme.primaryAccent,
                  ),
                  label: Text(
                    launcherVm.isDemoMode ? 'Exit Demo' : 'Demo',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: launcherVm.isDownloading
                      ? null
                      : () {
                          if (launcherVm.isDemoMode) {
                            _endDemoWalkthrough();
                          } else {
                            _startDemoWalkthrough();
                          }
                        },
                ),
                const SizedBox(width: 4),

                // User Manual (PDF) link — matches app card Manual button style
                Tooltip(
                  message: 'User Manual (PDF)',
                  child: OutlinedButton.icon(
                    key: const Key('user_manual_help_button'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.primaryAccent,
                      side: BorderSide(
                        color: AppTheme.primaryAccent.withValues(alpha: 0.45),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 13),
                    label: const Text(
                      'Manual',
                      style: TextStyle(fontSize: 11),
                    ),
                    onPressed: () => _openUserManual(context),
                  ),
                ),
                const SizedBox(width: 6),

                // Current Launcher Version Tag
                Container(
                  key: const Key('launcher_version_tag'),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceHighest,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Text(
                    SuiteConstants.currentVersion,
                    style: TextStyle(
                      fontFamily: 'Consolas',
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. GLOBAL ALERT / STATUS BANNER (Conditional - Tier 2)
          if (launcherVm.isRateLimited)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: AppTheme.warning.withValues(alpha: 0.15),
              child: Row(
                children: [
                  Icon(Icons.hourglass_top, size: 16, color: AppTheme.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'GitHub API rate limit reached (60 req/hr per IP). ${launcherVm.rateLimitResetDescription ?? 'Resetting shortly.'} • Serving locally cached releases.',
                      style: TextStyle(fontSize: 12, color: AppTheme.warning),
                    ),
                  ),
                ],
              ),
            )
          else if (launcherVm.errorMessage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: AppTheme.error.withValues(alpha: 0.2),
              child: Row(
                children: [
                  Icon(Icons.error_outline, size: 16, color: AppTheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      launcherVm.errorMessage!,
                      style: TextStyle(fontSize: 12, color: AppTheme.error),
                    ),
                  ),
                ],
              ),
            ),

          // 3 & 4. PRIMARY CONTENT WORKSPACE
          Expanded(
            child: IndexedStack(
              index: launcherVm.selectedTabIndex,
              children: [
                KeyedSubtree(
                  key: _storeWorkspaceKey,
                  child: const AppsDashboardView(),
                ),
                KeyedSubtree(
                  key: _devicesWorkspaceKey,
                  child: const DeviceManagerView(),
                ),
                KeyedSubtree(
                  key: _powerWorkspaceKey,
                  child: const PowerLibraryView(),
                ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _buildNavTab({
    required int index,
    required String label,
    required IconData icon,
    required int badgeCount,
    required Color badgeColor,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.primaryAccent.withValues(alpha: 0.15)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected ? AppTheme.primaryAccent.withValues(alpha: 0.4) : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: isSelected ? AppTheme.primaryAccent : AppTheme.textSecondary,
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                color: isSelected ? AppTheme.textPrimary : AppTheme.textSecondary,
              ),
            ),
            if (badgeCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: badgeColor.withValues(alpha: 0.5)),
                ),
                child: Text(
                  '$badgeCount',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
