import 'dart:async';
import 'package:network_suite_shared/network_suite_shared.dart';

/// Repository wrapper around [SharedFixturePowerDatabase] (`fixture_power.db`).
class FixturePowerRepository {
  final SharedFixturePowerDatabase _database;

  FixturePowerRepository({SharedFixturePowerDatabase? database})
      : _database = database ?? SharedFixturePowerDatabase.instance;

  Stream<void> get onFixturesChanged => _database.onFixturesChanged;

  bool get isInitialized => _database.isInitialized;

  String? get databasePath => _database.databasePath;

  Future<void> init({String? dbPath}) async {
    await _database.init(dbPath: dbPath);
  }

  List<FixturePowerRecord> getFixtures({
    String? query,
    String? manufacturer,
    String? category,
    VoltageBand? voltageBand,
    FixtureCompletenessFilter completeness = FixtureCompletenessFilter.all,
    String sortBy = 'updated_at',
    bool ascending = false,
  }) {
    return _database.getFixtures(
      query: query,
      manufacturer: manufacturer,
      category: category,
      voltageBand: voltageBand,
      completeness: completeness,
      sortBy: sortBy,
      ascending: ascending,
    );
  }

  FixturePowerRecord? getFixtureById(String id) {
    return _database.getFixtureById(id);
  }

  List<String> getDistinctManufacturers() => _database.getDistinctManufacturers();

  List<String> getDistinctCategories() => _database.getDistinctCategories();

  Set<VoltageBand> getAvailableVoltageBands() =>
      _database.getAvailableVoltageBands();

  int getFixtureCount() => _database.getFixtureCount();

  void upsertFixture(
    FixturePowerRecord record, {
    bool preserveExistingTelemetry = true,
  }) {
    _database.upsertFixture(
      record,
      preserveExistingTelemetry: preserveExistingTelemetry,
    );
  }

  bool updateFixtureMetadata(
    String id, {
    String? manufacturer,
    String? model,
    String? mode,
    String? category,
    VoltageBand? voltageBand,
    double? nominalVoltageV,
    double? nominalFrequencyHz,
    List<String>? tags,
  }) {
    return _database.updateFixtureMetadata(
      id,
      manufacturer: manufacturer,
      model: model,
      mode: mode,
      category: category,
      voltageBand: voltageBand,
      nominalVoltageV: nominalVoltageV,
      nominalFrequencyHz: nominalFrequencyHz,
      tags: tags,
    );
  }

  bool clearStatesBlock(String id) => _database.clearStatesBlock(id);

  bool clearInrushBlock(String id) => _database.clearInrushBlock(id);

  bool deleteFixture(String id) => _database.deleteFixture(id);

  int deleteFixtures(List<String> ids) => _database.deleteFixtures(ids);

  FixtureImportAnalysis analyzeImport(List<FixturePowerRecord> incoming) {
    return _database.analyzeImport(incoming);
  }

  FixtureImportSummary importRecords(
    List<FixturePowerRecord> incoming, {
    Map<String, FixtureImportDecision> decisions = const {},
    FixtureConflictResolution defaultConflictResolution =
        FixtureConflictResolution.keepLocal,
  }) {
    return _database.importRecords(
      incoming,
      decisions: decisions,
      defaultConflictResolution: defaultConflictResolution,
    );
  }
}
