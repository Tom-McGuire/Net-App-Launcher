import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:network_suite_shared/network_suite_shared.dart';

import '../../../core/app_theme.dart';

/// Read-only Telemetry Inspector dialog for a [FixturePowerRecord], displaying
/// metadata/tags, steady-state (`fixture_states`) metrics + harmonics, and
/// inrush (`fixture_inrush`) metrics + 50 ms envelope sparkline.
class FixtureInspectorDialog extends StatelessWidget {
  final FixturePowerRecord record;
  final VoidCallback? onEditMetadata;
  final VoidCallback? onExportSingle;
  final VoidCallback? onClearStates;
  final VoidCallback? onClearInrush;

  const FixtureInspectorDialog({
    super.key,
    required this.record,
    this.onEditMetadata,
    this.onExportSingle,
    this.onClearStates,
    this.onClearInrush,
  });

  static final DateFormat _dateFmt = DateFormat('yyyy-MM-dd HH:mm');

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppTheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppTheme.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860, maxHeight: 720),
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
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.bolt,
                      size: 20,
                      color: AppTheme.primaryAccent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '${record.manufacturer} ${record.model}',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                            _pill(
                              record.mode,
                              AppTheme.primaryAccent,
                            ),
                            _pill(
                              '${record.voltageBand.label} • ${record.nominalFrequencyHz.toStringAsFixed(0)}Hz',
                              AppTheme.warning,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'ID: ${record.id}  •  Category: ${record.category}  •  Nominal: ${record.nominalVoltageV.toStringAsFixed(1)}V  •  Updated: ${_dateFmt.format(record.updatedAt.toLocal())}',
                          style: TextStyle(
                            fontFamily: 'Consolas',
                            fontSize: 11,
                            color: AppTheme.textSecondary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (onEditMetadata != null) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: onEditMetadata,
                      icon: const Icon(Icons.edit_outlined, size: 14),
                      label: const Text(
                        'Edit Metadata',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                  if (onExportSingle != null) ...[
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      onPressed: onExportSingle,
                      icon: const Icon(Icons.download_outlined, size: 14),
                      label: const Text(
                        '.fixture.json',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Body
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (record.tags.isNotEmpty) ...[
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          Text(
                            'Tags:',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          ...record.tags.map(
                            (tag) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceHighest,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppTheme.border),
                              ),
                              child: Text(
                                tag,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Steady-State Telemetry Section
                    _buildStatesSection(context),
                    const SizedBox(height: 16),

                    // Inrush Telemetry Section
                    _buildInrushSection(context),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatesSection(BuildContext context) {
    final states = record.states;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHigh,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                states != null ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 16,
                color: states != null ? AppTheme.success : AppTheme.textMuted,
              ),
              const SizedBox(width: 8),
              Text(
                'Steady-State Telemetry (fixture_states)',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textPrimary,
                ),
              ),
              const Spacer(),
              if (states != null && onClearStates != null)
                TextButton.icon(
                  onPressed: () => _confirmClear(
                    context,
                    title: 'Clear Steady-State Block?',
                    message:
                        'This removes all steady-state measurements (Standby, 50% Mid, 100% Full Load) for "${record.manufacturer} ${record.model}" so it can be re-measured in Power Scout. Inrush telemetry and metadata will be preserved.',
                    onConfirm: onClearStates!,
                  ),
                  icon: Icon(
                    Icons.delete_outline,
                    size: 14,
                    color: AppTheme.error,
                  ),
                  label: Text(
                    'Clear States Block',
                    style: TextStyle(fontSize: 11, color: AppTheme.error),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (states == null)
            Text(
              'No steady-state telemetry recorded yet. Capture steady-state loads in Power Scout or import a matching ${record.voltageBand.label} fixture file to auto-fill this block.',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            )
          else ...[
            _buildSupplyContextChips([
              ('Recorded', _dateFmt.format(states.supplyContext.recordedAt.toLocal())),
              if (states.supplyContext.measuredVoltageV != null)
                ('Measured V', '${states.supplyContext.measuredVoltageV!.toStringAsFixed(1)} V'),
              if (states.supplyContext.backgroundThdVPercent != null)
                ('Bg THD_V', '${states.supplyContext.backgroundThdVPercent!.toStringAsFixed(1)}%'),
              ('Qty Avg', '${states.supplyContext.fixtureQuantityAveraged}'),
              if (states.supplyContext.location != null)
                ('Location', states.supplyContext.location!),
              if (states.supplyContext.logger != null)
                ('Logger', states.supplyContext.logger!),
            ]),
            if (states.supplyContext.notes != null &&
                states.supplyContext.notes!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Notes: ${states.supplyContext.notes}',
                style: TextStyle(
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            _buildStatesTable(states),
            _buildHarmonicsStrip(states),
          ],
        ],
      ),
    );
  }

  Widget _buildStatesTable(FixtureStateTelemetry states) {
    final standby = states.standby;
    final mid = states.midLoad;
    final full = states.fullLoad;

    String fmt(double? v, int decimals, {String suffix = ''}) {
      if (v == null) return '—';
      return '${v.toStringAsFixed(decimals)}$suffix';
    }

    final rows = <(String, String, String, String)>[
      ('Active Power (W)', fmt(standby?.activePowerW, 1, suffix: ' W'), fmt(mid?.activePowerW, 1, suffix: ' W'), fmt(full.activePowerW, 1, suffix: ' W')),
      ('Apparent Power (VA)', fmt(standby?.apparentPowerVa, 1, suffix: ' VA'), fmt(mid?.apparentPowerVa, 1, suffix: ' VA'), fmt(full.apparentPowerVa, 1, suffix: ' VA')),
      ('Reactive Power (var)', fmt(standby?.reactivePowerVar, 1, suffix: ' var'), fmt(mid?.reactivePowerVar, 1, suffix: ' var'), fmt(full.reactivePowerVar, 1, suffix: ' var')),
      ('Current RMS (A)', fmt(standby?.currentRmsA, 2, suffix: ' A'), fmt(mid?.currentRmsA, 2, suffix: ' A'), fmt(full.currentRmsA, 2, suffix: ' A')),
      ('Power Factor (PF)', fmt(standby?.powerFactor, 3), fmt(mid?.powerFactor, 3), fmt(full.powerFactor, 3)),
      ('Displacement PF (DPF)', fmt(standby?.displacementPf, 3), fmt(mid?.displacementPf, 3), fmt(full.displacementPf, 3)),
      ('Crest Factor (CF)', fmt(standby?.crestFactor, 2), fmt(mid?.crestFactor, 2), fmt(full.crestFactor, 2)),
      ('Current THD_I (%)', fmt(standby?.thdIPercent, 1, suffix: '%'), fmt(mid?.thdIPercent, 1, suffix: '%'), fmt(full.thdIPercent, 1, suffix: '%')),
      ('Neutral Factor (k_N)', fmt(standby?.neutralFactorKn, 3), fmt(mid?.neutralFactorKn, 3), fmt(full.neutralFactorKn, 3)),
    ];

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.surfaceHighest.withValues(alpha: 0.45),
              border: Border(bottom: BorderSide(color: AppTheme.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text('Metric', style: _headerStyle()),
                ),
                Expanded(
                  flex: 2,
                  child: Text('Standby', style: _headerStyle(), textAlign: TextAlign.right),
                ),
                Expanded(
                  flex: 2,
                  child: Text('50% Mid', style: _headerStyle(), textAlign: TextAlign.right),
                ),
                Expanded(
                  flex: 2,
                  child: Text('100% Full Load', style: _headerStyle(), textAlign: TextAlign.right),
                ),
              ],
            ),
          ),
          ...rows.map(
            (r) => Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: AppTheme.border.withValues(alpha: 0.5),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      r.$1,
                      style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(r.$2, style: _monoStyle(), textAlign: TextAlign.right),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(r.$3, style: _monoStyle(), textAlign: TextAlign.right),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      r.$4,
                      style: _monoStyle(bold: true),
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHarmonicsStrip(FixtureStateTelemetry states) {
    final harmonics = states.fullLoad.harmonicsIPercent;
    if (harmonics.isEmpty) {
      return const SizedBox.shrink();
    }
    final sortedKeys = harmonics.keys.toList()..sort();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Full-Load Current Harmonics (% of Fundamental)',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: sortedKeys.map((h) {
              final label = h.toUpperCase().startsWith('H') ? h : 'H$h';
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Text(
                  '$label: ${harmonics[h]!.toStringAsFixed(1)}%',
                  style: const TextStyle(fontFamily: 'Consolas', fontSize: 11),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildInrushSection(BuildContext context) {
    final inrush = record.inrush;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.surfaceHigh,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                inrush != null ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 16,
                color: inrush != null ? AppTheme.success : AppTheme.textMuted,
              ),
              const SizedBox(width: 8),
              Text(
                'Inrush Telemetry (fixture_inrush)',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textPrimary,
                ),
              ),
              const Spacer(),
              if (inrush != null && onClearInrush != null)
                TextButton.icon(
                  onPressed: () => _confirmClear(
                    context,
                    title: 'Clear Inrush Block?',
                    message:
                        'This removes inrush transient measurements for "${record.manufacturer} ${record.model}" so it can be re-captured in Power Scout. Steady-state telemetry and metadata will be preserved.',
                    onConfirm: onClearInrush!,
                  ),
                  icon: Icon(
                    Icons.delete_outline,
                    size: 14,
                    color: AppTheme.error,
                  ),
                  label: Text(
                    'Clear Inrush Block',
                    style: TextStyle(fontSize: 11, color: AppTheme.error),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (inrush == null)
            Text(
              'No inrush telemetry recorded yet. Capture a cold-start inrush event in Power Scout or import a matching ${record.voltageBand.label} fixture file to auto-fill this block.',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            )
          else ...[
            _buildSupplyContextChips([
              ('Recorded', _dateFmt.format(inrush.supplyContext.recordedAt.toLocal())),
              if (inrush.supplyContext.measuredVoltageV != null)
                ('Measured V', '${inrush.supplyContext.measuredVoltageV!.toStringAsFixed(1)} V'),
              if (inrush.supplyContext.sourceImpedanceZsOhm != null)
                ('Source Zs', '${inrush.supplyContext.sourceImpedanceZsOhm!.toStringAsFixed(2)} Ω'),
              (
                'Cold Start',
                inrush.supplyContext.coldStartVerified ? 'Verified' : 'Unverified',
              ),
              if (inrush.supplyContext.location != null)
                ('Location', inrush.supplyContext.location!),
              if (inrush.supplyContext.logger != null)
                ('Logger', inrush.supplyContext.logger!),
            ]),
            if (inrush.supplyContext.notes != null &&
                inrush.supplyContext.notes!.trim().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Notes: ${inrush.supplyContext.notes}',
                style: TextStyle(
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                  color: AppTheme.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _metricTile(
                    'Peak Current (I_peak)',
                    '${inrush.iPeakA.toStringAsFixed(2)} A',
                    AppTheme.warning,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _metricTile(
                    'Half-Cycle RMS',
                    '${inrush.iRmsHalfCycleA.toStringAsFixed(2)} A',
                    AppTheme.primaryAccent,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _metricTile(
                    'Pulse Width (t50)',
                    '${inrush.pulseWidthT50Ms.toStringAsFixed(2)} ms',
                    AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _metricTile(
                    'Energy (I²t 100ms)',
                    '${inrush.i2t100msA2s.toStringAsFixed(3)} A²s',
                    AppTheme.textPrimary,
                  ),
                ),
              ],
            ),
            if (inrush.hasEnvelope50ms) ...[
              const SizedBox(height: 12),
              _InrushEnvelopeSparkline(samples: inrush.envelope50msA!),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildSupplyContextChips(List<(String, String)> pairs) {
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: pairs.map((p) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: AppTheme.border),
          ),
          child: Text(
            '${p.$1}: ${p.$2}',
            style: TextStyle(
              fontSize: 11,
              color: AppTheme.textSecondary,
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _metricTile(String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 10, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Consolas',
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  TextStyle _headerStyle() => TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.bold,
    color: AppTheme.textSecondary,
  );

  TextStyle _monoStyle({bool bold = false}) => TextStyle(
    fontFamily: 'Consolas',
    fontSize: 12,
    fontWeight: bold ? FontWeight.bold : FontWeight.normal,
    color: AppTheme.textPrimary,
  );

  Future<void> _confirmClear(
    BuildContext context, {
    required String title,
    required String message,
    required VoidCallback onConfirm,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title, style: const TextStyle(fontSize: 15)),
        content: Text(message, style: const TextStyle(fontSize: 13)),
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
            child: const Text('Clear Block'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      onConfirm();
    }
  }
}

/// Compact sparkline visualization of `envelope_50ms_a`.
class _InrushEnvelopeSparkline extends StatelessWidget {
  final List<double> samples;

  const _InrushEnvelopeSparkline({required this.samples});

  @override
  Widget build(BuildContext context) {
    final maxVal = samples.reduce((a, b) => a > b ? a : b);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '50 ms Inrush Decay Envelope (${samples.length} samples)',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                'Peak: ${maxVal.toStringAsFixed(1)} A  →  End: ${samples.last.toStringAsFixed(1)} A',
                style: TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: 11,
                  color: AppTheme.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 54,
            width: double.infinity,
            child: CustomPaint(
              painter: _SparklinePainter(
                samples: samples,
                lineColor: AppTheme.warning,
                gridColor: AppTheme.border,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> samples;
  final Color lineColor;
  final Color gridColor;

  _SparklinePainter({
    required this.samples,
    required this.lineColor,
    required this.gridColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.length < 2) return;

    final maxVal = samples.reduce((a, b) => a > b ? a : b);
    final safeMax = maxVal <= 0 ? 1.0 : maxVal;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      gridPaint,
    );
    canvas.drawLine(
      Offset(0, size.height * 0.5),
      Offset(size.width, size.height * 0.5),
      gridPaint..color = gridColor.withValues(alpha: 0.45),
    );

    final path = Path();
    final fillPath = Path();
    final stepX = size.width / (samples.length - 1);

    for (var i = 0; i < samples.length; i++) {
      final x = i * stepX;
      final norm = (samples[i] / safeMax).clamp(0.0, 1.0);
      final y = size.height - (norm * (size.height - 6)) - 3;
      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, size.height);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }
    fillPath.lineTo(size.width, size.height);
    fillPath.close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..color = lineColor.withValues(alpha: 0.16)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.samples != samples || oldDelegate.lineColor != lineColor;
}
