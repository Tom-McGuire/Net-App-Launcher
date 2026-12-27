import 'dart:io';

import 'package:network_suite_shared/network_suite_shared_core.dart';

import '../../data/services/fixture_power_export_service.dart';

/// `scout fixtures list | export | import` — Queries, exports, and imports the
/// shared `fixture_power.db` electrical fixture library from the CLI.
class FixturesCommand extends SuiteCliCommand {
  FixturesCommand({SharedFixturePowerDatabase? database}) {
    addSubcommand(_FixturesListSubcommand(database: database));
    addSubcommand(_FixturesExportSubcommand(database: database));
    addSubcommand(_FixturesImportSubcommand(database: database));
  }

  @override
  String get name => 'fixtures';

  @override
  String get description =>
      'Query, export, and import fixture power profiles in fixture_power.db.';
}

Future<({SharedFixturePowerDatabase db, bool shouldClose})> _openFixtureDb(
  SharedFixturePowerDatabase? injected,
) async {
  if (injected != null) {
    if (!injected.isInitialized) {
      await injected.init(dbPath: SuitePaths.fixturePowerDbPath());
    }
    return (db: injected, shouldClose: false);
  }
  final db = SharedFixturePowerDatabase(notifyThrottleDuration: Duration.zero);
  await db.init(dbPath: SuitePaths.fixturePowerDbPath());
  return (db: db, shouldClose: true);
}

class _FixturesListSubcommand extends SuiteCliCommand {
  final SharedFixturePowerDatabase? _injectedDb;

  _FixturesListSubcommand({SharedFixturePowerDatabase? database})
      : _injectedDb = database {
    argParser
      ..addOption(
        'search',
        valueHelp: 'query',
        help: 'Search manufacturer, model, mode, category, ID, or tags.',
      )
      ..addOption(
        'voltage-band',
        valueHelp: 'band',
        help: 'Filter by voltage band (e.g. 230-240V, 110-120V, 277V).',
      );
  }

  @override
  String get name => 'list';

  @override
  String get description => 'List fixture power profiles in fixture_power.db.';

