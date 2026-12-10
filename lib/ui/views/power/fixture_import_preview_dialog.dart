import 'package:material_ui/material_ui.dart';
import 'package:network_suite_shared/network_suite_shared.dart';

import '../../../core/app_theme.dart';

/// Smart Merge Preview Dialog for importing `.fixture.json` /
/// `.fixturepack.json` files into `fixture_power.db`.
///
/// Returns a `Map<String, FixtureImportDecision>` keyed by incoming fixture ID
/// when confirmed, or `null` if cancelled.
class FixtureImportPreviewDialog extends StatefulWidget {
  final FixtureImportAnalysis analysis;
  final String sourceLabel;

  const FixtureImportPreviewDialog({
    super.key,
    required this.analysis,
    required this.sourceLabel,
  });

  @override
  State<FixtureImportPreviewDialog> createState() =>
      _FixtureImportPreviewDialogState();
}

class _FixtureImportPreviewDialogState
    extends State<FixtureImportPreviewDialog> {
  final Map<String, FixtureConflictResolution> _resolutions = {};
  final Map<String, TextEditingController> _suffixControllers = {};

  @override
  void initState() {
    super.initState();
    for (final item in widget.analysis.items) {
      final id = item.incoming.id;
      switch (item.status) {
        case FixtureImportStatus.newFixture:
        case FixtureImportStatus.mergeMissingBlock:
          _resolutions[id] = FixtureConflictResolution.mergeMissingBlocks;
          break;
        case FixtureImportStatus.voltageBandMismatch:
          _resolutions[id] = FixtureConflictResolution.importAsVariant;
          final defaultBandSuffix = item.incoming.voltageBand.idSuffix
              .replaceFirst('-', '');
          _suffixControllers[id] = TextEditingController(
            text: defaultBandSuffix,
          );
          break;
        case FixtureImportStatus.conflict:
          _resolutions[id] = FixtureConflictResolution.keepLocal;
          _suffixControllers[id] = TextEditingController(text: 'imported');
          break;
      }
    }
  }

  @override
  void dispose() {
    for (final c in _suffixControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _suffixFor(String id, {String fallback = 'variant'}) {
    return _suffixControllers.putIfAbsent(
      id,
      () => TextEditingController(text: fallback),
    );
  }

  void _setAllConflicts(FixtureConflictResolution resolution) {
    setState(() {
      for (final item in widget.analysis.conflictItems) {
        _resolutions[item.incoming.id] = resolution;
      }
    });
  }

  void _confirm() {
    final decisions = <String, FixtureImportDecision>{};
    for (final item in widget.analysis.items) {
      final id = item.incoming.id;
      final res = _resolutions[id] ?? FixtureConflictResolution.keepLocal;
      final suffix = res == FixtureConflictResolution.importAsVariant
          ? _suffixFor(id).text.trim()
          : null;
      decisions[id] = FixtureImportDecision(
        resolution: res,
        variantSuffix: (suffix != null && suffix.isNotEmpty) ? suffix : null,
      );
    }
    Navigator.of(context).pop(decisions);
  }

  @override
  Widget build(BuildContext context) {
    final analysis = widget.analysis;
    final newItems = analysis.newItems;
    final mergeItems = analysis.mergeableItems;
    final mismatchItems = analysis.voltageMismatchItems;
    final conflictItems = analysis.conflictItems;

    return Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppTheme.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 680),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              decoration: BoxDecoration(
                color: AppTheme.surfaceHigh,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(10),
                ),
                border: Border(bottom: BorderSide(color: AppTheme.border)),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.merge_type,
                    size: 20,
                    color: AppTheme.primaryAccent,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Smart Merge Import Preview',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        Text(
                          '${widget.sourceLabel} • ${analysis.items.length} incoming fixtures analyzed',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.textSecondary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Summary strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: AppTheme.border)),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _countChip('New: ${newItems.length}', AppTheme.success),
                  _countChip(
                    'Auto-Fill Missing Block: ${mergeItems.length}',
                    AppTheme.primaryAccent,
                  ),
                  if (mismatchItems.isNotEmpty)
                    _countChip(
                      'Cross-Voltage Mismatch: ${mismatchItems.length}',
                      AppTheme.error,
                    ),
                  if (conflictItems.isNotEmpty)
                    _countChip(
                      'Conflicts: ${conflictItems.length}',
                      AppTheme.warning,
                    ),
                ],
              ),
            ),

            // Scrollable Groups
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (newItems.isNotEmpty)
                      _buildGroup(
                        title: 'New Fixtures (${newItems.length})',
                        subtitle: 'Will be inserted into fixture_power.db.',
                        color: AppTheme.success,
                        children: newItems.map(_buildNewItemRow).toList(),
                      ),
                    if (mergeItems.isNotEmpty)
                      _buildGroup(
                        title:
                            'Auto-Fill Missing Telemetry Blocks (${mergeItems.length})',
                        subtitle:
                            'Same voltage band — incoming file supplies missing steady-state or inrush telemetry without overwriting existing data.',
                        color: AppTheme.primaryAccent,
                        children: mergeItems.map(_buildMergeItemRow).toList(),
                      ),
                    if (mismatchItems.isNotEmpty)
                      _buildGroup(
                        title:
                            'Cross-Voltage Band Mismatches (${mismatchItems.length})',
                        subtitle:
                            'Merging across different voltage bands is blocked. Import as a separate voltage-band variant or skip.',
                        color: AppTheme.error,
                        children: mismatchItems
                            .map(_buildMismatchItemRow)
                            .toList(),
                      ),
                    if (conflictItems.isNotEmpty)
                      _buildGroup(
                        title: 'Conflicts (${conflictItems.length})',
                        subtitle:
                            'Both local and incoming records contain overlapping telemetry in the same voltage band.',
                        color: AppTheme.warning,
                        trailing: Wrap(
                          spacing: 6,
                          children: [
                            TextButton(
                              onPressed: () => _setAllConflicts(
                                FixtureConflictResolution.overwriteWithIncoming,
                              ),
                              child: const Text(
                                'All Overwrite',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                            TextButton(
                              onPressed: () => _setAllConflicts(
                                FixtureConflictResolution.keepLocal,
                              ),
                              child: const Text(
                                'All Keep Local',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                            TextButton(
                              onPressed: () => _setAllConflicts(
                                FixtureConflictResolution.importAsVariant,
                              ),
                              child: const Text(
                                'All Variant',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                          ],
                        ),
                        children: conflictItems
                            .map(_buildConflictItemRow)
                            .toList(),
                      ),
                  ],
                ),
              ),
            ),

            // Footer actions
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceHigh,
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(10),
                ),
                border: Border(top: BorderSide(color: AppTheme.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'All accepted items commit atomically in one transaction.',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 12),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: _confirm,
                    icon: const Icon(Icons.check, size: 15),
                    label: const Text('Commit Import'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGroup({
    required String title,
    required String subtitle,
    required Color color,
    Widget? trailing,
    required List<Widget> children,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHigh,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: color,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _buildNewItemRow(FixtureImportItemAnalysis item) {
    final f = item.incoming;
    final checked = _resolutions[f.id] != FixtureConflictResolution.keepLocal;
    return _rowCard(
      child: Row(
        children: [
          Checkbox(
            value: checked,
            onChanged: (val) => setState(() {
              _resolutions[f.id] = (val ?? false)
                  ? FixtureConflictResolution.mergeMissingBlocks
                  : FixtureConflictResolution.keepLocal;
            }),
          ),
          Expanded(
            child: _fixtureSummary(f, subtitle: _blocksLabel(f)),
          ),
        ],
      ),
    );
  }

  Widget _buildMergeItemRow(FixtureImportItemAnalysis item) {
    final f = item.incoming;
    final checked =
        _resolutions[f.id] == FixtureConflictResolution.mergeMissingBlocks;
    final filling = [
      if (item.canFillMissingStates) 'Steady-State',
      if (item.canFillMissingInrush) 'Inrush',
    ].join(' + ');
    return _rowCard(
      child: Row(
        children: [
          Checkbox(
            value: checked,
            onChanged: (val) => setState(() {
              _resolutions[f.id] = (val ?? false)
                  ? FixtureConflictResolution.mergeMissingBlocks
                  : FixtureConflictResolution.keepLocal;
            }),
          ),
          Expanded(
            child: _fixtureSummary(
              f,
              subtitle: 'Merge Missing Telemetry Block: +$filling',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMismatchItemRow(FixtureImportItemAnalysis item) {
    final f = item.incoming;
    final existingBand = item.existing?.voltageBand.label ?? 'Unknown';
    final current = _resolutions[f.id] ?? FixtureConflictResolution.importAsVariant;
    return _rowCard(
      child: Row(
        children: [
          Expanded(
            child: _fixtureSummary(
              f,
              subtitle:
                  'Local is $existingBand • Incoming is ${f.voltageBand.label}',
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 215,
            child: DropdownButtonFormField<FixtureConflictResolution>(
              initialValue: current,
              isDense: true,
              isExpanded: true,
              decoration: const InputDecoration(isDense: true),
              items: const [
                DropdownMenuItem(
                  value: FixtureConflictResolution.importAsVariant,
                  child: Text(
                    'Import as Voltage Variant',
                    style: TextStyle(fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: FixtureConflictResolution.keepLocal,
                  child: Text(
                    'Skip (Keep Local)',
                    style: TextStyle(fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _resolutions[f.id] = val);
              },
            ),
          ),
          if (current == FixtureConflictResolution.importAsVariant) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 90,
              child: TextField(
                controller: _suffixFor(f.id),
                style: const TextStyle(fontFamily: 'Consolas', fontSize: 11),
                decoration: const InputDecoration(
                  labelText: 'Suffix',
                  isDense: true,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConflictItemRow(FixtureImportItemAnalysis item) {
    final f = item.incoming;
    final current = _resolutions[f.id] ?? FixtureConflictResolution.keepLocal;
    final overlap = [
      if (item.statesConflict) 'States',
      if (item.inrushConflict) 'Inrush',
    ].join(' & ');
    return _rowCard(
      child: Row(
        children: [
          Expanded(
            child: _fixtureSummary(
              f,
              subtitle: 'Overlapping $overlap block(s) in ${f.voltageBand.label}',
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 205,
            child: DropdownButtonFormField<FixtureConflictResolution>(
              initialValue: current,
              isDense: true,
              isExpanded: true,
              decoration: const InputDecoration(isDense: true),
              items: const [
                DropdownMenuItem(
                  value: FixtureConflictResolution.overwriteWithIncoming,
                  child: Text(
                    'Overwrite with Incoming',
                    style: TextStyle(fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: FixtureConflictResolution.keepLocal,
                  child: Text(
                    'Keep Local',
                    style: TextStyle(fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                DropdownMenuItem(
                  value: FixtureConflictResolution.importAsVariant,
                  child: Text(
                    'Import as Variant',
                    style: TextStyle(fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _resolutions[f.id] = val);
              },
            ),
          ),
          if (current == FixtureConflictResolution.importAsVariant) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 90,
              child: TextField(
                controller: _suffixFor(f.id, fallback: 'imported'),
                style: const TextStyle(fontFamily: 'Consolas', fontSize: 11),
                decoration: const InputDecoration(
                  labelText: 'Suffix',
                  isDense: true,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _rowCard({required Widget child}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.border),
      ),
      child: child,
    );
  }

  Widget _fixtureSummary(FixturePowerRecord f, {required String subtitle}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${f.manufacturer} ${f.model} — ${f.mode} (${f.voltageBand.label})',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary,
          ),
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          '${f.id}  •  $subtitle',
          style: TextStyle(
            fontFamily: 'Consolas',
            fontSize: 10,
            color: AppTheme.textSecondary,
          ),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  String _blocksLabel(FixturePowerRecord f) {
    final blocks = [
      if (f.hasStates) 'States',
      if (f.hasInrush) 'Inrush',
    ];
    return blocks.isEmpty ? 'Metadata only' : 'Includes: ${blocks.join(' + ')}';
  }

  Widget _countChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}
