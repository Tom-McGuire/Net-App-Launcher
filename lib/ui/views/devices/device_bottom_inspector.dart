import 'package:material_ui/material_ui.dart';
import 'package:network_suite_shared/network_suite_shared.dart';
import 'package:provider/provider.dart';
import '../../../core/app_theme.dart';
import '../../view_models/device_manager_view_model.dart';
import 'edit_device_dialog.dart';

/// Collapsible device detail inspector and persistent bottom status bar (Tier 5).
class DeviceBottomInspector extends StatelessWidget {
  const DeviceBottomInspector({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<DeviceManagerViewModel>();
    final selected = vm.selectedDevice;

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: Column(
        children: [
          if (selected != null) _buildSelectedInspector(context, vm, selected),
          _buildStatusBar(vm),
        ],
      ),
    );
  }

  Widget _buildSelectedInspector(
    BuildContext context,
    DeviceManagerViewModel vm,
    SharedDevice selected,
  ) {
    final cat = vm.resolveCategory(selected.deviceType);
    final accent = cat.color ?? AppTheme.primaryAccent;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: AppTheme.surfaceHigh,
      child: Row(
        children: [
          Icon(cat.icon, size: 16, color: accent),
          const SizedBox(width: 8),
          Text(
            '${selected.macAddress} • ${selected.name}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              cat.label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: accent,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Text(
            'Vendor: ${selected.vendor ?? 'Unknown'}',
            style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
          ),
          if (selected.notes != null && selected.notes!.isNotEmpty) ...[
            const SizedBox(width: 16),
            Text(
              'Notes: ${selected.notes}',
              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
            ),
          ],
          const Spacer(),
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            ),
            icon: const Icon(Icons.edit, size: 13),
            label: const Text('Edit Details', style: TextStyle(fontSize: 11)),
            onPressed: () {
              showDialog(
                context: context,
                builder: (_) => EditDeviceDialog(
                  device: selected,
                  onSave: ({
                    required String name,
                    required String category,
                    String? vendor,
                    String? notes,
                  }) =>
                      vm.updateDeviceDetails(
                    mac: selected.macAddress,
                    name: name,
                    category: category,
                    vendor: vendor,
                    notes: notes,
                  ),
                ),
              );
            },
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.close, size: 15),
            onPressed: () => vm.selectDevice(null),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBar(DeviceManagerViewModel vm) {
    final feedbackColor = vm.isFeedbackError ? AppTheme.error : AppTheme.success;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          Text(
            vm.hideDefaultNamed
                ? 'Showing ${vm.devices.length} of ${vm.totalCount} devices (unnamed hidden)'
                : 'Showing ${vm.devices.length} of ${vm.totalCount} devices',
            style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
          ),
          const SizedBox(width: 16),
          Text('•', style: TextStyle(color: AppTheme.textSecondary)),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              'Cross-Process Database: ${SharedDeviceDatabase.getDefaultDatabasePath()}',
              style: TextStyle(
                fontFamily: 'Consolas',
                fontSize: 10,
                color: AppTheme.textSecondary,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (vm.feedbackMessage != null) ...[
            Text(
              vm.feedbackMessage!,
              style: TextStyle(fontSize: 11, color: feedbackColor),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(Icons.close, size: 12),
              onPressed: vm.clearFeedback,
            ),
          ],
        ],
      ),
    );
  }
}
