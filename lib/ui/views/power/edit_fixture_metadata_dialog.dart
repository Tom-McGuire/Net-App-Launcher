import 'package:material_ui/material_ui.dart';
import 'package:network_suite_shared/network_suite_shared.dart';

import '../../../core/app_theme.dart';

/// Result returned when the user saves metadata edits in
/// [EditFixtureMetadataDialog].
class FixtureMetadataEditResult {
  final String manufacturer;
  final String model;
  final String mode;
  final String category;
  final VoltageBand voltageBand;
  final double nominalVoltageV;
  final double nominalFrequencyHz;
  final List<String> tags;

  const FixtureMetadataEditResult({
    required this.manufacturer,
    required this.model,
    required this.mode,
    required this.category,
    required this.voltageBand,
    required this.nominalVoltageV,
    required this.nominalFrequencyHz,
    required this.tags,
  });
}

/// Non-destructive metadata editor for a [FixturePowerRecord].
/// Preserves measured `fixture_states` and `fixture_inrush` blocks untouched.
class EditFixtureMetadataDialog extends StatefulWidget {
  final FixturePowerRecord record;

  const EditFixtureMetadataDialog({super.key, required this.record});

  @override
  State<EditFixtureMetadataDialog> createState() =>
      _EditFixtureMetadataDialogState();
}

class _EditFixtureMetadataDialogState extends State<EditFixtureMetadataDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _manufacturerCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _modeCtrl;
  late final TextEditingController _categoryCtrl;
  late final TextEditingController _voltageCtrl;
  late final TextEditingController _freqCtrl;
  late final TextEditingController _tagsCtrl;
  late VoltageBand _voltageBand;

  @override
  void initState() {
    super.initState();
    final r = widget.record;
    _manufacturerCtrl = TextEditingController(text: r.manufacturer);
    _modelCtrl = TextEditingController(text: r.model);
    _modeCtrl = TextEditingController(text: r.mode);
    _categoryCtrl = TextEditingController(text: r.category);
    _voltageCtrl = TextEditingController(
      text: r.nominalVoltageV.toStringAsFixed(1),
    );
    _freqCtrl = TextEditingController(
      text: r.nominalFrequencyHz.toStringAsFixed(0),
    );
    _tagsCtrl = TextEditingController(text: r.tags.join(', '));
    _voltageBand = r.voltageBand;
  }

  @override
  void dispose() {
    _manufacturerCtrl.dispose();
    _modelCtrl.dispose();
    _modeCtrl.dispose();
    _categoryCtrl.dispose();
    _voltageCtrl.dispose();
    _freqCtrl.dispose();
    _tagsCtrl.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final tags = _tagsCtrl.text
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toSet()
        .toList();

    Navigator.of(context).pop(
      FixtureMetadataEditResult(
        manufacturer: _manufacturerCtrl.text.trim(),
        model: _modelCtrl.text.trim(),
        mode: _modeCtrl.text.trim(),
        category: _categoryCtrl.text.trim(),
        voltageBand: _voltageBand,
        nominalVoltageV: double.parse(_voltageCtrl.text.trim()),
        nominalFrequencyHz: double.parse(_freqCtrl.text.trim()),
        tags: tags,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Edit Fixture Metadata', style: TextStyle(fontSize: 16)),
          const SizedBox(height: 2),
          Text(
            widget.record.id,
            style: TextStyle(
              fontFamily: 'Consolas',
              fontSize: 11,
              color: AppTheme.textSecondary,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryAccent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: AppTheme.primaryAccent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 15,
                        color: AppTheme.primaryAccent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Non-destructive edit: measured steady-state and inrush telemetry remain untouched.',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        controller: _manufacturerCtrl,
                        label: 'Manufacturer',
                        validator: _required,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _field(
                        controller: _modelCtrl,
                        label: 'Model',
                        validator: _required,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _field(
                        controller: _modeCtrl,
                        label: 'Mode / Operating Profile',
                        validator: _required,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _field(
                        controller: _categoryCtrl,
                        label: 'Category',
                        validator: _required,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: DropdownButtonFormField<VoltageBand>(
                        initialValue: _voltageBand,
                        decoration: const InputDecoration(
                          labelText: 'Voltage Band',
                          isDense: true,
                        ),
                        items: VoltageBand.values
                            .map(
                              (b) => DropdownMenuItem(
                                value: b,
                                child: Text(
                                  b.label,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _voltageBand = val);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _field(
                        controller: _voltageCtrl,
                        label: 'Nominal V',
                        validator: _positiveDouble,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _field(
                        controller: _freqCtrl,
                        label: 'Freq (Hz)',
                        validator: _positiveDouble,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _field(
                  controller: _tagsCtrl,
                  label: 'Tags (comma-separated)',
                  hint: 'e.g. FOH, Touring, Moving Head',
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('Save Metadata'),
        ),
      ],
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    String? hint,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: controller,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
      ),
      validator: validator,
    );
  }

  String? _required(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Required' : null;

  String? _positiveDouble(String? v) {
    final parsed = double.tryParse((v ?? '').trim());
    if (parsed == null || parsed <= 0) return 'Invalid';
    return null;
  }
}