  @override
  Future<int> run() async {
    final handle = await _openFixtureDb(_injectedDb);
    try {
      final search = argResults?.option('search')?.trim();
      final rawBand = argResults?.option('voltage-band')?.trim();
      final band =
          (rawBand != null && rawBand.isNotEmpty) ? VoltageBand.tryFromKey(rawBand) : null;

      final fixtures = handle.db.getFixtures(
        query: search,
        voltageBand: band,
        sortBy: 'manufacturer',
        ascending: true,
      );

      final items = fixtures
          .map(
            (f) => {
              'id': f.id,
              'manufacturer': f.manufacturer,
              'model': f.model,
              'mode': f.mode,
              'category': f.category,
              'voltageBand': f.voltageBand.key,
              'nominalVoltageV': f.nominalVoltageV,
              'hasStates': f.hasStates,
              'hasInrush': f.hasInrush,
              'fullLoadW': f.states?.fullLoad.activePowerW,
              'inrushPeakA': f.inrush?.iPeakA,
              'updatedAtUtc': f.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList();

      return emitSuccess(
        {'count': items.length, 'fixtures': items},
        tableRenderer: (_) {
          if (items.isEmpty) return 'No fixture power profiles found in fixture_power.db.';
          return SuiteCliOutput.renderTable(
            headers: const [
              'ID',
              'Fixture',
              'Band',
              'Full (W)',
              'Inrush (A)',
              'States/Inrush',
            ],
            rows: items
                .map(
                  (f) => [
                    '${f['id']}',
                    '${f['manufacturer']} ${f['model']}',
                    '${f['voltageBand']}',
                    f['fullLoadW'] != null
                        ? (f['fullLoadW'] as num).toStringAsFixed(0)
                        : '-',
                    f['inrushPeakA'] != null
                        ? (f['inrushPeakA'] as num).toStringAsFixed(1)
                        : '-',
                    '${f['hasStates'] == true ? 'S' : '-'}/${f['hasInrush'] == true ? 'I' : '-'}',
                  ],
                )
                .toList(),
          );
        },
      );
    } finally {
      if (handle.shouldClose) handle.db.close();
    }
  }
}

class _FixturesExportSubcommand extends SuiteCliCommand {
  final SharedFixturePowerDatabase? _injectedDb;

  _FixturesExportSubcommand({SharedFixturePowerDatabase? database})
      : _injectedDb = database {
    argParser
      ..addOption(
        'format',
        allowed: const ['json', 'csv'],
        defaultsTo: 'json',
        help: 'Export format (json = .fixturepack.json v1.2, csv = flat summary CSV).',
      )
      ..addOption(
        'out',
        valueHelp: 'file',
        help: 'Output file path (if omitted, returns content inside envelope data).',
      );
  }

  @override
  String get name => 'export';

  @override
  String get description =>
      'Export fixture_power.db to .fixturepack.json (v1.2) or summary CSV.';

  @override
  Future<int> run() async {
    final handle = await _openFixtureDb(_injectedDb);
    try {
      final exportFormat = argResults?.option('format') ?? 'json';
      final outPath = argResults?.option('out')?.trim();
      final fixtures = handle.db.getFixtures(
        sortBy: 'manufacturer',
        ascending: true,
      );
      final payload = exportFormat == 'csv'
          ? FixturePowerExportService.exportSummaryCsv(fixtures)
          : FixturePowerExportService.exportFixturePackJson(fixtures);

      if (outPath != null && outPath.isNotEmpty) {
        final file = File(outPath);
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(payload);
        return emitSuccess({
          'count': fixtures.length,
          'format': exportFormat,
          'outputFile': outPath,
        });
      }

      return emitSuccess({
        'count': fixtures.length,
        'format': exportFormat,
        'outputFile': null,
        'content': payload,
      });
    } finally {
      if (handle.shouldClose) handle.db.close();
    }
  }
}

class _FixturesImportSubcommand extends SuiteCliCommand {
  final SharedFixturePowerDatabase? _injectedDb;

  _FixturesImportSubcommand({SharedFixturePowerDatabase? database})
      : _injectedDb = database {
    argParser
      ..addOption(
        'file',
        valueHelp: 'path',
        mandatory: true,
        help: 'Path to a .fixture.json or .fixturepack.json file.',
      )
      ..addFlag(
        'overwrite',
        negatable: false,
        help: 'Overwrite conflicting same-band telemetry blocks instead of keeping local.',
      );
  }

  @override
  String get name => 'import';

  @override
  String get description =>
      'Import a .fixture.json or .fixturepack.json file into fixture_power.db.';

  @override
  Future<int> run() async {
    final filePath = argResults!.option('file')!.trim();
    final overwrite = argResults?.flag('overwrite') ?? false;
    final file = File(filePath);
    if (!file.existsSync()) {
      return emitFailure(
        exitCode: SuiteExitCode.runtimeError,
        code: 'FILE_NOT_FOUND',
        message: 'Fixture import file not found: $filePath',
      );
    }

    final records = FixturePowerExportService.decodeImportJson(
      file.readAsStringSync(),
    );

    final handle = await _openFixtureDb(_injectedDb);
    try {
      final summary = handle.db.importRecords(
        records,
        defaultConflictResolution: overwrite
            ? FixtureConflictResolution.overwriteWithIncoming
            : FixtureConflictResolution.keepLocal,
      );
      return emitSuccess({
        'file': filePath,
        'imported': summary.insertedCount,
        'updated': summary.mergedCount + summary.overwrittenCount,
        'variants': summary.variantCount,
        'skipped': summary.skippedCount,
      });
    } finally {
      if (handle.shouldClose) handle.db.close();
    }
  }
}
