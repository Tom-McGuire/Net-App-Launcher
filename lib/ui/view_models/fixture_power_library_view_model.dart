import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:network_suite_shared/network_suite_shared.dart';

import '../../data/repositories/fixture_power_repository.dart';
import '../../data/services/fixture_power_export_service.dart';

/// ViewModel managing the Fixture Power Library (`fixture_power.db`) tab in
/// Scout Launcher.
class FixturePowerLibraryViewModel extends ChangeNotifier {
  final FixturePowerRepository _repository;
  final Duration searchDebounce;

  StreamSubscription<void>? _changeSub;
  Timer? _searchDebounceTimer;
  Timer? _suppressionResetTimer;
  bool _disposed = false;
  bool _suppressStreamEvents = false;
  bool _externalReloadScheduled = false;

  FixturePowerLibraryViewModel({
    FixturePowerRepository? repository,
    this.searchDebounce = const Duration(milliseconds: 250),
  }) : _repository = repository ?? FixturePowerRepository() {
    _init();
  }

  List<FixturePowerRecord> _fixtures = [];
  List<String> _categories = [];
  List<String> _manufacturers = [];
  List<VoltageBand> _availableVoltageBands = const [
    VoltageBand.v230To240,
    VoltageBand.v110To120,
  ];

  int _totalCount = 0;
  int _completeCount = 0;
  int _missingInrushCount = 0;
  int _missingStatesCount = 0;

  bool _isLoading = false;
  String? _initError;
  String _searchQuery = '';
  VoltageBand? _selectedVoltageBand;
  String? _selectedCategory;
  String? _selectedManufacturer;
  FixtureCompletenessFilter _completenessFilter = FixtureCompletenessFilter.all;
  String _sortBy = 'updated_at';
  bool _sortAscending = false;

  final Set<String> _selectedIds = {};
  String? _feedbackMessage;
  bool _isFeedbackError = false;

  bool _isDemoMode = false;
  List<FixturePowerRecord> _demoFixtures = [];

  List<FixturePowerRecord> get fixtures => _fixtures;
  List<String> get categories => _categories;
  List<String> get manufacturers => _manufacturers;
  List<VoltageBand> get availableVoltageBands => _availableVoltageBands;
  bool get has277VFixtures =>
      _availableVoltageBands.contains(VoltageBand.v277);

  int get totalCount => _totalCount;
  int get completeCount => _completeCount;
  int get missingInrushCount => _missingInrushCount;
  int get missingStatesCount => _missingStatesCount;

  bool get isLoading => _isLoading;
  String? get initError => _initError;
  String? get databasePath =>
      _isDemoMode ? 'Demo In-Memory (fixture_power.db)' : _repository.databasePath;
  String get searchQuery => _searchQuery;
  VoltageBand? get selectedVoltageBand => _selectedVoltageBand;
  String? get selectedCategory => _selectedCategory;
  String? get selectedManufacturer => _selectedManufacturer;
  FixtureCompletenessFilter get completenessFilter => _completenessFilter;
  String get sortBy => _sortBy;
  bool get sortAscending => _sortAscending;

  Set<String> get selectedIds => Set.unmodifiable(_selectedIds);
  bool get hasSelection => _selectedIds.isNotEmpty;
  bool isSelected(String id) => _selectedIds.contains(id);

  String? get feedbackMessage => _feedbackMessage;
  bool get isFeedbackError => _isFeedbackError;
  bool get isDemoMode => _isDemoMode;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _setFeedback(String message, {bool isError = false}) {
    _feedbackMessage = message;
    _isFeedbackError = isError;
  }

  void _runInternalWrite(void Function() writeOp) {
    _suppressStreamEvents = true;
    _suppressionResetTimer?.cancel();
    try {
      writeOp();
    } finally {
      _suppressionResetTimer = Timer(Duration.zero, () {
        _suppressStreamEvents = false;
      });
    }
  }

