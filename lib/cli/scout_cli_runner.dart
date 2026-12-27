import 'dart:io';

import 'package:args/args.dart';
import 'package:network_suite_shared/network_suite_shared_core.dart';

import '../core/app_catalog_metadata.dart';
import '../data/services/app_installer_service.dart';
import '../data/services/dependency_service.dart';
import '../data/services/github_service.dart';
import '../data/services/linux_desktop_entry_service.dart';
import '../data/services/local_app_registry.dart';
import 'commands/apps_command.dart';
import 'commands/capabilities_command.dart';
import 'commands/deps_command.dart';
import 'commands/devices_command.dart';
import 'commands/fixtures_command.dart';
import 'commands/status_command.dart';
import 'dispatcher.dart';
import 'mcp_server.dart';

/// Unified `scout` CLI runner for **Scout Launcher**.
///
/// Handles suite-level commands directly (`version`, `status`, `capabilities`,
/// `mcp`, `apps`, `deps`, `devices`, `fixtures`) and dynamically dispatches
/// `scout <alias> <subcommand> [flags]` via [ScoutDispatcher].
class ScoutCliRunner extends SuiteCliRunner {
  final LocalAppRegistry registry;
  final SuiteRuntimeRegistry runtimeRegistry;
  final ScoutDispatcher dispatcher;
  final WorkerProcessRunner? workerRunner;
  final String? workerDirOverride;
  final StringSink _scoutOutSink;
  final StringSink _scoutErrSink;
  final bool? _scoutHasTerminal;
  final Map<String, String>? _scoutEnvironment;

  ScoutCliRunner({
    LocalAppRegistry? registry,
    SuiteRuntimeRegistry? runtimeRegistry,
    GitHubService? gitHubService,
    AppInstallerService? installerService,
    DependencyService? dependencyService,
    LinuxDesktopEntryService? desktopEntryService,
    SharedDeviceDatabase? deviceDatabase,
    SharedFixturePowerDatabase? fixtureDatabase,
    WorkerProcessRunner? workerRunner,
    String? workerDirOverride,
    super.outSink,
    super.errSink,
    super.hasTerminal,
    super.environment,
    super.onShutdown,
  })  : registry = registry ?? LocalAppRegistry(),
        runtimeRegistry = runtimeRegistry ?? SuiteRuntimeRegistry(),
        workerRunner = workerRunner,
        workerDirOverride = workerDirOverride,
        _scoutOutSink = outSink ?? stdout,
        _scoutErrSink = errSink ?? stderr,
        _scoutHasTerminal = hasTerminal,
        _scoutEnvironment = environment,
        dispatcher = ScoutDispatcher(
          registry: registry ?? LocalAppRegistry(),
          runtimeRegistry: runtimeRegistry ?? SuiteRuntimeRegistry(),
          workerRunner: workerRunner,
          workerDirOverride: workerDirOverride,
        ),
        super(
          appId: SuiteMetadataConstants.appId,
          appName: SuiteMetadataConstants.appTitle,
          version: SuiteMetadataConstants.currentVersion,
          executableName: 'scout',
          defaultControlPort: SuiteControlPorts.scoutLauncher,
          supportedModes: const ['headless', 'connect'],
          description:
              'Unified Network Suite CLI & dispatcher for Scout Launcher and all Scout desktop tools.',
        ) {
    // Replace default SuiteCliRunner capabilities command with suite-wide aggregator.
    addCommand(
      StatusCommand(
        registry: this.registry,
        runtimeRegistry: this.runtimeRegistry,
        workerDirOverride: workerDirOverride,
      ),
    );
    // Extend the built-in SuiteCliRunner `capabilities` command with `--app`.
    argParser.commands['capabilities']?.addOption(
      'app',
      valueHelp: 'alias',
      help: 'Filter capabilities to a single app alias or ID.',
    );
    addCommand(
      McpCommand(
        serverFactory: () => createMcpServer(),
      ),
    );
    addCommand(
      AppsCommand(
        registry: this.registry,
        gitHubService: gitHubService,
        installerService: installerService,
        desktopEntryService: desktopEntryService,
        workerDirOverride: workerDirOverride,
      ),
    );
    addCommand(DepsCommand(dependencyService: dependencyService));
    addCommand(DevicesCommand(database: deviceDatabase));
    addCommand(FixturesCommand(database: fixtureDatabase));
  }

