import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:network_suite_shared/network_suite_shared.dart';
import '../../data/repositories/device_repository.dart';
import '../../data/services/device_export_service.dart';

class DeviceManagerViewModel extends ChangeNotifier {
  final DeviceRepository _repository;
  final Duration searchDebounce;
  StreamSubscription<void>? _changeSub;
  Timer? _searchDebounceTimer;
  Timer? _suppressionResetTimer;
  bool _disposed = false;
  bool _suppressStreamEvents = false;
  bool _externalReloadScheduled = false;

  DeviceManagerViewModel({
    DeviceRepository? repository,
    this.searchDebounce = const Duration(milliseconds: 250),
  }) : _repository = repository ?? DeviceRepository() {
    _init();
  }

  List<SharedDevice> _devices = [];
  List<UnifiedDeviceCategory> _categories = [];
  List<CustomDeviceCategory> _customCategories = [];
  int _totalCount = 0;
  bool _isLoading = false;
  String _searchQuery = '';
  String _selectedCategory = 'all';
  bool _hideDefaultNamed = true;
  String _sortBy = 'updated_at';
  bool _sortAscending = false;
  SharedDevice? _selectedDevice;
  String? _feedbackMessage;
  bool _isFeedbackError = false;
  final Set<String> _selectedMacs = {};
  bool _isDemoMode = false;
  List<SharedDevice> _demoDevices = [];

  List<SharedDevice> get devices => _devices;
  bool get isDemoMode => _isDemoMode;
  List<UnifiedDeviceCategory> get categories => _categories;
  List<CustomDeviceCategory> get customCategories => _customCategories;
  int get totalCount => _totalCount;
  bool get isLoading => _isLoading;
  String get searchQuery => _searchQuery;
  String get selectedCategory => _selectedCategory;
  bool get hideDefaultNamed => _hideDefaultNamed;
  String get sortBy => _sortBy;
  bool get sortAscending => _sortAscending;
  SharedDevice? get selectedDevice => _selectedDevice;
  String? get feedbackMessage => _feedbackMessage;
  bool get isFeedbackError => _isFeedbackError;
  Set<String> get selectedMacs => Set.unmodifiable(_selectedMacs);
  bool get hasSelection => _selectedMacs.isNotEmpty;
  bool isMacSelected(String mac) => _selectedMacs.contains(SharedDevice.normalizeMac(mac));

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _setFeedback(String message, {bool isError = false}) {
    _feedbackMessage = message;
    _isFeedbackError = isError;
  }