  void _onExternalDatabaseChanged() {
    if (_disposed || _suppressStreamEvents || _isDemoMode) return;
    if (_externalReloadScheduled) return;
    _externalReloadScheduled = true;
    scheduleMicrotask(() {
      _externalReloadScheduled = false;
      if (!_disposed) {
        loadFixtures();
      }
    });
  }

  Future<void> _init() async {
    _isLoading = true;
    _safeNotify();

    try {
      await _repository.init();
      if (_disposed) return;

      _initError = null;
      _changeSub = _repository.onFixturesChanged.listen((_) {
        _onExternalDatabaseChanged();
      });
      loadFixtures();
    } catch (e) {
      if (_disposed) return;
      _initError = 'Failed to open fixture_power.db: $e';
      _setFeedback(_initError!, isError: true);
    } finally {
      if (!_disposed) {
        _isLoading = false;
        _safeNotify();
      }
    }
  }

  void loadFixtures() {
    if (_disposed) return;
    if (_isDemoMode) {
      _applyDemoFilter();
      _safeNotify();
      return;
    }
    if (!_repository.isInitialized) {
      _safeNotify();
      return;
    }
    try {
      _categories = _repository.getDistinctCategories();
      _manufacturers = _repository.getDistinctManufacturers();

      final dbBands = _repository.getAvailableVoltageBands();
      final bands = <VoltageBand>[
        VoltageBand.v230To240,
        VoltageBand.v110To120,
        if (dbBands.contains(VoltageBand.v277)) VoltageBand.v277,
      ];
      _availableVoltageBands = bands;

      if (_selectedCategory != null && !_categories.contains(_selectedCategory)) {
        _selectedCategory = null;
      }
      if (_selectedManufacturer != null &&
          !_manufacturers.contains(_selectedManufacturer)) {
        _selectedManufacturer = null;
      }
      if (_selectedVoltageBand == VoltageBand.v277 &&
          !bands.contains(VoltageBand.v277)) {
        _selectedVoltageBand = null;
      }

      _fixtures = _repository.getFixtures(
        query: _searchQuery,
        manufacturer: _selectedManufacturer,
        category: _selectedCategory,
        voltageBand: _selectedVoltageBand,
        completeness: _completenessFilter,
        sortBy: _sortBy,
        ascending: _sortAscending,
      );

      // Compute summary strip counts across the full library.
      final all = _repository.getFixtures();
      _computeSummaryCounts(all);

      // Drop stale selection IDs no longer in the library.
      final existingIds = all.map((f) => f.id).toSet();
      _selectedIds.removeWhere((id) => !existingIds.contains(id));
    } catch (e) {
      _setFeedback('Fixture library read failed: $e', isError: true);
    }
    _safeNotify();
  }

  void _computeSummaryCounts(List<FixturePowerRecord> all) {
    _totalCount = all.length;
    var complete = 0;
    var missingInrush = 0;
    var missingStates = 0;
    for (final f in all) {
      if (f.isComplete) {
        complete++;
      } else if (f.hasStates && !f.hasInrush) {
        missingInrush++;
      } else if (!f.hasStates && f.hasInrush) {
        missingStates++;
      }
    }
    _completeCount = complete;
    _missingInrushCount = missingInrush;
    _missingStatesCount = missingStates;
  }

  // ---------------------------------------------------------------------------
  // Filters & Sorting
  // ---------------------------------------------------------------------------

  void setSearchQuery(String query, {bool immediate = false}) {
    _searchQuery = query;
    _searchDebounceTimer?.cancel();
    if (immediate || searchDebounce <= Duration.zero) {
      loadFixtures();
      return;
    }
    _safeNotify();
    _searchDebounceTimer = Timer(searchDebounce, () {
      if (!_disposed) {
        loadFixtures();
      }
    });
  }

  void setVoltageBand(VoltageBand? band) {
    if (_selectedVoltageBand == band) return;
    _selectedVoltageBand = band;
    loadFixtures();
  }

