import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_suite_shared/network_suite_shared_core.dart';
import 'package:path/path.dart' as p;
import 'package:scout_launcher/cli/dispatcher.dart';
import 'package:scout_launcher/cli/scout_cli_runner.dart';
import 'package:scout_launcher/core/app_catalog_metadata.dart';
import 'package:scout_launcher/data/services/local_app_registry.dart';
import 'package:scout_launcher/main.dart';

void main() {
  late Directory tempDir;
  late String workerDir;
  late LocalAppRegistry registry;
  late SuiteRuntimeRegistry runtimeRegistry;
  late SharedDeviceDatabase deviceDb;
  late SharedFixturePowerDatabase fixtureDb;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('scout_cli_test_');
    SuitePaths.setDataDirOverride(tempDir.path);
    workerDir = p.join(tempDir.path, 'workers');
    await Directory(workerDir).create(recursive: true);

    registry = LocalAppRegistry(customBaseDir: tempDir.path);
    runtimeRegistry = SuiteRuntimeRegistry(dataDirOverride: tempDir.path);

    deviceDb = SharedDeviceDatabase();
    await deviceDb.init(dbPath: p.join(tempDir.path, 'shared_devices.db'));

    fixtureDb = SharedFixturePowerDatabase();
    await fixtureDb.init(dbPath: p.join(tempDir.path, 'fixture_power.db'));
  });

  tearDown(() async {
    deviceDb.close();
    fixtureDb.close();
    SuitePaths.setDataDirOverride(null);
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  ScoutCliRunner buildRunner({
    required StringBuffer outBuf,
    required StringBuffer errBuf,
    bool hasTerminal = false,
    WorkerProcessRunner? workerRunner,
    Map<String, String>? environment,
  }) {
    return ScoutCliRunner(
      registry: registry,
      runtimeRegistry: runtimeRegistry,
      deviceDatabase: deviceDb,
      fixtureDatabase: fixtureDb,
      workerRunner: workerRunner,
      workerDirOverride: workerDir,
      outSink: outBuf,
      errSink: errBuf,
      hasTerminal: hasTerminal,
      environment: environment ?? const {},
    );
  }

  group('Direct suite commands & output discipline', () {
    test('version --json returns valid SuiteCliEnvelope', () async {
      final outBuf = StringBuffer();
      final errBuf = StringBuffer();
      final runner = buildRunner(outBuf: outBuf, errBuf: errBuf);

      final code = await runner.run(['version', '--json']);

      expect(code, SuiteExitCode.ok);
      expect(errBuf.toString(), isEmpty);
      final payload = jsonDecode(outBuf.toString()) as Map<String, dynamic>;
      expect(payload['ok'], isTrue);
      expect(payload['appId'], SuiteMetadataConstants.appId);
      expect(payload['command'], 'version');
      expect(payload['data']['version'], SuiteMetadataConstants.currentVersion);
    });

    test('apps list renders table on TTY and JSON envelope when piped', () async {
      final ttyOut = StringBuffer();
      final ttyErr = StringBuffer();
      final ttyRunner = buildRunner(
        outBuf: ttyOut,
        errBuf: ttyErr,
        hasTerminal: true,
      );

      final ttyCode = await ttyRunner.run(['apps', 'list']);
      expect(ttyCode, SuiteExitCode.ok);
      expect(ttyOut.toString(), contains('arp-scout'));
      expect(ttyOut.toString(), contains('Port'));

      final jsonOut = StringBuffer();
      final jsonErr = StringBuffer();
      final jsonRunner = buildRunner(
        outBuf: jsonOut,
        errBuf: jsonErr,
        hasTerminal: false,
      );

      final jsonCode = await jsonRunner.run(['apps', 'list']);
      expect(jsonCode, SuiteExitCode.ok);
      final decoded = jsonDecode(jsonOut.toString()) as Map<String, dynamic>;
      expect(decoded['ok'], isTrue);
      expect(decoded['data']['count'], SuiteCatalogMetadata.catalog.length);
    });

    test('apps remove rejects without --yes and succeeds with --yes', () async {
      final installDir = Directory(p.join(tempDir.path, 'apps', 'arp-scout'));
      await installDir.create(recursive: true);
      final fakeExe = File(p.join(installDir.path, 'arp_scout'));
      await fakeExe.writeAsString('bin');

      registry.recordInstallation(
        InstalledAppRecord(
          appId: 'arp-scout',
          version: '1.0.0',
          installPath: installDir.path,
          executablePath: fakeExe.path,
          installedAt: DateTime.now().toUtc(),
        ),
      );

      final out1 = StringBuffer();
      final err1 = StringBuffer();
      final runner1 = buildRunner(outBuf: out1, errBuf: err1);
      final code1 = await runner1.run(['apps', 'remove', 'arp', '--json']);
      expect(code1, SuiteExitCode.permissionDenied);
      expect(jsonDecode(out1.toString())['error']['code'], 'CONFIRMATION_REQUIRED');
      expect(registry.loadRegistry()['arp-scout'], isNotNull);

      final out2 = StringBuffer();
      final err2 = StringBuffer();
      final runner2 = buildRunner(outBuf: out2, errBuf: err2);
      final code2 = await runner2.run([
        'apps',
        'remove',
        'arp',
        '--yes',
        '--json',
      ]);
      expect(code2, SuiteExitCode.ok);
      expect(registry.loadRegistry()['arp-scout'], isNull);
      expect(installDir.existsSync(), isFalse);
    });

    test('devices list, export, and import round-trip shared_devices.db', () async {
      final now = DateTime.now().toUtc();
      deviceDb.upsertDevice(
        SharedDevice(
          macAddress: 'AA:BB:CC:DD:EE:01',
          name: 'FOH Console',
          deviceType: 'console',
          vendor: 'DiGiCo',
          sourceApp: 'scout-launcher',
          createdAt: now,
          updatedAt: now,
        ),
      );

      final listOut = StringBuffer();
      final listErr = StringBuffer();
      final listCode = await buildRunner(
        outBuf: listOut,
        errBuf: listErr,
      ).run(['devices', 'list', '--json']);

      expect(listCode, SuiteExitCode.ok);
      final listJson = jsonDecode(listOut.toString()) as Map<String, dynamic>;
      expect(listJson['data']['count'], 1);

      final exportFile = p.join(tempDir.path, 'devices.json');
      final expOut = StringBuffer();
      final expCode = await buildRunner(
        outBuf: expOut,
        errBuf: StringBuffer(),
      ).run(['devices', 'export', '--format', 'json', '--out', exportFile]);
      expect(expCode, SuiteExitCode.ok);
      expect(File(exportFile).existsSync(), isTrue);

      deviceDb.deleteDevice('AA:BB:CC:DD:EE:01');
      expect(deviceDb.getDeviceCount(), 0);

      final impOut = StringBuffer();
      final impCode = await buildRunner(
        outBuf: impOut,
        errBuf: StringBuffer(),
      ).run(['devices', 'import', '--file', exportFile, '--json']);
      expect(impCode, SuiteExitCode.ok);
      expect(deviceDb.getDeviceCount(), 1);
    });

    test('fixtures list, export, and import round-trip fixture_power.db', () async {
      final now = DateTime.utc(2026, 12, 10, 12, 0);
      fixtureDb.upsertFixture(
        FixturePowerRecord(
          id: 'test-fixture-1',
          manufacturer: 'Robe',
          model: 'MegaPointe',
          mode: 'Standard',
          category: 'Moving Head',
          voltageBand: VoltageBand.v230To240,
          nominalVoltageV: 230.0,
          nominalFrequencyHz: 50.0,
          tags: const ['FOH'],
          createdAt: now,
          updatedAt: now,
        ),
      );

      final listOut = StringBuffer();
      final listCode = await buildRunner(
        outBuf: listOut,
        errBuf: StringBuffer(),
      ).run(['fixtures', 'list', '--json']);
      expect(listCode, SuiteExitCode.ok);
      final listJson = jsonDecode(listOut.toString()) as Map<String, dynamic>;
      expect(listJson['data']['count'], 1);

      final exportFile = p.join(tempDir.path, 'fixtures.json');
      final expCode = await buildRunner(
        outBuf: StringBuffer(),
        errBuf: StringBuffer(),
      ).run(['fixtures', 'export', '--format', 'json', '--out', exportFile]);
      expect(expCode, SuiteExitCode.ok);
      expect(File(exportFile).existsSync(), isTrue);

      fixtureDb.deleteFixture('test-fixture-1');
      expect(fixtureDb.getFixtureCount(), 0);

      final impCode = await buildRunner(
        outBuf: StringBuffer(),
        errBuf: StringBuffer(),
      ).run(['fixtures', 'import', '--file', exportFile, '--json']);
      expect(impCode, SuiteExitCode.ok);
      expect(fixtureDb.getFixtureCount(), 1);
    });

    test('status and capabilities commands return valid envelopes', () async {
      final statusOut = StringBuffer();
      final statusCode = await buildRunner(
        outBuf: statusOut,
        errBuf: StringBuffer(),
      ).run(['status', '--json']);
      expect(statusCode, SuiteExitCode.ok);
      final statusJson = jsonDecode(statusOut.toString()) as Map<String, dynamic>;
      expect(statusJson['ok'], isTrue);
      expect(statusJson['data']['running'], isA<List>());

      final capOut = StringBuffer();
      final capCode = await buildRunner(
        outBuf: capOut,
        errBuf: StringBuffer(),
      ).run(['capabilities', '--json']);
      expect(capCode, SuiteExitCode.ok);
      final capJson = jsonDecode(capOut.toString()) as Map<String, dynamic>;
      expect(capJson['ok'], isTrue);
      expect(
        (capJson['data']['apps'] as Map).containsKey(SuiteMetadataConstants.appId),
        isTrue,
      );
    });
  });

  group('Dynamic ScoutDispatcher', () {
    test('returns NOT_SUPPORTED (exit 5) when worker and server are absent', () async {
      final outBuf = StringBuffer();
      final errBuf = StringBuffer();
      final runner = buildRunner(outBuf: outBuf, errBuf: errBuf);

      final code = await runner.run(['arp', 'sweep', '--json']);

      expect(code, SuiteExitCode.missingDependency);
      final decoded = jsonDecode(outBuf.toString()) as Map<String, dynamic>;
      expect(decoded['ok'], isFalse);
      expect(decoded['error']['code'], 'NOT_SUPPORTED');
      expect(decoded['appId'], 'arp-scout');
    });

    test('dispatches to headless worker found via SCOUT_WORKER_DIR', () async {
      final workerName = Platform.isWindows ? 'arp_scout_cli.exe' : 'arp_scout_cli';
      final workerFile = File(p.join(workerDir, workerName));
      await workerFile.writeAsString('#!/bin/sh\necho ok\n');

      String? capturedPath;
      List<String>? capturedArgs;
      Map<String, String>? capturedEnv;

      final outBuf = StringBuffer();
      final errBuf = StringBuffer();
      final runner = buildRunner(
        outBuf: outBuf,
        errBuf: errBuf,
        workerRunner: (path, args, env) async {
          capturedPath = path;
          capturedArgs = args;
          capturedEnv = env;
          return WorkerInvocationResult(
            exitCode: SuiteExitCode.ok,
            stdoutText: jsonEncode({
              'ok': true,
              'appId': 'arp_scout',
              'command': 'sweep',
              'data': {'hostsFound': 3},
            }),
            stderrText: '',
          );
        },
      );

      final code = await runner.run([
        'arp',
        'sweep',
        '--subnet',
        '192.168.1.0/24',
        '--json',
      ]);

      expect(code, SuiteExitCode.ok);
      expect(capturedPath, workerFile.path);
      expect(
        capturedArgs,
        containsAllInOrder(['sweep', '--subnet', '192.168.1.0/24', '--json']),
      );
      expect(capturedEnv?[SuitePaths.dataDirEnvVar], tempDir.path);
      final decoded = jsonDecode(outBuf.toString()) as Map<String, dynamic>;
      expect(decoded['data']['hostsFound'], 3);
    });

    test('routes --connect and gui subcommands to live SuiteControlServer', () async {
      var shutdownCalled = false;
      String? lastAction;
      Map<String, dynamic>? lastParams;

      final mockServer = SuiteControlServer(
        appId: 'arp_scout',
        version: '2.0.0',
        port: 0,
        runtimeRegistry: runtimeRegistry,
        onStatus: () => {'appId': 'arp_scout', 'scanning': false},
        onResults: () => {'hosts': ['10.0.0.1']},
        onCapabilities: () => {'appId': 'arp_scout', 'actions': [{'name': 'sweep'}]},
        onAction: (action, params) async {
          lastAction = action;
          lastParams = params;
          return {'started': true, 'subnet': params['subnet']};
        },
        onShutdown: () {
          shutdownCalled = true;
        },
      );
      await mockServer.start();
      addTearDown(mockServer.stop);

      // 1. gui results
      final resOut = StringBuffer();
      final resCode = await buildRunner(
        outBuf: resOut,
        errBuf: StringBuffer(),
      ).run([
        '--connect',
        '--control-port',
        '${mockServer.boundPort}',
        'arp',
        'gui',
        'results',
        '--json',
      ]);
      expect(resCode, SuiteExitCode.ok);
      final resJson = jsonDecode(resOut.toString()) as Map<String, dynamic>;
      expect(resJson['ok'], isTrue);
      expect(resJson['data']['hosts'], ['10.0.0.1']);

      // 2. action forwarding with kebab-case flag conversion
      final actOut = StringBuffer();
      final actCode = await buildRunner(
        outBuf: actOut,
        errBuf: StringBuffer(),
      ).run([
        '--connect',
        '--control-port',
        '${mockServer.boundPort}',
        'arp',
        'sweep',
        '--subnet',
        '10.0.0.0/24',
        '--max-hops',
        '4',
        '--json',
      ]);
      expect(actCode, SuiteExitCode.ok);
      expect(lastAction, 'sweep');
      expect(lastParams?['subnet'], '10.0.0.0/24');
      expect(lastParams?['maxHops'], 4);

      // 3. gui shutdown
      final shutOut = StringBuffer();
      final shutCode = await buildRunner(
        outBuf: shutOut,
        errBuf: StringBuffer(),
      ).run([
        '--connect',
        '--control-port',
        '${mockServer.boundPort}',
        'arp',
        'gui',
        'shutdown',
        '--json',
      ]);
      expect(shutCode, SuiteExitCode.ok);
      expect(shutdownCalled, isTrue);
    });
  });

  group('ScoutMcpServer (scout mcp)', () {
    test('handles initialize, notifications, tools/list (with dynamic worker tools), and tools/call', () async {
      final workerName = Platform.isWindows ? 'arp_scout_cli.exe' : 'arp_scout_cli';
      await File(p.join(workerDir, workerName)).writeAsString('stub');

      final runner = buildRunner(
        outBuf: StringBuffer(),
        errBuf: StringBuffer(),
        workerRunner: (path, args, env) async {
          if (args.contains('capabilities')) {
            return WorkerInvocationResult(
              exitCode: SuiteExitCode.ok,
              stdoutText: jsonEncode({
                'ok': true,
                'appId': 'arp_scout',
                'data': {
                  'commands': [
                    {
                      'name': 'sweep',
                      'description': 'Sweep a subnet for ARP hosts.',
                      'options': [
                        {'name': 'subnet', 'type': 'option', 'mandatory': true},
                      ],
                    },
                  ],
                },
              }),
              stderrText: '',
            );
          }
          return WorkerInvocationResult(
            exitCode: SuiteExitCode.ok,
            stdoutText: jsonEncode({
              'ok': true,
              'appId': 'arp_scout',
              'command': 'sweep',
              'data': {'count': 2, 'args': args},
            }),
            stderrText: '',
          );
        },
      );

      final mcp = runner.createMcpServer();

      final initResp = await mcp.handleMessage({
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {},
      });
      expect(initResp?['result']['serverInfo']['name'], 'scout-mcp');

      final notifResp = await mcp.handleMessage({
        'jsonrpc': '2.0',
        'method': 'notifications/initialized',
      });
      expect(notifResp, isNull);

      final listResp = await mcp.handleMessage({
        'jsonrpc': '2.0',
        'id': 2,
        'method': 'tools/list',
      });
      final tools = (listResp?['result']['tools'] as List)
          .cast<Map<String, dynamic>>();
      final toolNames = tools.map((t) => t['name']).toList();
      expect(toolNames, contains('scout_status'));
      expect(toolNames, contains('scout_apps_list'));
      expect(toolNames, contains('scout_arp_sweep'));

      // Call built-in suite tool
      final appsCall = await mcp.handleMessage({
        'jsonrpc': '2.0',
        'id': 3,
        'method': 'tools/call',
        'params': {'name': 'scout_apps_list', 'arguments': {}},
      });
      expect(appsCall?['result']['isError'], isFalse);
      final appsText = appsCall?['result']['content'][0]['text'] as String;
      expect(jsonDecode(appsText)['ok'], isTrue);

      // Call dynamic worker tool
      final sweepCall = await mcp.handleMessage({
        'jsonrpc': '2.0',
        'id': 4,
        'method': 'tools/call',
        'params': {
          'name': 'scout_arp_sweep',
          'arguments': {'subnet': '10.10.0.0/24'},
        },
      });
      expect(sweepCall?['result']['isError'], isFalse);
      final sweepText = sweepCall?['result']['content'][0]['text'] as String;
      expect(jsonDecode(sweepText)['data']['count'], 2);
    });
  });

  group('LauncherStartupOptions & createLauncherControlServer', () {
    test('parses startup flags and SCOUT_CONTROL_TOKEN fallback', () {
      final parsed = LauncherStartupOptions.parse(
        [
          '--control-port',
          '44999',
          '--control-host',
          '127.0.0.1',
          '--no-control-server',
          '--data-dir',
          '/tmp/custom-scout',
        ],
        environment: {'SCOUT_CONTROL_TOKEN': 'secret-token'},
      );

      expect(parsed.controlPort, 44999);
      expect(parsed.controlHost, '127.0.0.1');
      expect(parsed.controlToken, 'secret-token');
      expect(parsed.disableControlServer, isTrue);
      expect(parsed.dataDir, '/tmp/custom-scout');
    });

    test('createLauncherControlServer serves /status, /capabilities, and actions', () async {
      final now = DateTime.now().toUtc();
      deviceDb.upsertDevice(
        SharedDevice(
          macAddress: '11:22:33:44:55:66',
          name: 'Lighting Switch',
          sourceApp: 'scout-launcher',
          createdAt: now,
          updatedAt: now,
        ),
      );

      final server = createLauncherControlServer(
        options: const LauncherStartupOptions(controlPort: 0),
        deviceDb: deviceDb,
        powerDb: fixtureDb,
        appRegistry: registry,
        runtimeRegistry: runtimeRegistry,
      );
      await server.start();
      addTearDown(server.stop);

      final client = SuiteControlClient(
        host: '127.0.0.1',
        port: server.boundPort!,
      );

      final status = await client.getStatus();
      expect(status.ok, isTrue);
      final statusData = status.data as Map<String, dynamic>;
      expect((statusData['counts'] as Map)['devices'], 1);

      final caps = await client.getCapabilities();
      expect(caps.ok, isTrue);
      final capsData = caps.data as Map<String, dynamic>;
      expect(capsData['defaultControlPort'], SuiteControlPorts.scoutLauncher);

      final listDevices = await client.invokeAction('list-devices', const {});
      expect(listDevices.ok, isTrue);
      final listData = listDevices.data as Map<String, dynamic>;
      expect(listData['count'], 1);

      final setTheme = await client.invokeAction('set-theme', {'mode': 'light'});
      expect(setTheme.ok, isTrue);
      expect(await deviceDb.getThemeMode(), 'light');
    });
  });
}
