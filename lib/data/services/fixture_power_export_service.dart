import 'package:csv/csv.dart';
import 'package:network_suite_shared/network_suite_shared_core.dart';

import 'device_export_service.dart';

/// Serialization helpers for exporting fixture power profiles to
/// `.fixture.json`, `.fixturepack.json`, and flat summary CSV files.
class FixturePowerExportService {
  FixturePowerExportService._();

  /// Encodes a single fixture as a portable `schema_version: "1.2"`
  /// `.fixture.json` string.
  static String exportSingleFixtureJson(FixturePowerRecord record) {
    return FixturePowerInterchange.encodeSingleFixture(record);
  }

  /// Encodes a list of fixtures as a portable `schema_version: "1.2"`
  /// `.fixturepack.json` bundle.
  static String exportFixturePackJson(
    List<FixturePowerRecord> fixtures, {
    String? packName,
  }) {
    return FixturePowerInterchange.encodeFixturePack(
      fixtures,
      packName: packName,
    );
  }

  /// Decodes any `.fixture.json` or `.fixturepack.json` string into a list of
  /// [FixturePowerRecord] objects.
  static List<FixturePowerRecord> decodeImportJson(String jsonContent) {
    return FixturePowerInterchange.decodeAny(jsonContent);
  }

  /// Builds a filesystem-safe default filename for a single fixture export:
  /// `<Manufacturer>_<Model>_<Mode>.fixture.json`.
  static String buildSingleFixtureFilename(FixturePowerRecord record) {
    String clean(String input) {
      return input
          .trim()
          .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_')
          .replaceAll(RegExp(r'_+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
    }

    final parts = [
      clean(record.manufacturer),
      clean(record.model),
      clean(record.mode),
    ].where((p) => p.isNotEmpty).toList();

    final stem = parts.isEmpty ? clean(record.id) : parts.join('_');
    return '${stem.isEmpty ? 'fixture' : stem}.fixture.json';
  }

  /// Exports a flat production/electrical summary CSV matching
  /// `FIXTURE_POWER_LIBRARY_SPEC.md` §4.2.
  static String exportSummaryCsv(List<FixturePowerRecord> fixtures) {
    final rows = <List<dynamic>>[
      [
        'id',
        'manufacturer',
        'model',
        'mode',
        'category',
        'voltage_band',
        'nominal_voltage_v',
        'standby_w',
        'full_load_w',
        'full_load_va',
        'full_load_pf',
        'full_load_kn',
        'inrush_i_peak_a',
        'inrush_t50_ms',
        'inrush_i2t_100ms',
        'has_envelope_50ms',
        'updated_at',
      ],
      ...fixtures.map((f) {
        final standby = f.states?.standby;
        final full = f.states?.fullLoad;
        final inrush = f.inrush;
        return [
          DeviceExportService.sanitizeCsvCell(f.id),
          DeviceExportService.sanitizeCsvCell(f.manufacturer),
          DeviceExportService.sanitizeCsvCell(f.model),
          DeviceExportService.sanitizeCsvCell(f.mode),
          DeviceExportService.sanitizeCsvCell(f.category),
          DeviceExportService.sanitizeCsvCell(f.voltageBand.key),
          _fmtNum(f.nominalVoltageV, 1),
          standby != null ? _fmtNum(standby.activePowerW, 2) : '',
          full != null ? _fmtNum(full.activePowerW, 2) : '',
          full != null ? _fmtNum(full.apparentPowerVa, 2) : '',
          full != null ? _fmtNum(full.powerFactor, 3) : '',
          full?.neutralFactorKn != null ? _fmtNum(full!.neutralFactorKn!, 3) : '',
          inrush != null ? _fmtNum(inrush.iPeakA, 2) : '',
          inrush != null ? _fmtNum(inrush.pulseWidthT50Ms, 2) : '',
          inrush != null ? _fmtNum(inrush.i2t100msA2s, 3) : '',
          inrush != null ? (inrush.hasEnvelope50ms ? 'true' : 'false') : 'false',
          f.updatedAt.toUtc().toIso8601String(),
        ];
      }),
    ];

    return Csv().encode(rows);
  }

  static String _fmtNum(double value, int decimals) {
    return value.toStringAsFixed(decimals);
  }
}
