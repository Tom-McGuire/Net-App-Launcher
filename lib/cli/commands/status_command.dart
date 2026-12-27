import 'package:network_suite_shared/network_suite_shared_core.dart';

import '../../core/app_catalog_metadata.dart';
import '../../data/services/local_app_registry.dart';

/// `scout status` — Reads `run/*.json`, probes `GET /status` across all
/// registered ports (`44101`–`44118`), and lists installed CLI workers.
class StatusCommand extends SuiteCliCommand {
  final LocalAppRegistry registry;
  final SuiteRuntimeRegistry runtimeRegistry;
  final String? workerDirOverride;
  final Duration probeTimeout;

  StatusCommand({
    LocalAppRegistry? registry,
    SuiteRuntimeRegistry? runtimeRegistry,
    this.workerDirOverride,
    this.probeTimeout = const Duration(milliseconds: 300),
  })  : registry = registry ?? LocalAppRegistry(),
        runtimeRegistry = runtimeRegistry ?? SuiteRuntimeRegistry();

  @override
  String get name => 'status';

  @override
  String get description =>
      'Show running Scout Suite instances (ports 44101-44118) and installed CLI workers.';

  @override
  Future<int> run() async {
    final activeEntries = runtimeRegistry.listActiveEntries();
    final entryByAppId = {for (final e in activeEntries) e.appId: e};

    final running = <Map<String, dynamic>>[];

    // Probe all descriptors in parallel for fast status reporting
    final probeFutures = SuiteControlPorts.allDescriptors.map((desc) async {
      final entry = entryByAppId[desc.appId];
      final host = entry?.host ?? '127.0.0.1';
      final port = entry?.port ?? desc.defaultPort;
      final client = SuiteControlClient(
        host: host,
        port: port,
        authToken: entry?.token,
        timeout: probeTimeout,
      );
      try {
        final env = await client.getStatus();
        if (!env.ok) return null;
        final data = env.data is Map<String, dynamic>
            ? env.data as Map<String, dynamic>
            : const <String, dynamic>{};
        final uptimeSec = (data['uptimeSec'] as num?)?.toInt() ??
            (entry != null
                ? DateTime.now().toUtc().difference(entry.startedAtUtc).inSeconds
                : 0);
        return <String, dynamic>{
          'appId': desc.appId,
          'alias': desc.alias,
          'name': desc.displayName,
          'mode': entry?.mode ?? env.mode,
          'host': host,
          'port': port,
          'pid': entry?.pid ?? data['pid'],
          'version': env.version.isNotEmpty ? env.version : (entry?.version ?? ''),
          'uptimeSec': uptimeSec,
        };
      } catch (_) {
        return null;
      }
    });

    final probeResults = await Future.wait(probeFutures);
    for (final item in probeResults) {
      if (item != null) running.add(item);
    }

    // List installed CLI workers
    final installedWorkers = <Map<String, dynamic>>[];
    for (final app in SuiteCatalogMetadata.catalog) {
      final workerPath = registry.resolveCliWorkerPath(
        app,
        workerDirOverride: workerDirOverride,
      );
      if (workerPath != null) {
        installedWorkers.add({
          'appId': app.id,
          'alias': app.alias,
          'name': app.name,
          'workerPath': workerPath,
          'controlPort': app.controlPort,
        });
      }
    }

    return emitSuccess(
      {
        'running': running,
        'installedWorkers': installedWorkers,
        'dataDir': SuitePaths.rootDataDir(),
        'isSandboxed': SuitePaths.isSandboxed(),
      },
      tableRenderer: (env) => _renderTable(running, installedWorkers),
    );
  }

  static String _renderTable(
    List<Map<String, dynamic>> running,
    List<Map<String, dynamic>> installedWorkers,
  ) {
    final buf = StringBuffer();
    buf.writeln('Running Suite Instances (${running.length}):');
    if (running.isEmpty) {
      buf.writeln('  (none)');
    } else {
      buf.writeln(
        SuiteCliOutput.renderTable(
          headers: const ['App ID', 'Mode', 'Port', 'PID', 'Version', 'Uptime'],
          rows: running
              .map(
                (r) => [
                  '${r['appId']}',
                  '${r['mode']}',
                  '${r['port']}',
                  '${r['pid'] ?? '-'}',
                  '${r['version'] ?? '-'}',
                  '${r['uptimeSec'] ?? 0}s',
                ],
              )
              .toList(),
        ),
      );
    }
    buf.writeln();
    buf.writeln('Installed CLI Workers (${installedWorkers.length}):');
    if (installedWorkers.isEmpty) {
      buf.writeln('  (none)');
    } else {
      buf.writeln(
        SuiteCliOutput.renderTable(
          headers: const ['Alias', 'App ID', 'Port', 'Worker Path'],
          rows: installedWorkers
              .map(
                (w) => [
                  '${w['alias']}',
                  '${w['appId']}',
                  '${w['controlPort']}',
                  '${w['workerPath']}',
                ],
              )
              .toList(),
        ),
      );
    }
    return buf.toString().trimRight();
  }
}