  void setCategory(String? category) {
    if (_selectedCategory == category) return;
    _selectedCategory = category;
    loadFixtures();
  }

  void setManufacturer(String? manufacturer) {
    if (_selectedManufacturer == manufacturer) return;
    _selectedManufacturer = manufacturer;
    loadFixtures();
  }

  void setCompletenessFilter(FixtureCompletenessFilter filter) {
    if (_completenessFilter == filter) return;
    _completenessFilter = filter;
    loadFixtures();
  }

  void setSortBy(String column, {bool? ascending}) {
    if (ascending != null) {
      _sortBy = column;
      _sortAscending = ascending;
    } else if (_sortBy == column) {
      _sortAscending = !_sortAscending;
    } else {
      _sortBy = column;
      _sortAscending = column != 'updated_at';
    }
    loadFixtures();
  }

  void toggleSortDirection() {
    _sortAscending = !_sortAscending;
    loadFixtures();
  }

  void resetFilters() {
    _searchQuery = '';
    _selectedVoltageBand = null;
    _selectedCategory = null;
    _selectedManufacturer = null;
    _completenessFilter = FixtureCompletenessFilter.all;
    loadFixtures();
  }

  // ---------------------------------------------------------------------------
  // Selection
  // ---------------------------------------------------------------------------

  void toggleSelect(String id) {
    if (_selectedIds.contains(id)) {
      _selectedIds.remove(id);
    } else {
      _selectedIds.add(id);
    }
    _safeNotify();
  }

  void selectAll(List<FixturePowerRecord> visible) {
    for (final f in visible) {
      _selectedIds.add(f.id);
    }
    _safeNotify();
  }

