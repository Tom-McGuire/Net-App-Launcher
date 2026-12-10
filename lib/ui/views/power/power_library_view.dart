import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_suite_shared/network_suite_shared.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../../../core/app_theme.dart';
import '../../../data/services/fixture_power_export_service.dart';
import '../../view_models/fixture_power_library_view_model.dart';
import 'edit_fixture_metadata_dialog.dart';
import 'fixture_import_preview_dialog.dart';
import 'fixture_inspector_dialog.dart';

/// Main workspace view for the **Power Library** (`fixture_power.db`) tab.
class PowerLibraryView extends StatefulWidget {
  const PowerLibraryView({super.key});

  @override
  State<PowerLibraryView> createState() => _PowerLibraryViewState();
}

class _PowerLibraryViewState extends State<PowerLibraryView> {
  final TextEditingController _searchController = TextEditingController();
  static final DateFormat _dateFmt = DateFormat('yyyy-MM-dd HH:mm');

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<FixturePowerLibraryViewModel>();
    if (_searchController.text != vm.searchQuery && vm.searchQuery.isEmpty) {
      _searchController.clear();
    }

    return Column(
      children: [
        // Feedback / Init Error Banner
        if (vm.feedbackMessage != null) _buildFeedbackBanner(vm),

        // Tier 3: Search, Voltage Band, Category/Manufacturer/Completeness, Sort & Import/Export
        _buildToolbar(context, vm),

        // Contextual Batch Action Bar
        if (vm.hasSelection) _buildBatchActionBar(context, vm),

        // Tier 4: High-Density Fixture Data Table
        Expanded(child: _buildTableArea(context, vm)),

        // Tier 5: Summary Strip + Clickable DB Path Chip
        _buildFooterStrip(context, vm),
      ],
    );
  }

  Widget _buildFeedbackBanner(FixturePowerLibraryViewModel vm) {
    final color = vm.isFeedbackError ? AppTheme.error : AppTheme.success;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        border: Border(bottom: BorderSide(color: color.withValues(alpha: 0.4))),
      ),
      child: Row(
        children: [
          Icon(
            vm.isFeedbackError ? Icons.error_outline : Icons.check_circle_outline,
            size: 15,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              vm.feedbackMessage!,
              style: TextStyle(fontSize: 12, color: color),
            ),
          ),
          IconButton(
            icon: Icon(Icons.close, size: 15, color: color),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
            tooltip: 'Dismiss',
            onPressed: vm.clearFeedback,
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar(BuildContext context, FixturePowerLibraryViewModel vm) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(bottom: BorderSide(color: AppTheme.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Row 1: Search, Voltage Band chips, Import & Export
          Row(
            children: [
              SizedBox(
                width: 260,
                height: 32,
                child: TextField(
                  key: const Key('power_library_search_field'),
                  controller: _searchController,
                  style: const TextStyle(fontSize: 12),
                  decoration: InputDecoration(
                    hintText: 'Search fixture, model, mode, tags...',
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
              const SizedBox(width: 12),

              // Voltage Band Filter Chips
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _bandChip(vm, null, 'All Bands'),
                      ...vm.availableVoltageBands.map(
                        (band) => _bandChip(vm, band, band.label),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(width: 10),

              // Import Fixtures button
              OutlinedButton.icon(
                key: const Key('power_library_import_button'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.file_upload_outlined, size: 15),
                label: const Text(
                  'Import Fixtures...',
                  style: TextStyle(fontSize: 12),
                ),
                onPressed: () => _handleImport(context, vm),
              ),
              const SizedBox(width: 8),

              // Export Menu
              PopupMenuButton<String>(
                key: const Key('power_library_export_menu'),
                tooltip: 'Export Fixture Library',
                onSelected: (choice) {
                  if (choice == 'pack') {
                    _handleExportPack(context, vm, selectedOnly: vm.hasSelection);
                  } else if (choice == 'csv') {
                    _handleExportCsv(context, vm, selectedOnly: vm.hasSelection);
                  }
                },
                child: Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryAccent,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.file_download_outlined,
                        size: 15,
                        color: AppTheme.onFilled,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Export',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.onFilled,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.arrow_drop_down,
                        size: 16,
                        color: AppTheme.onFilled,
                      ),
                    ],
                  ),
                ),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'pack',
                    child: Row(
                      children: [
                        const Icon(Icons.inventory_2_outlined, size: 16),
                        const SizedBox(width: 8),
                        Text(
                          vm.hasSelection
                              ? 'Export Selected (.fixturepack.json)'
                              : 'Export Visible (.fixturepack.json)',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'csv',
                    child: Row(
                      children: [
                        const Icon(Icons.table_chart_outlined, size: 16),
                        const SizedBox(width: 8),
                        Text(
                          vm.hasSelection
                              ? 'Export Selected Summary CSV'
                              : 'Export Summary CSV',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),

          const SizedBox(height: 8),

          // Row 2: Category, Manufacturer, Completeness, Sort
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _compactDropdown<String?>(
                label: 'Category',
                width: 155,
                value: vm.selectedCategory,
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('All Categories', overflow: TextOverflow.ellipsis),
                  ),
                  ...vm.categories.map(
                    (c) => DropdownMenuItem<String?>(
                      value: c,
                      child: Text(c, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
                onChanged: vm.setCategory,
              ),
              _compactDropdown<String?>(
                label: 'Manufacturer',
                width: 165,
                value: vm.selectedManufacturer,
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      'All Manufacturers',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ...vm.manufacturers.map(
                    (m) => DropdownMenuItem<String?>(
                      value: m,
                      child: Text(m, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
                onChanged: vm.setManufacturer,
              ),
              _compactDropdown<FixtureCompletenessFilter>(
                label: 'Telemetry',
                width: 215,
                value: vm.completenessFilter,
                items: const [
                  DropdownMenuItem(
                    value: FixtureCompletenessFilter.all,
                    child: Text('All Telemetry'),
                  ),
                  DropdownMenuItem(
                    value: FixtureCompletenessFilter.complete,
                    child: Text('Complete (States + Inrush)'),
                  ),
                  DropdownMenuItem(
                    value: FixtureCompletenessFilter.statesOnly,
                    child: Text('States Only (Missing Inrush)'),
                  ),
                  DropdownMenuItem(
                    value: FixtureCompletenessFilter.inrushOnly,
                    child: Text('Inrush Only (Missing States)'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) vm.setCompletenessFilter(val);
                },
              ),
              _compactDropdown<String>(
                label: 'Sort',
                width: 150,
                value: vm.sortBy,
                items: const [
                  DropdownMenuItem(value: 'updated_at', child: Text('Updated')),
                  DropdownMenuItem(
                    value: 'manufacturer',
                    child: Text('Manufacturer'),
                  ),
                  DropdownMenuItem(value: 'model', child: Text('Model')),
                  DropdownMenuItem(value: 'category', child: Text('Category')),
                  DropdownMenuItem(
                    value: 'full_load_w',
                    child: Text('Full Load (W)'),
                  ),
                  DropdownMenuItem(
                    value: 'inrush_peak',
                    child: Text('Inrush Peak (A)'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) vm.setSortBy(val);
                },
              ),
              SizedBox(
                width: 30,
                height: 30,
                child: IconButton(
                  icon: Icon(
                    vm.sortAscending ? Icons.arrow_upward : Icons.arrow_downward,
                    size: 15,
                  ),
                  padding: EdgeInsets.zero,
                  tooltip: vm.sortAscending ? 'Ascending' : 'Descending',
                  onPressed: vm.toggleSortDirection,
                ),
              ),
              if (vm.searchQuery.isNotEmpty ||
                  vm.selectedVoltageBand != null ||
                  vm.selectedCategory != null ||
                  vm.selectedManufacturer != null ||
                  vm.completenessFilter != FixtureCompletenessFilter.all)
                TextButton.icon(
                  onPressed: () {
                    _searchController.clear();
                    vm.resetFilters();
                  },
                  icon: const Icon(Icons.filter_alt_off, size: 14),
                  label: const Text('Reset', style: TextStyle(fontSize: 11)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bandChip(
    FixturePowerLibraryViewModel vm,
    VoltageBand? band,
    String label,
  ) {
    final isSelected = vm.selectedVoltageBand == band;
    final accent = band == null ? AppTheme.primaryAccent : AppTheme.warning;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        label: Text(label, style: const TextStyle(fontSize: 11)),
        selected: isSelected,
        onSelected: (_) => vm.setVoltageBand(band),
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        selectedColor: accent.withValues(alpha: 0.22),
        side: BorderSide(color: isSelected ? accent : AppTheme.border),
      ),
    );
  }

  Widget _compactDropdown<T>({
    required String label,
    required double width,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label:',
          style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
        ),
        const SizedBox(width: 6),
        Container(
          width: width,
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: AppTheme.inputFill,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: AppTheme.border),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<T>(
              value: value,
              isDense: true,
              isExpanded: true,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontSize: 11,
                color: AppTheme.textPrimary,
              ),
              dropdownColor: AppTheme.inputFill,
              items: items,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBatchActionBar(
    BuildContext context,
    FixturePowerLibraryViewModel vm,
  ) {
    final count = vm.selectedIds.length;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.primaryAccent.withValues(alpha: 0.12),
        border: Border(
          bottom: BorderSide(color: AppTheme.primaryAccent.withValues(alpha: 0.35)),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.primaryAccent.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              count == 1 ? '1 fixture selected' : '$count fixtures selected',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: AppTheme.primaryAccent,
              ),
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            icon: const Icon(Icons.inventory_2_outlined, size: 14),
            label: const Text(
              'Export Selected (.fixturepack.json)',
              style: TextStyle(fontSize: 11),
            ),
            onPressed: () => _handleExportPack(context, vm, selectedOnly: true),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            icon: const Icon(Icons.delete_sweep, size: 14),
            label: const Text('Delete Selected', style: TextStyle(fontSize: 11)),
            onPressed: () => _confirmBatchDelete(context, vm),
          ),
          const Spacer(),
          TextButton(
            onPressed: vm.clearSelection,
            child: const Text('Deselect All', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }

  Widget _buildTableArea(
    BuildContext context,
    FixturePowerLibraryViewModel vm,
  ) {
    if (vm.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final fixtures = vm.fixtures;
    final visibleSelectedCount =
        fixtures.where((f) => vm.isSelected(f.id)).length;
    final bool? masterValue = fixtures.isEmpty || visibleSelectedCount == 0
        ? false
        : (visibleSelectedCount == fixtures.length ? true : null);

    return Column(
      children: [
        // Table Header
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppTheme.surfaceHigh,
            border: Border(bottom: BorderSide(color: AppTheme.border)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 36,
                child: Checkbox(
                  tristate: true,
                  value: masterValue,
                  onChanged: fixtures.isEmpty
                      ? null
                      : (_) {
                          if (visibleSelectedCount == fixtures.length) {
                            vm.clearSelection();
                          } else {
                            vm.selectAll(fixtures);
                          }
                        },
                ),
              ),
              Expanded(flex: 3, child: Text('FIXTURE / MODE', style: _colHdr())),
              SizedBox(width: 96, child: Text('BAND', style: _colHdr())),
              Expanded(flex: 2, child: Text('CATEGORY & TAGS', style: _colHdr())),
              Expanded(flex: 3, child: Text('STEADY-STATE (FULL)', style: _colHdr())),
              Expanded(flex: 3, child: Text('INRUSH SUMMARY', style: _colHdr())),
              SizedBox(width: 132, child: Text('STATUS', style: _colHdr())),
              SizedBox(width: 112, child: Text('UPDATED', style: _colHdr())),
              SizedBox(
                width: 108,
                child: Text('ACTIONS', style: _colHdr(), textAlign: TextAlign.right),
              ),
            ],
          ),
        ),

        // Virtualized Table Rows or Empty State
        Expanded(
          child: fixtures.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.bolt_outlined,
                          size: 44,
                          color: AppTheme.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          vm.totalCount == 0
                              ? 'No fixture power profiles in fixture_power.db yet'
                              : 'No fixtures match your current filters',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          vm.totalCount == 0
                              ? 'Capture bench telemetry in Power Scout or click "Import Fixtures..." to load a .fixturepack.json bundle.'
                              : 'Try clearing the search query or switching voltage band / completeness filters.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textSecondary,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  itemCount: fixtures.length,
                  itemBuilder: (context, index) =>
                      _buildFixtureRow(context, vm, fixtures[index]),
                ),
        ),
      ],
    );
  }

  Widget _buildFixtureRow(
    BuildContext context,
    FixturePowerLibraryViewModel vm,
    FixturePowerRecord f,
  ) {
    final selected = vm.isSelected(f.id);
    final full = f.states?.fullLoad;
    final inrush = f.inrush;

    return InkWell(
      onTap: () => _openInspector(context, vm, f),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.primaryAccent.withValues(alpha: 0.08)
              : Colors.transparent,
          border: Border(
            bottom: BorderSide(color: AppTheme.border.withValues(alpha: 0.7)),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              child: Checkbox(
                value: selected,
                onChanged: (_) => vm.toggleSelect(f.id),
              ),
            ),

            // Fixture + Mode + ID slug
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${f.manufacturer} ${f.model}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${f.mode}  •  ${f.id}',
                      style: TextStyle(
                        fontFamily: 'Consolas',
                        fontSize: 10,
                        color: AppTheme.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),

            // Voltage Band + Frequency
            SizedBox(
              width: 96,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.warning.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: AppTheme.warning.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      f.voltageBand.label,
                      style: TextStyle(
                        fontFamily: 'Consolas',
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.warning,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${f.nominalFrequencyHz.toStringAsFixed(0)}Hz',
                    style: TextStyle(
                      fontFamily: 'Consolas',
                      fontSize: 10,
                      color: AppTheme.textMuted,
                    ),
                  ),
                ],
              ),
            ),

            // Category & Tags
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryAccent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        f.category,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryAccent,
                        ),
                      ),
                    ),
                    ...f.tags.take(2).map(
                      (tag) => Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.surfaceHighest,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          tag,
                          style: TextStyle(
                            fontSize: 10,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    if (f.tags.length > 2)
                      Text(
                        '+${f.tags.length - 2}',
                        style: TextStyle(
                          fontSize: 10,
                          color: AppTheme.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // Steady-State Summary
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: full == null
                    ? Text('—', style: TextStyle(color: AppTheme.textMuted))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${full.activePowerW.toStringAsFixed(0)} W / ${full.apparentPowerVa.toStringAsFixed(0)} VA / ${full.currentRmsA.toStringAsFixed(2)} A',
                            style: TextStyle(
                              fontFamily: 'Consolas',
                              fontSize: 11,
                              color: AppTheme.textPrimary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'PF ${full.powerFactor.toStringAsFixed(2)}  •  k_N ${full.neutralFactorKn?.toStringAsFixed(2) ?? '—'}',
                            style: TextStyle(
                              fontFamily: 'Consolas',
                              fontSize: 10,
                              color: AppTheme.textSecondary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
              ),
            ),

            // Inrush Summary
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: inrush == null
                    ? Text('—', style: TextStyle(color: AppTheme.textMuted))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  '${inrush.iPeakA.toStringAsFixed(1)} A  •  ${inrush.pulseWidthT50Ms.toStringAsFixed(1)} ms',
                                  style: TextStyle(
                                    fontFamily: 'Consolas',
                                    fontSize: 11,
                                    color: AppTheme.textPrimary,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (inrush.hasEnvelope50ms) ...[
                                const SizedBox(width: 5),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryAccent
                                        .withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    '50ms',
                                    style: TextStyle(
                                      fontFamily: 'Consolas',
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.primaryAccent,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          Text(
                            'I²t ${inrush.i2t100msA2s.toStringAsFixed(2)} A²s',
                            style: TextStyle(
                              fontFamily: 'Consolas',
                              fontSize: 10,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
              ),
            ),

            // Status Badges
            SizedBox(
              width: 132,
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  if (f.hasStates)
                    _statusBadge('States', AppTheme.success, checked: true),
                  if (f.hasInrush)
                    _statusBadge('Inrush', AppTheme.success, checked: true),
                  if (!f.isComplete)
                    _statusBadge('Partial', AppTheme.warning),
                ],
              ),
            ),

            // Last Updated (.toLocal())
            SizedBox(
              width: 112,
              child: Text(
                _dateFmt.format(f.updatedAt.toLocal()),
                style: TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: 10,
                  color: AppTheme.textSecondary,
                ),
              ),
            ),

            // Row Actions
            SizedBox(
              width: 108,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _rowAction(
                    icon: Icons.visibility_outlined,
                    tooltip: 'Inspect Telemetry',
                    onTap: () => _openInspector(context, vm, f),
                  ),
                  _rowAction(
                    icon: Icons.edit_outlined,
                    tooltip: 'Edit Metadata',
                    onTap: () => _openEditMetadata(context, vm, f),
                  ),
                  _rowAction(
                    icon: Icons.download_outlined,
                    tooltip: 'Export .fixture.json',
                    onTap: () => _handleExportSingle(context, vm, f),
                  ),
                  _rowAction(
                    icon: Icons.delete_outline,
                    tooltip: 'Delete Fixture',
                    color: AppTheme.error,
                    onTap: () => _confirmSingleDelete(context, vm, f),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rowAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color? color,
  }) {
    return SizedBox(
      width: 26,
      height: 26,
      child: IconButton(
        icon: Icon(icon, size: 15, color: color ?? AppTheme.textSecondary),
        padding: EdgeInsets.zero,
        tooltip: tooltip,
        onPressed: onTap,
      ),
    );
  }

  Widget _statusBadge(String label, Color color, {bool checked = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (checked) ...[
            Icon(Icons.check, size: 10, color: color),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooterStrip(
    BuildContext context,
    FixturePowerLibraryViewModel vm,
  ) {
    final dbPath = vm.databasePath;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: Row(
        children: [
          Icon(Icons.bolt, size: 14, color: AppTheme.primaryAccent),
          const SizedBox(width: 6),
          Text(
            '${vm.totalCount} fixtures  •  ${vm.completeCount} complete  •  ${vm.missingInrushCount} missing inrush  •  ${vm.missingStatesCount} missing states',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: AppTheme.textPrimary,
            ),
          ),
          const Spacer(),
          if (dbPath != null)
            Tooltip(
              message: 'Open Containing Folder ($dbPath)',
              child: InkWell(
                onTap: vm.isDemoMode ? null : () => _openContainingFolder(dbPath),
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceHigh,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.folder_open_outlined,
                        size: 13,
                        color: AppTheme.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: Text(
                          dbPath,
                          style: TextStyle(
                            fontFamily: 'Consolas',
                            fontSize: 10,
                            color: AppTheme.textSecondary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  TextStyle _colHdr() => TextStyle(
    fontSize: 10,
    fontWeight: FontWeight.bold,
    letterSpacing: 0.4,
    color: AppTheme.textSecondary,
  );

  // ---------------------------------------------------------------------------
  // Dialog & File Actions
  // ---------------------------------------------------------------------------

  Future<void> _openInspector(
    BuildContext context,
    FixturePowerLibraryViewModel vm,
    FixturePowerRecord record,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => FixtureInspectorDialog(
        record: record,
        onEditMetadata: () {
          Navigator.of(dialogCtx).pop();
          _openEditMetadata(context, vm, record);
        },
        onExportSingle: () => _handleExportSingle(context, vm, record),
        onClearStates: () {
          vm.clearStatesBlock(record.id);
          Navigator.of(dialogCtx).pop();
        },
        onClearInrush: () {
          vm.clearInrushBlock(record.id);
          Navigator.of(dialogCtx).pop();
        },
      ),
    );
  }

  Future<void> _openEditMetadata(
    BuildContext context,
    FixturePowerLibraryViewModel vm,
    FixturePowerRecord record,
  ) async {
    final result = await showDialog<FixtureMetadataEditResult>(
      context: context,
      builder: (_) => EditFixtureMetadataDialog(record: record),
    );
    if (result == null) return;
    vm.updateMetadata(
      id: record.id,
      manufacturer: result.manufacturer,
      model: result.model,
      mode: result.mode,
      category: result.category,
      voltageBand: result.voltageBand,
      nominalVoltageV: result.nominalVoltageV,
      nominalFrequencyHz: result.nominalFrequencyHz,
      tags: result.tags,
    );
  }

  Future<void> _handleImport(
    BuildContext context,
    FixturePowerLibraryViewModel vm,
  ) async {
    if (vm.isDemoMode) {
      vm.setFeedbackMessage(
        'Exit Demo Mode to import fixtures into fixture_power.db',
      );
      return;
    }
    try {
      final picked = await FilePicker.pickFiles(
        dialogTitle: 'Import Fixture Power Profiles (.fixture.json / .fixturepack.json)',
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (picked.isEmpty) return;

      final incoming = <FixturePowerRecord>[];
      final names = <String>[];
      for (final file in picked) {
        if (file.path == null) continue;
        final content = await File(file.path!).readAsString();
        incoming.addAll(FixturePowerExportService.decodeImportJson(content));
        names.add(file.name);
      }

      if (incoming.isEmpty) {
        vm.setFeedbackMessage(
          'No valid fixture records found in selected file(s)',
          isError: true,
        );
        return;
      }

      final analysis = vm.analyzeImport(incoming);
      if (!context.mounted) return;

      final decisions = await showDialog<Map<String, FixtureImportDecision>>(
        context: context,
        builder: (_) => FixtureImportPreviewDialog(
          analysis: analysis,
          sourceLabel: names.length == 1
              ? names.first
              : '${names.length} files (${names.first}, ...)',
        ),
      );
      if (decisions == null) return;

      vm.commitImport(incoming, decisions: decisions);
    } catch (e) {
      vm.setFeedbackMessage('Failed to import fixture file: $e', isError: true);
    }
  }

  Future<void> _handleExportSingle(
    BuildContext context,
    FixturePowerLibraryViewModel vm,
    FixturePowerRecord record,
  ) async {
    try {
      final content = FixturePowerExportService.exportSingleFixtureJson(record);
      final fileName =
          FixturePowerExportService.buildSingleFixtureFilename(record);
      final saveUri = await FilePicker.saveFile(
        dialogTitle: 'Export Fixture (.fixture.json)',
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(content)),
      );
      if (saveUri != null) {
        vm.setFeedbackMessage('Exported $fileName');
      }
    } catch (e) {
      vm.setFeedbackMessage('Failed to export fixture: $e', isError: true);
    }
  }

  Future<void> _handleExportPack(
    BuildContext context,
    FixturePowerLibraryViewModel vm, {
    required bool selectedOnly,
  }) async {
    final targets = vm.getExportTargets(selectedOnly: selectedOnly);
    if (targets.isEmpty) {
      vm.setFeedbackMessage('No fixtures available to export', isError: true);
      return;
    }

    final packNameCtrl = TextEditingController(
      text: 'Scout Fixture Pack ${DateFormat('yyyy-MM-dd').format(DateTime.now())}',
    );
    final packName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Export ${targets.length} Fixture${targets.length == 1 ? '' : 's'} as .fixturepack.json',
          style: const TextStyle(fontSize: 15),
        ),
        content: TextField(
          controller: packNameCtrl,
          decoration: const InputDecoration(
            labelText: 'Optional Pack Name',
            hintText: 'e.g. Touring Rig 2026',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(packNameCtrl.text.trim()),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    packNameCtrl.dispose();
    if (packName == null) return;

    try {
      final content = vm.exportFixturePackJson(
        packName: packName.isEmpty ? null : packName,
        selectedOnly: selectedOnly,
      );
      final fileName =
          'fixture_pack_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.fixturepack.json';
      final saveUri = await FilePicker.saveFile(
        dialogTitle: 'Export Fixture Pack',
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(content)),
      );
      if (saveUri != null) {
        vm.setFeedbackMessage(
          'Exported ${targets.length} fixture(s) to $fileName',
        );
      }
    } catch (e) {
      vm.setFeedbackMessage('Failed to export fixture pack: $e', isError: true);
    }
  }

  Future<void> _handleExportCsv(
    BuildContext context,
    FixturePowerLibraryViewModel vm, {
    required bool selectedOnly,
  }) async {
    final targets = vm.getExportTargets(selectedOnly: selectedOnly);
    if (targets.isEmpty) {
      vm.setFeedbackMessage('No fixtures available to export', isError: true);
      return;
    }
    try {
      final content = vm.exportSummaryCsv(selectedOnly: selectedOnly);
      final fileName =
          'fixture_power_summary_${DateFormat('yyyyMMdd_HHmmss').format(DateTime.now())}.csv';
      final saveUri = await FilePicker.saveFile(
        dialogTitle: 'Export Fixture Power Summary CSV',
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(content)),
      );
      if (saveUri != null) {
        vm.setFeedbackMessage(
          'Exported ${targets.length} fixture(s) to $fileName',
        );
      }
    } catch (e) {
      vm.setFeedbackMessage('Failed to export CSV: $e', isError: true);
    }
  }

  Future<void> _confirmSingleDelete(
    BuildContext context,
    FixturePowerLibraryViewModel vm,
    FixturePowerRecord f,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Fixture?', style: TextStyle(fontSize: 15)),
        content: Text(
          'Delete "${f.manufacturer} ${f.model} (${f.mode})" and all associated steady-state and inrush telemetry from fixture_power.db? This action cannot be undone.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      vm.deleteFixture(f.id);
    }
  }

  Future<void> _confirmBatchDelete(
    BuildContext context,
    FixturePowerLibraryViewModel vm,
  ) async {
    final count = vm.selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Delete Selected Fixtures?',
          style: TextStyle(fontSize: 15),
        ),
        content: Text(
          'Are you sure you want to delete $count fixture${count == 1 ? '' : 's'} and their telemetry blocks from fixture_power.db? This action cannot be undone.',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.error,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete Selected'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      vm.deleteSelectedFixtures();
    }
  }

  Future<void> _openContainingFolder(String dbPath) async {
    final dirPath = p.dirname(dbPath);
    try {
      if (Platform.isWindows) {
        await Process.run('explorer', [dirPath]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [dirPath]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [dirPath]);
      }
    } catch (_) {
      // Ignore if desktop file manager is unavailable in headless environments.
    }
  }
}
