import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:scout_launcher/core/app_theme.dart';
import 'package:scout_launcher/core/constants.dart';
import 'package:scout_launcher/data/repositories/device_repository.dart';
import 'package:scout_launcher/data/repositories/fixture_power_repository.dart';
import 'package:scout_launcher/data/repositories/suite_repository.dart';
import 'package:scout_launcher/data/services/app_installer_service.dart';
import 'package:scout_launcher/data/services/app_runner_service.dart';
import 'package:scout_launcher/data/services/dependency_service.dart';
import 'package:scout_launcher/data/services/device_export_service.dart';
import 'package:scout_launcher/data/services/fixture_power_export_service.dart';
import 'package:scout_launcher/data/services/github_service.dart';
import 'package:scout_launcher/data/services/launcher_self_update_service.dart';
import 'package:scout_launcher/data/services/linux_desktop_entry_service.dart';
import 'package:scout_launcher/data/services/local_app_registry.dart';
import 'package:scout_launcher/domain/models/dependency_info.dart';
import 'package:scout_launcher/domain/models/network_adapter_option.dart';
import 'package:scout_launcher/domain/models/release_info.dart';
import 'package:scout_launcher/domain/models/suite_app.dart';
import 'package:scout_launcher/ui/view_models/device_manager_view_model.dart';
import 'package:scout_launcher/ui/view_models/fixture_power_library_view_model.dart';
import 'package:scout_launcher/ui/view_models/launcher_view_model.dart';
import 'package:scout_launcher/ui/views/launcher_self_update_dialog.dart';
import 'package:network_suite_shared/network_suite_shared.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

class FakeHttpClient extends http.BaseClient {
  final Future<http.StreamedResponse> Function(http.BaseRequest request) handler;
  FakeHttpClient(this.handler);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => handler(request);
}

class RecordingRunnerService extends AppRunnerService {
  List<String>? lastArguments;

  @override
  Future<Process> launchApp({
    required String appId,
    required String executablePath,
    List<String> arguments = const [],
    void Function()? onExited,
  }) async {
    lastArguments = arguments;
    throw Exception('Simulated test execution');
  }
}

