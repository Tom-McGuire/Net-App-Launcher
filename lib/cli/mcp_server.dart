import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:network_suite_shared/network_suite_shared_core.dart';

import '../core/app_catalog_metadata.dart';
import '../data/services/local_app_registry.dart';
import 'commands/capabilities_command.dart';
import 'dispatcher.dart';

/// Stdio JSON-RPC 2.0 Model Context Protocol (MCP) server (`scout mcp`) that
/// dynamically exposes suite-level commands and every installed/running Scout
/// app's discovered capabilities as native MCP tools.
class ScoutMcpServer {
  static const String protocolVersion = '2024-11-05';

  final SuiteCliRunner suiteRunner;
  final ScoutDispatcher dispatcher;
  final LocalAppRegistry registry;
  final SuiteRuntimeRegistry runtimeRegistry;
  final Future<int> Function(List<String> args, StringSink outSink, StringSink errSink)
      _inProcessRunner;
  final WorkerProcessRunner? workerRunner;
  final String? workerDirOverride;

  ScoutMcpServer({
    required this.suiteRunner,
    required this.dispatcher,
    required this.registry,
    required this.runtimeRegistry,
    required Future<int> Function(
      List<String> args,
      StringSink outSink,
      StringSink errSink,
    ) inProcessRunner,
    this.workerRunner,
    this.workerDirOverride,
  }) : _inProcessRunner = inProcessRunner;

