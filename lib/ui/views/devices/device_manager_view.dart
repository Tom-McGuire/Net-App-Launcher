import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'device_bottom_inspector.dart';
import 'device_table.dart';
import 'device_toolbar.dart';

class DeviceManagerView extends StatelessWidget {
  const DeviceManagerView({super.key});

  @override
  Widget build(BuildContext context) {
    final dateFormat = DateFormat('yyyy-MM-dd HH:mm');

    return Column(
      children: [
        // Filter & Triage Toolbar (Tier 3)
        const DeviceToolbar(),

        // Contextual Batch Action Bar (when selection is non-empty)
        const DeviceBatchActionBar(),

        // Primary Data Workspace (Tier 4) - High-Density Virtualized Data Table
        Expanded(child: DeviceTable(dateFormat: dateFormat)),

        // Collapsible Detail Inspector & Persistent Status Bar (Tier 5)
        const DeviceBottomInspector(),
      ],
    );
  }
}
