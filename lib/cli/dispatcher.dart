import 'dart:convert';
import 'dart:io';

import 'package:network_suite_shared/network_suite_shared_core.dart';

import '../core/app_catalog_metadata.dart';
import '../data/services/local_app_registry.dart';

/// Result returned by a spawned pure-Dart `<app>_cli` worker process.
class WorkerInvocationResult {
  final int exitCode;
  final String stdoutText;
  final String stderrText;

  const WorkerInvocationResult({
    required this.exitCode,
    required this.stdoutText,
    required this.stderrText,
  });
}

/// Injectable worker-spawning function for unit testing without OS subprocesses.
typedef WorkerProcessRunner = Future<WorkerInvocationResult> Function(
  String workerPath,
  List<String> arguments,
  Map<String, String> environment,
);

/// Dynamic `scout <alias> <subcommand> [flags]` dispatcher.
///
/// Resolution order:
/// 1. Active `SuiteControlServer` (when `--connect` is set, when the subcommand
///    is `gui`, or when an active `run/<app-id>.json` entry exists and
///    `--headless` is not forced).
/// 2. Headless local pure-Dart `<app>_cli[.exe]` worker discovered via
///    [LocalAppRegistry.resolveCliWorkerPath].
/// 3. Graceful `NOT_SUPPORTED` (`SuiteExitCode.missingDependency` = 5) envelope.
class ScoutDispatcher {
  final LocalAppRegistry registry;
  final SuiteRuntimeRegistry runtimeRegistry;
  final WorkerProcessRunner _workerRunner;
  final String launcherVersion;
  final String? workerDirOverride;

  ScoutDispatcher({
    LocalAppRegistry? registry,
    SuiteRuntimeRegistry? runtimeRegistry,
    WorkerProcessRunner? workerRunner,
    this.launcherVersion = SuiteMetadataConstants.currentVersion,
    this.workerDirOverride,
  })  : registry = registry ?? LocalAppRegistry(),
        runtimeRegistry = runtimeRegistry ?? SuiteRuntimeRegistry(),
        _workerRunner = workerRunner ?? _defaultWorkerRunner;