  /// Runs the stdio JSON-RPC loop reading newline-delimited JSON requests from
  /// [input] and writing responses to [outputSink] (diagnostics strictly to
  /// [errSink]).
  Future<void> serveStdio({
    Stream<List<int>>? input,
    StringSink? outputSink,
    StringSink? errSink,
  }) async {
    final inStream = input ?? stdin;
    final out = outputSink ?? stdout;
    final err = errSink ?? stderr;

    await for (final line
        in inStream.transform(utf8.decoder).transform(const LineSplitter())) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is! Map<String, dynamic>) {
          out.writeln(
            jsonEncode(_errorResponse(null, -32600, 'Invalid Request')),
          );
          continue;
        }
        final response = await handleMessage(decoded);
        if (response != null) {
          out.writeln(jsonEncode(response));
        }
      } catch (e) {
        err.writeln('scout mcp parse error: $e');
        out.writeln(jsonEncode(_errorResponse(null, -32700, 'Parse error: $e')));
      }
    }
  }

  /// Handles a single JSON-RPC 2.0 MCP message and returns a response map (or
  /// `null` for notifications).
  Future<Map<String, dynamic>?> handleMessage(
    Map<String, dynamic> message,
  ) async {
    final id = message['id'];
    final method = message['method'] as String?;
    final params = message['params'] is Map<String, dynamic>
        ? message['params'] as Map<String, dynamic>
        : const <String, dynamic>{};

    if (method == null) {
      return _errorResponse(id, -32600, 'Missing "method" field.');
    }

    // Notifications (no id) do not receive a response.
    if (method == 'notifications/initialized' || method.startsWith('notifications/')) {
      return null;
    }

    switch (method) {
      case 'initialize':
        return _resultResponse(id, {
          'protocolVersion': protocolVersion,
          'capabilities': {
            'tools': {'listChanged': false},
          },
          'serverInfo': {
            'name': 'scout-mcp',
            'version': SuiteMetadataConstants.currentVersion,
          },
        });

      case 'ping':
        return _resultResponse(id, const <String, dynamic>{});

      case 'tools/list':
        final tools = await buildToolList();
        return _resultResponse(id, {'tools': tools});

      case 'tools/call':
        final toolName = params['name'] as String?;
        final arguments = params['arguments'] is Map<String, dynamic>
            ? params['arguments'] as Map<String, dynamic>
            : const <String, dynamic>{};
        if (toolName == null || toolName.trim().isEmpty) {
          return _errorResponse(id, -32602, 'Missing required tool "name".');
        }
        final result = await invokeTool(toolName.trim(), arguments);
        return _resultResponse(id, result);

      default:
        return _errorResponse(id, -32601, 'Method not found: $method');
    }
  }

  /// Dynamically builds the MCP tool catalog from built-in suite commands plus
  /// discovered capabilities of installed/running apps.
  Future<List<Map<String, dynamic>>> buildToolList() async {
    final tools = <Map<String, dynamic>>[
      _toolSchema(
        name: 'scout_status',
        description:
            'Probe running Scout Suite instances (ports 44101-44118) and list installed CLI workers.',
      ),
      _toolSchema(
        name: 'scout_capabilities',
        description:
            'Aggregate machine-readable capabilities from Scout Launcher, installed workers, and running apps.',
        properties: {
          'app': {
            'type': 'string',
            'description': 'Optional app alias or ID filter.',
          },
        },
      ),
      _toolSchema(
        name: 'scout_apps_list',
        description:
            'List Scout Suite catalog apps, installation status, CLI workers, and control ports.',
        properties: {
          'installedOnly': {
            'type': 'boolean',
            'description': 'Only include installed apps.',
          },
        },
      ),
      _toolSchema(
        name: 'scout_deps_check',
        description:
            'Check external dependencies (Wireshark/TShark, iPerf3, capture permissions).',
        properties: {
          'app': {
            'type': 'string',
            'description': 'Optional app alias or ID filter.',
          },
        },
      ),
      _toolSchema(
        name: 'scout_devices_list',
        description:
            'Query the shared_devices.db SQLite inventory across all Scout apps.',
        properties: {
          'category': {'type': 'string', 'description': 'Device category filter.'},
          'search': {'type': 'string', 'description': 'Search query.'},
        },
      ),
      _toolSchema(
        name: 'scout_fixtures_list',
        description:
            'Query fixture power profiles stored in fixture_power.db.',
        properties: {
          'search': {'type': 'string', 'description': 'Search query.'},
          'voltageBand': {
            'type': 'string',
            'description': 'Voltage band (230-240V, 110-120V, 277V).',
          },
        },
      ),
    ];

    final caps = await CapabilitiesCommand.collectCapabilities(
      suiteRunner: suiteRunner,
      registry: registry,
      runtimeRegistry: runtimeRegistry,
      workerRunner: workerRunner,
      workerDirOverride: workerDirOverride,
    );

    for (final entry in caps.entries) {
      if (entry.key == SuiteMetadataConstants.appId) continue;
      final appData = entry.value;
      if (appData is! Map<String, dynamic>) continue;
      final alias = (appData['alias'] as String?) ?? entry.key;
      final commands = appData['commands'];
      if (commands is! List) continue;
      for (final cmd in commands) {
        if (cmd is! Map) continue;
        final cmdName = (cmd['name'] as String?)?.trim();
        if (cmdName == null ||
            cmdName.isEmpty ||
            cmdName == 'version' ||
            cmdName == 'capabilities') {
          continue;
        }
        final desc = (cmd['description'] as String?) ??
            'Invoke scout $alias $cmdName';
        final props = <String, dynamic>{};
        final requiredFields = <String>[];
        final options = cmd['options'];
        if (options is List) {
          for (final opt in options) {
            if (opt is! Map) continue;
            final optName = opt['name']?.toString();
            if (optName == null || optName.isEmpty) continue;
            final optType = opt['type'] == 'flag' ? 'boolean' : 'string';
            props[optName] = {
              'type': optType,
              if (opt['help'] != null) 'description': opt['help'].toString(),
            };
            if (opt['mandatory'] == true) {
              requiredFields.add(optName);
            }
          }
        }
        tools.add(
          _toolSchema(
            name: 'scout_${_sanitizeToolSegment(alias)}_${_sanitizeToolSegment(cmdName)}',
            description: '[$alias] $desc',
            properties: props,
            required: requiredFields,
          ),
        );
      }
    }

    return tools;
  }

  /// Executes an MCP tool call and returns an MCP `CallToolResult`.
  Future<Map<String, dynamic>> invokeTool(
    String toolName,
    Map<String, dynamic> arguments,
  ) async {
    final cliArgs = _toolToCliArgs(toolName, arguments);
    if (cliArgs == null) {
      return {
        'isError': true,
        'content': [
          {'type': 'text', 'text': 'Unknown MCP tool: $toolName'},
        ],
      };
    }

    final outBuf = StringBuffer();
    final errBuf = StringBuffer();
    final exitCode = await _inProcessRunner(
      [...cliArgs, '--json'],
      outBuf,
      errBuf,
    );

    final text = outBuf.toString().trim().isNotEmpty
        ? outBuf.toString().trim()
        : errBuf.toString().trim();

    return {
      'isError': exitCode != SuiteExitCode.ok,
      'content': [
        {'type': 'text', 'text': text},
      ],
    };
  }

  List<String>? _toolToCliArgs(
    String toolName,
    Map<String, dynamic> arguments,
  ) {
    switch (toolName) {
      case 'scout_status':
        return ['status'];
      case 'scout_capabilities':
        return [
          'capabilities',
          if (arguments['app'] != null) ...['--app', '${arguments['app']}'],
        ];
      case 'scout_apps_list':
        return [
          'apps',
          'list',
          if (arguments['installedOnly'] == true) '--installed-only',
        ];
      case 'scout_deps_check':
        return [
          'deps',
          'check',
          if (arguments['app'] != null) ...['--app', '${arguments['app']}'],
        ];
      case 'scout_devices_list':
        return [
          'devices',
          'list',
          if (arguments['category'] != null) ...[
            '--category',
            '${arguments['category']}',
          ],
          if (arguments['search'] != null) ...[
            '--search',
            '${arguments['search']}',
          ],
        ];
      case 'scout_fixtures_list':
        return [
          'fixtures',
          'list',
          if (arguments['search'] != null) ...[
            '--search',
            '${arguments['search']}',
          ],
          if (arguments['voltageBand'] != null) ...[
            '--voltage-band',
            '${arguments['voltageBand']}',
          ],
        ];
    }

    // Dynamic app tool: scout_<alias>_<subcommand>
    if (toolName.startsWith('scout_')) {
      final rest = toolName.substring('scout_'.length);
      final idx = rest.indexOf('_');
      if (idx > 0 && idx < rest.length - 1) {
        final alias = rest.substring(0, idx);
        final subcommand = rest.substring(idx + 1).replaceAll('_', '-');
        if (SuiteCatalogMetadata.findByIdOrAlias(alias) != null) {
          final args = <String>[alias, subcommand];
          for (final e in arguments.entries) {
            if (e.value == null) continue;
            if (e.value is bool) {
              if (e.value == true) args.add('--${e.key}');
            } else {
              args.addAll(['--${e.key}', '${e.value}']);
            }
          }
          return args;
        }
      }
    }
    return null;
  }

  static Map<String, dynamic> _toolSchema({
    required String name,
    required String description,
    Map<String, dynamic> properties = const {},
    List<String> required = const [],
  }) {
    return {
      'name': name,
      'description': description,
      'inputSchema': {
        'type': 'object',
        'properties': properties,
        if (required.isNotEmpty) 'required': required,
      },
    };
  }

  static String _sanitizeToolSegment(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');

  static Map<String, dynamic> _resultResponse(
    Object? id,
    Map<String, dynamic> result,
  ) => {
    'jsonrpc': '2.0',
    'id': id,
    'result': result,
  };

  static Map<String, dynamic> _errorResponse(
    Object? id,
    int code,
    String message,
  ) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };
}

/// `scout mcp` — Runs the stdio JSON-RPC MCP server.
class McpCommand extends SuiteCliCommand {
  final ScoutMcpServer Function() _serverFactory;

  McpCommand({required ScoutMcpServer Function() serverFactory})
      : _serverFactory = serverFactory;

  @override
  String get name => 'mcp';

  @override
  String get description =>
      'Run the stdio JSON-RPC MCP server exposing installed/running Scout Suite tools.';

  @override
  Future<int> run() async {
    final server = _serverFactory();
    await server.serveStdio();
    return SuiteExitCode.ok;
  }
}
