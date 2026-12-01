import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../../core/app_theme.dart';
import '../../../domain/models/suite_app.dart';
import '../../view_models/launcher_view_model.dart';
import 'app_card_item.dart';

class AppsDashboardView extends StatelessWidget {
  const AppsDashboardView({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.read<LauncherViewModel>();
    final toolbarState = context.select(
      (LauncherViewModel m) => (
        searchQuery: m.searchQuery,
        selectedCategory: m.selectedCategory,
        showUnreleased: m.showUnreleased,
        isLoading: m.isLoading,
        isDownloading: m.isDownloading,
      ),
    );

    return Column(
      children: [
        // Filter & Search Toolbar (Tier 3)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            border: Border(bottom: BorderSide(color: AppTheme.border)),
          ),
          child: Row(
            children: [
              // Search Field
              SizedBox(
                width: 280,
                height: 32,
                child: TextField(
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Search suite applications...',
                    prefixIcon: const Icon(Icons.search, size: 15),
                    suffixIcon: toolbarState.searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 14),
                            onPressed: () => vm.setSearchQuery(''),
                          )
                        : null,
                  ),
                  onChanged: vm.setSearchQuery,
                ),
              ),
              const SizedBox(width: 12),

              // Category Filter Chips
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: vm.availableCategories.map((cat) {
                      final isSelected = (toolbarState.selectedCategory ?? 'All') == cat;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          label: Text(cat, style: const TextStyle(fontSize: 11)),
                          selected: isSelected,
                          onSelected: (_) => vm.setSelectedCategory(cat == 'All' ? null : cat),
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          selectedColor: AppTheme.primaryAccent.withValues(alpha: 0.25),
                          side: BorderSide(
                            color: isSelected ? AppTheme.primaryAccent : AppTheme.border,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),

              // Toggle to show unreleased / private tools for developer testing
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Developer View',
                    style: TextStyle(
                      fontSize: 11,
                      color: toolbarState.showUnreleased
                          ? AppTheme.primaryAccent
                          : AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Switch(
                    value: toolbarState.showUnreleased,
                    onChanged: toolbarState.isDownloading
                        ? null
                        : (_) => vm.toggleShowUnreleased(),
                    activeThumbColor: AppTheme.primaryAccent,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ],
              ),
              const SizedBox(width: 8),

              IconButton(
                tooltip: toolbarState.isDownloading
                    ? 'Refresh disabled while installing'
                    : 'Check GitHub Releases',
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: (toolbarState.isLoading || toolbarState.isDownloading)
                    ? null
                    : () => vm.loadApps(forceRefresh: true),
              ),
            ],
          ),
        ),

        // Primary Grid View (Tier 4)
        Expanded(
          child: toolbarState.isLoading
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Discovering public tools on GitHub...', style: TextStyle(fontSize: 12)),
                    ],
                  ),
                )
              : Selector<LauncherViewModel, List<String>>(
                  selector: (_, m) => m.filteredApps.map((a) => a.id).toList(),
                  shouldRebuild: (prev, next) => !listEquals(prev, next),
                  builder: (context, appIds, _) {
                    if (appIds.isEmpty) {
                      return _buildEmptyState(context, vm, toolbarState.isDownloading);
                    }
                    return LayoutBuilder(
                      builder: (context, constraints) {
                        // Responsive 2-column or 3-column layout
                        final crossAxisCount = constraints.maxWidth > 1100
                            ? 3
                            : constraints.maxWidth > 750
                                ? 2
                                : 1;

                        return GridView.builder(
                          padding: const EdgeInsets.all(16),
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: crossAxisCount,
                            crossAxisSpacing: 14,
                            mainAxisSpacing: 14,
                            mainAxisExtent: 210,
                          ),
                          itemCount: appIds.length,
                          itemBuilder: (context, index) {
                            final appId = appIds[index];
                            return Selector<LauncherViewModel, SuiteApp?>(
                              selector: (_, m) => m.findAppById(appId),
                              shouldRebuild: (prev, next) => !identical(prev, next),
                              builder: (context, app, _) {
                                if (app == null) return const SizedBox.shrink();
                                return AppCardItem(
                                  app: app,
                                  onInstallOrUpdate: () => vm.installOrUpdate(app),
                                  onLaunch: () => vm.launch(app),
                                  onStop: () => vm.stop(app),
                                  onUninstall: () => vm.uninstall(app),
                                  onDownloadManual: app.hasManualPdf
                                      ? () => _handleDownloadManual(context, vm, app)
                                      : null,
                                );
                              },
                            );
                          },
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    LauncherViewModel vm,
    bool isDownloading,
  ) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 550),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.radar,
                size: 56,
                color: AppTheme.primaryAccent.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 16),
              const Text(
                'No Public Tools Found',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                vm.showUnreleased
                    ? 'No apps matched your search filters.'
                    : 'The Launcher only shows tools with published releases in public repositories under GitHub (Tom-McGuire). As you make repositories public and tag releases (v*), they will automatically appear here!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textPrimary.withValues(alpha: 0.7),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: (vm.isLoading || isDownloading)
                        ? null
                        : () => vm.loadApps(forceRefresh: true),
                    icon: const Icon(Icons.refresh, size: 15),
                    label: const Text('Refresh Discovery'),
                  ),
                  if (!vm.showUnreleased)
                    OutlinedButton.icon(
                      onPressed: isDownloading ? null : vm.toggleShowUnreleased,
                      icon: const Icon(Icons.developer_mode, size: 15),
                      label: const Text('Show All Suite Catalog'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleDownloadManual(
    BuildContext context,
    LauncherViewModel vm,
    SuiteApp app,
  ) async {
    final bytes = await vm.downloadManualBytes(app);
    if (!context.mounted) return;
    if (bytes == null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              vm.errorMessage ?? 'Failed to download ${app.name} manual.',
            ),
            duration: const Duration(seconds: 5),
            showCloseIcon: true,
            behavior: SnackBarBehavior.floating,
          ),
        );
      return;
    }

    final defaultFileName = '${app.definition.repoName}_USER_MANUAL.pdf';
    final saveUri = await FilePicker.saveFile(
      dialogTitle: 'Save ${app.name} Manual',
      fileName: defaultFileName,
      bytes: bytes,
    );
    if (saveUri != null && context.mounted) {
      final canOpen = saveUri.scheme == 'file';
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text('Saved ${app.name} manual'),
            duration: const Duration(seconds: 5),
            persist: false,
            showCloseIcon: true,
            behavior: SnackBarBehavior.floating,
            action: canOpen
                ? SnackBarAction(
                    label: 'Open',
                    onPressed: () {
                      ScaffoldMessenger.of(context).hideCurrentSnackBar();
                      _openLocalFile(saveUri.toFilePath());
                    },
                  )
                : null,
          ),
        );
    }
  }

  static void _openLocalFile(String filePath) {
    if (Platform.isWindows) {
      // Avoid cmd.exe (/c start) so paths containing & or ^ are never interpreted by the shell
      Process.run('rundll32.exe', ['url.dll,FileProtocolHandler', filePath]);
    } else if (Platform.isMacOS) {
      Process.run('open', [filePath]);
    } else {
      Process.run('xdg-open', [filePath]);
    }
  }
}