  void clearSelection() {
    _selectedIds.clear();
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Metadata Editing & Maintenance
  // ---------------------------------------------------------------------------

  bool updateMetadata({
    required String id,
    required String manufacturer,
    required String model,
    required String mode,
    required String category,
    required VoltageBand voltageBand,
    required double nominalVoltageV,
    required double nominalFrequencyHz,
    required List<String> tags,
  }) {
    if (_isDemoMode) {
      final idx = _demoFixtures.indexWhere((f) => f.id == id);
      if (idx == -1) return false;
      final existing = _demoFixtures[idx];
      _demoFixtures[idx] = existing.copyWith(
        manufacturer: manufacturer.trim(),
        model: model.trim(),
        mode: mode.trim(),
        category: category.trim(),
        voltageBand: voltageBand,
        nominalVoltageV: nominalVoltageV,
        nominalFrequencyHz: nominalFrequencyHz,
        tags: List<String>.unmodifiable(tags),
        updatedAt: DateTime.now().toUtc(),
      );
      _setFeedback('Updated metadata for ${manufacturer.trim()} ${model.trim()}');
      loadFixtures();
      return true;
    }

    try {
      var updated = false;
      _runInternalWrite(() {
        updated = _repository.updateFixtureMetadata(
          id,
          manufacturer: manufacturer.trim(),
          model: model.trim(),
          mode: mode.trim(),
          category: category.trim(),
          voltageBand: voltageBand,
          nominalVoltageV: nominalVoltageV,
          nominalFrequencyHz: nominalFrequencyHz,
          tags: tags,
        );
      });
      if (updated) {
        _setFeedback(
          'Updated metadata for ${manufacturer.trim()} ${model.trim()}',
        );
      } else {
        _setFeedback('Fixture $id not found', isError: true);
      }
      loadFixtures();
      return updated;
    } catch (e) {
      _setFeedback('Failed to update metadata: $e', isError: true);
      _safeNotify();
      return false;
    }
  }

  bool clearStatesBlock(String id) {
    if (_isDemoMode) {
      final idx = _demoFixtures.indexWhere((f) => f.id == id);
      if (idx == -1) return false;
      _demoFixtures[idx] = _demoFixtures[idx].copyWith(
        clearStates: true,
        updatedAt: DateTime.now().toUtc(),
      );
      _setFeedback('Cleared steady-state telemetry block');
      loadFixtures();
      return true;
    }

    try {
      var ok = false;
      _runInternalWrite(() {
        ok = _repository.clearStatesBlock(id);
      });
      _setFeedback(
        ok ? 'Cleared steady-state telemetry block' : 'No states block to clear',
      );
      loadFixtures();
      return ok;
    } catch (e) {
      _setFeedback('Failed to clear states block: $e', isError: true);
      _safeNotify();
      return false;
    }
  }

  bool clearInrushBlock(String id) {
    if (_isDemoMode) {
      final idx = _demoFixtures.indexWhere((f) => f.id == id);
      if (idx == -1) return false;
      _demoFixtures[idx] = _demoFixtures[idx].copyWith(
        clearInrush: true,
        updatedAt: DateTime.now().toUtc(),
      );
      _setFeedback('Cleared inrush telemetry block');
      loadFixtures();
      return true;
    }

    try {
      var ok = false;
      _runInternalWrite(() {
        ok = _repository.clearInrushBlock(id);
      });
      _setFeedback(
        ok ? 'Cleared inrush telemetry block' : 'No inrush block to clear',
      );
      loadFixtures();
      return ok;
    } catch (e) {
      _setFeedback('Failed to clear inrush block: $e', isError: true);
      _safeNotify();
      return false;
    }
  }

  FixturePowerRecord? getFixtureById(String id) {
    if (_isDemoMode) {
      for (final f in _demoFixtures) {
        if (f.id == id) return f;
      }
      return null;
    }
    return _repository.getFixtureById(id);
  }

  void deleteFixture(String id) {
    if (_isDemoMode) {
      _demoFixtures.removeWhere((f) => f.id == id);
      _selectedIds.remove(id);
      _setFeedback('Deleted fixture $id');
      loadFixtures();
      return;
    }

    try {
      _runInternalWrite(() => _repository.deleteFixture(id));
      _selectedIds.remove(id);
      _setFeedback('Deleted fixture $id');
      loadFixtures();
    } catch (e) {
      _setFeedback('Failed to delete fixture: $e', isError: true);
      _safeNotify();
    }
  }

  void deleteSelectedFixtures() {
    if (_selectedIds.isEmpty) return;
    final ids = List<String>.of(_selectedIds);
    final count = ids.length;

    if (_isDemoMode) {
      _demoFixtures.removeWhere((f) => _selectedIds.contains(f.id));
      _selectedIds.clear();
      _setFeedback(count == 1 ? 'Deleted 1 fixture' : 'Deleted $count fixtures');
      loadFixtures();
      return;
    }

    try {
      _runInternalWrite(() => _repository.deleteFixtures(ids));
      _selectedIds.clear();
      _setFeedback(count == 1 ? 'Deleted 1 fixture' : 'Deleted $count fixtures');
      loadFixtures();
    } catch (e) {
      _setFeedback('Failed to delete selected fixtures: $e', isError: true);
      loadFixtures();
    }
  }

  // ---------------------------------------------------------------------------
  // Import & Export
  // ---------------------------------------------------------------------------

  FixtureImportAnalysis analyzeImport(List<FixturePowerRecord> incoming) {
    return _repository.analyzeImport(incoming);
  }

  FixtureImportSummary commitImport(
    List<FixturePowerRecord> incoming, {
    Map<String, FixtureImportDecision> decisions = const {},
    FixtureConflictResolution defaultConflictResolution =
        FixtureConflictResolution.keepLocal,
  }) {
    late FixtureImportSummary summary;
    _runInternalWrite(() {
      summary = _repository.importRecords(
        incoming,
        decisions: decisions,
        defaultConflictResolution: defaultConflictResolution,
      );
    });

    final parts = <String>[
      if (summary.insertedCount > 0) '${summary.insertedCount} added',
      if (summary.mergedCount > 0) '${summary.mergedCount} merged',
      if (summary.overwrittenCount > 0) '${summary.overwrittenCount} overwritten',
      if (summary.variantCount > 0) '${summary.variantCount} variants',
      if (summary.skippedCount > 0) '${summary.skippedCount} skipped',
    ];
    _setFeedback(
      parts.isEmpty
          ? 'No fixtures imported'
          : 'Import complete: ${parts.join(', ')}',
    );
    loadFixtures();
    return summary;
  }

  List<FixturePowerRecord> getExportTargets({bool selectedOnly = false}) {
    if (selectedOnly && _selectedIds.isNotEmpty) {
      return _fixtures.where((f) => _selectedIds.contains(f.id)).toList();
    }
    return List<FixturePowerRecord>.of(_fixtures);
  }

  String exportFixturePackJson({String? packName, bool selectedOnly = false}) {
    final targets = getExportTargets(selectedOnly: selectedOnly);
    return FixturePowerExportService.exportFixturePackJson(
      targets,
      packName: packName,
    );
  }

  String exportSummaryCsv({bool selectedOnly = false}) {
    final targets = getExportTargets(selectedOnly: selectedOnly);
    return FixturePowerExportService.exportSummaryCsv(targets);
  }

  void setFeedbackMessage(String message, {bool isError = false}) {
    _setFeedback(message, isError: isError);
    _safeNotify();
  }

  void clearFeedback() {
    _feedbackMessage = null;
    _isFeedbackError = false;
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Demo Mode (Isolated In-Memory)
  // ---------------------------------------------------------------------------

  void startDemoMode() {
    if (_isDemoMode) return;
    _isDemoMode = true;
    _isLoading = false;
    _searchQuery = '';
    _selectedVoltageBand = null;
    _selectedCategory = null;
    _selectedManufacturer = null;
    _completenessFilter = FixtureCompletenessFilter.all;
    _selectedIds.clear();

    final now = DateTime.now().toUtc();
    _demoFixtures = [
      FixturePowerRecord(
        id: 'robe-esprite-profile-mode1-230v',
        manufacturer: 'Robe',
        model: 'Esprite Profile',
        mode: 'Mode 1 (49ch)',
        category: 'LED Profile',
        voltageBand: VoltageBand.v230To240,
        nominalVoltageV: 230.0,
        nominalFrequencyHz: 50.0,
        tags: const ['FOH', 'Touring', 'Moving Head'],
        createdAt: now.subtract(const Duration(days: 6)),
        updatedAt: now.subtract(const Duration(minutes: 14)),
        states: FixtureStateTelemetry(
          supplyContext: FixtureStateSupplyContext(
            recordedAt: now.subtract(const Duration(days: 2)),
            location: 'Bench Lab A',
            logger: 'Power Scout Bench #1',
            measuredVoltageV: 234.2,
            backgroundThdVPercent: 2.1,
            fixtureQuantityAveraged: 2,
          ),
          standby: const FixtureLoadState(
            activePowerW: 48.0,
            apparentPowerVa: 62.0,
            reactivePowerVar: 39.2,
            currentRmsA: 0.26,
            powerFactor: 0.77,
            displacementPf: 0.84,
            crestFactor: 1.92,
            thdIPercent: 28.4,
            neutralFactorKn: 0.34,
          ),
          midLoad: const FixtureLoadState(
            activePowerW: 412.0,
            apparentPowerVa: 430.0,
            reactivePowerVar: 123.0,
            currentRmsA: 1.84,
            powerFactor: 0.958,
            displacementPf: 0.972,
            crestFactor: 1.54,
            thdIPercent: 11.8,
            neutralFactorKn: 0.19,
          ),
          fullLoad: const FixtureLoadState(
            activePowerW: 842.0,
            apparentPowerVa: 865.0,
            reactivePowerVar: 198.0,
            currentRmsA: 3.70,
            powerFactor: 0.973,
            displacementPf: 0.985,
            crestFactor: 1.48,
            thdIPercent: 8.6,
            neutralFactorKn: 0.15,
            harmonicsIPercent: {'H3': 6.4, 'H5': 3.8, 'H7': 2.1, 'H9': 1.4},
          ),
          updatedAt: now.subtract(const Duration(days: 2)),
        ),
        inrush: FixtureInrushTelemetry(
          supplyContext: FixtureInrushSupplyContext(
            recordedAt: now.subtract(const Duration(minutes: 14)),
            location: 'Bench Lab A',
            logger: 'Power Scout Inrush Probe',
            measuredVoltageV: 233.8,
            sourceImpedanceZsOhm: 0.24,
            coldStartVerified: true,
            fixtureQuantityAveraged: 1,
          ),
          iPeakA: 46.5,
          iRmsHalfCycleA: 24.8,
          pulseWidthT50Ms: 2.4,
          i2t100msA2s: 6.84,
          envelope50msA: const [
            46.5, 31.2, 18.4, 11.5, 7.8, 5.9, 4.9, 4.3, 4.0, 3.8,
          ],
          updatedAt: now.subtract(const Duration(minutes: 14)),
        ),
      ),
      FixturePowerRecord(
        id: 'martin-mac-aura-pxl-extended-230v',
        manufacturer: 'Martin',
        model: 'MAC Aura PXL',
        mode: 'Extended',
        category: 'Moving Wash',
        voltageBand: VoltageBand.v230To240,
        nominalVoltageV: 230.0,
        nominalFrequencyHz: 50.0,
        tags: const ['Stage', 'Wash'],
        createdAt: now.subtract(const Duration(days: 4)),
        updatedAt: now.subtract(const Duration(hours: 3)),
        states: FixtureStateTelemetry(
          supplyContext: FixtureStateSupplyContext(
            recordedAt: now.subtract(const Duration(hours: 3)),
            location: 'Warehouse Prep',
            logger: 'Power Scout',
            measuredVoltageV: 232.6,
            backgroundThdVPercent: 1.8,
          ),
          standby: const FixtureLoadState(
            activePowerW: 32.0,
            apparentPowerVa: 44.0,
            reactivePowerVar: 30.2,
            currentRmsA: 0.19,
            powerFactor: 0.727,
            displacementPf: 0.81,
            crestFactor: 2.05,
            thdIPercent: 32.0,
            neutralFactorKn: 0.38,
          ),
          fullLoad: const FixtureLoadState(
            activePowerW: 518.0,
            apparentPowerVa: 540.0,
            reactivePowerVar: 152.0,
            currentRmsA: 2.32,
            powerFactor: 0.959,
            displacementPf: 0.974,
            crestFactor: 1.55,
            thdIPercent: 12.1,
            neutralFactorKn: 0.21,
          ),
          updatedAt: now.subtract(const Duration(hours: 3)),
        ),
      ),
      FixturePowerRecord(
        id: 'etc-source-four-led-s3-lustr-x8-120v',
        manufacturer: 'ETC',
        model: 'Source Four LED S3',
        mode: 'Lustr X8 Direct',
        category: 'LED Profile',
        voltageBand: VoltageBand.v110To120,
        nominalVoltageV: 120.0,
        nominalFrequencyHz: 60.0,
        tags: const ['US Rig', 'FOH'],
        createdAt: now.subtract(const Duration(days: 8)),
        updatedAt: now.subtract(const Duration(hours: 6)),
        states: FixtureStateTelemetry(
          supplyContext: FixtureStateSupplyContext(
            recordedAt: now.subtract(const Duration(hours: 6)),
            location: 'Nashville Shop',
            logger: 'Power Scout',
            measuredVoltageV: 120.4,
            backgroundThdVPercent: 2.4,
          ),
          standby: const FixtureLoadState(
            activePowerW: 11.5,
            apparentPowerVa: 16.0,
            reactivePowerVar: 11.1,
            currentRmsA: 0.13,
            powerFactor: 0.719,
            displacementPf: 0.80,
            crestFactor: 1.88,
            thdIPercent: 24.5,
            neutralFactorKn: 0.29,
          ),
          fullLoad: const FixtureLoadState(
            activePowerW: 256.0,
            apparentPowerVa: 263.0,
            reactivePowerVar: 60.2,
            currentRmsA: 2.18,
            powerFactor: 0.973,
            displacementPf: 0.986,
            crestFactor: 1.46,
            thdIPercent: 7.4,
            neutralFactorKn: 0.13,
          ),
          updatedAt: now.subtract(const Duration(hours: 6)),
        ),
        inrush: FixtureInrushTelemetry(
          supplyContext: FixtureInrushSupplyContext(
            recordedAt: now.subtract(const Duration(hours: 6)),
            location: 'Nashville Shop',
            logger: 'Power Scout',
            measuredVoltageV: 120.4,
            sourceImpedanceZsOhm: 0.18,
            coldStartVerified: true,
          ),
          iPeakA: 24.2,
          iRmsHalfCycleA: 13.6,
          pulseWidthT50Ms: 1.9,
          i2t100msA2s: 2.12,
          updatedAt: now.subtract(const Duration(hours: 6)),
        ),
      ),
      FixturePowerRecord(
        id: 'l-acoustics-la12x-full-230v',
        manufacturer: 'L-Acoustics',
        model: 'LA12X',
        mode: '4x3300W Pink Noise',
        category: 'Audio Amp',
        voltageBand: VoltageBand.v230To240,
        nominalVoltageV: 230.0,
        nominalFrequencyHz: 50.0,
        tags: const ['PA Rack', 'Audio'],
        createdAt: now.subtract(const Duration(days: 5)),
        updatedAt: now.subtract(const Duration(minutes: 42)),
        states: FixtureStateTelemetry(
          supplyContext: FixtureStateSupplyContext(
            recordedAt: now.subtract(const Duration(minutes: 42)),
            location: 'Audio Bay 2',
            logger: 'Power Scout',
            measuredVoltageV: 235.1,
            backgroundThdVPercent: 1.6,
          ),
          standby: const FixtureLoadState(
            activePowerW: 115.0,
            apparentPowerVa: 145.0,
            reactivePowerVar: 88.0,
            currentRmsA: 0.62,
            powerFactor: 0.793,
            displacementPf: 0.86,
            crestFactor: 1.85,
            thdIPercent: 22.0,
            neutralFactorKn: 0.28,
          ),
          fullLoad: const FixtureLoadState(
            activePowerW: 2940.0,
            apparentPowerVa: 3060.0,
            reactivePowerVar: 848.0,
            currentRmsA: 13.02,
            powerFactor: 0.961,
            displacementPf: 0.978,
            crestFactor: 1.51,
            thdIPercent: 9.8,
            neutralFactorKn: 0.17,
          ),
          updatedAt: now.subtract(const Duration(minutes: 42)),
        ),
        inrush: FixtureInrushTelemetry(
          supplyContext: FixtureInrushSupplyContext(
            recordedAt: now.subtract(const Duration(minutes: 42)),
            location: 'Audio Bay 2',
            logger: 'Power Scout',
            measuredVoltageV: 235.1,
            sourceImpedanceZsOhm: 0.19,
            coldStartVerified: true,
          ),
          iPeakA: 19.8,
          iRmsHalfCycleA: 11.2,
          pulseWidthT50Ms: 4.1,
          i2t100msA2s: 3.45,
          envelope50msA: const [
            19.8, 16.4, 14.1, 12.6, 11.4, 10.5, 9.9, 9.6, 9.4, 9.2,
          ],
          updatedAt: now.subtract(const Duration(minutes: 42)),
        ),
      ),
      FixturePowerRecord(
        id: 'astera-titan-tube-fp1-charger-230v',
        manufacturer: 'Astera',
        model: 'Titan Tube FP1 (8x Case)',
        mode: 'Charging Case',
        category: 'Battery / Charger',
        voltageBand: VoltageBand.v230To240,
        nominalVoltageV: 230.0,
        nominalFrequencyHz: 50.0,
        tags: const ['Wireless', 'Prep'],
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(hours: 1)),
        inrush: FixtureInrushTelemetry(
          supplyContext: FixtureInrushSupplyContext(
            recordedAt: now.subtract(const Duration(hours: 1)),
            location: 'Bench Lab A',
            logger: 'Power Scout',
            measuredVoltageV: 234.0,
            sourceImpedanceZsOhm: 0.25,
            coldStartVerified: true,
          ),
          iPeakA: 34.0,
          iRmsHalfCycleA: 16.5,
          pulseWidthT50Ms: 1.6,
          i2t100msA2s: 2.85,
          updatedAt: now.subtract(const Duration(hours: 1)),
        ),
      ),
    ];

    _applyDemoFilter();
    _safeNotify();
  }

  void _applyDemoFilter() {
    _categories = _demoFixtures.map((f) => f.category).toSet().toList()..sort();
    _manufacturers =
        _demoFixtures.map((f) => f.manufacturer).toSet().toList()..sort();
    _availableVoltageBands = const [
      VoltageBand.v230To240,
      VoltageBand.v110To120,
    ];
    _computeSummaryCounts(_demoFixtures);

    final q = _searchQuery.trim().toLowerCase();
    final filtered = _demoFixtures.where((f) {
      if (_selectedVoltageBand != null &&
          f.voltageBand != _selectedVoltageBand) {
        return false;
      }
      if (_selectedCategory != null && f.category != _selectedCategory) {
        return false;
      }
      if (_selectedManufacturer != null &&
          f.manufacturer != _selectedManufacturer) {
        return false;
      }
      switch (_completenessFilter) {
        case FixtureCompletenessFilter.all:
          break;
        case FixtureCompletenessFilter.complete:
          if (!f.isComplete) return false;
          break;
        case FixtureCompletenessFilter.statesOnly:
          if (!(f.hasStates && !f.hasInrush)) return false;
          break;
        case FixtureCompletenessFilter.inrushOnly:
          if (!(!f.hasStates && f.hasInrush)) return false;
          break;
      }
      if (q.isNotEmpty) {
        final hay =
            '${f.id} ${f.manufacturer} ${f.model} ${f.mode} ${f.category} ${f.tags.join(' ')}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      int cmp;
      switch (_sortBy) {
        case 'manufacturer':
          cmp = a.manufacturer.compareTo(b.manufacturer);
          break;
        case 'model':
          cmp = a.model.compareTo(b.model);
          break;
        case 'category':
          cmp = a.category.compareTo(b.category);
          break;
        case 'full_load_w':
          cmp = (a.states?.fullLoad.activePowerW ?? -1)
              .compareTo(b.states?.fullLoad.activePowerW ?? -1);
          break;
        case 'inrush_peak':
          cmp = (a.inrush?.iPeakA ?? -1).compareTo(b.inrush?.iPeakA ?? -1);
          break;
        case 'updated_at':
        default:
          cmp = a.updatedAt.compareTo(b.updatedAt);
          break;
      }
      return _sortAscending ? cmp : -cmp;
    });

    _fixtures = filtered;
  }

  void endDemoMode() {
    if (!_isDemoMode) return;
    _isDemoMode = false;
    _demoFixtures = [];
    _selectedIds.clear();
    _searchQuery = '';
    _selectedVoltageBand = null;
    _selectedCategory = null;
    _selectedManufacturer = null;
    _completenessFilter = FixtureCompletenessFilter.all;
    loadFixtures();
  }

  @override
  void dispose() {
    _disposed = true;
    _searchDebounceTimer?.cancel();
    _suppressionResetTimer?.cancel();
    _changeSub?.cancel();
    super.dispose();
  }
}