  /// Runs a repository write while suppressing the redundant self-triggered
  /// `onDatabaseChanged` stream microtasks so each write causes at most one reload.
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
        loadDevices();
      }
    });
  }

  Future<void> _init() async {
    _isLoading = true;
    _safeNotify();

    try {
      await _repository.init();
      if (_disposed) return;

      _changeSub = _repository.onDatabaseChanged.listen((_) {
        _onExternalDatabaseChanged();
      });
      loadDevices();
    } catch (e) {
      if (_disposed) return;
      _setFeedback('Failed to initialize device database: $e', isError: true);
    } finally {
      if (!_disposed) {
        _isLoading = false;
        _safeNotify();
      }
    }
  }

  void loadDevices() {
    if (_disposed) return;
    if (_isDemoMode) {
      _applyDemoFilter();
      _safeNotify();
      return;
    }
    try {
      _customCategories = _repository.getCustomCategories();
      _categories = _repository.getUnifiedCategories();
      _devices = _repository.getAllDevices(
        query: _searchQuery,
        deviceType: _selectedCategory,
        hideDefaultNamed: _hideDefaultNamed,
        sortBy: _sortBy,
        ascending: _sortAscending,
      );
      _totalCount = _repository.getDeviceCount();
    } catch (e) {
      _setFeedback('Database read failed: $e', isError: true);
    }
    _safeNotify();
  }

  /// Populates realistic in-memory demo devices without touching SharedDeviceDatabase.
  void startDemoMode() {
    if (_isDemoMode) return;
    _isDemoMode = true;
    _isLoading = false;
    _searchQuery = '';
    _selectedCategory = 'all';
    _selectedMacs.clear();
    _selectedDevice = null;

    final now = DateTime.now();
    _demoDevices = [
      SharedDevice(
        macAddress: 'AA:BB:CC:10:00:01',
        name: 'FOH-Core-Switch (M4250)',
        vendor: 'Netgear Inc.',
        deviceType: 'switch',
        notes: 'Primary AV Management & Dante Core Switch',
        sourceApp: 'Show-Scout',
        createdAt: now.subtract(const Duration(days: 5)),
        updatedAt: now.subtract(const Duration(minutes: 4)),
        isIgmpQuerier: true,
        igmpQuerierVersion: 'v2',
      ),
      SharedDevice(
        macAddress: 'AA:BB:CC:10:00:02',
        name: 'Stage-Left-GigaCore',
        vendor: 'Luminex Network Intelligence',
        deviceType: 'switch',
        notes: 'Stage Left Fiber Ring Trunk (Port 25/26)',
        sourceApp: 'Show-Scout',
        createdAt: now.subtract(const Duration(days: 5)),
        updatedAt: now.subtract(const Duration(minutes: 6)),
      ),
      SharedDevice(
        macAddress: 'AA:BB:CC:20:01:10',
        name: 'GrandMA3-FullSize-FOH',
        vendor: 'MA Lighting Technology',
        deviceType: 'workstation',
        notes: 'sACN Universe 1-32 Primary Lighting Console',
        sourceApp: 'ARP-Scout',
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now.subtract(const Duration(minutes: 12)),
      ),
      SharedDevice(
        macAddress: 'AA:BB:CC:30:02:05',
        name: 'Yamaha-Rio3224-D2',
        vendor: 'Yamaha Corporation',
        deviceType: 'iot',
        notes: 'Dante Primary/Secondary Stagebox (VLAN 20)',
        sourceApp: 'Socket-Scout',
        createdAt: now.subtract(const Duration(days: 2)),
        updatedAt: now.subtract(const Duration(minutes: 18)),
      ),
      SharedDevice(
        macAddress: 'AA:BB:CC:40:03:08',
        name: 'FOH-Gateway-Router',
        vendor: 'Cisco Systems',
        deviceType: 'router',
        notes: 'Production WAN & Management Gateway',
        sourceApp: 'Net-Route-Scout',
        createdAt: now.subtract(const Duration(days: 7)),
        updatedAt: now.subtract(const Duration(hours: 1)),
      ),
      SharedDevice(
        macAddress: 'AA:BB:CC:50:04:12',
        name: 'Media-Server-Disguise',
        vendor: 'Super Micro Computer',
        deviceType: 'server',
        notes: 'NDI & Disguise gx3 Playback Node',
        sourceApp: 'Packet-Scout',
        createdAt: now.subtract(const Duration(days: 1)),
        updatedAt: now.subtract(const Duration(minutes: 30)),
      ),
    ];

    if (_categories.isEmpty) {
      _categories = DeviceCategory.values
          .map((c) => UnifiedDeviceCategory.fromBuiltIn(c))
          .toList();
    }
    _applyDemoFilter();
    _safeNotify();
  }

  void _applyDemoFilter() {
    final q = _searchQuery.trim().toLowerCase();
    _devices = _demoDevices.where((d) {
      if (_selectedCategory != 'all' &&
          (d.deviceType ?? 'other') != _selectedCategory) {
        return false;
      }
      if (q.isNotEmpty) {
        final inName = d.name.toLowerCase().contains(q);
        final inMac = d.macAddress.toLowerCase().contains(q);
        final inVendor = (d.vendor ?? '').toLowerCase().contains(q);
        if (!inName && !inMac && !inVendor) return false;
      }
      return true;
    }).toList();
    _totalCount = _demoDevices.length;
  }

  /// Exits Demo Mode, clears all in-memory demo devices, and reloads real DB state.
  void endDemoMode() {
    if (!_isDemoMode) return;
    _isDemoMode = false;
    _demoDevices = [];
    _selectedMacs.clear();
    _selectedDevice = null;
    _searchQuery = '';
    _selectedCategory = 'all';
    loadDevices();
  }

  /// Resolves any device category key into a [UnifiedDeviceCategory] with icon and label.
  UnifiedDeviceCategory resolveCategory(String? key) {
    return UnifiedDeviceCategory.resolve(key, customCategories: _customCategories);
  }

  void setSearchQuery(String query, {bool immediate = false}) {
    _searchQuery = query;
    _searchDebounceTimer?.cancel();
    if (immediate || searchDebounce <= Duration.zero) {
      loadDevices();
      return;
    }
    _safeNotify();
    _searchDebounceTimer = Timer(searchDebounce, () {
      if (!_disposed) {
        loadDevices();
      }
    });
  }

  void setSelectedCategory(String category) {
    _selectedCategory = category;
    loadDevices();
  }

  void setHideDefaultNamed(bool hide) {
    if (_hideDefaultNamed != hide) {
      _hideDefaultNamed = hide;
      loadDevices();
    }
  }

  void toggleHideDefaultNamed() {
    setHideDefaultNamed(!_hideDefaultNamed);
  }

  void setSorting(String column) {
    if (_sortBy == column) {
      _sortAscending = !_sortAscending;
    } else {
      _sortBy = column;
      _sortAscending = true;
    }
    loadDevices();
  }

  void selectDevice(SharedDevice? device) {
    _selectedDevice = device;
    _safeNotify();
  }

  /// Updates only the friendly name of a device identified by its MAC address.
  /// Can be called at any point per requirements.
  void updateDeviceName(String mac, String newName) {
    if (newName.trim().isEmpty) return;

    try {
      _runInternalWrite(() => _repository.updateDeviceName(mac, newName));
      _setFeedback('Updated name for $mac');
      if (_selectedDevice?.macAddress == SharedDevice.normalizeMac(mac)) {
        _selectedDevice = _repository.getDeviceByMac(mac);
      }
      loadDevices();
    } catch (e) {
      _setFeedback('Failed to update name for $mac: $e', isError: true);
      _safeNotify();
    }
  }

  /// Updates full device details (name, category/deviceType, vendor, notes).
  void updateDeviceDetails({
    required String mac,
    String? name,
    String? category,
    String? vendor,
    String? notes,
  }) {
    try {
      _runInternalWrite(
        () => _repository.updateDeviceDetails(
          mac,
          name: name,
          deviceType: category,
          vendor: vendor,
          notes: notes,
        ),
      );
      _setFeedback('Updated details for $mac');
      if (_selectedDevice?.macAddress == SharedDevice.normalizeMac(mac)) {
        _selectedDevice = _repository.getDeviceByMac(mac);
      }
      loadDevices();
    } catch (e) {
      _setFeedback('Failed to update details for $mac: $e', isError: true);
      _safeNotify();
    }
  }

  /// Convenience method to quickly assign or change category for a device.
  void updateDeviceCategory(String mac, String newCategory) {
    updateDeviceDetails(mac: mac, category: newCategory);
  }

  /// Creates a new user-defined custom device category.
  void createCustomCategory({
    required String id,
    required String label,
    String iconName = 'devices_other',
    String? colorHex,
  }) {
    final now = DateTime.now();
    final cleanId = id.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');
    final cat = CustomDeviceCategory(
      id: cleanId,
      label: label.trim(),
      iconName: iconName,
      colorHex: colorHex,
      createdAt: now,
      updatedAt: now,
    );
    try {
      _runInternalWrite(() => _repository.upsertCustomCategory(cat));
      _setFeedback('Created category "${label.trim()}"');
      loadDevices();
    } catch (e) {
      _setFeedback('Failed to create category: $e', isError: true);
      _safeNotify();
    }
  }

  /// Deletes a custom category by id and moves its devices to 'other'.
  void deleteCustomCategory(String id) {
    try {
      _runInternalWrite(() => _repository.deleteCustomCategory(id));
      _setFeedback('Deleted category $id');
      if (_selectedCategory == id) {
        _selectedCategory = 'all';
      }
      loadDevices();
    } catch (e) {
      _setFeedback('Failed to delete category $id: $e', isError: true);
      _safeNotify();
    }
  }

  /// Adds or updates a device record.
  void addDevice({
    required String rawMac,
    required String name,
    String? category,
    String? vendor,
    String? notes,
  }) {
    if (!SharedDevice.isValidMac(rawMac)) {
      _setFeedback('Invalid MAC address format', isError: true);
      _safeNotify();
      return;
    }

    final normalizedMac = SharedDevice.normalizeMac(rawMac);
    final resolvedVendor = (vendor != null && vendor.trim().isNotEmpty)
        ? vendor.trim()
        : OuiLookup.lookupVendor(normalizedMac);

    final resolvedCategory = (category != null && category.trim().isNotEmpty)
        ? category.trim()
        : OuiLookup.inferCategory(resolvedVendor, name).key;

    final now = DateTime.now();
    final device = SharedDevice(
      macAddress: normalizedMac,
      name: name.trim().isNotEmpty ? name.trim() : 'Device $normalizedMac',
      vendor: resolvedVendor,
      deviceType: resolvedCategory,
      notes: notes?.trim(),
      sourceApp: 'launcher',
      createdAt: now,
      updatedAt: now,
    );

    try {
      _runInternalWrite(() => _repository.upsertDevice(device));
      _setFeedback('Device $normalizedMac added');
      loadDevices();
    } catch (e) {
      _setFeedback('Failed to add device $normalizedMac: $e', isError: true);
      _safeNotify();
    }
  }

  void toggleSelect(String mac) {
    final normalized = SharedDevice.normalizeMac(mac);
    if (_selectedMacs.contains(normalized)) {
      _selectedMacs.remove(normalized);
    } else {
      _selectedMacs.add(normalized);
    }
    _safeNotify();
  }

  void selectAll(List<SharedDevice> visibleDevices) {
    for (final d in visibleDevices) {
      _selectedMacs.add(SharedDevice.normalizeMac(d.macAddress));
    }
    _safeNotify();
  }

  void clearSelection() {
    _selectedMacs.clear();
    _safeNotify();
  }

  void deleteSelectedDevices() {
    if (_selectedMacs.isEmpty) return;
    final macsToDelete = List<String>.of(_selectedMacs);
    final count = macsToDelete.length;
    try {
      _runInternalWrite(() => _repository.deleteDevices(macsToDelete));
      if (_selectedDevice != null && _selectedMacs.contains(_selectedDevice!.macAddress)) {
        _selectedDevice = null;
      }
      _selectedMacs.clear();
      _setFeedback(count == 1 ? 'Deleted 1 device' : 'Deleted $count devices');
      loadDevices();
    } catch (e) {
      _setFeedback('Failed to delete selected devices: $e', isError: true);
      loadDevices();
    }
  }

  void deleteDevice(String mac) {
    final normalized = SharedDevice.normalizeMac(mac);
    try {
      _runInternalWrite(() => _repository.deleteDevice(mac));
      _selectedMacs.remove(normalized);
      if (_selectedDevice?.macAddress == normalized) {
        _selectedDevice = null;
      }
      _setFeedback('Deleted device $mac');
      loadDevices();
    } catch (e) {
      _setFeedback('Failed to delete device $mac: $e', isError: true);
      _safeNotify();
    }
  }

  void importFromCsv(String csvContent) {
    try {
      final list = DeviceExportService.importFromCsv(csvContent);
      if (list.isNotEmpty) {
        _runInternalWrite(() => _repository.importDevices(list));
        _setFeedback('Successfully imported ${list.length} devices from CSV');
        loadDevices();
      } else {
        _setFeedback('No valid device records found in CSV');
        _safeNotify();
      }
    } catch (e) {
      _setFeedback('Failed to parse CSV: $e', isError: true);
      _safeNotify();
    }
  }

  void importFromJson(String jsonContent) {
    try {
      final list = DeviceExportService.importFromJson(jsonContent);
      if (list.isNotEmpty) {
        _runInternalWrite(() => _repository.importDevices(list));
        _setFeedback('Successfully imported ${list.length} devices from JSON');
        loadDevices();
      } else {
        _setFeedback('No valid device records found in JSON');
        _safeNotify();
      }
    } catch (e) {
      _setFeedback('Failed to parse JSON: $e', isError: true);
      _safeNotify();
    }
  }

  void setFeedbackMessage(String message, {bool isError = false}) {
    _setFeedback(message, isError: isError);
    _safeNotify();
  }

  String exportCsv() => _repository.exportToCsv();
  String exportJson() => _repository.exportToJson();

  void clearFeedback() {
    _feedbackMessage = null;
    _isFeedbackError = false;
    _safeNotify();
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