  /// Dispatches [appArgs] (everything after `<alias>`) for [appMeta].
  Future<int> dispatch({
    required AppCatalogMetadata appMeta,
    required List<String> appArgs,
    required List<String> globalForwardedArgs,
    required SuiteCliOutput output,
    required bool forceConnect,
    required bool forceHeadless,
    String? controlHost,
    int? controlPort,
    String? controlToken,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final sw = Stopwatch()..start();
    final subcommand = appArgs.isNotEmpty ? appArgs.first : 'help';
    final activeRuntime = runtimeRegistry.readEntry(appMeta.id);

    final shouldUseControl =
        forceConnect ||
        subcommand == 'gui' ||
        (!forceHeadless && activeRuntime != null);

    if (shouldUseControl) {
      try {
        return await _dispatchViaControlServer(
          appMeta: appMeta,
          appArgs: appArgs,
          output: output,
          controlHost: controlHost,
          controlPort: controlPort,
          controlToken: controlToken,
          timeout: timeout,
        );
      } on SuiteCliException catch (e) {
        if (forceConnect || subcommand == 'gui') {
          output.writeEnvelope(
            SuiteCliEnvelope.failure(
              appId: appMeta.id,
              version: launcherVersion,
              command: subcommand,
              mode: 'connect',
              durationMs: sw.elapsedMilliseconds,
              error: SuiteCliError(
                code: e.code,
                message: e.message,
                details: e.details,
              ),
            ),
          );
          return e.exitCode;
        }
        // Otherwise fall back to headless worker if active runtime became unreachable.
        output.writeVerbose(
          'Control server for ${appMeta.id} unreachable (${e.message}); '
          'falling back to headless worker.',
        );
      }
    }

    // 2. Headless local worker (<app>_cli[.exe])
    final workerPath = registry.resolveCliWorkerPath(
      appMeta,
      workerDirOverride: workerDirOverride,
    );
    if (workerPath != null) {
      final forwarded = <String>[...globalForwardedArgs, ...appArgs];
      final env = Map<String, String>.of(Platform.environment);
      if (SuitePaths.isSandboxed()) {
        env[SuitePaths.dataDirEnvVar] = SuitePaths.rootDataDir();
      }
      final result = await _workerRunner(workerPath, forwarded, env);
      if (result.stdoutText.isNotEmpty) {
        output.writePrimary(result.stdoutText.trimRight());
      }
      if (result.stderrText.isNotEmpty) {
        output.writeError(result.stderrText.trimRight());
      }
      return result.exitCode;
    }

    // 3. Graceful unimplemented fallback (NOT_SUPPORTED, exit code 5)
    output.writeEnvelope(
      SuiteCliEnvelope.failure(
        appId: appMeta.id,
        version: launcherVersion,
        command: subcommand,
        mode: forceConnect ? 'connect' : 'headless',
        durationMs: sw.elapsedMilliseconds,
        error: SuiteCliError(
          code: 'NOT_SUPPORTED',
          message:
              '${appMeta.name} (${appMeta.id}) does not yet have an installed '
              'CLI worker (${appMeta.workerExecutableName}) or a running '
              'SuiteControlServer on port ${appMeta.controlPort}.',
          details: {
            'appId': appMeta.id,
            'alias': appMeta.alias,
            'expectedWorker': appMeta.workerExecutableName,
            'defaultControlPort': appMeta.controlPort,
          },
        ),
      ),
    );
    return SuiteExitCode.missingDependency;
  }

  Future<int> _dispatchViaControlServer({
    required AppCatalogMetadata appMeta,
    required List<String> appArgs,
    required SuiteCliOutput output,
    String? controlHost,
    int? controlPort,
    String? controlToken,
    required Duration timeout,
  }) async {
    final client = SuiteControlClient.resolve(
      appIdOrAlias: appMeta.id,
      hostOverride: controlHost,
      portOverride: controlPort,
      tokenOverride: controlToken,
      runtimeRegistry: runtimeRegistry,
      timeout: timeout,
    );

    if (appArgs.isEmpty || appArgs.first == 'status') {
      final env = await client.getStatus();
      output.writeEnvelope(env);
      return env.ok ? SuiteExitCode.ok : SuiteExitCode.runtimeError;
    }

    if (appArgs.first == 'capabilities') {
      final env = await client.getCapabilities();
      output.writeEnvelope(env);
      return env.ok ? SuiteExitCode.ok : SuiteExitCode.runtimeError;
    }

    if (appArgs.first == 'gui') {
      final guiCmd = appArgs.length > 1 ? appArgs[1] : 'status';
      final SuiteCliEnvelope env;
      switch (guiCmd) {
        case 'status':
          env = await client.getStatus();
          break;
        case 'results':
          env = await client.getResults();
          break;
        case 'shutdown':
          env = await client.shutdown();
          break;
        default:
          throw SuiteCliException(
            exitCode: SuiteExitCode.usageError,
            code: 'USAGE_ERROR',
            message:
                'Unknown gui subcommand "$guiCmd". Expected: status, results, or shutdown.',
          );
      }
      output.writeEnvelope(env);
      return env.ok ? SuiteExitCode.ok : SuiteExitCode.runtimeError;
    }

    // Generic action invocation: POST /action/<subcommand> with parsed flags
    final actionName = appArgs.first;
    final params = parseFlagParams(appArgs.sublist(1));
    final env = await client.invokeAction(actionName, params);
    output.writeEnvelope(env);
    return env.ok ? SuiteExitCode.ok : SuiteExitCode.runtimeError;
  }

  /// Parses CLI `--key value` / `--key=value` / `--flag` pairs into a JSON map
  /// for forwarding to `POST /action/<name>`.
  static Map<String, dynamic> parseFlagParams(List<String> args) {
    final params = <String, dynamic>{};
    final positional = <String>[];

    for (var i = 0; i < args.length; i++) {
      final token = args[i];
      if (token.startsWith('--') && token.length > 2) {
        final raw = token.substring(2);
        final eqIdx = raw.indexOf('=');
        if (eqIdx != -1) {
          final key = _toCamelCase(raw.substring(0, eqIdx));
          params[key] = _coerceValue(raw.substring(eqIdx + 1));
        } else {
          final key = _toCamelCase(raw);
          if (i + 1 < args.length && !args[i + 1].startsWith('-')) {
            params[key] = _coerceValue(args[++i]);
          } else {
            params[key] = true;
          }
        }
      } else {
        positional.add(token);
      }
    }

    if (positional.isNotEmpty) {
      params['args'] = positional;
    }
    return params;
  }

  static String _toCamelCase(String kebab) {
    final parts = kebab.split('-');
    if (parts.length == 1) return kebab;
    final buf = StringBuffer(parts.first);
    for (var i = 1; i < parts.length; i++) {
      final part = parts[i];
      if (part.isEmpty) continue;
      buf.write(part[0].toUpperCase());
      if (part.length > 1) buf.write(part.substring(1));
    }
    return buf.toString();
  }

  static Object _coerceValue(String raw) {
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    final asInt = int.tryParse(raw);
    if (asInt != null) return asInt;
    final asDouble = double.tryParse(raw);
    if (asDouble != null) return asDouble;
    return raw;
  }

  static Future<WorkerInvocationResult> _defaultWorkerRunner(
    String workerPath,
    List<String> arguments,
    Map<String, String> environment,
  ) async {
    final process = await Process.start(
      workerPath,
      arguments,
      environment: environment,
    );
    final stdoutFuture = utf8.decoder.bind(process.stdout).join();
    final stderrFuture = utf8.decoder.bind(process.stderr).join();
    final code = await process.exitCode;
    return WorkerInvocationResult(
      exitCode: code,
      stdoutText: await stdoutFuture,
      stderrText: await stderrFuture,
    );
  }
}
