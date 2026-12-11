import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../../../core/app_theme.dart';
import '../../view_models/device_manager_view_model.dart';
import 'add_device_dialog.dart';
import 'create_category_dialog.dart';

/// Filter, search, category chip, and import/export toolbar for the Device Manager (Tier 3).
class DeviceToolbar extends StatefulWidget {
  const DeviceToolbar({super.key});

  @override
  State<DeviceToolbar> createState() => _DeviceToolbarState();
}

class _DeviceToolbarState extends State<DeviceToolbar> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<DeviceManagerViewModel>();
    if (_searchController.text != vm.searchQuery && vm.searchQuery.isEmpty) {
      _searchController.clear();
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        children: [
          // Search Input
          SizedBox(
            width: 240,
            height: 32,
            child: TextField(
              controller: _searchController,
              style: const TextStyle(fontSize: 12),
              decoration: InputDecoration(
                hintText: 'Search MAC, name, vendor...',
                prefixIcon: const Icon(Icons.search, size: 15),
                suffixIcon: vm.searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 14),
                        onPressed: () {
                          _searchController.clear();
                          vm.setSearchQuery('', immediate: true);
                        },
                      )
                    : null,
              ),
              onChanged: vm.setSearchQuery,
            ),
          ),
          const SizedBox(width: 8),

          // Toggle: Hide Unnamed Devices (On by default)
          Tooltip(
            message: vm.hideDefaultNamed
                ? 'Hiding devices with default MAC address labels (Click to show all)'
                : 'Showing all devices (Click to hide devices with default MAC labels)',
            child: InkWell(
              onTap: vm.toggleHideDefaultNamed,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: vm.hideDefaultNamed
                      ? AppTheme.primaryAccent.withValues(alpha: 0.15)
                      : AppTheme.inputFill,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: vm.hideDefaultNamed
                        ? AppTheme.primaryAccent.withValues(alpha: 0.6)
                        : AppTheme.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      vm.hideDefaultNamed
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 14,
                      color: vm.hideDefaultNamed
                          ? AppTheme.primaryAccent
                          : AppTheme.textSecondary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Hide Unnamed',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: vm.hideDefaultNamed
                            ? FontWeight.w600
                            : FontWeight.normal,
                        color: vm.hideDefaultNamed
                            ? AppTheme.primaryAccent
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Category Filter Chips
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildCategoryChip(vm, 'all', 'All Devices', Icons.devices),
                  ...vm.categories.map(
                    (c) => _buildCategoryChip(
                      vm,
                      c.key,
                      c.label,
                      c.icon,
                      color: c.color,
                      isCustom: c.isCustom,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Create Custom Category',
                    child: InkWell(
                      onTap: () {
                        showDialog(
                          context: context,
                          builder: (_) => CreateCategoryDialog(
                            onCreate: vm.createCustomCategory,
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        height: 26,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        decoration: BoxDecoration(
                          color: AppTheme.inputFill,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.add, size: 12, color: AppTheme.primaryAccent),
                            const SizedBox(width: 4),
                            Text(
                              'Category',
                              style: TextStyle(
                                fontSize: 10,
                                color: AppTheme.primaryAccent,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Actions: Add Device, Import, Export
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryAccent,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            ),
            icon: const Icon(Icons.add, size: 15),
            label: const Text('Add Device', style: TextStyle(fontSize: 12)),
            onPressed: () {
              showDialog(
                context: context,
                builder: (_) => AddDeviceDialog(onAdd: vm.addDevice),
              );
            },
          ),
          const SizedBox(width: 8),

          PopupMenuButton<String>(
            tooltip: 'Import Devices',
            icon: const Icon(Icons.file_upload_outlined, size: 18),
            onSelected: (val) => _handleImport(vm, val),
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'csv',
                child: Row(
                  children: [
                    Icon(Icons.table_chart_outlined, size: 16),
                    SizedBox(width: 8),
                    Text('Import from CSV', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'json',
                child: Row(
                  children: [
                    Icon(Icons.code, size: 16),
                    SizedBox(width: 8),
                    Text('Import from JSON', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),

          PopupMenuButton<String>(
            tooltip: 'Export Devices',
            icon: const Icon(Icons.file_download_outlined, size: 18),
            onSelected: (val) => _handleExport(context, vm, val),
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'csv',
                child: Row(
                  children: [
                    Icon(Icons.table_chart_outlined, size: 16),
                    SizedBox(width: 8),
                    Text('Export to CSV', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'json',
                child: Row(
                  children: [
                    Icon(Icons.code, size: 16),
                    SizedBox(width: 8),
                    Text('Export to JSON', style: TextStyle(fontSize: 12)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryChip(
    DeviceManagerViewModel vm,
    String key,
    String label,
    IconData icon, {
    Color? color,
    bool isCustom = false,
  }) {
    final isSelected = vm.selectedCategory == key;
    final accentColor = color ?? AppTheme.primaryAccent;

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        avatar: Icon(
          icon,
          size: 13,
          color: isSelected ? accentColor : AppTheme.textSecondary,
        ),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(fontSize: 11)),
            if (isCustom) ...[
              const SizedBox(width: 4),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ],
        ),
        selected: isSelected,
        showCheckmark: false,
        onSelected: (_) => vm.setSelectedCategory(key),
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        selectedColor: accentColor.withValues(alpha: 0.25),
        side: BorderSide(
          color: isSelected ? accentColor : AppTheme.border,
        ),
      ),
    );
  }

  Future<void> _handleImport(DeviceManagerViewModel vm, String format) async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: [format],
      );

      if (picked.isNotEmpty && picked.single.path != null) {
        final file = File(picked.single.path!);
        final content = await file.readAsString();
        if (format == 'csv') {
          vm.importFromCsv(content);
        } else {
          vm.importFromJson(content);
        }
      }
    } catch (e) {
      vm.setFeedbackMessage('Failed to read $format file: $e', isError: true);
    }
  }

  Future<void> _handleExport(
    BuildContext context,
    DeviceManagerViewModel vm,
    String format,
  ) async {
    try {
      final content = format == 'csv' ? vm.exportCsv() : vm.exportJson();
      final defaultFileName =
          'network_suite_devices_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.$format';

      final bytes = Uint8List.fromList(utf8.encode(content));
      final saveUri = await FilePicker.saveFile(
        dialogTitle: 'Export Shared Devices',
        fileName: defaultFileName,
        bytes: bytes,
      );

      if (saveUri != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Devices exported successfully ($format)')),
        );
      }
    } catch (e) {
      vm.setFeedbackMessage('Failed to export $format file: $e', isError: true);
    }
  }
}

/// Contextual batch action bar displayed when one or more device rows are checked.
class DeviceBatchActionBar extends StatelessWidget {
  const DeviceBatchActionBar({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.read<DeviceManagerViewModel>();
    final count = context.select((DeviceManagerViewModel m) => m.selectedMacs.length);
    if (count == 0) return const SizedBox.shrink();

    final label = count == 1 ? '1 device selected' : '$count devices selected';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.error.withValues(alpha: 0.1),
        border: Border(
          bottom: BorderSide(color: AppTheme.error.withValues(alpha: 0.3)),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.error.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.error.withValues(alpha: 0.4)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.check_box_outlined, size: 14, color: AppTheme.error),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.error,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.textSecondary,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            ),
            icon: const Icon(Icons.close, size: 14),
            label: const Text('Deselect All', style: TextStyle(fontSize: 12)),
            onPressed: vm.clearSelection,
          ),
          const Spacer(),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            ),
            icon: const Icon(Icons.delete_sweep, size: 16),
            label: Text(
              'Delete Selected ($count)',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
            onPressed: () => _confirmBatchDelete(context, vm, count),
          ),
        ],
      ),
    );
  }

  void _confirmBatchDelete(
    BuildContext context,
    DeviceManagerViewModel vm,
    int count,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppTheme.error, size: 22),
            const SizedBox(width: 8),
            const Text('Confirm Batch Deletion', style: TextStyle(fontSize: 15)),
          ],
        ),
        content: Text(
          'Are you sure you want to delete $count devices from the shared database? This action cannot be undone.',
          style: const TextStyle(fontSize: 12, height: 1.4),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.error),
            onPressed: () {
              Navigator.of(ctx).pop();
              vm.deleteSelectedDevices();
            },
            child: const Text('Delete Devices'),
          ),
        ],
      ),
    );
  }
}