  /// Creates a [ScoutMcpServer] wired to this runner (useful for `scout mcp`
  /// and in-memory unit tests).
  ScoutMcpServer createMcpServer() {
    return ScoutMcpServer(
      suiteRunner: this,
      dispatcher: dispatcher,
      registry: registry,
      runtimeRegistry: runtimeRegistry,
      workerRunner: workerRunner,
      workerDirOverride: workerDirOverride,
      inProcessRunner: (args, outSink, errSink) async {
        final subRunner = ScoutCliRunner(
          registry: registry,
          runtimeRegistry: runtimeRegistry,
          workerRunner: workerRunner,
          workerDirOverride: workerDirOverride,
          outSink: outSink,
          errSink: errSink,
          hasTerminal: false,
          environment: _scoutEnvironment,
        );
        return subRunner.run(args);
      },
    );
  }

  static const Set<String> _globalValueOptions = {
    '--format',
    '--out',
    '--timeout',
    '--adapter-ip',
    '--adapter-name',
    '--control-port',
    '--control-host',
    '--control-token',
    '--data-dir',
  };

  static const Set<String> _globalFlags = {
    '--json',
    '--pretty',
    '--quiet',
    '-q',
    '--verbose',
    '-v',
    '--connect',
    '--headless',
  };

  @override
  Future<int?> runCommand(ArgResults topLevelResults) async {
    if (topLevelResults.command?.name == 'capabilities') {
      final filterApp = topLevelResults.command?.option('app')?.trim();
      final appsMap = await CapabilitiesCommand.collectCapabilities(
        suiteRunner: this,
        registry: registry,
        runtimeRegistry: runtimeRegistry,
        filterApp: filterApp,
        workerRunner: workerRunner,
        workerDirOverride: workerDirOverride,
      );
      final env = SuiteCliEnvelope.success(
        appId: appId,
        version: version,
        command: 'capabilities',
        mode: executionMode,
        durationMs: elapsedMs,
        data: {'apps': appsMap},
      );
      output.writeEnvelope(
        env,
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
      return SuiteExitCode.ok;
    }
    return super.runCommand(topLevelResults);
  }

  @override
  Future<int> run(Iterable<String> args) async {
    final argList = args.toList(growable: false);
    if (argList.isEmpty) {
      printUsage();
      return SuiteExitCode.ok;
    }

    // Check whether the first positional command token is an app alias/ID
    // (e.g. `scout arp sweep --subnet ...` or `scout --connect arp gui status`).
    final targetIndex = _findFirstPositionalIndex(argList);
    if (targetIndex != null) {
      final token = argList[targetIndex];
      final isDirectCommand = commands.containsKey(token);
      if (!isDirectCommand) {
        final appMeta = SuiteCatalogMetadata.findByIdOrAlias(token);
        if (appMeta != null) {
          return _runDispatched(
            appMeta: appMeta,
            leadingArgs: argList.sublist(0, targetIndex),
            trailingArgs: argList.sublist(targetIndex + 1),
          );
        }
      }
    }

    return super.run(argList);
  }

  Future<int> _runDispatched({
    required AppCatalogMetadata appMeta,
    required List<String> leadingArgs,
    required List<String> trailingArgs,
  }) async {
    // Extract global flags that may appear before OR after <alias>
    String? formatOption;
    var forceJson = false;
    var pretty = false;
    var quiet = false;
    var verbose = false;
    String? outPath;
    String? dataDir;
    var forceConnect = false;
    var forceHeadless = false;
    String? controlHost;
    int? controlPort;
    String? controlToken;
    Duration timeout = const Duration(seconds: 10);

    final globalForwarded = <String>[];
    final appArgs = <String>[];

    void consumeLeading(List<String> tokens) {
      for (var i = 0; i < tokens.length; i++) {
        final tok = tokens[i];
        if (tok == '--json') {
          forceJson = true;
          globalForwarded.add(tok);
        } else if (tok == '--pretty') {
          pretty = true;
          globalForwarded.add(tok);
        } else if (tok == '--quiet' || tok == '-q') {
          quiet = true;
          globalForwarded.add(tok);
        } else if (tok == '--verbose' || tok == '-v') {
          verbose = true;
          globalForwarded.add(tok);
        } else if (tok == '--connect') {
          forceConnect = true;
        } else if (tok == '--headless') {
          forceHeadless = true;
        } else if (_globalValueOptions.contains(tok) && i + 1 < tokens.length) {
          final val = tokens[++i];
          if (tok == '--format') formatOption = val;
          if (tok == '--out') outPath = val;
          if (tok == '--data-dir') dataDir = val;
          if (tok == '--control-host') controlHost = val;
          if (tok == '--control-port') controlPort = int.tryParse(val);
          if (tok == '--control-token') controlToken = val;
          if (tok == '--timeout') {
            final sec = double.tryParse(val);
            if (sec != null && sec > 0) {
              timeout = Duration(milliseconds: (sec * 1000).round());
            }
          }
          if (tok != '--control-host' &&
              tok != '--control-port' &&
              tok != '--control-token') {
            globalForwarded.addAll([tok, val]);
          }
        }
      }
    }

    consumeLeading(leadingArgs);

    // Scan trailingArgs for launcher-level routing flags while preserving all
    // subcommand flags verbatim.
    for (var i = 0; i < trailingArgs.length; i++) {
      final tok = trailingArgs[i];
      if (tok == '--connect') {
        forceConnect = true;
      } else if (tok == '--headless') {
        forceHeadless = true;
      } else if (tok == '--control-host' && i + 1 < trailingArgs.length) {
        controlHost = trailingArgs[++i];
      } else if (tok == '--control-port' && i + 1 < trailingArgs.length) {
        controlPort = int.tryParse(trailingArgs[++i]);
      } else if (tok == '--control-token' && i + 1 < trailingArgs.length) {
        controlToken = trailingArgs[++i];
      } else if (tok == '--data-dir' && i + 1 < trailingArgs.length) {
        final val = trailingArgs[++i];
        dataDir = val;
        appArgs.addAll(['--data-dir', val]);
      } else if (tok == '--json') {
        forceJson = true;
        appArgs.add(tok);
      } else if (tok == '--pretty') {
        pretty = true;
        appArgs.add(tok);
      } else if (tok == '--format' && i + 1 < trailingArgs.length) {
        final val = trailingArgs[++i];
        formatOption = val;
        appArgs.addAll(['--format', val]);
      } else {
        appArgs.add(tok);
      }
    }

    String? previousDataDir;
    var appliedDataDir = false;
    final resolvedDataDir = dataDir?.trim();
    if (resolvedDataDir != null && resolvedDataDir.isNotEmpty) {
      previousDataDir = SuitePaths.isSandboxed() ? SuitePaths.rootDataDir() : null;
      SuitePaths.setDataDirOverride(resolvedDataDir);
      appliedDataDir = true;
    }

    try {
      final resolvedOutput = SuiteCliOutput.resolve(
        formatOption: formatOption,
        forceJson: forceJson,
        pretty: pretty,
        quiet: quiet,
        verbose: verbose,
        outFilePath: outPath,
        hasTerminal: _scoutHasTerminal,
        environment: _scoutEnvironment,
        outSink: _scoutOutSink,
        errSink: _scoutErrSink,
      );

      final envToken = (_scoutEnvironment ?? Platform.environment)['SCOUT_CONTROL_TOKEN'];
      return await dispatcher.dispatch(
        appMeta: appMeta,
        appArgs: appArgs,
        globalForwardedArgs: globalForwarded,
        output: resolvedOutput,
        forceConnect: forceConnect,
        forceHeadless: forceHeadless,
        controlHost: controlHost,
        controlPort: controlPort,
        controlToken: controlToken ?? envToken,
        timeout: timeout,
      );
    } finally {
      if (appliedDataDir) {
        SuitePaths.setDataDirOverride(previousDataDir);
      }
    }
  }

  static int? _findFirstPositionalIndex(List<String> args) {
    for (var i = 0; i < args.length; i++) {
      final tok = args[i];
      if (tok == '--') return null;
      if (tok == '-h' || tok == '--help') return null;
      if (_globalFlags.contains(tok)) continue;
      if (_globalValueOptions.contains(tok)) {
        i++; // skip option value
        continue;
      }
      if (tok.startsWith('-')) {
        // Handle --opt=val form
        if (tok.contains('=')) continue;
        return null;
      }
      return i;
    }
    return null;
  }
}

/// Top-level helper invoked by the thin `bin/scout.dart` entrypoint.
Future<int> runScoutCli(List<String> args) async {
  final runner = ScoutCliRunner();
  runner.installSignalHandlers();
  try {
    return await runner.run(args);
  } finally {
    await runner.disposeSignalHandlers();
  }
}
