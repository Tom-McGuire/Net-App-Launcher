import 'dart:io';

import 'package:network_suite_shared/network_suite_shared_core.dart';

import '../../data/services/device_export_service.dart';

/// `scout devices list | export | import` — Queries, exports, and imports the
/// suite-wide `shared_devices.db` inventory directly from the CLI.
class DevicesCommand extends SuiteCliCommand {
  DevicesCommand({SharedDeviceDatabase? database}) {
    addSubcommand(_DevicesListSubcommand(database: database));
    addSubcommand(_DevicesExportSubcommand(database: database));
    addSubcommand(_DevicesImportSubcommand(database: database));
  }

  @override
  String get name => 'devices';

  @override
  String get description =>
      'Query, export, and import devices in the shared_devices.db SQLite inventory.';
}

Future<({SharedDeviceDatabase db, bool shouldClose})> _openDeviceDb(
  SharedDeviceDatabase? injected,
) async {
  if (injected != null) {
    if (!injected.isInitialized) {
      await injected.init(dbPath: SuitePaths.sharedDevicesDbPath());
    }
    return (db: injected, shouldClose: false);
  }
  final db = SharedDeviceDatabase(notifyThrottleDuration: Duration.zero);
  await db.init(dbPath: SuitePaths.sharedDevicesDbPath());
  return (db: db, shouldClose: true);
}

class _DevicesListSubcommand extends SuiteCliCommand {
  final SharedDeviceDatabase? _injectedDb;

  _DevicesListSubcommand({SharedDeviceDatabase? database})
      : _injectedDb = database {
    argParser
      ..addOption(
        'category',
        valueHelp: 'category',
        help: 'Filter by device category key (e.g. switch, router, server).',
      )
      ..addOption(
        'search',
        valueHelp: 'query',
        help: 'Search MAC address, name, vendor, or notes.',
      )
      ..addFlag(
        'hide-unnamed',
        negatable: false,
        help: 'Hide auto-discovered devices with default MAC placeholder names.',
      );
  }

  @override
  String get name => 'list';

  @override
  String get description => 'List devices stored in shared_devices.db.';

  @override
  Future<int> run() async {
    final handle = await _openDeviceDb(_injectedDb);
    try {
      final category = argResults?.option('category')?.trim();
      final search = argResults?.option('search')?.trim();
      final hideUnnamed = argResults?.flag('hide-unnamed') ?? false;

      final devices = handle.db.getAllDevices(
        query: search,
        deviceType: (category != null && category.isNotEmpty) ? category : null,
        hideDefaultNamed: hideUnnamed,
        sortBy: 'name',
        ascending: true,
      );

      final items = devices
          .map(
            (d) => {
              'mac': d.macAddress,
              'customName': d.name,
              'vendor': d.vendor,
              'category': d.deviceType ?? 'other',
              'notes': d.notes,
              'sourceApp': d.sourceApp,
              'updatedAtUtc': d.updatedAt.toUtc().toIso8601String(),
            },
          )
          .toList();

      return emitSuccess(
        {'count': items.length, 'devices': items},
        tableRenderer: (_) {
          if (items.isEmpty) return 'No devices found in shared_devices.db.';
          return SuiteCliOutput.renderTable(
            headers: const ['MAC', 'Name', 'Category', 'Vendor', 'Source'],
            rows: items
                .map(
                  (d) => [
                    '${d['mac']}',
                    '${d['customName']}',
                    '${d['category']}',
                    (d['vendor'] ?? '-').toString(),
                    '${d['sourceApp']}',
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

class _DevicesExportSubcommand extends SuiteCliCommand {
  final SharedDeviceDatabase? _injectedDb;

  _DevicesExportSubcommand({SharedDeviceDatabase? database})
      : _injectedDb = database {
    argParser
      ..addOption(
        'format',
        allowed: const ['json', 'csv'],
        defaultsTo: 'json',
        help: 'Export payload format (json or csv).',
      )
      ..addOption(
        'out',
        valueHelp: 'file',
        help: 'Output file path (if omitted, prints payload in envelope data).',
      );
  }

  @override
  String get name => 'export';

  @override
  String get description => 'Export shared_devices.db to JSON or CSV.';

  @override
  Future<int> run() async {
    final handle = await _openDeviceDb(_injectedDb);
    try {
      final exportFormat = argResults?.option('format') ?? 'json';
      final outPath = argResults?.option('out')?.trim();
      final devices = handle.db.getAllDevices(sortBy: 'name', ascending: true);
      final payload = exportFormat == 'csv'
          ? DeviceExportService.exportToCsv(devices)
          : DeviceExportService.exportToJson(devices);

      if (outPath != null && outPath.isNotEmpty) {
        final file = File(outPath);
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(payload);
        return emitSuccess({
          'count': devices.length,
          'format': exportFormat,
          'outputFile': outPath,
        });
      }

      return emitSuccess({
        'count': devices.length,
        'format': exportFormat,
        'outputFile': null,
        'content': payload,
      });
    } finally {
      if (handle.shouldClose) handle.db.close();
    }
  }
}

class _DevicesImportSubcommand extends SuiteCliCommand {
  final SharedDeviceDatabase? _injectedDb;

  _DevicesImportSubcommand({SharedDeviceDatabase? database})
      : _injectedDb = database {
    argParser
      ..addOption(
        'file',
        valueHelp: 'path',
        mandatory: true,
        help: 'Path to a JSON or CSV device file to import.',
      )
      ..addFlag(
        'merge',
        defaultsTo: true,
        help: 'Merge with existing records (upsert by MAC address).',
      );
  }

  @override
  String get name => 'import';

  @override
  String get description => 'Import JSON or CSV devices into shared_devices.db.';

  @override
  Future<int> run() async {
    final filePath = argResults!.option('file')!.trim();
    final file = File(filePath);
    if (!file.existsSync()) {
      return emitFailure(
        exitCode: SuiteExitCode.runtimeError,
        code: 'FILE_NOT_FOUND',
        message: 'Import file not found: $filePath',
      );
    }

    final content = file.readAsStringSync();
    final isCsv = filePath.toLowerCase().endsWith('.csv');
    final parsed = isCsv
        ? DeviceExportService.importFromCsv(content)
        : DeviceExportService.importFromJson(content);

    final handle = await _openDeviceDb(_injectedDb);
    try {
      var inserted = 0;
      var updated = 0;
      for (final d in parsed) {
        if (handle.db.getDeviceByMac(d.macAddress) != null) {
          updated++;
        } else {
          inserted++;
        }
      }
      if (parsed.isNotEmpty) {
        handle.db.importBatch(parsed);
      }

      return emitSuccess({
        'file': filePath,
        'imported': inserted,
        'updated': updated,
        'skipped': 0,
      });
    } finally {
      if (handle.shouldClose) handle.db.close();
    }
  }
}
