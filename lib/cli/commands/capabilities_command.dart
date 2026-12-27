import 'dart:convert';
import 'dart:io';

import 'package:network_suite_shared/network_suite_shared_core.dart';

import '../../core/app_catalog_metadata.dart';
import '../../data/services/local_app_registry.dart';
import '../dispatcher.dart';

/// `scout capabilities [--app <alias>]` — Aggregates capability schemas from
/// Scout Launcher, installed CLI workers, and running `SuiteControlServer`
/// instances.
class CapabilitiesCommand extends SuiteCliCommand {
  final LocalAppRegistry registry;
  final SuiteRuntimeRegistry runtimeRegistry;
  final WorkerProcessRunner? workerRunner;
  final String? workerDirOverride;

  CapabilitiesCommand({
    LocalAppRegistry? registry,
    SuiteRuntimeRegistry? runtimeRegistry,
    this.workerRunner,
    this.workerDirOverride,
  })  : registry = registry ?? LocalAppRegistry(),
        runtimeRegistry = runtimeRegistry ?? SuiteRuntimeRegistry() {
    argParser.addOption(
      'app',
      valueHelp: 'alias',
      help: 'Filter capabilities to a single app alias or ID.',
    );
  }

  @override
  String get name => 'capabilities';

  @override
  String get description =>
      'Aggregate machine-readable capabilities from Scout Launcher, installed workers, and running apps.';

  @override
  Future<int> run() async {
    final filterApp = argResults?.option('app')?.trim();
    final appsMap = await collectCapabilities(
      suiteRunner: suiteRunner,
      registry: registry,
      runtimeRegistry: runtimeRegistry,
      filterApp: filterApp,
      workerRunner: workerRunner,
      workerDirOverride: workerDirOverride,
    );

    return emitSuccess(
      {'apps': appsMap},
      tableRenderer: (_) {
        if (appsMap.isEmpty) return 'No matching capabilities found.';
        return SuiteCliOutput.renderTable(
          headers: const ['App ID', 'Mode', 'Commands'],
          rows: appsMap.entries.map((e) {
            final info = e.value as Map<String, dynamic>;
            final cmds = (info['commands'] as List? ?? const [])
                .map((c) => c is Map ? '${c['name']}' : '$c')
                .join(', ');
            return [e.key, '${info['mode'] ?? '-'}', cmds];
          }).toList(),
        );
      },
    );
  }

  /// Reusable helper shared with `ScoutMcpServer` (`tools/list`).
  static Future<Map<String, dynamic>> collectCapabilities({
    required SuiteCliRunner suiteRunner,
    required LocalAppRegistry registry,
    required SuiteRuntimeRegistry runtimeRegistry,
    String? filterApp,
    WorkerProcessRunner? workerRunner,
    String? workerDirOverride,
  }) async {
    final apps = <String, dynamic>{};

    final includeLauncher = filterApp == null ||
        filterApp.isEmpty ||
        filterApp.toLowerCase() == 'scout' ||
        filterApp.toLowerCase() == 'scout-launcher';

    if (includeLauncher) {
      final selfCaps = suiteRunner.describeCapabilities();
      apps[SuiteMetadataConstants.appId] = {
        'mode': 'direct',
        'alias': 'scout',
        'defaultControlPort': SuiteControlPorts.scoutLauncher,
        ...selfCaps,
      };
    }

    final targets = filterApp != null && filterApp.isNotEmpty
        ? [
            if (SuiteCatalogMetadata.findByIdOrAlias(filterApp) != null)
              SuiteCatalogMetadata.findByIdOrAlias(filterApp)!,
          ]
        : SuiteCatalogMetadata.catalog;

    for (final app in targets) {
      // 1. Check active SuiteControlServer
      final runtime = runtimeRegistry.readEntry(app.id);
      if (runtime != null) {
        try {
          final client = SuiteControlClient(
            host: runtime.host,
            port: runtime.port,
            authToken: runtime.token,
            timeout: const Duration(milliseconds: 500),
          );
          final env = await client.getCapabilities();
          if (env.ok && env.data is Map<String, dynamic>) {
            apps[app.id] = {
              'mode': 'connect',
              'alias': app.alias,
              'port': runtime.port,
              ...(env.data as Map<String, dynamic>),
            };
            continue;
          }
        } catch (_) {}
      }

      // 2. Check installed CLI worker
      final workerPath = registry.resolveCliWorkerPath(
        app,
        workerDirOverride: workerDirOverride,
      );
      if (workerPath != null) {
        try {
          final res = workerRunner != null
              ? await workerRunner(
                  workerPath,
                  const ['capabilities', '--json'],
                  Platform.environment,
                )
              : await _runWorkerCapabilities(workerPath);
          if (res.exitCode == 0 && res.stdoutText.trim().isNotEmpty) {
            final decoded = jsonDecode(res.stdoutText.trim());
            if (decoded is Map<String, dynamic>) {
              final data = decoded['data'];
              if (data is Map<String, dynamic>) {
                apps[app.id] = {
                  'mode': 'headless',
                  'alias': app.alias,
                  'workerPath': workerPath,
                  ...data,
                };
              }
            }
          }
        } catch (_) {}
      }
    }

    return apps;
  }

  static Future<WorkerInvocationResult> _runWorkerCapabilities(
    String workerPath,
  ) async {
    final result = await Process.run(
      workerPath,
      const ['capabilities', '--json'],
    ).timeout(const Duration(seconds: 3));
    return WorkerInvocationResult(
      exitCode: result.exitCode,
      stdoutText: result.stdout.toString(),
      stderrText: result.stderr.toString(),
    );
  }
}
