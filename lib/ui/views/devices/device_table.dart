import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_suite_shared/network_suite_shared.dart';
import 'package:provider/provider.dart';
import '../../../core/app_theme.dart';
import '../../view_models/device_manager_view_model.dart';
import 'add_device_dialog.dart';
import 'create_category_dialog.dart';
import 'edit_device_dialog.dart';

/// Virtualized high-density device table and empty states (Tier 4).
class DeviceTable extends StatelessWidget {
  final DateFormat dateFormat;

  const DeviceTable({super.key, required this.dateFormat});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<DeviceManagerViewModel>();

    if (vm.devices.isEmpty) {
      return _buildEmptyState(context, vm);
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: 1100,
        child: Column(
          children: [
            _buildTableHeader(vm),
            const Divider(),
            Expanded(
              child: ListView.separated(
                itemCount: vm.devices.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final device = vm.devices[index];
                  final isSelected = vm.selectedDevice?.macAddress == device.macAddress;

                  return _buildTableRow(
                    context: context,
                    vm: vm,
                    device: device,
                    isSelected: isSelected,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTableHeader(DeviceManagerViewModel vm) {
    final allSelected = vm.devices.isNotEmpty &&
        vm.devices.every((d) => vm.isMacSelected(d.macAddress));
    final someSelected = vm.devices.any((d) => vm.isMacSelected(d.macAddress));
    final bool? masterCheckboxValue =
        allSelected ? true : (someSelected ? null : false);

    return Container(
      color: AppTheme.surfaceHighest,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Checkbox(
              tristate: true,
              value: masterCheckboxValue,
              onChanged: (_) {
                if (allSelected) {
                  vm.clearSelection();
                } else {
                  vm.selectAll(vm.devices);
                }
              },
              visualDensity: VisualDensity.compact,
            ),
          ),
          _buildHeaderColumn('MAC ADDRESS', 'mac', 160, vm),
          Expanded(child: _buildHeaderColumn('DEVICE NAME', 'name', 0, vm)),
          _buildHeaderColumn('CATEGORY', 'type', 140, vm),
          _buildHeaderColumn('HARDWARE VENDOR', 'vendor', 180, vm),
          SizedBox(
            width: 100,
            child: Text(
              'SOURCE',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
          _buildHeaderColumn('LAST MODIFIED', 'updated_at', 150, vm),
          SizedBox(
            width: 70,
            child: Text(
              'ACTIONS',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderColumn(
    String label,
    String sortKey,
    double width,
    DeviceManagerViewModel vm,
  ) {
    final isSorted = vm.sortBy == sortKey;
    final widget = InkWell(
      onTap: () => vm.setSorting(sortKey),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: isSorted ? AppTheme.primaryAccent : AppTheme.textSecondary,
            ),
          ),
          if (isSorted) ...[
            const SizedBox(width: 4),
            Icon(
              vm.sortAscending ? Icons.arrow_upward : Icons.arrow_downward,
              size: 11,
              color: AppTheme.primaryAccent,
            ),
          ],
        ],
      ),
    );

    if (width > 0) {
      return SizedBox(width: width, child: widget);
    }
    return widget;
  }

  Widget _buildTableRow({
    required BuildContext context,
    required DeviceManagerViewModel vm,
    required SharedDevice device,
    required bool isSelected,
  }) {
    final cat = vm.resolveCategory(device.deviceType);
    final isChecked = vm.isMacSelected(device.macAddress);

    void openEditDialog() {
      showDialog(
        context: context,
        builder: (_) => EditDeviceDialog(
          device: device,
          onSave: ({
            required String name,
            required String category,
            String? vendor,
            String? notes,
          }) =>
              vm.updateDeviceDetails(
            mac: device.macAddress,
            name: name,
            category: category,
            vendor: vendor,
            notes: notes,
          ),
        ),
      );
    }

    return InkWell(
      onTap: () => vm.selectDevice(device),
      onDoubleTap: openEditDialog,
      child: Container(
        color: isSelected
            ? AppTheme.primaryAccent.withValues(alpha: 0.15)
            : (isChecked
                ? AppTheme.primaryAccent.withValues(alpha: 0.08)
                : Colors.transparent),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Checkbox(
                value: isChecked,
                onChanged: (_) => vm.toggleSelect(device.macAddress),
                visualDensity: VisualDensity.compact,
              ),
            ),
            SizedBox(
              width: 160,
              child: Text(
                device.macAddress,
                style: TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primaryAccent,
                ),
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      device.name,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: Icon(Icons.edit, size: 13, color: AppTheme.textSecondary),
                    tooltip: 'Edit device details',
                    onPressed: openEditDialog,
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 140,
              child: Align(
                alignment: Alignment.centerLeft,
                child: PopupMenuButton<String>(
                  tooltip: 'Change category for ${device.name}',
                  offset: const Offset(0, 24),
                  onSelected: (newCat) {
                    if (newCat == '__new__') {
                      showDialog(
                        context: context,
                        builder: (_) => CreateCategoryDialog(
                          onCreate: ({
                            required String id,
                            required String label,
                            String iconName = 'devices_other',
                            String? colorHex,
                          }) {
                            vm.createCustomCategory(
                              id: id,
                              label: label,
                              iconName: iconName,
                              colorHex: colorHex,
                            );
                            vm.updateDeviceCategory(device.macAddress, id);
                          },
                        ),
                      );
                    } else {
                      vm.updateDeviceCategory(device.macAddress, newCat);
                    }
                  },
                  itemBuilder: (context) => [
                    ...vm.categories.map(
                      (c) => PopupMenuItem<String>(
                        value: c.key,
                        height: 32,
                        child: Row(
                          children: [
                            Icon(c.icon, size: 14, color: c.color ?? AppTheme.primaryAccent),
                            const SizedBox(width: 8),
                            Text(c.label, style: const TextStyle(fontSize: 12)),
                            if (c.key == cat.key) ...[
                              const Spacer(),
                              Icon(Icons.check, size: 14, color: AppTheme.primaryAccent),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem<String>(
                      value: '__new__',
                      height: 32,
                      child: Row(
                        children: [
                          Icon(Icons.add, size: 14, color: AppTheme.primaryAccent),
                          const SizedBox(width: 8),
                          const Text(
                            'New Category...',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (cat.color ?? AppTheme.primaryAccent).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: (cat.color ?? AppTheme.primaryAccent).withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(cat.icon, size: 12, color: cat.color ?? AppTheme.primaryAccent),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            cat.label,
                            style: TextStyle(
                              fontSize: 11,
                              color: cat.color ?? AppTheme.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(Icons.arrow_drop_down, size: 13, color: AppTheme.textSecondary),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 180,
              child: Text(
                device.vendor ?? 'Unknown Hardware',
                style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.textPrimary.withValues(alpha: 0.8),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(
              width: 100,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceHighest,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  device.sourceApp,
                  style: TextStyle(
                    fontSize: 9,
                    color: AppTheme.textPrimary.withValues(alpha: 0.6),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            SizedBox(
              width: 150,
              child: Text(
                dateFormat.format(device.updatedAt.toLocal()),
                style: TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: 11,
                  color: AppTheme.textSecondary,
                ),
              ),
            ),
            SizedBox(
              width: 70,
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(Icons.delete_outline, size: 15, color: AppTheme.error),
                    tooltip: 'Delete Device',
                    onPressed: () => _confirmDelete(context, vm, device),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, DeviceManagerViewModel vm) {
    if (vm.totalCount > 0 && vm.hideDefaultNamed) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.filter_list_off,
                  size: 56,
                  color: AppTheme.primaryAccent.withValues(alpha: 0.6),
                ),
                const SizedBox(height: 16),
                const Text(
                  'No User-Named Devices Found',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'There are ${vm.totalCount} devices in the inventory, but they have default MAC labels and "Hide Unnamed" is active.\n'
                  'Toggle off "Hide Unnamed" to view and label scanned devices, or register a new device.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.4),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => vm.setHideDefaultNamed(false),
                      icon: const Icon(Icons.visibility_outlined, size: 15),
                      label: const Text('Show Unnamed Devices'),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      onPressed: () {
                        showDialog(
                          context: context,
                          builder: (_) => AddDeviceDialog(onAdd: vm.addDevice),
                        );
                      },
                      icon: const Icon(Icons.add, size: 15),
                      label: const Text('Add Device'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.devices_other,
                size: 56,
                color: AppTheme.primaryAccent.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 16),
              const Text(
                'No Devices in Shared Database',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Devices discovered by arp-scout or packet-scout will automatically populate here.\n'
                'You can also manually register devices or import a list from CSV/JSON.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (_) => AddDeviceDialog(onAdd: vm.addDevice),
                  );
                },
                icon: const Icon(Icons.add, size: 15),
                label: const Text('Add First Device'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _confirmDelete(
    BuildContext context,
    DeviceManagerViewModel vm,
    SharedDevice device,
  ) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Device', style: TextStyle(fontSize: 15)),
        content: Text(
          'Are you sure you want to delete ${device.name} (${device.macAddress}) from the shared database?',
          style: const TextStyle(fontSize: 12),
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
              vm.deleteDevice(device.macAddress);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}