void main() {
  group('ReleaseInfo Asset Matching & Semantic Versioning', () {
    test('matches Windows zip asset on Windows platform', () {
      final release = ReleaseInfo(
        tagName: 'v1.0.0',
        name: 'Initial Release',
        publishedAt: DateTime.now(),
        body: 'Release notes',
        assets: const [
          ReleaseAsset(
            name: 'ARP-Scout_linux_x64.tar.gz',
            downloadUrl: 'https://github.com/.../linux.tar.gz',
            sizeBytes: 15000000,
            contentType: 'application/gzip',
          ),
          ReleaseAsset(
            name: 'ARP-Scout_windows_x64.zip',
            downloadUrl: 'https://github.com/.../windows.zip',
            sizeBytes: 18000000,
            contentType: 'application/zip',
          ),
          ReleaseAsset(
            name: 'ARP-Scout_macos.zip',
            downloadUrl: 'https://github.com/.../macos.zip',
            sizeBytes: 16000000,
            contentType: 'application/zip',
          ),
        ],
      );

      final asset = release.findAssetForCurrentPlatform();
      expect(asset, isNotNull);
      if (Platform.isWindows) {
        expect(asset!.name, 'ARP-Scout_windows_x64.zip');
      }
    });

    test('matches installer assets and prioritizes installer in findLauncherAssetForCurrentPlatform', () {
      final release = ReleaseInfo(
        tagName: 'v0.7.0.Beta',
        name: 'Release 0.7.0.Beta',
        publishedAt: DateTime.now(),
        body: 'Installer release',
        assets: const [
          ReleaseAsset(
            name: 'NetworkSuiteLauncher_windows_x64.zip',
            downloadUrl: 'https://github.com/.../windows.zip',
            sizeBytes: 15000000,
            contentType: 'application/zip',
          ),
          ReleaseAsset(
            name: 'NetworkSuiteLauncher_windows_x64_Setup.exe',
            downloadUrl: 'https://github.com/.../windows_Setup.exe',
            sizeBytes: 16000000,
            contentType: 'application/octet-stream',
          ),
          ReleaseAsset(
            name: 'NetworkSuiteLauncher_macos.zip',
            downloadUrl: 'https://github.com/.../macos.zip',
            sizeBytes: 14000000,
            contentType: 'application/zip',
          ),
          ReleaseAsset(
            name: 'NetworkSuiteLauncher_macos.dmg',
            downloadUrl: 'https://github.com/.../macos.dmg',
            sizeBytes: 15000000,
            contentType: 'application/octet-stream',
          ),
          ReleaseAsset(
            name: 'NetworkSuiteLauncher_linux_x64.tar.gz',
            downloadUrl: 'https://github.com/.../linux.tar.gz',
            sizeBytes: 13000000,
            contentType: 'application/gzip',
          ),
          ReleaseAsset(
            name: 'NetworkSuiteLauncher_linux_amd64.deb',
            downloadUrl: 'https://github.com/.../linux_amd64.deb',
            sizeBytes: 13500000,
            contentType: 'application/vnd.debian.binary-package',
          ),
        ],
      );

      final installer = release.findInstallerForCurrentPlatform();
      expect(installer, isNotNull);
      final preferred = release.findLauncherAssetForCurrentPlatform();
      expect(preferred, isNotNull);

      if (Platform.isWindows) {
        expect(installer!.name, 'NetworkSuiteLauncher_windows_x64_Setup.exe');
        expect(preferred!.name, 'NetworkSuiteLauncher_windows_x64_Setup.exe');
      } else if (Platform.isMacOS) {
        expect(installer!.name, 'NetworkSuiteLauncher_macos.dmg');
        expect(preferred!.name, 'NetworkSuiteLauncher_macos.dmg');
      } else if (Platform.isLinux) {
        expect(installer!.name, 'NetworkSuiteLauncher_linux_amd64.deb');
        expect(preferred!.name, 'NetworkSuiteLauncher_linux_amd64.deb');
      }
    });

    test('semantic version comparison handles v prefix and prevents downgrades', () {
      final release = ReleaseInfo(
        tagName: 'v1.2.0',
        name: 'Release 1.2.0',
        publishedAt: DateTime.now(),
        body: '',
        assets: const [],
      );

      expect(release.isNewerThan('v1.0.0'), isTrue);
      expect(release.isNewerThan('1.1.9'), isTrue);
      expect(release.isNewerThan('v1.2.0'), isFalse);
      expect(release.isNewerThan('1.2.0'), isFalse);
      expect(release.isNewerThan('v1.3.0'), isFalse);
    });
  });

  group('Manual PDF Discovery & Download', () {
    late Directory manualCacheDir;

    setUp(() {
      manualCacheDir = Directory.systemTemp.createTempSync('gh_manual_test_');
    });

    tearDown(() {
      try {
        manualCacheDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('resolveManualPdfUrl returns URL on 200 PDF HEAD and null on 404 or HTML', () async {
      const def = AppCatalogDefinition(
        id: 'net-design',
        name: 'Net Design',
        repoName: 'Net-Design',
        defaultExecutableName: 'net_design',
        category: 'Topology & Routing',
        summary: 'Network topology canvas',
        icon: Icons.account_tree,
      );

      final pdfClient = FakeHttpClient((request) async {
        expect(request.method, 'HEAD');
        expect(
          request.url.toString(),
          'https://raw.githubusercontent.com/Tom-McGuire/Net-Design/main/USER_MANUAL.pdf',
        );
        return http.StreamedResponse(
          const Stream.empty(),
          200,
          headers: {'content-type': 'application/pdf'},
        );
      });

      final serviceOk = GitHubService(
        client: pdfClient,
        customCacheDir: manualCacheDir.path,
      );
      final resolved = await serviceOk.resolveManualPdfUrl(def);
      expect(
        resolved,
        'https://raw.githubusercontent.com/Tom-McGuire/Net-Design/main/USER_MANUAL.pdf',
      );

      final htmlClient = FakeHttpClient((request) async {
        return http.StreamedResponse(
          const Stream.empty(),
          200,
          headers: {'content-type': 'text/html; charset=utf-8'},
        );
      });
      final serviceHtml = GitHubService(
        client: htmlClient,
        customCacheDir: manualCacheDir.path,
      );
      expect(await serviceHtml.resolveManualPdfUrl(def, forceRefresh: true), isNull);

      final missingClient = FakeHttpClient((request) async {
        return http.StreamedResponse(const Stream.empty(), 404);
      });
      final service404 = GitHubService(
        client: missingClient,
        customCacheDir: manualCacheDir.path,
      );
      expect(await service404.resolveManualPdfUrl(def, forceRefresh: true), isNull);
    });

    test('resolveManualPdfUrl prefers attached PDF release asset and downloadManualBytes fetches bytes', () async {
      const def = AppCatalogDefinition(
        id: 'net-design',
        name: 'Net Design',
        repoName: 'Net-Design',
        defaultExecutableName: 'net_design',
        category: 'Topology & Routing',
        summary: 'Network topology canvas',
        icon: Icons.account_tree,
      );

      final release = ReleaseInfo(
        tagName: 'v1.0.0',
        name: 'v1.0.0',
        publishedAt: DateTime(2026, 11, 21),
        body: '',
        assets: const [
          ReleaseAsset(
            name: 'Net-Design_windows_x64.zip',
            downloadUrl: 'https://github.com/Tom-McGuire/Net-Design/releases/download/v1.0.0/Net-Design_windows_x64.zip',
            sizeBytes: 1024,
            contentType: 'application/zip',
          ),
          ReleaseAsset(
            name: 'USER_MANUAL.pdf',
            downloadUrl: 'https://github.com/Tom-McGuire/Net-Design/releases/download/v1.0.0/USER_MANUAL.pdf',
            sizeBytes: 512,
            contentType: 'application/pdf',
          ),
        ],
      );

      final client = FakeHttpClient((request) async {
        expect(request.method, 'GET');
        return http.StreamedResponse(
          Stream.value(utf8.encode('%PDF-1.4\n')),
          200,
        );
      });

      final service = GitHubService(
        client: client,
        customCacheDir: manualCacheDir.path,
      );
      final url = await service.resolveManualPdfUrl(def, release: release);
      expect(
        url,
        'https://github.com/Tom-McGuire/Net-Design/releases/download/v1.0.0/USER_MANUAL.pdf',
      );

      final bytes = await service.downloadManualBytes(url!);
      expect(utf8.decode(bytes), '%PDF-1.4\n');
    });
  });

  group('GitHubService Caching & Rate Limiting', () {
    late Directory cacheTempDir;

    setUp(() {
      cacheTempDir = Directory.systemTemp.createTempSync('gh_cache_test_');
    });

    tearDown(() {
      try {
        cacheTempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('caches release response and avoids network request within TTL', () async {
      int requestCount = 0;
      final fakeClient = FakeHttpClient((request) async {
        requestCount++;
        final jsonStr = jsonEncode({
          'tag_name': 'v1.0.0',
          'name': 'Release 1.0.0',
          'published_at': '2026-11-01T12:00:00Z',
          'body': 'Initial release notes',
          'assets': [
            {
              'name': 'ARP-Scout_windows_x64.zip',
              'browser_download_url': 'https://github.com/Tom-McGuire/ARP-Scout/releases/download/v1.0.0/app.zip',
              'size': 12345,
              'content_type': 'application/zip',
            }
          ],
        });
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonStr)),
          200,
          headers: {'etag': 'W/"etag-test-123"'},
        );
      });

      final service = GitHubService(
        client: fakeClient,
        customCacheDir: cacheTempDir.path,
        cacheTtl: const Duration(minutes: 15),
      );

      // First call -> hits network
      final release1 = await service.fetchLatestRelease('ARP-Scout');
      expect(release1, isNotNull);
      expect(release1!.tagName, 'v1.0.0');
      expect(requestCount, 1);

      // Second call within TTL -> returns cached without network request
      final release2 = await service.fetchLatestRelease('ARP-Scout');
      expect(release2, isNotNull);
      expect(release2!.tagName, 'v1.0.0');
      expect(requestCount, 1); // requestCount did NOT increment!
    });

    test('sends If-None-Match ETag on forceRefresh and handles HTTP 304 gracefully', () async {
      String? sentIfNoneMatch;
      int requestCount = 0;

      final fakeClient = FakeHttpClient((request) async {
        requestCount++;
        sentIfNoneMatch = request.headers['if-none-match'];

        if (requestCount == 1) {
          final jsonStr = jsonEncode({
            'tag_name': 'v1.0.0',
            'name': 'Release 1.0.0',
            'published_at': '2026-11-01T12:00:00Z',
            'body': 'Initial notes',
            'assets': [],
          });
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonStr)),
            200,
            headers: {'etag': 'W/"etag-test-456"'},
          );
        } else {
          // Second request: return 304 Not Modified
          return http.StreamedResponse(
            const Stream.empty(),
            304,
            headers: {'etag': 'W/"etag-test-456"'},
          );
        }
      });

      final service = GitHubService(
        client: fakeClient,
        customCacheDir: cacheTempDir.path,
      );

      final r1 = await service.fetchLatestRelease('ARP-Scout');
      expect(r1, isNotNull);
      expect(requestCount, 1);
      expect(sentIfNoneMatch, isNull);

      // Force refresh -> should send ETag in If-None-Match header
      final r2 = await service.fetchLatestRelease('ARP-Scout', forceRefresh: true);
      expect(r2, isNotNull);
      expect(r2!.tagName, 'v1.0.0');
      expect(requestCount, 2);
      expect(sentIfNoneMatch, 'W/"etag-test-456"');
    });

    test('detects rate limit, parses reset timestamp, and serves cached data', () async {
      final resetEpochSec = DateTime.now().add(const Duration(minutes: 25)).millisecondsSinceEpoch ~/ 1000;

      int callIndex = 0;
      final fakeClient = FakeHttpClient((request) async {
        callIndex++;
        if (callIndex == 1) {
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode({
              'tag_name': 'v1.0.0',
              'name': 'Release 1.0.0',
              'published_at': '2026-11-01T12:00:00Z',
              'body': '',
              'assets': [],
            }))),
            200,
            headers: {'etag': 'W/"etag-abc"'},
          );
        } else {
          // Rate limited response
          return http.StreamedResponse(
            Stream.value(utf8.encode('{"message":"API rate limit exceeded"}')),
            403,
            headers: {
              'x-ratelimit-remaining': '0',
              'x-ratelimit-reset': resetEpochSec.toString(),
            },
          );
        }
      });

      final service = GitHubService(
        client: fakeClient,
        customCacheDir: cacheTempDir.path,
      );

      // Populate cache
      await service.fetchLatestRelease('ARP-Scout');
      expect(service.isRateLimited, isFalse);

      // Second call encounters rate limit
      final release = await service.fetchLatestRelease('ARP-Scout', forceRefresh: true);
      expect(service.isRateLimited, isTrue);
      expect(service.rateLimitResetTime, isNotNull);
      // Graceful fallback returns cached release!
      expect(release, isNotNull);
      expect(release!.tagName, 'v1.0.0');
    });

    test('persists cache to disk and restores it across instances', () async {
      final fakeClient = FakeHttpClient((request) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({
            'tag_name': 'v2.1.0',
            'name': 'Release 2.1.0',
            'published_at': '2026-11-01T12:00:00Z',
            'body': 'Persisted release notes',
            'assets': [],
          }))),
          200,
          headers: {'etag': 'W/"persisted-etag"'},
        );
      });

      final service1 = GitHubService(
        client: fakeClient,
        customCacheDir: cacheTempDir.path,
      );
      await service1.fetchLatestRelease('ARP-Scout');

      // Create a brand new instance pointing to same directory with a client that throws
      final throwingClient = FakeHttpClient((_) => throw StateError('Should not hit network'));
      final service2 = GitHubService(
        client: throwingClient,
        customCacheDir: cacheTempDir.path,
        cacheTtl: const Duration(minutes: 30),
      );

      // Should load from disk cache without throwing
      final restored = await service2.fetchLatestRelease('ARP-Scout');
      expect(restored, isNotNull);
      expect(restored!.tagName, 'v2.1.0');
      expect(service2.cache.containsKey('ARP-Scout'), isTrue);
    });
  });

  group('Security Controls: Installer & URL Validation', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('sec_test_');
    });

    tearDown(() {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('blocks Zip Slip path traversal entries during extraction', () {
      final archive = Archive();
      final payload = utf8.encode('malicious payload');
      archive.addFile(ArchiveFile('../escaped.exe', payload.length, payload));

      final zipBytes = ZipEncoder().encode(archive);
      final zipFile = File(p.join(tempDir.path, 'malicious.zip'));
      zipFile.writeAsBytesSync(zipBytes);

      final destDir = Directory(p.join(tempDir.path, 'target'));
      destDir.createSync(recursive: true);

      expect(
        () => AppInstallerService.extractArchiveSafely(zipFile.path, destDir.path),
        throwsA(isA<SecurityException>()),
      );
      expect(File(p.join(tempDir.path, 'escaped.exe')).existsSync(), isFalse);
    });

    test('verifies SHA-256 checksums accurately', () {
      final file = File(p.join(tempDir.path, 'binary.bin'));
      final content = utf8.encode('verified binary content');
      file.writeAsBytesSync(content);

      final expectedHex = sha256.convert(content).toString();

      expect(AppInstallerService.verifyFileSha256(file.path, expectedHex), isTrue);
      expect(AppInstallerService.verifyFileSha256(file.path, 'sha256:$expectedHex'), isTrue);
      expect(
        AppInstallerService.verifyFileSha256(
          file.path,
          'sha256:0000000000000000000000000000000000000000000000000000000000000000',
        ),
        isFalse,
      );
    });

    test('enforces HTTPS and trusted GitHub domains for downloads', () {
      expect(
        AppInstallerService.isTrustedDownloadUrl(
          'https://github.com/Tom-McGuire/ARP-Scout/releases/download/v1.0.0/ARP-Scout_windows_x64.zip',
        ),
        isTrue,
      );
      expect(
        AppInstallerService.isTrustedDownloadUrl(
          'https://objects.githubusercontent.com/github-production-release-asset/123',
        ),
        isTrue,
      );
      expect(
        AppInstallerService.isTrustedDownloadUrl(
          'http://github.com/Tom-McGuire/ARP-Scout/releases/download/v1.0.0/app.zip',
        ),
        isFalse,
      );
      expect(
        AppInstallerService.isTrustedDownloadUrl('https://evil.example.com/app.zip'),
        isFalse,
      );
    });

    test('rejects shell metacharacters and non-HTTPS schemes in openUrl validator', () {
      expect(
        LauncherSelfUpdateDialog.isValidExternalHttpsUrl(
          'https://github.com/Tom-McGuire/Net-App-Launcher/releases/tag/v1.0.1',
        ),
        isTrue,
      );
      expect(
        LauncherSelfUpdateDialog.isValidExternalHttpsUrl(
          'https://github.com/Tom-McGuire/Net-App-Launcher & calc.exe',
        ),
        isFalse,
      );
      expect(
        LauncherSelfUpdateDialog.isValidExternalHttpsUrl('javascript:alert(1)'),
        isFalse,
      );
    });
  });

  group('LocalAppRegistry', () {
    late Directory tempDir;
    late LocalAppRegistry registry;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('reg_test_');
      registry = LocalAppRegistry(customBaseDir: tempDir.path);
    });

    tearDown(() {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('records and retrieves app installations', () async {
      final record = InstalledAppRecord(
        appId: 'arp-scout',
        version: 'v1.0.0',
        installPath: tempDir.path,
        executablePath: '${tempDir.path}/arp_scout.exe',
        installedAt: DateTime.now(),
      );

      registry.recordInstallation(record);

      final loaded = registry.loadRegistry();
      expect(loaded.containsKey('arp-scout'), isTrue);
      expect(loaded['arp-scout']!.version, 'v1.0.0');

      await registry.removeInstallation('arp-scout', deleteFiles: false);
      final afterRemove = registry.loadRegistry();
      expect(afterRemove.containsKey('arp-scout'), isFalse);
    });

    test('rejects path traversal in appId', () {
      expect(() => registry.getAppInstallPath('../outside'), throwsArgumentError);
      expect(() => registry.getAppInstallPath('nested/app'), throwsArgumentError);
    });
  });

  group('DeviceExportService', () {
    test('exports to CSV and imports back without volatile IPs', () {
      final now = DateTime.now();
      final devices = [
        SharedDevice(
          macAddress: '00:1A:2B:3C:4D:5E',
          name: 'Core Switch',
          vendor: 'Cisco Systems, Inc.',
          deviceType: 'switch',
          notes: 'Server Room Rack 1',
          sourceApp: 'launcher',
          createdAt: now,
          updatedAt: now,
        ),
        SharedDevice(
          macAddress: 'F0:18:98:11:22:33',
          name: "Tom's MacBook Pro",
          vendor: 'Apple, Inc.',
          deviceType: 'pc',
          sourceApp: 'arp-scout',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final csv = DeviceExportService.exportToCsv(devices);
      expect(csv.contains('00:1A:2B:3C:4D:5E'), isTrue);
      expect(csv.contains('Core Switch'), isTrue);
      expect(csv.contains('IP Address'), isFalse); // No IP address column

      final imported = DeviceExportService.importFromCsv(csv);
      expect(imported.length, 2);
      expect(imported.first.macAddress, '00:1A:2B:3C:4D:5E');
      expect(imported.first.name, 'Core Switch');
      expect(imported.first.vendor, 'Cisco Systems, Inc.');
    });

    test('neutralizes CSV formula injection payloads and round-trips cleanly', () {
      final now = DateTime.now();
      final devices = [
        SharedDevice(
          macAddress: '00:1A:2B:3C:4D:5E',
          name: '=CMD|\' /C calc\'!A0',
          vendor: 'Cisco',
          deviceType: 'switch',
          notes: '@SUM(1+1)',
          sourceApp: 'arp-scout',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final csv = DeviceExportService.exportToCsv(devices);
      expect(csv.contains("'=CMD"), isTrue);
      expect(csv.contains("'@SUM"), isTrue);

      final imported = DeviceExportService.importFromCsv(csv);
      expect(imported.length, 1);
      expect(imported.first.name, '=CMD|\' /C calc\'!A0');
      expect(imported.first.notes, '@SUM(1+1)');
    });

    test('exports to JSON and imports back correctly', () {
      final now = DateTime.now();
      final devices = [
        SharedDevice(
          macAddress: 'B8:27:EB:01:02:03',
          name: 'Pi Hole DNS',
          vendor: 'Raspberry Pi Foundation',
          deviceType: 'iot',
          notes: 'DNS blocker',
          sourceApp: 'net-services',
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final jsonStr = DeviceExportService.exportToJson(devices);
      expect(jsonStr.contains('B8:27:EB:01:02:03'), isTrue);
      expect(jsonStr.contains('last_ip'), isFalse); // No IP property

      final imported = DeviceExportService.importFromJson(jsonStr);
      expect(imported.length, 1);
      expect(imported.first.macAddress, 'B8:27:EB:01:02:03');
      expect(imported.first.name, 'Pi Hole DNS');
      expect(imported.first.deviceType, 'iot');
    });

    test('throws FormatException on malformed or non-array JSON', () {
      expect(
        () => DeviceExportService.importFromJson('{not valid json'),
        throwsFormatException,
      );
      expect(
        () => DeviceExportService.importFromJson('{"not": "a list"}'),
        throwsFormatException,
      );
    });

    test('accurately identifies custom vs default MAC label names', () {
      final now = DateTime.now();
      final custom1 = SharedDevice(
        macAddress: '00:1A:2B:3C:4D:5E',
        name: 'Living Room Apple TV',
        sourceApp: 'test',
        createdAt: now,
        updatedAt: now,
      );
      final custom2 = SharedDevice(
        macAddress: '00:1A:2B:3C:4D:5E',
        name: 'Switch 1',
        sourceApp: 'test',
        createdAt: now,
        updatedAt: now,
      );
      final default1 = SharedDevice(
        macAddress: '00:1A:2B:3C:4D:5E',
        name: 'Device 00:1A:2B:3C:4D:5E',
        sourceApp: 'test',
        createdAt: now,
        updatedAt: now,
      );
      final default2 = SharedDevice(
        macAddress: '00:1A:2B:3C:4D:5E',
        name: '00:1A:2B:3C:4D:5E',
        sourceApp: 'test',
        createdAt: now,
        updatedAt: now,
      );
      final default3 = SharedDevice(
        macAddress: '00:1A:2B:3C:4D:5E',
        name: 'Unknown Device',
        sourceApp: 'test',
        createdAt: now,
        updatedAt: now,
      );

      expect(custom1.hasCustomName, isTrue);
      expect(custom2.hasCustomName, isTrue);
      expect(default1.hasCustomName, isFalse);
      expect(default2.hasCustomName, isFalse);
      expect(default3.hasCustomName, isFalse);
    });

    test('SharedDeviceDatabase theme mode defaults to dark and persists changes', () async {
      final db = SharedDeviceDatabase(
        customDb: sqlite3.openInMemory(),
        notifyThrottleDuration: Duration.zero,
      );
      expect(await db.getThemeMode(), 'dark');

      var notifications = 0;
      final sub = db.onDatabaseChanged.listen((_) => notifications++);

      await db.setThemeMode('light');
      expect(await db.getThemeMode(), 'light');
      await Future<void>.delayed(Duration.zero);
      await db.setThemeMode('dark');
      expect(await db.getThemeMode(), 'dark');
      await Future<void>.delayed(Duration.zero);
      expect(notifications, 2);

      await expectLater(db.setThemeMode('sepia'), throwsArgumentError);
      await sub.cancel();
      db.close();
    });

    test('SharedDeviceDatabase notifies when another process changes the theme', () async {
      final dir = Directory.systemTemp.createTempSync('suite_theme_sync_');
      final path = p.join(dir.path, 'shared_devices.db');
      final a = SharedDeviceDatabase();
      final b = SharedDeviceDatabase();
      addTearDown(() {
        a.close();
        b.close();
        dir.deleteSync(recursive: true);
      });
      await a.init(dbPath: path);
      await b.init(dbPath: path);

      final changed = Completer<void>();
      final sub = a.onDatabaseChanged.listen((_) {
        if (!changed.isCompleted) changed.complete();
      });

      await b.setThemeMode('light'); // separate connection == separate process
      await changed.future.timeout(const Duration(seconds: 5));
      expect(await a.getThemeMode(), 'light');
      await sub.cancel();
    });

    test('AppTheme resolves tokens against isDark', () {
      addTearDown(() => AppTheme.isDark = true);
      AppTheme.applyThemeMode('light');
      expect(AppTheme.isDark, isFalse);
      expect(AppTheme.themeMode, 'light');
      expect(AppTheme.scaffoldBackground, const Color(0xFFF3F4F6));
      expect(AppTheme.surface, const Color(0xFFFFFFFF));
      expect(AppTheme.textPrimary, const Color(0xFF111827));
      expect(AppTheme.lightTheme().brightness, Brightness.light);

      AppTheme.applyThemeMode('dark');
      expect(AppTheme.isDark, isTrue);
      expect(AppTheme.scaffoldBackground, const Color(0xFF141414));
      expect(AppTheme.darkTheme().brightness, Brightness.dark);
    });

    test('SharedDeviceDatabase filters default-named devices when hideDefaultNamed is true', () {
      final db = SharedDeviceDatabase(customDb: sqlite3.openInMemory());
      final now = DateTime.now();

      db.upsertDevice(SharedDevice(
        macAddress: '00:11:22:33:44:55',
        name: 'Core Router',
        sourceApp: 'test',
        createdAt: now,
        updatedAt: now,
      ));
      db.upsertDevice(SharedDevice(
        macAddress: 'AA:BB:CC:DD:EE:FF',
        name: 'Device AA:BB:CC:DD:EE:FF',
        sourceApp: 'test',
        createdAt: now,
        updatedAt: now,
      ));

      expect(db.getAllDevices(hideDefaultNamed: false).length, 2);
      final filtered = db.getAllDevices(hideDefaultNamed: true);
      expect(filtered.length, 1);
      expect(filtered.first.name, 'Core Router');
    });

    test('SharedDeviceDatabase supports updating device category and custom categories', () {
      final db = SharedDeviceDatabase(customDb: sqlite3.openInMemory());
      final now = DateTime.now();

      // 1. Insert a discovered device with default/inferred category
      db.upsertDevice(SharedDevice(
        macAddress: '00:11:22:33:44:55',
        name: 'Device 00:11:22:33:44:55',
        deviceType: 'other',
        sourceApp: 'arp-scout',
        createdAt: now,
        updatedAt: now,
      ));

      // 2. Change category to built-in 'router' and assign friendly name
      db.updateDeviceDetails(
        '00:11:22:33:44:55',
        name: 'Gateway Router',
        deviceType: 'router',
      );

      var updated = db.getDeviceByMac('00:11:22:33:44:55');
      expect(updated, isNotNull);
      expect(updated!.name, 'Gateway Router');
      expect(updated.deviceType, 'router');

      // 3. Create a custom category 'firewall'
      db.upsertCustomCategory(CustomDeviceCategory(
        id: 'firewall',
        label: 'Firewall / UTM',
        iconName: 'security',
        colorHex: '#FF5722',
        createdAt: now,
        updatedAt: now,
      ));

      final customCats = db.getCustomCategories();
      expect(customCats.length, 1);
      expect(customCats.first.id, 'firewall');
      expect(customCats.first.label, 'Firewall / UTM');

      // 4. Assign custom category to the device
      db.updateDeviceDetails(
        '00:11:22:33:44:55',
        deviceType: 'firewall',
      );

      updated = db.getDeviceByMac('00:11:22:33:44:55');
      expect(updated!.deviceType, 'firewall');

      // 5. Test UnifiedDeviceCategory resolution
      final unified = db.getUnifiedCategories();
      expect(unified.any((c) => c.key == 'firewall' && c.isCustom), isTrue);

      // 6. Delete custom category and ensure device falls back to 'other'
      db.deleteCustomCategory('firewall');
      expect(db.getCustomCategories(), isEmpty);
      updated = db.getDeviceByMac('00:11:22:33:44:55');
      expect(updated!.deviceType, 'other');
    });
  });

  group('SuiteApp & DependencyInfo Domain Models', () {
    const sampleDef = AppCatalogDefinition(
      id: 'test-app',
      name: 'Test App',
      repoName: 'Test-App',
      defaultExecutableName: 'test_app',
      category: 'Testing',
      summary: 'A test utility application.',
      icon: Icons.science,
    );

    test('SuiteApp canLaunch, hasUpdate, and copyWith logic', () {
      const app = SuiteApp(
        definition: sampleDef,
        status: AppStatus.notInstalled,
      );

      expect(app.id, 'test-app');
      expect(app.name, 'Test App');
      expect(app.category, 'Testing');
      expect(app.summary, 'A test utility application.');
      expect(app.canLaunch, isFalse);
      expect(app.hasUpdate, isFalse);

      final installedApp = app.copyWith(
        status: AppStatus.installed,
        executablePath: '/usr/bin/test_app',
        installedVersion: 'v1.0.0',
      );
      expect(installedApp.canLaunch, isTrue);
      expect(installedApp.hasUpdate, isFalse);

      final updateApp = installedApp.copyWith(status: AppStatus.updateAvailable);
      expect(updateApp.canLaunch, isTrue);
      expect(updateApp.hasUpdate, isTrue);
    });

    test('DependencyInfo copyWith logic', () {
      const dep = DependencyInfo(
        id: 'tshark',
        name: 'Wireshark / TShark',
        isInstalled: false,
        installCommand: 'winget install -e --id WiresharkFoundation.Wireshark',
      );

      expect(dep.isInstalled, isFalse);
      expect(dep.version, isNull);

      final resolved = dep.copyWith(
        isInstalled: true,
        version: 'TShark (Wireshark) 4.2.0',
      );
      expect(resolved.isInstalled, isTrue);
      expect(resolved.version, 'TShark (Wireshark) 4.2.0');
    });

    test('NetworkAdapterOption model, formatting, and equality', () async {
      const opt1 = NetworkAdapterOption(name: 'eth0', ipAddress: '192.168.1.100');
      const opt2 = NetworkAdapterOption(name: 'eth0', ipAddress: '192.168.1.100');
      const opt3 = NetworkAdapterOption(name: 'wlan0', ipAddress: '10.0.0.50');

      expect(opt1.displayLabel, 'eth0 (192.168.1.100)');
      expect(opt1.toString(), 'eth0 (192.168.1.100)');
      expect(opt1, equals(opt2));
      expect(opt1.hashCode, equals(opt2.hashCode));
      expect(opt1, isNot(equals(opt3)));

      final discovered = await NetworkAdapterOption.discoverAdapters();
      expect(discovered, isA<List<NetworkAdapterOption>>());
    });
  });

  group('LocalAppRegistry Executable Discovery', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('reg_exe_test_');
    });

    tearDown(() {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('finds exact executable matching fallbackName in directory root', () {
      final registry = LocalAppRegistry(customBaseDir: tempDir.path);
      final appDir = Directory(p.join(tempDir.path, 'apps', 'test-app'))..createSync(recursive: true);

      final binaryName = Platform.isWindows ? 'test_app.exe' : 'test_app';
      final binFile = File(p.join(appDir.path, binaryName))..writeAsStringSync('#!/bin/sh\nexit 0');

      final found = registry.findExecutableInDirectory(appDir.path, 'test_app');
      expect(found, isNotNull);
      expect(found, binFile.path);
    });

    test('finds executable in subdirectories while ignoring helper files', () {
      final registry = LocalAppRegistry(customBaseDir: tempDir.path);
      final subDir = Directory(p.join(tempDir.path, 'apps', 'test-app', 'bin'))..createSync(recursive: true);

      File(p.join(tempDir.path, 'apps', 'test-app', 'readme.txt')).writeAsStringSync('docs');
      File(p.join(tempDir.path, 'apps', 'test-app', 'unins000.exe')).writeAsStringSync('uninstaller');

      final binaryName = Platform.isWindows ? 'test_app.exe' : 'test_app';
      final binFile = File(p.join(subDir.path, binaryName))..writeAsStringSync('binary');

      final found = registry.findExecutableInDirectory(p.join(tempDir.path, 'apps', 'test-app'), 'test_app');
      expect(found, isNotNull);
      expect(found, binFile.path);
    });

    test('manages installation records, paths, and deletion', () async {
      final registry = LocalAppRegistry(customBaseDir: tempDir.path);

      expect(registry.loadRegistry().containsKey('sample-app'), isFalse);
      expect(registry.getAppInstallPath('sample-app'), contains('sample-app'));

      final appDir = Directory(registry.getAppInstallPath('sample-app'))..createSync(recursive: true);
      final binPath = p.join(appDir.path, 'sample_app');
      File(binPath).writeAsStringSync('executable');

      expect(LocalAppRegistry.executableExists(binPath), isTrue);
      expect(LocalAppRegistry.executableExists('/does/not/exist'), isFalse);
      expect(LocalAppRegistry.executableExists(null), isFalse);

      // Record installation
      registry.recordInstallation(InstalledAppRecord(
        appId: 'sample-app',
        version: 'v2.1.0',
        installPath: appDir.path,
        executablePath: binPath,
        installedAt: DateTime.now(),
      ));

      var records = registry.loadRegistry();
      expect(records.containsKey('sample-app'), isTrue);
      expect(records['sample-app']?.version, 'v2.1.0');

      // Remove installation keeping files
      await registry.removeInstallation('sample-app', deleteFiles: false);
      expect(registry.loadRegistry().containsKey('sample-app'), isFalse);
      expect(appDir.existsSync(), isTrue);

      // Record again and remove with deleteFiles: true
      registry.recordInstallation(InstalledAppRecord(
        appId: 'sample-app',
        version: 'v2.1.0',
        installPath: appDir.path,
        executablePath: binPath,
        installedAt: DateTime.now(),
      ));
      await registry.removeInstallation('sample-app', deleteFiles: true);
      expect(appDir.existsSync(), isFalse);
    });
  });

  group('AppRunnerService Process Management', () {
    test('reports not running for unknown app and throws for missing binary', () async {
      final runner = AppRunnerService();
      expect(runner.isAppRunning('non-existent'), isFalse);

      expect(
        () => runner.launchApp(appId: 'non-existent', executablePath: '/does/not/exist/bin'),
        throwsA(isA<Exception>()),
      );

      // terminateApp does not throw on unknown appId
      await runner.terminateApp('non-existent');
    });
  });

  group('DependencyService CLI Resolution', () {
    test('correctly identifies standard platform binaries or missing commands', () async {
      final depService = DependencyService();

      // Check standard POSIX binary (or 'cmd' on Windows)
      final existingBin = Platform.isWindows ? 'cmd' : 'sh';
      final result = await depService.checkDependency(
        id: existingBin,
        name: 'Shell',
        installCommand: 'builtin',
      );

      expect(result.id, existingBin);
      expect(result.isInstalled, isTrue);

      // Check non-existent command
      final missingResult = await depService.checkDependency(
        id: 'non_existent_command_12345_xyz',
        name: 'Missing Tool',
        installCommand: 'install it',
      );

      expect(missingResult.isInstalled, isFalse);
      expect(missingResult.version, isNull);
    });

    test('delegates tshark/dumpcap/tcpdump checks to CaptureBinaryLocator', () async {
      final locator = CaptureBinaryLocator(
        isWindows: true,
        isLinux: false,
        isMacOS: false,
        environment: const {
          'ProgramFiles': r'C:\Program Files',
          'SystemRoot': r'C:\Windows',
        },
        fileExists: (path) =>
            path == r'C:\Program Files\Wireshark\tshark.exe' ||
            path == r'C:\Windows\System32\Npcap\wpcap.dll',
        processRunner: (executable, args) async {
          if (executable == r'C:\Program Files\Wireshark\tshark.exe' &&
              args.contains('-v')) {
            return ProcessResult(0, 0, 'TShark (Wireshark) 4.4.0\n', '');
          }
          if (executable == 'sc' && args.contains('npcap')) {
            return ProcessResult(0, 0, 'STATE : 4 RUNNING\n', '');
          }
          return ProcessResult(0, 1, '', 'not found');
        },
      );

      final depService = DependencyService(captureLocator: locator);

      final tsharkInfo = await depService.checkDependency(
        id: 'tshark',
        name: 'Wireshark / TShark',
        installCommand: 'winget install -e --id WiresharkFoundation.Wireshark',
      );
      expect(tsharkInfo.isInstalled, isTrue);
      expect(tsharkInfo.version, 'TShark (Wireshark) 4.4.0');

      final dumpcapInfo = await depService.checkDependency(
        id: 'dumpcap',
        name: 'Dumpcap',
        installCommand: 'winget install -e --id WiresharkFoundation.Wireshark',
      );
      expect(dumpcapInfo.isInstalled, isFalse);
      expect(dumpcapInfo.version, isNull);

      final tcpdumpInfo = await depService.checkDependency(
        id: 'tcpdump',
        name: 'tcpdump',
        installCommand: 'sudo apt install -y tcpdump',
      );
      expect(tcpdumpInfo.isInstalled, isFalse);

      final perm = await depService.checkCapturePermissions(CaptureTool.tshark);
      expect(perm.canCapture, isTrue);
      expect(perm.binaryPath, r'C:\Program Files\Wireshark\tshark.exe');
    });
  });

  group('SuiteRepository App Status & Lifecycle Coordination', () {
    late Directory tempDir;
    late LocalAppRegistry registry;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('suite_repo_test_');
      registry = LocalAppRegistry(customBaseDir: tempDir.path);
    });

    tearDown(() {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('resolves app statuses correctly between GitHub releases and local disk installations', () async {
      // 1. Simulate an installed app 'arp-scout' at version v1.0.0
      final arpBin = File(p.join(tempDir.path, 'apps', 'arp-scout', Platform.isWindows ? 'arp_scout.exe' : 'arp_scout'))
        ..createSync(recursive: true)
        ..writeAsStringSync('binary');

      registry.recordInstallation(InstalledAppRecord(
        appId: 'arp-scout',
        version: 'v1.0.0',
        installPath: p.dirname(arpBin.path),
        executablePath: arpBin.path,
        installedAt: DateTime.now(),
      ));

      // 2. Mock GitHub responses:
      // - 'ARP-Scout' has a newer release v1.2.0 (triggers updateAvailable)
      // - 'packet-inspector' has v1.0.0 (not installed locally -> notInstalled)
      // - Other repos return 404 (unreleased)
      final fakeClient = FakeHttpClient((request) async {
        if (request.url.path.contains('ARP-Scout')) {
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode({
              'tag_name': 'v1.2.0',
              'name': 'v1.2.0 Release',
              'published_at': '2026-11-01T12:00:00Z',
              'body': 'Notes',
              'assets': [],
            }))),
            200,
          );
        } else if (request.url.path.contains('Packet-Inspector')) {
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonEncode({
              'tag_name': 'v1.0.0',
              'name': 'v1.0.0 Release',
              'published_at': '2026-11-01T12:00:00Z',
              'body': 'Notes',
              'assets': [],
            }))),
            200,
          );
        }
        return http.StreamedResponse(const Stream.empty(), 404);
      });

      final gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      final repo = SuiteRepository(
        gitHubService: gh,
        registry: registry,
      );

      final apps = await repo.loadSuiteApps(includeUnreleased: false);

      // Only published or installed apps should appear
      expect(apps.any((a) => a.id == 'arp-scout'), isTrue);
      expect(apps.any((a) => a.id == 'packet-scout'), isTrue);

      final arpApp = apps.firstWhere((a) => a.id == 'arp-scout');
      expect(arpApp.status, AppStatus.updateAvailable);
      expect(arpApp.installedVersion, 'v1.0.0');
      expect(arpApp.latestRelease?.tagName, 'v1.2.0');
      expect(arpApp.canLaunch, isTrue);

      final packetApp = apps.firstWhere((a) => a.id == 'packet-scout');
      expect(packetApp.status, AppStatus.notInstalled);
      expect(packetApp.canLaunch, isFalse);

      // When includeUnreleased: true, all catalog apps appear
      final allApps = await repo.loadSuiteApps(includeUnreleased: true);
      expect(allApps.length, SuiteConstants.catalog.length);
    });

    test('installApp throws when app has no release, launchApp throws when binary missing', () async {
      final repo = SuiteRepository(registry: registry);

      const unreleasedApp = SuiteApp(
        definition: AppCatalogDefinition(
          id: 'test',
          name: 'Test',
          repoName: 'Test',
          defaultExecutableName: 'test',
          category: 'General',
          summary: 'Summary',
          icon: Icons.science,
        ),
        status: AppStatus.notInstalled,
        latestRelease: null,
      );

      expect(
        () => repo.installApp(app: unreleasedApp, onProgress: (_, _, _) {}),
        throwsA(isA<Exception>()),
      );

      expect(
        () => repo.launchApp(unreleasedApp),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('LauncherViewModel Search, Filter, and Tab State', () {
    late Directory tempDir;
    late LocalAppRegistry registry;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('vm_test_');
      registry = LocalAppRegistry(customBaseDir: tempDir.path);
    });

    tearDown(() {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('manages tabs, category filtering, search queries, and cooldown descriptions', () async {
      final fakeClient = FakeHttpClient((request) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({
            'tag_name': 'v1.0.0',
            'name': 'v1.0.0',
            'published_at': '2026-11-01T12:00:00Z',
            'body': 'Notes',
            'assets': [],
          }))),
          200,
        );
      });

      final gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      final repo = SuiteRepository(gitHubService: gh, registry: registry);
      final vm = LauncherViewModel(repository: repo);

      await vm.loadApps();

      // Tab switching
      expect(vm.selectedTabIndex, 0);
      vm.switchTab(1);
      expect(vm.selectedTabIndex, 1);
      vm.switchTab(0);

      // Available categories includes 'All'
      expect(vm.availableCategories.contains('All'), isTrue);

      // Filtering by category
      vm.setSelectedCategory('Discovery & Topology');
      expect(vm.selectedCategory, 'Discovery & Topology');
      for (final a in vm.filteredApps) {
        expect(a.category, 'Discovery & Topology');
      }

      vm.setSelectedCategory('All');

      // Search query filtering
      vm.setSearchQuery('packet');
      expect(vm.filteredApps.any((a) => a.name.toLowerCase().contains('packet')), isTrue);
      vm.setSearchQuery('');

      // Toggle unreleased
      final prevCount = vm.apps.length;
      vm.toggleShowUnreleased();
      expect(vm.showUnreleased, isTrue);
      expect(vm.apps.length, greaterThanOrEqualTo(prevCount));
    });
  });

  group('Scout Rebrand Dual Legacy/New Support', () {
    late Directory tempDir;
    late LocalAppRegistry registry;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('scout_rebrand_test_');
      registry = LocalAppRegistry(customBaseDir: tempDir.path);
    });

    tearDown(() {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('catalog includes all 7 rebranded Scout apps with legacy metadata', () {
      final expected = {
        'packet-scout': ('Packet-Inspector', 'packet-inspector', 'packet_inspector'),
        'service-scout': ('Net-Services', 'net-services', 'net_services'),
        'syslog-scout': ('Syslog-Server', 'syslog-server', 'syslog_server'),
        'bench-scout': ('Net-Bench', 'net-bench', 'net_bench'),
        'multicast-scout': ('IGMP-Tester', 'igmp-tester', 'igmp_tester'),
        'route-scout': ('Net-Route-Scout', 'net-route-scout', 'net_route_scout'),
        'design-scout': ('Net-Design', 'net-design', 'net_design'),
      };

      for (final entry in expected.entries) {
        final def = SuiteConstants.catalog.firstWhere((c) => c.id == entry.key);
        expect(def.legacyRepoName, entry.value.$1);
        expect(def.legacyId, entry.value.$2);
        expect(def.legacyExecutableName, entry.value.$3);
      }
    });

    test('fetchAllPublicReleases falls back to legacyRepoName when repoName returns 404', () async {
      const def = AppCatalogDefinition(
        id: 'packet-scout',
        name: 'Packet Scout',
        repoName: 'Packet-Scout',
        defaultExecutableName: 'packet_scout',
        legacyId: 'packet-inspector',
        legacyRepoName: 'Packet-Inspector',
        legacyExecutableName: 'packet_inspector',
        category: 'Packet Analysis',
        summary: 'Packet decoder',
        icon: Icons.analytics,
      );

      final requestedPaths = <String>[];
      final fakeClient = FakeHttpClient((request) async {
        requestedPaths.add(request.url.path);
        if (request.url.path.contains('/Packet-Scout/')) {
          return http.StreamedResponse(const Stream.empty(), 404);
        }
        if (request.url.path.contains('/Packet-Inspector/')) {
          final jsonStr = jsonEncode({
            'tag_name': 'v0.6.0.Beta',
            'name': 'v0.6.0.Beta',
            'published_at': '2026-11-20T12:00:00Z',
            'body': 'Legacy repo release',
            'assets': const [],
          });
          return http.StreamedResponse(
            Stream.value(utf8.encode(jsonStr)),
            200,
          );
        }
        return http.StreamedResponse(const Stream.empty(), 404);
      });

      final gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      final releases = await gh.fetchAllPublicReleases([def]);

      expect(releases.containsKey('packet-scout'), isTrue);
      expect(releases['packet-scout']!.tagName, 'v0.6.0.Beta');
      expect(requestedPaths.any((p) => p.contains('/Packet-Scout/')), isTrue);
      expect(requestedPaths.any((p) => p.contains('/Packet-Inspector/')), isTrue);
    });

    test('findExecutableInDirectoryCandidates resolves both new and legacy executable names', () {
      final appDir = Directory(p.join(tempDir.path, 'apps', 'packet-scout'))
        ..createSync(recursive: true);

      final legacyBinName =
          Platform.isWindows ? 'packet_inspector.exe' : 'packet_inspector';
      final legacyBin = File(p.join(appDir.path, legacyBinName))
        ..writeAsStringSync('legacy-bin');

      final foundLegacy = registry.findExecutableInDirectoryCandidates(
        appDir.path,
        const ['packet_scout', 'packet_inspector'],
      );
      expect(foundLegacy, legacyBin.path);

      final newBinName =
          Platform.isWindows ? 'packet_scout.exe' : 'packet_scout';
      final newBin = File(p.join(appDir.path, newBinName))
        ..writeAsStringSync('new-bin');

      final foundNew = registry.findExecutableInDirectoryCandidates(
        appDir.path,
        const ['packet_scout', 'packet_inspector'],
      );
      expect(foundNew, newBin.path);
    });

    test('SuiteRepository detects legacyId installation and cleans it up on uninstall', () async {
      final legacyDir = Directory(registry.getAppInstallPath('packet-inspector'))
        ..createSync(recursive: true);
      final legacyExe = File(
        p.join(
          legacyDir.path,
          Platform.isWindows ? 'packet_inspector.exe' : 'packet_inspector',
        ),
      )..writeAsStringSync('binary');

      registry.recordInstallation(
        InstalledAppRecord(
          appId: 'packet-inspector',
          version: 'v0.5.0.Beta',
          installPath: legacyDir.path,
          executablePath: legacyExe.path,
          installedAt: DateTime(2026, 11, 1),
        ),
      );

      final fakeClient = FakeHttpClient((request) async {
        if (request.url.path.contains('/Packet-Scout/releases/latest')) {
          final jsonStr = jsonEncode({
            'tag_name': 'v0.7.0.Beta',
            'name': 'v0.7.0.Beta',
            'published_at': '2026-11-29T12:00:00Z',
            'body': 'Rebranded release',
            'assets': const [],
          });
          return http.StreamedResponse(Stream.value(utf8.encode(jsonStr)), 200);
        }
        return http.StreamedResponse(const Stream.empty(), 404);
      });

      final gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      final repo = SuiteRepository(gitHubService: gh, registry: registry);

      final apps = await repo.loadSuiteApps(includeUnreleased: true);
      final packetScout = apps.firstWhere((a) => a.id == 'packet-scout');

      expect(packetScout.installedVersion, 'v0.5.0.Beta');
      expect(packetScout.executablePath, legacyExe.path);
      expect(packetScout.status, AppStatus.updateAvailable);

      await repo.uninstallApp('packet-scout');
      expect(registry.loadRegistry().containsKey('packet-inspector'), isFalse);
      expect(legacyDir.existsSync(), isFalse);
    });

    test('rateLimitResetDescription handles negative, seconds, and minutes formats', () async {
      final nowEpoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;

      // Null case
      var fakeClient = FakeHttpClient((_) async => http.StreamedResponse(const Stream.empty(), 404));
      var gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      var repo = SuiteRepository(gitHubService: gh, registry: registry);
      var vm = LauncherViewModel(repository: repo);
      expect(vm.rateLimitResetDescription, isNull);

      // Momentarily (past reset)
      fakeClient = FakeHttpClient((_) async => http.StreamedResponse(
        Stream.value(utf8.encode('{}')),
        403,
        headers: {
          'x-ratelimit-remaining': '0',
          'x-ratelimit-reset': '${nowEpoch - 10}',
        },
      ));
      gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      repo = SuiteRepository(gitHubService: gh, registry: registry);
      vm = LauncherViewModel(repository: repo);
      await gh.fetchLatestRelease('repo1');
      expect(vm.rateLimitResetDescription, 'Resets momentarily');

      // Seconds (< 60s)
      fakeClient = FakeHttpClient((_) async => http.StreamedResponse(
        Stream.value(utf8.encode('{}')),
        403,
        headers: {
          'x-ratelimit-remaining': '0',
          'x-ratelimit-reset': '${nowEpoch + 45}',
        },
      ));
      gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      repo = SuiteRepository(gitHubService: gh, registry: registry);
      vm = LauncherViewModel(repository: repo);
      await gh.fetchLatestRelease('repo2');
      expect(vm.rateLimitResetDescription, contains('Resets in '));
      expect(vm.rateLimitResetDescription, contains('s (at '));

      // Minutes (> 60s)
      fakeClient = FakeHttpClient((_) async => http.StreamedResponse(
        Stream.value(utf8.encode('{}')),
        403,
        headers: {
          'x-ratelimit-remaining': '0',
          'x-ratelimit-reset': '${nowEpoch + 600}',
        },
      ));
      gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      repo = SuiteRepository(gitHubService: gh, registry: registry);
      vm = LauncherViewModel(repository: repo);
      await gh.fetchLatestRelease('repo3');
      expect(vm.rateLimitResetDescription, contains('Resets in '));
      expect(vm.rateLimitResetDescription, contains('m (at '));
    });

    test('LauncherViewModel installOrUpdate and launch handling', () async {
      final fakeClient = FakeHttpClient((request) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({
            'tag_name': 'v1.0.0',
            'name': 'v1.0.0',
            'published_at': '2026-11-01T12:00:00Z',
            'body': '',
            'assets': [],
          }))),
          200,
        );
      });

      final gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      final repo = SuiteRepository(gitHubService: gh, registry: registry);
      final vm = LauncherViewModel(repository: repo);
      await vm.loadApps();

      final app = vm.apps.first;
      // Calling installOrUpdate with no matching asset throws and updates error status
      await vm.installOrUpdate(app);
      expect(vm.errorMessage, contains('No compatible release binary found'));
      final failedApp = vm.apps.firstWhere((a) => a.id == app.id);
      expect(failedApp.status, AppStatus.error);

      // Launching app without valid executable throws and updates error message
      await vm.launch(app);
      expect(vm.errorMessage, isNotNull);
    });

    test('uninstall resets app state and removes unreleased items', () async {
      final fakeClient = FakeHttpClient((request) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({
            'tag_name': 'v1.0.0',
            'name': 'v1.0.0',
            'published_at': '2026-11-01T12:00:00Z',
            'body': '',
            'assets': [],
          }))),
          200,
        );
      });

      final gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      final repo = SuiteRepository(gitHubService: gh, registry: registry);
      final vm = LauncherViewModel(repository: repo);

      await vm.loadApps();

      final installedApp = vm.apps.first.copyWith(
        status: AppStatus.installed,
        executablePath: '/dummy/bin',
      );

      await vm.uninstall(installedApp);
      final resetApp = vm.apps.firstWhere((a) => a.id == installedApp.id);
      expect(resetApp.status, AppStatus.notInstalled);
      expect(resetApp.executablePath, isNull);
    });

    test('LauncherViewModel manages network adapter selection and passes arguments on launch', () async {
      final fakeClient = FakeHttpClient((request) async {
        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({
            'tag_name': 'v1.0.0',
            'name': 'v1.0.0',
            'published_at': '2026-11-01T12:00:00Z',
            'body': '',
            'assets': [],
          }))),
          200,
        );
      });

      final recordingRunner = RecordingRunnerService();
      final gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      final repo = SuiteRepository(
        gitHubService: gh,
        registry: registry,
        runnerService: recordingRunner,
      );
      final vm = LauncherViewModel(repository: repo);

      const eth0 = NetworkAdapterOption(name: 'eth0', ipAddress: '192.168.1.10');
      const wlan0 = NetworkAdapterOption(name: 'wlan0', ipAddress: '10.0.0.5');

      // Refresh with mock list
      await vm.refreshAdapters(discoverFn: () async => [eth0, wlan0]);
      expect(vm.adapters.length, 2);
      expect(vm.selectedAdapter, eth0); // Defaults to first

      // User selects wlan0
      vm.setSelectedAdapter(wlan0);
      expect(vm.selectedAdapter, wlan0);

      // Refresh retaining wlan0
      await vm.refreshAdapters(discoverFn: () async => [eth0, wlan0]);
      expect(vm.selectedAdapter, wlan0);

      // Refresh when wlan0 removed falls back to first
      await vm.refreshAdapters(discoverFn: () async => [eth0]);
      expect(vm.selectedAdapter, eth0);

      // User selects App Default (None)
      vm.setSelectedAdapter(null);
      expect(vm.selectedAdapter, isNull);

      // Refresh retains null because user explicitly selected null
      await vm.refreshAdapters(discoverFn: () async => [eth0, wlan0]);
      expect(vm.selectedAdapter, isNull);

      // Verify launch with adapter arguments
      vm.setSelectedAdapter(wlan0);
      final binFile = File(p.join(tempDir.path, 'mock_bin'))..createSync();
      final testApp = SuiteApp(
        definition: SuiteConstants.catalog.first,
        status: AppStatus.installed,
        executablePath: binFile.path,
      );

      await vm.launch(testApp);
      expect(recordingRunner.lastArguments, ['--adapter-ip', '10.0.0.5', '--adapter-name', 'wlan0']);

      // Launch with null adapter passes no arguments
      vm.setSelectedAdapter(null);
      await vm.launch(testApp);
      expect(recordingRunner.lastArguments, isEmpty);
    });
  });

  group('DeviceRepository Direct Operations', () {
    test('initializes, counts, exports, updates and deletes devices', () async {
      final db = SharedDeviceDatabase(customDb: sqlite3.openInMemory());
      final repo = DeviceRepository(database: db);

      await repo.init();
      expect(repo.getDeviceCount(), 0);

      final now = DateTime.now();
      repo.upsertDevice(SharedDevice(
        macAddress: '00:11:22:33:44:55',
        name: 'Device A',
        deviceType: 'pc',
        sourceApp: 'test',
        createdAt: now,
        updatedAt: now,
      ));

      expect(repo.getDeviceCount(), 1);
      final dev = repo.getDeviceByMac('00:11:22:33:44:55');
      expect(dev, isNotNull);
      expect(dev!.name, 'Device A');

      repo.updateDeviceName('00:11:22:33:44:55', 'Workstation A');
      expect(repo.getDeviceByMac('00:11:22:33:44:55')!.name, 'Workstation A');

      // Export
      final csv = repo.exportToCsv();
      expect(csv.contains('Workstation A'), isTrue);
      final jsonStr = repo.exportToJson();
      expect(jsonStr.contains('Workstation A'), isTrue);

      // Import batch
      repo.importDevices([
        SharedDevice(
          macAddress: 'AA:BB:CC:DD:EE:FF',
          name: 'Device B',
          sourceApp: 'import',
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      expect(repo.getDeviceCount(), 2);

      // Delete single
      repo.deleteDevice('00:11:22:33:44:55');
      expect(repo.getDeviceCount(), 1);
      expect(repo.getDeviceByMac('00:11:22:33:44:55'), isNull);

      // Batch Delete
      repo.upsertDevice(SharedDevice(
        macAddress: '11:22:33:44:55:66',
        name: 'Batch 1',
        sourceApp: 'test',
        createdAt: now,
        updatedAt: now,
      ));
      repo.upsertDevice(SharedDevice(
        macAddress: '22:33:44:55:66:77',
        name: 'Batch 2',
        sourceApp: 'test',
        createdAt: now,
        updatedAt: now,
      ));
      expect(repo.getDeviceCount(), 3);

      repo.deleteDevices(['11:22:33:44:55:66', '22:33:44:55:66:77']);
      expect(repo.getDeviceCount(), 1);
      expect(repo.getDeviceByMac('11:22:33:44:55:66'), isNull);
      expect(repo.getDeviceByMac('22:33:44:55:66:77'), isNull);
    });
  });

  group('DeviceManagerViewModel Operations & Workflow', () {
    test('handles sorting, search filtering, device selection, and import/export', () async {
      final db = SharedDeviceDatabase(customDb: sqlite3.openInMemory());
      final repo = DeviceRepository(database: db);
      final vm = DeviceManagerViewModel(
        repository: repo,
        searchDebounce: Duration.zero,
      );
      addTearDown(vm.dispose);

      // Wait briefly for init to settle
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(vm.totalCount, 0);

      // Add device
      vm.addDevice(
        rawMac: '00:11:22:33:44:55',
        name: 'Office Switch',
        category: 'switch',
        vendor: 'Cisco',
        notes: 'Floor 1',
      );

      expect(vm.devices.length, 1);
      expect(vm.devices.first.name, 'Office Switch');

      // Select device
      vm.selectDevice(vm.devices.first);
      expect(vm.selectedDevice, isNotNull);
      expect(vm.selectedDevice!.macAddress, '00:11:22:33:44:55');

      // Update name & details
      vm.updateDeviceName('00:11:22:33:44:55', 'Core Switch 1');
      expect(vm.devices.first.name, 'Core Switch 1');

      // Search filtering
      vm.setSearchQuery('NonExistent');
      expect(vm.devices.isEmpty, isTrue);
      vm.setSearchQuery('');
      expect(vm.devices.length, 1);

      // Category filtering
      vm.setSelectedCategory('router');
      expect(vm.devices.isEmpty, isTrue);
      vm.setSelectedCategory('switch');
      expect(vm.devices.length, 1);
      vm.setSelectedCategory('all');

      // Sort column and direction
      vm.setSorting('name');
      expect(vm.sortBy, 'name');
      expect(vm.sortAscending, isTrue);
      vm.setSorting('name'); // Toggles ascending
      expect(vm.sortAscending, isFalse);

      // Hide unnamed toggle
      vm.toggleHideDefaultNamed();
      expect(vm.hideDefaultNamed, isFalse);
      vm.toggleHideDefaultNamed();
      expect(vm.hideDefaultNamed, isTrue);

      // Custom categories
      vm.createCustomCategory(
        id: 'nas_storage',
        label: 'NAS Storage',
        iconName: 'storage',
      );
      expect(vm.customCategories.any((c) => c.id == 'nas_storage'), isTrue);

      vm.deleteCustomCategory('nas_storage');
      expect(vm.customCategories.any((c) => c.id == 'nas_storage'), isFalse);

      // Export / Import
      final csv = repo.exportToCsv();
      expect(csv.contains('Core Switch 1'), isTrue);

      final jsonStr = repo.exportToJson();
      expect(jsonStr.contains('Core Switch 1'), isTrue);

      vm.deleteDevice('00:11:22:33:44:55');
      expect(vm.devices.isEmpty, isTrue);

      // Re-import via CSV
      vm.importFromCsv(csv);
      expect(vm.devices.length, 1);

      // Clear selection
      vm.selectDevice(null);
      expect(vm.selectedDevice, isNull);
    });

    test('supports multi-select, toggleSelect, selectAll, clearSelection, and batch delete', () async {
      final db = SharedDeviceDatabase(customDb: sqlite3.openInMemory());
      final repo = DeviceRepository(database: db);
      final vm = DeviceManagerViewModel(repository: repo);

      await Future<void>.delayed(const Duration(milliseconds: 50));

      vm.addDevice(rawMac: '11:11:11:11:11:11', name: 'Dev 1');
      vm.addDevice(rawMac: '22:22:22:22:22:22', name: 'Dev 2');
      vm.addDevice(rawMac: '33:33:33:33:33:33', name: 'Dev 3');
      expect(vm.devices.length, 3);

      expect(vm.hasSelection, isFalse);
      expect(vm.selectedMacs.isEmpty, isTrue);

      // Toggle single device
      vm.toggleSelect('11:11:11:11:11:11');
      expect(vm.hasSelection, isTrue);
      expect(vm.selectedMacs.length, 1);
      expect(vm.isMacSelected('11:11:11:11:11:11'), isTrue);
      expect(vm.isMacSelected('22:22:22:22:22:22'), isFalse);

      // Toggle off
      vm.toggleSelect('11:11:11:11:11:11');
      expect(vm.hasSelection, isFalse);
      expect(vm.isMacSelected('11:11:11:11:11:11'), isFalse);

      // Select all visible
      vm.selectAll(vm.devices);
      expect(vm.selectedMacs.length, 3);
      expect(vm.isMacSelected('11:11:11:11:11:11'), isTrue);
      expect(vm.isMacSelected('22:22:22:22:22:22'), isTrue);
      expect(vm.isMacSelected('33:33:33:33:33:33'), isTrue);

      // Clear selection
      vm.clearSelection();
      expect(vm.hasSelection, isFalse);
      expect(vm.selectedMacs.isEmpty, isTrue);

      // Select 2 devices and delete
      vm.toggleSelect('11:11:11:11:11:11');
      vm.toggleSelect('22:22:22:22:22:22');
      expect(vm.selectedMacs.length, 2);

      vm.deleteSelectedDevices();
      expect(vm.devices.length, 1);
      expect(vm.devices.first.macAddress, '33:33:33:33:33:33');
      expect(vm.hasSelection, isFalse);
      expect(vm.selectedMacs.isEmpty, isTrue);
      expect(vm.feedbackMessage, 'Deleted 2 devices');

      // Delete when selection is empty does nothing
      vm.deleteSelectedDevices();
      expect(vm.devices.length, 1);
      vm.dispose();
    });

    test('debounces search queries and suppresses duplicate reloads on writes (M4)', () async {
      final db = SharedDeviceDatabase(customDb: sqlite3.openInMemory());
      final repo = DeviceRepository(database: db);
      final vm = DeviceManagerViewModel(
        repository: repo,
        searchDebounce: const Duration(milliseconds: 60),
      );
      addTearDown(() {
        vm.dispose();
        db.close();
      });

      await Future<void>.delayed(const Duration(milliseconds: 30));

      var notifications = 0;
      vm.addListener(() => notifications++);

      vm.addDevice(rawMac: '11:22:33:44:55:66', name: 'Core Switch');
      vm.addDevice(rawMac: 'AA:BB:CC:DD:EE:FF', name: 'Lab Printer');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // Exactly 1 notification per addDevice (no duplicate reload from onDatabaseChanged)
      expect(notifications, 2);

      // Batch delete fires 1 notification, not N+1
      notifications = 0;
      vm.selectAll(vm.devices);
      notifications = 0;
      vm.deleteSelectedDevices();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(notifications, 1);
      expect(vm.devices, isEmpty);

      // Re-add and verify search debounce
      vm.addDevice(rawMac: '11:22:33:44:55:66', name: 'Core Switch');
      vm.addDevice(rawMac: 'AA:BB:CC:DD:EE:FF', name: 'Lab Printer');
      vm.setSearchQuery('Core');
      // Still 2 immediately before debounce fires
      expect(vm.devices.length, 2);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(vm.devices.length, 1);
      expect(vm.devices.first.name, 'Core Switch');
    });

    test('disposing DeviceManagerViewModel before init completes does not throw (M5)', () async {
      final completer = Completer<void>();
      final repo = _DelayedInitDeviceRepository(completer.future);
      final vm = DeviceManagerViewModel(repository: repo);

      // Dispose before repository.init() resolves
      vm.dispose();
      completer.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // No unhandled error or "used after being disposed" assertion
    });

    test('surfaces malformed JSON parse error in VM feedback (L6)', () async {
      final db = SharedDeviceDatabase(customDb: sqlite3.openInMemory());
      final repo = DeviceRepository(database: db);
      final vm = DeviceManagerViewModel(repository: repo);
      addTearDown(() {
        vm.dispose();
        db.close();
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));

      vm.importFromJson('{broken json');
      expect(vm.feedbackMessage, contains('Failed to parse JSON'));
      expect(vm.isFeedbackError, isTrue);
    });
  });

  group('Code Review Hardening Tests (H1-H5, M1-M6, L3-L5)', () {
    late Directory tempDir;
    late LocalAppRegistry registry;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('review_hardening_');
      registry = LocalAppRegistry(customBaseDir: tempDir.path);
    });

    tearDown(() {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('H1: failed extraction during update preserves existing working install and registry', () async {
      // 1. Seed existing working v1.0.0 installation
      final existingDir = Directory(registry.getAppInstallPath('arp-scout'))
        ..createSync(recursive: true);
      final binName = Platform.isWindows ? 'arp_scout.exe' : 'arp_scout';
      final existingExe = File(p.join(existingDir.path, binName))
        ..writeAsStringSync('working-v1-binary');

      registry.recordInstallation(
        InstalledAppRecord(
          appId: 'arp-scout',
          version: 'v1.0.0',
          installPath: existingDir.path,
          executablePath: existingExe.path,
          installedAt: DateTime(2026, 11, 1),
        ),
      );

      // 2. Serve a corrupt archive (not a valid zip) for v2.0.0
      final corruptBytes = utf8.encode('not-a-valid-zip-archive');
      final corruptDigest = 'sha256:${sha256.convert(corruptBytes)}';
      final assetName = Platform.isWindows
          ? 'ARP-Scout_windows_x64.zip'
          : Platform.isMacOS
              ? 'ARP-Scout_macos.zip'
              : 'ARP-Scout_linux_x64.zip';

      final fakeClient = FakeHttpClient((_) async {
        return http.StreamedResponse(
          Stream.value(corruptBytes),
          200,
          contentLength: corruptBytes.length,
        );
      });

      final installer = AppInstallerService(
        localRegistry: registry,
        client: fakeClient,
      );

      final release = ReleaseInfo(
        tagName: 'v2.0.0',
        name: 'v2.0.0',
        publishedAt: DateTime(2026, 12, 1),
        body: '',
        assets: [
          ReleaseAsset(
            name: assetName,
            downloadUrl: 'https://github.com/Tom-McGuire/ARP-Scout/releases/download/v2.0.0/$assetName',
            sizeBytes: corruptBytes.length,
            contentType: 'application/zip',
            digest: corruptDigest,
          ),
        ],
      );

      await expectLater(
        () => installer.installOrUpdateApp(
          appId: 'arp-scout',
          defaultExecutableName: 'arp_scout',
          release: release,
          onProgress: (_, _, _) {},
        ),
        throwsA(anything),
      );

      // Existing v1.0.0 binary and registry entry must remain completely intact!
      expect(existingExe.existsSync(), isTrue);
      expect(existingExe.readAsStringSync(), 'working-v1-binary');
      final loaded = registry.loadRegistry();
      expect(loaded['arp-scout']?.version, 'v1.0.0');
      expect(loaded['arp-scout']?.executablePath, existingExe.path);
    });

    test('H1: successful update atomically swaps install directory and updates registry', () async {
      final existingDir = Directory(registry.getAppInstallPath('arp-scout'))
        ..createSync(recursive: true);
      final binName = Platform.isWindows ? 'arp_scout.exe' : 'arp_scout';
      final existingExe = File(p.join(existingDir.path, binName))
        ..writeAsStringSync('working-v1-binary');
      File(p.join(existingDir.path, 'stale_v1_file.txt')).writeAsStringSync('old');

      registry.recordInstallation(
        InstalledAppRecord(
          appId: 'arp-scout',
          version: 'v1.0.0',
          installPath: existingDir.path,
          executablePath: existingExe.path,
          installedAt: DateTime(2026, 11, 1),
        ),
      );

      final archive = Archive();
      final newBinBytes = utf8.encode('#!/bin/sh\necho v2\n');
      final archiveFile = ArchiveFile(binName, newBinBytes.length, newBinBytes)
        ..mode = 0x1ed; // 0755
      archive.addFile(archiveFile);
      final zipBytes = ZipEncoder().encode(archive);
      final digest = 'sha256:${sha256.convert(zipBytes)}';
      final assetName = Platform.isWindows
          ? 'ARP-Scout_windows_x64.zip'
          : Platform.isMacOS
              ? 'ARP-Scout_macos.zip'
              : 'ARP-Scout_linux_x64.zip';

      final fakeClient = FakeHttpClient((_) async {
        return http.StreamedResponse(
          Stream.value(zipBytes),
          200,
          contentLength: zipBytes.length,
        );
      });

      final installer = AppInstallerService(
        localRegistry: registry,
        client: fakeClient,
      );

      final release = ReleaseInfo(
        tagName: 'v2.0.0',
        name: 'v2.0.0',
        publishedAt: DateTime(2026, 12, 1),
        body: '',
        assets: [
          ReleaseAsset(
            name: assetName,
            downloadUrl: 'https://github.com/Tom-McGuire/ARP-Scout/releases/download/v2.0.0/$assetName',
            sizeBytes: zipBytes.length,
            contentType: 'application/zip',
            digest: digest,
          ),
        ],
      );

      final installedExe = await installer.installOrUpdateApp(
        appId: 'arp-scout',
        defaultExecutableName: 'arp_scout',
        release: release,
        onProgress: (_, _, _) {},
      );

      expect(File(installedExe).readAsStringSync(), '#!/bin/sh\necho v2\n');
      expect(File(p.join(existingDir.path, 'stale_v1_file.txt')).existsSync(), isFalse);
      expect(registry.loadRegistry()['arp-scout']?.version, 'v2.0.0');
    });

    test('H2: LauncherSelfUpdateService enforces fail-closed digest, size, and host checks', () async {
      final payload = utf8.encode('fake-installer-binary-content');
      final goodDigest = 'sha256:${sha256.convert(payload)}';
      final badDigest =
          'sha256:0000000000000000000000000000000000000000000000000000000000000000';

      final fakeClient = FakeHttpClient((_) async {
        return http.StreamedResponse(
          Stream.value(payload),
          200,
          contentLength: payload.length,
        );
      });

      final service = LauncherSelfUpdateService(
        client: fakeClient,
        tempRootDir: tempDir,
      );

      // 1. Missing digest fails closed
      await expectLater(
        () => service.downloadAndVerifyAsset(
          asset: ReleaseAsset(
            name: 'NetworkSuiteLauncher_windows_x64_Setup.exe',
            downloadUrl: 'https://github.com/Tom-McGuire/Net-App-Launcher/releases/download/v1.0.0/Setup.exe',
            sizeBytes: payload.length,
            contentType: 'application/octet-stream',
            digest: null,
          ),
          onProgress: (_, _, _) {},
        ),
        throwsA(isA<SecurityException>()),
      );

      // 2. Digest mismatch fails and cleans up temp folder
      await expectLater(
        () => service.downloadAndVerifyAsset(
          asset: ReleaseAsset(
            name: 'NetworkSuiteLauncher_windows_x64_Setup.exe',
            downloadUrl: 'https://github.com/Tom-McGuire/Net-App-Launcher/releases/download/v1.0.0/Setup.exe',
            sizeBytes: payload.length,
            contentType: 'application/octet-stream',
            digest: badDigest,
          ),
          onProgress: (_, _, _) {},
        ),
        throwsA(isA<SecurityException>()),
      );
      expect(
        tempDir.listSync().whereType<Directory>().where(
              (d) => p.basename(d.path).startsWith(LauncherSelfUpdateService.tempDirPrefix),
            ),
        isEmpty,
      );

      // 3. Size mismatch fails
      await expectLater(
        () => service.downloadAndVerifyAsset(
          asset: ReleaseAsset(
            name: 'NetworkSuiteLauncher_windows_x64_Setup.exe',
            downloadUrl: 'https://github.com/Tom-McGuire/Net-App-Launcher/releases/download/v1.0.0/Setup.exe',
            sizeBytes: payload.length + 100,
            contentType: 'application/octet-stream',
            digest: goodDigest,
          ),
          onProgress: (_, _, _) {},
        ),
        throwsA(isA<SecurityException>()),
      );

      // 4. Valid URL, size, and SHA-256 succeeds
      final verifiedPath = await service.downloadAndVerifyAsset(
        asset: ReleaseAsset(
          name: 'NetworkSuiteLauncher_windows_x64_Setup.exe',
          downloadUrl: 'https://github.com/Tom-McGuire/Net-App-Launcher/releases/download/v1.0.0/Setup.exe',
          sizeBytes: payload.length,
          contentType: 'application/octet-stream',
          digest: goodDigest,
        ),
        onProgress: (_, _, _) {},
      );
      expect(File(verifiedPath).existsSync(), isTrue);
      expect(File(verifiedPath).readAsBytesSync(), payload);
    });

    test('Linux .deb self-update launches detached pkexec+relaunch updater and exits', () async {
      final debPath = '/tmp/launcher_update_test/Net-App-Launcher_linux_amd64.deb';
      final args = LauncherSelfUpdateService.buildLinuxDebUpdaterArgs(debPath);
      expect(args.length, 5);
      expect(args[0], '-c');
      expect(args[1], contains('pkexec dpkg -i "\$pkg"'));
      expect(args[1], contains('nohup "\$app"'));
      expect(args[1], contains('xdg-open "\$pkg"'));
      expect(args[1], isNot(contains(debPath))); // passed via $1, never interpolated
      expect(args[3], debPath);
      expect(args[4], '/usr/bin/scout-launcher');

      if (Platform.isLinux) {
        String? startedExe;
        List<String>? startedArgs;
        int? exitCode;

        final service = LauncherSelfUpdateService(
          startDetached: (exe, a) async {
            startedExe = exe;
            startedArgs = a;
          },
          exitProcess: (code) => exitCode = code,
        );

        final result = await service.launchVerifiedUpdate(debPath);
        expect(startedExe, '/bin/sh');
        expect(startedArgs, args);
        expect(exitCode, 0);
        expect(result.action, SelfUpdateLaunchAction.linuxPackageOpened);
      }
    });

    test('H3: loadApps during installOrUpdate does not throw RangeError or corrupt target app', () async {
      final chunkGate = Completer<void>();
      final archive = Archive();
      final binName = Platform.isWindows ? 'arp_scout.exe' : 'arp_scout';
      final binBytes = utf8.encode('#!/bin/sh\nexit 0\n');
      archive.addFile(ArchiveFile(binName, binBytes.length, binBytes));
      final zipBytes = ZipEncoder().encode(archive);
      final assetName = Platform.isWindows
          ? 'ARP-Scout_windows_x64.zip'
          : Platform.isMacOS
              ? 'ARP-Scout_macos.zip'
              : 'ARP-Scout_linux_x64.zip';

      var returnOnlyTarget = false;
      final fakeClient = FakeHttpClient((request) async {
        if (request.url.path.endsWith(assetName)) {
          final controller = StreamController<List<int>>();
          final half = zipBytes.length ~/ 2;
          controller.add(zipBytes.sublist(0, half));
          unawaited(() async {
            await chunkGate.future;
            controller.add(zipBytes.sublist(half));
            await controller.close();
          }());
          return http.StreamedResponse(
            controller.stream,
            200,
            contentLength: zipBytes.length,
          );
        }

        if (returnOnlyTarget && !request.url.path.contains('/ARP-Scout/')) {
          return http.StreamedResponse(const Stream.empty(), 404);
        }

        return http.StreamedResponse(
          Stream.value(utf8.encode(jsonEncode({
            'tag_name': 'v1.0.0',
            'name': 'v1.0.0',
            'published_at': '2026-12-01T00:00:00Z',
            'body': '',
            'assets': [
              {
                'name': assetName,
                'browser_download_url':
                    'https://github.com/Tom-McGuire/ARP-Scout/releases/download/v1.0.0/$assetName',
                'size': zipBytes.length,
                'content_type': 'application/zip',
              }
            ],
          }))),
          200,
        );
      });

      final gh = GitHubService(client: fakeClient, customCacheDir: tempDir.path);
      final installer = AppInstallerService(localRegistry: registry, client: fakeClient);
      final repo = SuiteRepository(
        gitHubService: gh,
        registry: registry,
        installerService: installer,
      );
      final vm = LauncherViewModel(repository: repo);
      addTearDown(vm.dispose);

      await vm.loadApps();
      expect(vm.apps.length, greaterThan(1));
      final targetApp = vm.apps.firstWhere((a) => a.id == 'arp-scout');

      // Start install
      final installFuture = vm.installOrUpdate(targetApp);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(vm.isDownloading, isTrue);

      // Force a concurrent loadApps that shrinks _apps to 1 element mid-download!
      returnOnlyTarget = true;
      await vm.loadApps(forceRefresh: true);
      expect(vm.apps.length, 1);
      expect(vm.apps.first.id, 'arp-scout');
      expect(vm.apps.first.status, AppStatus.downloading);

      // Finish download and verify clean completion
      chunkGate.complete();
      await installFuture;

      expect(vm.isDownloading, isFalse);
      expect(vm.errorMessage, isNull);
      final finished = vm.apps.firstWhere((a) => a.id == 'arp-scout');
      expect(finished.status, AppStatus.installed);
      expect(finished.installedVersion, 'v1.0.0');
    });

    test('H4 & H5: AppRunnerService blocks duplicate launch and waits for exit on terminateApp', () async {
      if (Platform.isWindows) return; // Uses POSIX /bin/sh sleep script

      final scriptFile = File(p.join(tempDir.path, 'sleeper.sh'))
        ..writeAsStringSync('#!/bin/sh\nsleep 30\n');
      Process.runSync('chmod', ['+x', scriptFile.path]);

      final runner = AppRunnerService();
      var exitedCalled = false;

      await runner.launchApp(
        appId: 'test-tool',
        executablePath: scriptFile.path,
        onExited: () => exitedCalled = true,
      );
      expect(runner.isAppRunning('test-tool'), isTrue);

      // Duplicate launch must be rejected
      await expectLater(
        () => runner.launchApp(
          appId: 'test-tool',
          executablePath: scriptFile.path,
        ),
        throwsStateError,
      );

      // terminateApp waits for exit and clears running state
      await runner.terminateApp('test-tool');
      expect(runner.isAppRunning('test-tool'), isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(exitedCalled, isTrue);
    });

    test('H5 & L3: removeInstallation keeps registry entry when delete fails and writes atomically', () async {
      final appDir = Directory(registry.getAppInstallPath('locked-app'))
        ..createSync(recursive: true);
      final binFile = File(p.join(appDir.path, 'locked_app'))
        ..writeAsStringSync('bin');

      registry.recordInstallation(
        InstalledAppRecord(
          appId: 'locked-app',
          version: 'v1.0.0',
          installPath: appDir.path,
          executablePath: binFile.path,
          installedAt: DateTime.now(),
        ),
      );
      // Atomic write leaves no .tmp file behind
      expect(File('${registry.registryFilePath}.tmp').existsSync(), isFalse);

      await expectLater(
        () => registry.removeInstallation(
          'locked-app',
          deleteFiles: true,
          deleteDirectoryFn: (_) async => throw const FileSystemException('File locked'),
        ),
        throwsA(isA<FileSystemException>()),
      );

      // Registry record must STILL exist because folder was not deleted
      expect(registry.loadRegistry().containsKey('locked-app'), isTrue);
      expect(appDir.existsSync(), isTrue);
    });

    test('M1: extractArchiveSafely preserves contained symlinks and Unix modes while blocking escapes', () {
      if (Platform.isWindows) return; // Unix symlink and mode test

      // 1. Archive with executable mode + contained symlink chain (like macOS framework)
      final safeArchive = Archive();
      final binContent = utf8.encode('#!/bin/sh\necho ok\n');
      final binEntry = ArchiveFile('Versions/A/tool', binContent.length, binContent)
        ..mode = 0x1ed; // 0755
      safeArchive.addFile(binEntry);
      safeArchive.addFile(ArchiveFile.symlink('Versions/Current', 'A'));
      safeArchive.addFile(ArchiveFile.symlink('tool', 'Versions/Current/tool'));

      final tarBytes = TarEncoder().encode(safeArchive);
      final gzBytes = GZipEncoder().encode(tarBytes);
      final tgzFile = File(p.join(tempDir.path, 'bundle.tar.gz'))
        ..writeAsBytesSync(gzBytes);

      final destDir = Directory(p.join(tempDir.path, 'extracted_bundle'));
      AppInstallerService.extractArchiveSafely(tgzFile.path, destDir.path);

      final extractedBin = File(p.join(destDir.path, 'Versions', 'A', 'tool'));
      expect(extractedBin.existsSync(), isTrue);
      // Verify execute permission bit restored
      expect(extractedBin.statSync().mode & 0x40, isNonZero);
      // Verify contained symlinks created and resolve cleanly
      final topLink = Link(p.join(destDir.path, 'tool'));
      expect(topLink.existsSync(), isTrue);
      expect(File(topLink.path).readAsStringSync(), '#!/bin/sh\necho ok\n');

      // 2. Archive with escaping symlink must throw SecurityException
      final evilArchive = Archive();
      evilArchive.addFile(ArchiveFile.symlink('escape', '../../etc/passwd'));
      final evilTgz = File(p.join(tempDir.path, 'evil.tar.gz'))
        ..writeAsBytesSync(GZipEncoder().encode(TarEncoder().encode(evilArchive)));

      final evilDest = Directory(p.join(tempDir.path, 'evil_dest'));
      expect(
        () => AppInstallerService.extractArchiveSafely(evilTgz.path, evilDest.path),
        throwsA(isA<SecurityException>()),
      );
    });

    test('M2: downloadStreamToFile enforces idle timeout and cancellation', () async {
      // 1. Idle timeout
      final stalledController = StreamController<List<int>>();
      addTearDown(stalledController.close);
      final stalledClient = FakeHttpClient((_) async {
        return http.StreamedResponse(stalledController.stream, 200, contentLength: 100);
      });

      await expectLater(
        () => AppInstallerService.downloadStreamToFile(
          client: stalledClient,
          url: 'https://github.com/Tom-McGuire/ARP-Scout/releases/download/v1.0.0/app.zip',
          savePath: p.join(tempDir.path, 'stalled.zip'),
          onProgress: (_, _, _) {},
          idleTimeout: const Duration(milliseconds: 80),
        ),
        throwsA(isA<TimeoutException>()),
      );

      // 2. Cancellation
      final cancelController = StreamController<List<int>>();
      addTearDown(cancelController.close);
      final cancelClient = FakeHttpClient((_) async {
        return http.StreamedResponse(cancelController.stream, 200, contentLength: 100);
      });
      final token = DownloadCancelToken();
      final future = AppInstallerService.downloadStreamToFile(
        client: cancelClient,
        url: 'https://github.com/Tom-McGuire/ARP-Scout/releases/download/v1.0.0/app.zip',
        savePath: p.join(tempDir.path, 'cancelled.zip'),
        onProgress: (_, _, _) {},
        cancelToken: token,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      token.cancel();
      await expectLater(future, throwsA(isA<DownloadCancelledException>()));
    });

    test('M6 & L4: GitHubService strips PAT for untrusted manual hosts and skips legacy fallback when rate-limited', () async {
      final seenAuthHeaders = <String, String?>{};
      final requestedPaths = <String>[];

      final fakeClient = FakeHttpClient((request) async {
        seenAuthHeaders[request.url.host] = request.headers['Authorization'];
        requestedPaths.add(request.url.path);

        if (request.url.host == 'api.github.com') {
          return http.StreamedResponse(
            Stream.value(utf8.encode('{"message":"API rate limit exceeded"}')),
            403,
            headers: {
              'x-ratelimit-remaining': '0',
              'x-ratelimit-reset': '${DateTime.now().add(const Duration(minutes: 30)).millisecondsSinceEpoch ~/ 1000}',
            },
          );
        }

        return http.StreamedResponse(
          Stream.value(utf8.encode('%PDF-1.4\n')),
          200,
          headers: {'content-type': 'application/pdf'},
        );
      });

      final gh = GitHubService(
        client: fakeClient,
        personalAccessToken: 'ghp_secret_test_token',
        customCacheDir: tempDir.path,
      );

      // Trusted GitHub host receives Authorization header
      await gh.downloadManualBytes(
        'https://raw.githubusercontent.com/Tom-McGuire/Net-Design/main/USER_MANUAL.pdf',
      );
      expect(seenAuthHeaders['raw.githubusercontent.com'], 'Bearer ghp_secret_test_token');

      // Third-party host must NOT receive GitHub PAT
      await gh.downloadManualBytes('https://docs.example.com/manual.pdf');
      expect(seenAuthHeaders['docs.example.com'], isNull);

      // Rate-limited primary lookup must NOT issue a second request to legacyRepoName
      const def = AppCatalogDefinition(
        id: 'packet-scout',
        name: 'Packet Scout',
        repoName: 'Packet-Scout',
        defaultExecutableName: 'packet_scout',
        legacyId: 'packet-inspector',
        legacyRepoName: 'Packet-Inspector',
        category: 'Packet Analysis',
        summary: 'Summary',
        icon: Icons.analytics,
      );
      requestedPaths.clear();
      await gh.fetchAllPublicReleases([def]);
      expect(requestedPaths.any((path) => path.contains('/Packet-Scout/')), isTrue);
      expect(requestedPaths.any((path) => path.contains('/Packet-Inspector/')), isFalse);
    });

    test('L5: Windows asset matcher ignores docs.zip/sources.zip and matches platform zip', () {
      final docsOnlyRelease = ReleaseInfo(
        tagName: 'v1.0.0',
        name: 'v1.0.0',
        publishedAt: DateTime(2026, 12, 1),
        body: '',
        assets: const [
          ReleaseAsset(
            name: 'docs.zip',
            downloadUrl: 'https://github.com/x/y/releases/download/v1.0.0/docs.zip',
            sizeBytes: 100,
            contentType: 'application/zip',
          ),
          ReleaseAsset(
            name: 'sources.zip',
            downloadUrl: 'https://github.com/x/y/releases/download/v1.0.0/sources.zip',
            sizeBytes: 100,
            contentType: 'application/zip',
          ),
        ],
      );
      expect(
        docsOnlyRelease.findAssetForPlatform(isWindows: true, isMacOS: false, isLinux: false),
        isNull,
      );

      final winFallbackRelease = ReleaseInfo(
        tagName: 'v1.0.0',
        name: 'v1.0.0',
        publishedAt: DateTime(2026, 12, 1),
        body: '',
        assets: const [
          ReleaseAsset(
            name: 'docs.zip',
            downloadUrl: 'https://github.com/x/y/releases/download/v1.0.0/docs.zip',
            sizeBytes: 100,
            contentType: 'application/zip',
          ),
          ReleaseAsset(
            name: 'ARP-Scout_win64.zip',
            downloadUrl: 'https://github.com/x/y/releases/download/v1.0.0/ARP-Scout_win64.zip',
            sizeBytes: 1000,
            contentType: 'application/zip',
          ),
        ],
      );
      expect(
        winFallbackRelease
            .findAssetForPlatform(isWindows: true, isMacOS: false, isLinux: false)
            ?.name,
        'ARP-Scout_win64.zip',
      );
    });
  });

  group('Fixture Power Library Manager (Issue #9)', () {
    late SharedFixturePowerDatabase powerDb;
    late FixturePowerRepository powerRepo;

    FixturePowerRecord buildSampleFixture({
      required String id,
      String manufacturer = 'Robe',
      String model = 'Esprite Profile',
      String mode = 'Mode 1',
      String category = 'LED Profile',
      VoltageBand voltageBand = VoltageBand.v230To240,
      double nominalVoltageV = 230.0,
      double nominalFrequencyHz = 50.0,
      List<String> tags = const ['FOH', 'Touring'],
      bool withStates = true,
      bool withInrush = true,
      double fullLoadW = 840.0,
      double inrushPeakA = 45.0,
    }) {
      final now = DateTime.utc(2026, 12, 10, 12, 0);
      return FixturePowerRecord(
        id: id,
        manufacturer: manufacturer,
        model: model,
        mode: mode,
        category: category,
        voltageBand: voltageBand,
        nominalVoltageV: nominalVoltageV,
        nominalFrequencyHz: nominalFrequencyHz,
        tags: tags,
        createdAt: now,
        updatedAt: now,
        states: withStates
            ? FixtureStateTelemetry(
                supplyContext: FixtureStateSupplyContext(
                  recordedAt: now,
                  location: 'Lab A',
                  logger: 'Power Scout',
                  measuredVoltageV: nominalVoltageV,
                ),
                standby: const FixtureLoadState(
                  activePowerW: 45.0,
                  apparentPowerVa: 60.0,
                  reactivePowerVar: 39.0,
                  currentRmsA: 0.26,
                  powerFactor: 0.75,
                  displacementPf: 0.82,
                  crestFactor: 1.9,
                  thdIPercent: 25.0,
                  neutralFactorKn: 0.30,
                ),
                fullLoad: FixtureLoadState(
                  activePowerW: fullLoadW,
                  apparentPowerVa: fullLoadW + 25.0,
                  reactivePowerVar: 180.0,
                  currentRmsA: fullLoadW / nominalVoltageV,
                  powerFactor: 0.97,
                  displacementPf: 0.98,
                  crestFactor: 1.48,
                  thdIPercent: 8.5,
                  neutralFactorKn: 0.16,
                  harmonicsIPercent: {'H3': 6.0, 'H5': 3.5},
                ),
                updatedAt: now,
              )
            : null,
        inrush: withInrush
            ? FixtureInrushTelemetry(
                supplyContext: FixtureInrushSupplyContext(
                  recordedAt: now,
                  location: 'Lab A',
                  logger: 'Power Scout',
                  measuredVoltageV: nominalVoltageV,
                  sourceImpedanceZsOhm: 0.22,
                  coldStartVerified: true,
                ),
                iPeakA: inrushPeakA,
                iRmsHalfCycleA: inrushPeakA * 0.55,
                pulseWidthT50Ms: 2.3,
                i2t100msA2s: 6.2,
                envelope50msA: [inrushPeakA, inrushPeakA * 0.6, 12.0, 5.0],
                updatedAt: now,
              )
            : null,
      );
    }

    setUp(() async {
      powerDb = SharedFixturePowerDatabase(notifyThrottleDuration: Duration.zero);
      await powerDb.init(dbPath: ':memory:');
      powerRepo = FixturePowerRepository(database: powerDb);
    });

    tearDown(() {
      powerDb.close();
    });

    test('filters, 277V auto-detection, live external sync, and batch delete', () async {
      final vm = FixturePowerLibraryViewModel(
        repository: powerRepo,
        searchDebounce: Duration.zero,
      );
      addTearDown(vm.dispose);
      await Future<void>.delayed(Duration.zero);

      expect(vm.totalCount, 0);
      expect(vm.has277VFixtures, isFalse);

      // Simulate external process (e.g. Power Scout) writing fixtures
      powerDb.upsertFixture(buildSampleFixture(
        id: 'robe-esprite-230v',
        voltageBand: VoltageBand.v230To240,
        withStates: true,
        withInrush: true,
      ));
      powerDb.upsertFixture(buildSampleFixture(
        id: 'etc-s4-120v',
        manufacturer: 'ETC',
        model: 'Source Four LED',
        category: 'Wash',
        voltageBand: VoltageBand.v110To120,
        nominalVoltageV: 120.0,
        nominalFrequencyHz: 60.0,
        withStates: true,
        withInrush: false,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(vm.totalCount, 2);
      expect(vm.completeCount, 1);
      expect(vm.missingInrushCount, 1);
      expect(vm.missingStatesCount, 0);
      expect(vm.has277VFixtures, isFalse);

      // Adding a 277V fixture automatically enables the 277V band chip
      powerDb.upsertFixture(buildSampleFixture(
        id: 'house-bay-277v',
        manufacturer: 'Acuity',
        model: 'HighBay 277',
        category: 'House Light',
        voltageBand: VoltageBand.v277,
        nominalVoltageV: 277.0,
        nominalFrequencyHz: 60.0,
        withStates: false,
        withInrush: true,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(vm.totalCount, 3);
      expect(vm.has277VFixtures, isTrue);
      expect(vm.missingStatesCount, 1);

      // Filter by completeness
      vm.setCompletenessFilter(FixtureCompletenessFilter.statesOnly);
      expect(vm.fixtures.map((f) => f.id), ['etc-s4-120v']);

      // Filter by voltage band
      vm.setCompletenessFilter(FixtureCompletenessFilter.all);
      vm.setVoltageBand(VoltageBand.v277);
      expect(vm.fixtures.map((f) => f.id), ['house-bay-277v']);

      // Reset & batch delete
      vm.resetFilters();
      vm.selectAll(vm.fixtures.take(2).toList());
      expect(vm.selectedIds.length, 2);
      vm.deleteSelectedFixtures();
      expect(vm.totalCount, 1);
      expect(vm.hasSelection, isFalse);
    });

    test('non-destructive metadata update preserves states and inrush telemetry', () async {
      final initial = buildSampleFixture(id: 'robe-esprite-230v');
      powerDb.upsertFixture(initial);

      final vm = FixturePowerLibraryViewModel(
        repository: powerRepo,
        searchDebounce: Duration.zero,
      );
      addTearDown(vm.dispose);
      await Future<void>.delayed(Duration.zero);

      final updated = vm.updateMetadata(
        id: 'robe-esprite-230v',
        manufacturer: 'Robe Lighting',
        model: 'Esprite Profile Mk2',
        mode: 'Mode 1 (49ch)',
        category: 'Moving Profile',
        voltageBand: VoltageBand.v230To240,
        nominalVoltageV: 230.0,
        nominalFrequencyHz: 50.0,
        tags: const ['FOH', 'Updated'],
      );
      expect(updated, isTrue);

      final reloaded = vm.getFixtureById('robe-esprite-230v')!;
      expect(reloaded.manufacturer, 'Robe Lighting');
      expect(reloaded.model, 'Esprite Profile Mk2');
      expect(reloaded.tags, ['FOH', 'Updated']);
      // Telemetry blocks must remain completely intact!
      expect(reloaded.hasStates, isTrue);
      expect(reloaded.states!.fullLoad.activePowerW, 840.0);
      expect(reloaded.hasInrush, isTrue);
      expect(reloaded.inrush!.iPeakA, 45.0);

      // Clearing inrush block preserves states
      vm.clearInrushBlock('robe-esprite-230v');
      final afterClearInrush = vm.getFixtureById('robe-esprite-230v')!;
      expect(afterClearInrush.hasStates, isTrue);
      expect(afterClearInrush.hasInrush, isFalse);

      // Clearing states block leaves metadata intact
      vm.clearStatesBlock('robe-esprite-230v');
      final afterClearStates = vm.getFixtureById('robe-esprite-230v')!;
      expect(afterClearStates.hasStates, isFalse);
      expect(afterClearStates.manufacturer, 'Robe Lighting');
    });

    test('Smart Merge analyzeImport and commitImport handle new, auto-fill, conflict, and cross-voltage guard', () async {
      // Existing local fixtures:
      // 1. States-only 230V (eligible for auto-fill inrush)
      // 2. Complete 230V (will conflict on same-band incoming)
      // 3. Complete 230V (will trigger cross-voltage mismatch on 120V incoming)
      powerDb.upsertFixture(buildSampleFixture(
        id: 'martin-aura-230v',
        manufacturer: 'Martin',
        model: 'MAC Aura',
        withStates: true,
        withInrush: false,
      ));
      powerDb.upsertFixture(buildSampleFixture(
        id: 'robe-conflict-230v',
        fullLoadW: 800.0,
      ));
      powerDb.upsertFixture(buildSampleFixture(
        id: 'etc-band-guard',
        voltageBand: VoltageBand.v230To240,
        nominalVoltageV: 230.0,
      ));

      final vm = FixturePowerLibraryViewModel(
        repository: powerRepo,
        searchDebounce: Duration.zero,
      );
      addTearDown(vm.dispose);
      await Future<void>.delayed(Duration.zero);

      final incoming = [
        buildSampleFixture(id: 'new-fixture-230v'),
        buildSampleFixture(
          id: 'martin-aura-230v',
          manufacturer: 'Martin',
          model: 'MAC Aura',
          withStates: false,
          withInrush: true,
          inrushPeakA: 33.5,
        ),
        buildSampleFixture(
          id: 'robe-conflict-230v',
          fullLoadW: 910.0,
        ),
        buildSampleFixture(
          id: 'etc-band-guard',
          voltageBand: VoltageBand.v110To120,
          nominalVoltageV: 120.0,
          nominalFrequencyHz: 60.0,
        ),
      ];

      final analysis = vm.analyzeImport(incoming);
      expect(analysis.newItems.map((i) => i.incoming.id), ['new-fixture-230v']);
      expect(analysis.mergeableItems.map((i) => i.incoming.id), ['martin-aura-230v']);
      expect(analysis.conflictItems.map((i) => i.incoming.id), ['robe-conflict-230v']);
      expect(analysis.voltageMismatchItems.map((i) => i.incoming.id), ['etc-band-guard']);

      final summary = vm.commitImport(
        incoming,
        decisions: {
          'new-fixture-230v': const FixtureImportDecision(
            resolution: FixtureConflictResolution.mergeMissingBlocks,
          ),
          'martin-aura-230v': const FixtureImportDecision(
            resolution: FixtureConflictResolution.mergeMissingBlocks,
          ),
          'robe-conflict-230v': const FixtureImportDecision(
            resolution: FixtureConflictResolution.overwriteWithIncoming,
          ),
          'etc-band-guard': const FixtureImportDecision(
            resolution: FixtureConflictResolution.importAsVariant,
            variantSuffix: '120v',
          ),
        },
      );

      expect(summary.insertedCount, 1);
      expect(summary.mergedCount, 1);
      expect(summary.overwrittenCount, 1);
      expect(summary.variantCount, 1);

      final mergedAura = vm.getFixtureById('martin-aura-230v')!;
      expect(mergedAura.isComplete, isTrue);
      expect(mergedAura.inrush!.iPeakA, 33.5);

      final overwritten = vm.getFixtureById('robe-conflict-230v')!;
      expect(overwritten.states!.fullLoad.activePowerW, 910.0);

      // Cross-voltage variant created separately without corrupting original 230V record
      expect(vm.getFixtureById('etc-band-guard')!.voltageBand, VoltageBand.v230To240);
      final variant = vm.fixtures.firstWhere((f) => f.id.contains('etc-band-guard') && f.voltageBand == VoltageBand.v110To120);
      expect(variant.nominalVoltageV, 120.0);
    });

    test('FixturePowerExportService round-trips JSON and formats summary CSV', () {
      final sample = buildSampleFixture(
        id: 'robe-esprite-230v',
        manufacturer: 'Robe',
        model: 'Esprite Profile',
        mode: 'Mode 1 (49ch)',
      );

      // Single fixture filename & round-trip
      expect(
        FixturePowerExportService.buildSingleFixtureFilename(sample),
        'Robe_Esprite_Profile_Mode_1_49ch.fixture.json',
      );
      final singleJson = FixturePowerExportService.exportSingleFixtureJson(sample);
      final decodedSingle = FixturePowerExportService.decodeImportJson(singleJson);
      expect(decodedSingle.length, 1);
      expect(decodedSingle.first.id, sample.id);
      expect(decodedSingle.first.states!.fullLoad.activePowerW, 840.0);
      expect(decodedSingle.first.inrush!.iPeakA, 45.0);

      // Pack round-trip
      final packJson = FixturePowerExportService.exportFixturePackJson(
        [sample],
        packName: 'Touring Pack',
      );
      expect(packJson, contains('"schema_version": "1.2"'));
      expect(packJson, contains('"pack_name": "Touring Pack"'));
      final decodedPack = FixturePowerExportService.decodeImportJson(packJson);
      expect(decodedPack.length, 1);
      expect(decodedPack.first.id, sample.id);

      // Summary CSV columns
      final csv = FixturePowerExportService.exportSummaryCsv([sample]);
      final lines = csv.trim().split(RegExp(r'\r?\n'));
      expect(
        lines.first,
        'id,manufacturer,model,mode,category,voltage_band,nominal_voltage_v,standby_w,full_load_w,full_load_va,full_load_pf,full_load_kn,inrush_i_peak_a,inrush_t50_ms,inrush_i2t_100ms,has_envelope_50ms,updated_at',
      );
      expect(lines[1], contains('robe-esprite-230v'));
      expect(lines[1], contains('840.00'));
      expect(lines[1], contains('45.00'));
      expect(lines[1], contains(',true,'));
    });
  });

  group('LinuxDesktopEntryService (Issue #12)', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('scout_desktop_entry_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('registers and unregisters .desktop file with StartupWMClass and bundled icon', () {
      final appsDir = p.join(tempDir.path, 'applications');
      final bundleDir = p.join(tempDir.path, 'bundle');
      final exePath = p.join(bundleDir, 'console_scout');
      final iconPath = p.join(
        bundleDir,
        'data',
        'flutter_assets',
        'assets',
        'icons',
        'app_icon.png',
      );
      File(exePath)
        ..createSync(recursive: true)
        ..writeAsStringSync('');
      File(iconPath)
        ..createSync(recursive: true)
        ..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47]);

      final service = LinuxDesktopEntryService(
        customApplicationsDir: appsDir,
        isLinuxOverride: true,
      );

      final def = SuiteConstants.catalog.firstWhere(
        (c) => c.id == 'console-scout',
      );
      final desktopPath = service.registerApp(
        definition: def,
        executablePath: exePath,
      );

      expect(desktopPath, p.join(appsDir, 'io.github.tommcguire.console_scout.desktop'));
      final content = File(desktopPath!).readAsStringSync();
      expect(content, contains('Name=Console Scout'));
      expect(content, contains('StartupWMClass=io.github.tommcguire.console_scout'));
      expect(content, contains('Icon=$iconPath'));
      expect(content, contains('Exec="$exePath" %U'));
      expect(content, contains('NoDisplay=true'));

      service.unregisterApp(def);
      expect(File(desktopPath).existsSync(), isFalse);
    });

    test('uses explicit linuxApplicationId when defined and no-ops on non-Linux', () {
      final showDef = SuiteConstants.catalog.firstWhere(
        (c) => c.id == 'show-scout',
      );
      expect(
        LinuxDesktopEntryService.resolveApplicationId(showDef),
        'com.tommcguire.show_scout',
      );

      final nonLinuxService = LinuxDesktopEntryService(
        customApplicationsDir: p.join(tempDir.path, 'apps'),
        isLinuxOverride: false,
      );
      expect(
        nonLinuxService.registerApp(
          definition: showDef,
          executablePath: '/tmp/show_scout',
        ),
        isNull,
      );
    });
  });
}

class _DelayedInitDeviceRepository extends DeviceRepository {
  final Future<void> _initFuture;

  _DelayedInitDeviceRepository(this._initFuture)
      : super(database: SharedDeviceDatabase(customDb: sqlite3.openInMemory()));

  @override
  Future<void> init() => _initFuture;
}
