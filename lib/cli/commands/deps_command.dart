import 'package:network_suite_shared/network_suite_shared_core.dart';

import '../../core/app_catalog_metadata.dart';
import '../../data/services/dependency_service.dart';

/// `scout deps check [--app <app-id>]` — Audits required external binaries
/// (`tshark`, `iperf3`, and OS packet-capture permissions).
class DepsCommand extends SuiteCliCommand {
  DepsCommand({DependencyService? dependencyService}) {
    addSubcommand(_DepsCheckSubcommand(dependencyService: dependencyService));
  }

  @override
  String get name => 'deps';

  @override
  String get description =>
      'Check external system dependencies (Wireshark/TShark, iPerf3, capture permissions).';
}

class _DepsCheckSubcommand extends SuiteCliCommand {
  final DependencyService _dependencyService;

  _DepsCheckSubcommand({DependencyService? dependencyService})
      : _dependencyService = dependencyService ?? DependencyService() {
    argParser.addOption(
      'app',
      valueHelp: 'app-id',
      help: 'Only check dependencies required by a specific app alias or ID.',
    );
  }

  @override
  String get name => 'check';

  @override
  String get description =>
      'Check installed status, version, and capture permissions for suite dependencies.';

  @override
  Future<int> run() async {
    final filterApp = argResults?.option('app')?.trim();
    final apps = filterApp != null && filterApp.isNotEmpty
        ? [
            if (SuiteCatalogMetadata.findByIdOrAlias(filterApp) != null)
              SuiteCatalogMetadata.findByIdOrAlias(filterApp)!,
          ]
        : SuiteCatalogMetadata.catalog;

    if (filterApp != null && filterApp.isNotEmpty && apps.isEmpty) {
      return emitFailure(
        exitCode: SuiteExitCode.usageError,
        code: 'UNKNOWN_APP',
        message: 'Unknown application "$filterApp".',
      );
    }

    final seen = <String>{};
    final dependencies = <Map<String, dynamic>>[];

    for (final app in apps) {
      final depId = app.dependencyId;
      if (depId == null || !seen.add(depId)) continue;

      final info = await _dependencyService.checkDependency(
        id: depId,
        name: app.dependencyName ?? depId,
        installCommand: app.dependencyInstallCmd ?? '',
        forceRefresh: true,
      );

      bool? capturePermsOk;
      String? captureHint;
      if (depId == 'tshark') {
        try {
          final perm = await _dependencyService.checkCapturePermissions(
            CaptureTool.tshark,
          );
          capturePermsOk = perm.state == CapturePermissionState.granted;
          captureHint = perm.remediationCommand;
        } catch (_) {}
      }

      dependencies.add({
        'id': info.id,
        'name': info.name,
        'appId': app.id,
        'installed': info.isInstalled,
        'version': info.version,
        'installCommand': info.installCommand,
        'capturePermissionsOk': ?capturePermsOk,
        if (captureHint != null && captureHint.isNotEmpty)
          'remediation': captureHint,
      });
    }

    return emitSuccess(
      {'dependencies': dependencies},
      tableRenderer: (_) {
        if (dependencies.isEmpty) {
          return 'No external dependencies required for selected app(s).';
        }
        return SuiteCliOutput.renderTable(
          headers: const ['ID', 'Name', 'Installed', 'Version', 'Capture Perms'],
          rows: dependencies
              .map(
                (d) => [
                  '${d['id']}',
                  '${d['name']}',
                  d['installed'] == true ? 'yes' : 'no',
                  '${d['version'] ?? '-'}',
                  d.containsKey('capturePermissionsOk')
                      ? (d['capturePermissionsOk'] == true ? 'ok' : 'missing')
                      : '-',
                ],
              )
              .toList(),
        );
      },
    );
  }
}
