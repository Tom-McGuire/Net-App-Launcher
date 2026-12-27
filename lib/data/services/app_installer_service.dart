import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../../domain/models/release_info.dart';
import 'local_app_registry.dart';

typedef DownloadProgressCallback = void Function(
  double progress,
  int bytesReceived,
  int totalBytes,
);

/// Cooperative cancellation token for in-flight downloads and installations.
class DownloadCancelToken {
  bool _isCancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _isCancelled;

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    final copy = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in copy) {
      try {
        listener();
      } catch (_) {}
    }
  }

  void throwIfCancelled() {
    if (_isCancelled) {
      throw const DownloadCancelledException();
    }
  }

  void addListener(void Function() listener) {
    if (_isCancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }
}

class DownloadCancelledException implements Exception {
  final String message;
  const DownloadCancelledException([this.message = 'Download cancelled by user.']);

  @override
  String toString() => message;
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

class AppInstallerService {
  static const Set<String> _trustedHosts = {
    'github.com',
    'api.github.com',
    'objects.githubusercontent.com',
    'release-assets.githubusercontent.com',
    'codeload.github.com',
  };

  static const Duration defaultConnectTimeout = Duration(seconds: 30);
  static const Duration defaultIdleTimeout = Duration(seconds: 30);

  final LocalAppRegistry registry;
  final http.Client _client;
  final bool allowUntrustedHosts;
  final Duration connectTimeout;
  final Duration idleTimeout;

  AppInstallerService({
    LocalAppRegistry? localRegistry,
    http.Client? client,
    this.allowUntrustedHosts = false,
    this.connectTimeout = defaultConnectTimeout,
    this.idleTimeout = defaultIdleTimeout,
  })  : registry = localRegistry ?? LocalAppRegistry(),
        _client = client ?? http.Client();

  /// Validates that [url] is a well-formed HTTPS URL from a trusted GitHub domain.
  static bool isTrustedDownloadUrl(String url, {bool allowUntrustedHosts = false}) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) return false;
    if (uri.scheme.toLowerCase() != 'https') return false;
    if (allowUntrustedHosts) return true;

    final host = uri.host.toLowerCase();
    if (_trustedHosts.contains(host)) return true;
    if (host.endsWith('.github.com') || host.endsWith('.githubusercontent.com')) {
      return true;
    }
    return false;
  }

  /// Verifies the SHA-256 digest of a downloaded file against [expectedDigest]
  /// by streaming the file in 64 KB chunks to avoid loading large archives into memory.
  /// Supports `sha256:<hex>` or raw 64-character hex strings.
  static bool verifyFileSha256(String filePath, String expectedDigest) {
    var cleanExpected = expectedDigest.trim().toLowerCase();
    if (cleanExpected.startsWith('sha256:')) {
      cleanExpected = cleanExpected.substring('sha256:'.length).trim();
    }
    if (cleanExpected.isEmpty) return false;

    final file = File(filePath);
    if (!file.existsSync()) return false;

    final digestSink = _DigestSink();
    final inputSink = sha256.startChunkedConversion(digestSink);
    final raf = file.openSync(mode: FileMode.read);
    try {
      const chunkSize = 64 * 1024;
      while (true) {
        final chunk = raf.readSync(chunkSize);
        if (chunk.isEmpty) break;
        inputSink.add(chunk);
      }
    } finally {
      raf.closeSync();
    }
    inputSink.close();

    final actualDigest = digestSink.value?.toString().toLowerCase();
    return actualDigest != null && actualDigest == cleanExpected;
  }

  /// Streams an HTTP GET download from [url] to [savePath] with connection and
  /// idle timeouts, cooperative cancellation, and guaranteed sink closure.
  ///
  /// Returns the number of bytes written and the server-reported content length
  /// (or 0 if unknown).
  static Future<({int bytesReceived, int contentLength})> downloadStreamToFile({
    required http.Client client,
    required String url,
    required String savePath,
    required DownloadProgressCallback onProgress,
    Duration connectTimeout = defaultConnectTimeout,
    Duration idleTimeout = defaultIdleTimeout,
    DownloadCancelToken? cancelToken,
  }) async {
    cancelToken?.throwIfCancelled();

    final request = http.Request('GET', Uri.parse(url));
    request.headers['User-Agent'] = 'ScoutLauncher/1.0';
    final response = await client.send(request).timeout(
          connectTimeout,
          onTimeout: () => throw TimeoutException(
            'Download connection timed out after ${connectTimeout.inSeconds}s.',
            connectTimeout,
          ),
        );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      // Drain body so the underlying socket can be reused/closed cleanly.
      try {
        await response.stream.drain<void>();
      } catch (_) {}
      throw HttpException('Failed to download asset: HTTP ${response.statusCode}');
    }

    final totalBytes = response.contentLength ?? 0;
    var receivedBytes = 0;
    final file = File(savePath);
    final sink = file.openWrite();

    final completer = Completer<void>();
    late StreamSubscription<List<int>> sub;

    void onCancel() {
      if (!completer.isCompleted) {
        sub.cancel();
        completer.completeError(const DownloadCancelledException());
      }
    }

    sub = response.stream
        .timeout(
          idleTimeout,
          onTimeout: (eventSink) {
            eventSink.addError(
              TimeoutException(
                'Download stalled for ${idleTimeout.inSeconds}s.',
                idleTimeout,
              ),
            );
            eventSink.close();
          },
        )
        .listen(
          (chunk) {
            if (cancelToken?.isCancelled ?? false) {
              onCancel();
              return;
            }
            sink.add(chunk);
            receivedBytes += chunk.length;
            if (totalBytes > 0) {
              onProgress(
                (receivedBytes / totalBytes).clamp(0.0, 1.0),
                receivedBytes,
                totalBytes,
              );
            } else {
              onProgress(0.0, receivedBytes, 0);
            }
          },
          onDone: () {
            if (!completer.isCompleted) {
              completer.complete();
            }
          },
          onError: (Object error, StackTrace stackTrace) {
            if (!completer.isCompleted) {
              completer.completeError(error, stackTrace);
            }
          },
          cancelOnError: true,
        );

    cancelToken?.addListener(onCancel);

    var succeeded = false;
    try {
      await completer.future;
      succeeded = true;
    } finally {
      cancelToken?.removeListener(onCancel);
      await sub.cancel();
      if (succeeded) {
        try {
          await sink.flush();
        } catch (_) {}
      }
      await sink.close();
    }

    return (bytesReceived: receivedBytes, contentLength: totalBytes);
  }

  /// Downloads the release asset, verifies integrity, extracts into a sibling
  /// staging directory, verifies the executable, and atomically swaps it into
  /// place so a failed update never destroys a working installation.
  Future<String> installOrUpdateApp({
    required String appId,
    required String defaultExecutableName,
    List<String> candidateExecutableNames = const [],
    required ReleaseInfo release,
    required DownloadProgressCallback onProgress,
    void Function(String message)? onStatusUpdate,
    DownloadCancelToken? cancelToken,
  }) async {
    final asset = release.findAssetForCurrentPlatform();
    if (asset == null || asset.downloadUrl.isEmpty) {
      throw Exception('No compatible release binary found for current operating system.');
    }

    if (!isTrustedDownloadUrl(asset.downloadUrl, allowUntrustedHosts: allowUntrustedHosts)) {
      throw SecurityException('Blocked download from untrusted or non-HTTPS URL: ${asset.downloadUrl}');
    }

    final safeAssetName = p.basename(asset.name.trim());
    if (safeAssetName.isEmpty || safeAssetName == '.' || safeAssetName == '..') {
      throw SecurityException('Invalid release asset filename: ${asset.name}');
    }

    onStatusUpdate?.call('Downloading $safeAssetName...');
    final targetDir = registry.getAppInstallPath(appId);
    final safeAppId = p.basename(targetDir);
    final appsRootDir = Directory(p.dirname(targetDir));
    final tempDir = Directory.systemTemp.createTempSync('net_suite_dl_');
    final tempFilePath = p.join(tempDir.path, safeAssetName);
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final stagingDir = Directory(p.join(appsRootDir.path, '.$safeAppId.staging-$timestamp'));
    final backupDir = Directory(p.join(appsRootDir.path, '.$safeAppId.old-$timestamp'));

    // Best-effort cleanup of stale staging/old folders from previous interrupted installs
    _cleanupStaleWorkDirs(appsRootDir, safeAppId);

    try {
      // 1. Stream download with timeouts and cancellation support
      await downloadStreamToFile(
        client: _client,
        url: asset.downloadUrl,
        savePath: tempFilePath,
        onProgress: onProgress,
        connectTimeout: connectTimeout,
        idleTimeout: idleTimeout,
        cancelToken: cancelToken,
      );

      cancelToken?.throwIfCancelled();

      // 2. Integrity & checksum verification
      final downloadedFile = File(tempFilePath);
      if (asset.sizeBytes > 0) {
        final actualSize = downloadedFile.lengthSync();
        if (actualSize != asset.sizeBytes) {
          throw SecurityException(
            'Downloaded file size mismatch (expected ${asset.sizeBytes} bytes, got $actualSize bytes).',
          );
        }
      }

      if (asset.digest != null && asset.digest!.trim().isNotEmpty) {
        onStatusUpdate?.call('Verifying SHA-256 checksum...');
        final isValid = await Isolate.run(
          () => verifyFileSha256(tempFilePath, asset.digest!),
        );
        if (!isValid) {
          throw SecurityException('SHA-256 checksum verification failed for $safeAssetName.');
        }
      }

      cancelToken?.throwIfCancelled();

      // 3. Safe Extraction into sibling staging directory on background Isolate
      onStatusUpdate?.call('Extracting application bundle...');
      stagingDir.createSync(recursive: true);

      final stagingPath = stagingDir.path;
      await Isolate.run(() => extractArchiveSafely(tempFilePath, stagingPath));

      cancelToken?.throwIfCancelled();

      // 4. Locate & validate executable inside staging directory BEFORE touching the existing install
      final candidates = <String>[
        defaultExecutableName,
        ...candidateExecutableNames,
      ];
      final stagedExePath = registry.findExecutableInDirectoryCandidates(
        stagingDir.path,
        candidates,
      );
      if (stagedExePath == null) {
        throw Exception(
          'Application extracted successfully, but executable could not be identified in $targetDir',
        );
      }

      // On Unix systems, ensure executable permission on the resolved main binary
      if (!Platform.isWindows) {
        try {
          if (File(stagedExePath).existsSync()) {
            Process.runSync('chmod', ['+x', stagedExePath]);
          }
        } catch (_) {}
      }

      // 5. Atomic swap: move current target -> backup, staging -> target, rollback on error
      onStatusUpdate?.call('Finalizing installation...');
      final destinationDir = Directory(targetDir);
      var movedExistingToBackup = false;

      if (destinationDir.existsSync()) {
        await _renameDirectoryWithRetry(destinationDir, backupDir.path);
        movedExistingToBackup = true;
      }

      try {
        await _renameDirectoryWithRetry(stagingDir, destinationDir.path);
      } catch (e) {
        // Roll back the previous installation so the user never loses a working app
        if (movedExistingToBackup && backupDir.existsSync() && !destinationDir.existsSync()) {
          try {
            await _renameDirectoryWithRetry(backupDir, destinationDir.path);
          } catch (_) {}
        }
        rethrow;
      }

      final relativeExe = p.relative(stagedExePath, from: stagingDir.path);
      final finalExePath = p.join(destinationDir.path, relativeExe);
      final workerBinaryName = '${defaultExecutableName}_cli';
      final cliExePath = registry.findCliWorkerInDirectory(
        destinationDir.path,
        workerBinaryName,
      );
      if (cliExePath != null && (Platform.isLinux || Platform.isMacOS)) {
        try {
          Process.runSync('chmod', ['+x', cliExePath]);
        } catch (_) {}
      }

      // 6. Save to local app registry (atomic write)
      registry.recordInstallation(
        InstalledAppRecord(
          appId: appId,
          version: release.tagName,
          installPath: destinationDir.path,
          executablePath: finalExePath,
          cliExecutablePath: cliExePath,
          installedAt: DateTime.now(),
        ),
      );

      // 7. Best-effort cleanup of old backup directory
      if (movedExistingToBackup && backupDir.existsSync()) {
        try {
          await LocalAppRegistry.deleteDirectoryWithRetry(backupDir);
        } catch (_) {
          // Leave for next cleanup pass; new install is already active
        }
      }

      onStatusUpdate?.call('Installation complete');
      return finalExePath;
    } finally {
      try {
        if (stagingDir.existsSync()) {
          stagingDir.deleteSync(recursive: true);
        }
      } catch (_) {}
      try {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    }
  }

  static Future<void> _renameDirectoryWithRetry(
    Directory source,
    String newPath, {
    int maxAttempts = 5,
    Duration initialDelay = const Duration(milliseconds: 150),
  }) async {
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        source.renameSync(newPath);
        return;
      } on FileSystemException {
        if (attempt == maxAttempts) rethrow;
        await Future<void>.delayed(initialDelay * attempt);
      }
    }
  }

  static void _cleanupStaleWorkDirs(Directory appsRootDir, String safeAppId) {
    if (!appsRootDir.existsSync()) return;
    final stagingPrefix = '.$safeAppId.staging-';
    final oldPrefix = '.$safeAppId.old-';
    try {
      for (final entity in appsRootDir.listSync(followLinks: false)) {
        if (entity is Directory) {
          final name = p.basename(entity.path);
          if (name.startsWith(stagingPrefix) || name.startsWith(oldPrefix)) {
            try {
              entity.deleteSync(recursive: true);
            } catch (_) {}
          }
        }
      }
    } catch (_) {}
  }

  static String _validateArchiveEntryPath(String rawName, String canonicalDest) {
    final entryName = rawName.replaceAll('\\', '/');
    final segments = p.posix.split(entryName);
    if (p.posix.isAbsolute(entryName) ||
        entryName.contains(':') ||
        segments.contains('..')) {
      throw SecurityException('Archive entry contains forbidden path traversal: $rawName');
    }

    final resolvedPath = p.canonicalize(p.join(canonicalDest, entryName));
    if (!p.isWithin(canonicalDest, resolvedPath) && resolvedPath != canonicalDest) {
      throw SecurityException('Archive entry escapes destination directory: $rawName');
    }
    return resolvedPath;
  }

  static String _validateSymlinkTarget(
    String resolvedLinkPath,
    String rawTarget,
    String canonicalDest,
  ) {
    final normalizedTarget = rawTarget.replaceAll('\\', '/').trim();
    if (normalizedTarget.isEmpty ||
        p.posix.isAbsolute(normalizedTarget) ||
        normalizedTarget.contains(':')) {
      throw SecurityException('Archive symlink has forbidden target: $rawTarget');
    }

    final resolvedTarget = p.canonicalize(
      p.join(p.dirname(resolvedLinkPath), normalizedTarget),
    );
    if (!p.isWithin(canonicalDest, resolvedTarget) && resolvedTarget != canonicalDest) {
      throw SecurityException('Archive symlink escapes destination directory: $rawTarget');
    }
    return normalizedTarget;
  }

  static bool _hasSymlinkAncestor(String canonicalDest, String targetPath) {
    var current = p.dirname(targetPath);
    while (p.isWithin(canonicalDest, current)) {
      if (FileSystemEntity.isLinkSync(current)) {
        return true;
      }
      final parent = p.dirname(current);
      if (parent == current) break;
      current = parent;
    }
    return false;
  }

  static void _restoreUnixPermissions(String filePath, int unixPermissions) {
    if (Platform.isWindows) return;
    final perms = unixPermissions & 0x1ff;
    if (perms == 0) return;
    // Restore whenever execute bits or non-default permissions are set.
    if ((perms & 0x111) != 0 || perms != 0x1a4) {
      try {
        final octal = perms.toRadixString(8).padLeft(3, '0');
        Process.runSync('chmod', [octal, filePath]);
      } catch (_) {}
    }
  }

  static void _extractEntryToDisk(
    ArchiveFile entry,
    String canonicalDest,
    List<({String linkPath, String target})> pendingLinks,
  ) {
    final resolvedPath = _validateArchiveEntryPath(entry.name, canonicalDest);

    if (entry.isSymbolicLink) {
      final safeTarget = _validateSymlinkTarget(
        resolvedPath,
        entry.symbolicLink ?? '',
        canonicalDest,
      );
      pendingLinks.add((linkPath: resolvedPath, target: safeTarget));
      return;
    }

    if (entry.isFile) {
      final outFile = File(resolvedPath);
      outFile.parent.createSync(recursive: true);
      final bufSize = entry.size > 0 && entry.size < 65536 ? entry.size : 65536;
      final output = OutputFileStream(resolvedPath, bufferSize: bufSize);
      try {
        entry.writeContent(output);
      } catch (_) {
        output.closeSync();
        if (outFile.existsSync()) {
          try {
            outFile.deleteSync();
          } catch (_) {}
        }
        rethrow;
      }
      output.closeSync();
      _restoreUnixPermissions(resolvedPath, entry.unixPermissions);
    } else {
      Directory(resolvedPath).createSync(recursive: true);
    }
  }

  static void _createAndVerifySymlinks(
    String canonicalDest,
    List<({String linkPath, String target})> pendingLinks,
  ) {
    if (pendingLinks.isEmpty) return;

    final created = <({String linkPath, String target})>[];
    for (final link in pendingLinks) {
      if (_hasSymlinkAncestor(canonicalDest, link.linkPath)) {
        throw SecurityException(
          'Archive symlink path traverses another symlink: ${link.linkPath}',
        );
      }
      final parentDir = Directory(p.dirname(link.linkPath));
      if (!parentDir.existsSync()) {
        parentDir.createSync(recursive: true);
      }
      if (FileSystemEntity.typeSync(link.linkPath, followLinks: false) !=
          FileSystemEntityType.notFound) {
        continue;
      }
      Link(link.linkPath).createSync(link.target);
      created.add(link);
    }

    // Re-verify real resolved targets after all symlinks exist so chained links
    // (e.g. macOS Versions/Current) are allowed only while staying contained.
    final realDest = p.canonicalize(Directory(canonicalDest).resolveSymbolicLinksSync());
    for (final link in created) {
      final targetType = FileSystemEntity.typeSync(link.linkPath, followLinks: true);
      if (targetType == FileSystemEntityType.notFound) {
        continue;
      }
      final resolvedReal = p.canonicalize(
        targetType == FileSystemEntityType.directory
            ? Directory(link.linkPath).resolveSymbolicLinksSync()
            : File(link.linkPath).resolveSymbolicLinksSync(),
      );
      if (!p.isWithin(realDest, resolvedReal) && resolvedReal != realDest) {
        try {
          Link(link.linkPath).deleteSync();
        } catch (_) {}
        throw SecurityException(
          'Archive symlink resolves outside destination directory: ${link.linkPath} -> ${link.target}',
        );
      }
    }
  }

  /// Extracts a `.zip`, `.tar.gz`, or `.tgz` archive into [destinationPath]
  /// using streaming I/O while enforcing strict Zip Slip and symlink
  /// containment checks and preserving Unix file permissions and contained symlinks.
  static void extractArchiveSafely(String archivePath, String destinationPath) {
    final destDir = Directory(destinationPath);
    if (!destDir.existsSync()) {
      destDir.createSync(recursive: true);
    }
    final canonicalDest = p.canonicalize(destinationPath);
    final lowerPath = archivePath.toLowerCase();
    final pendingLinks = <({String linkPath, String target})>[];

    if (lowerPath.endsWith('.zip')) {
      final input = InputFileStream(archivePath);
      var inputClosed = false;
      try {
        final archive = ZipDecoder().decodeStream(input);

        // Pre-validate all entry paths & symlink targets before writing anything
        for (final entry in archive) {
          final resolvedPath = _validateArchiveEntryPath(entry.name, canonicalDest);
          if (entry.isSymbolicLink) {
            _validateSymlinkTarget(
              resolvedPath,
              entry.symbolicLink ?? '',
              canonicalDest,
            );
          }
        }

        // On macOS, use `ditto -x -k` after strict entry validation so `.app`
        // bundle symlinks, permissions, xattrs, and code signatures stay intact.
        if (Platform.isMacOS) {
          input.closeSync();
          inputClosed = true;
          final result = Process.runSync('ditto', ['-x', '-k', archivePath, canonicalDest]);
          if (result.exitCode == 0) {
            return;
          }
          // Fall back to Dart streaming extraction if ditto fails
          final retryInput = InputFileStream(archivePath);
          try {
            final retryArchive = ZipDecoder().decodeStream(retryInput);
            for (final entry in retryArchive) {
              _extractEntryToDisk(entry, canonicalDest, pendingLinks);
            }
          } finally {
            retryInput.closeSync();
          }
        } else {
          for (final entry in archive) {
            _extractEntryToDisk(entry, canonicalDest, pendingLinks);
          }
        }
      } finally {
        if (!inputClosed) {
          input.closeSync();
        }
      }
    } else if (lowerPath.endsWith('.tar.gz') || lowerPath.endsWith('.tgz')) {
      final fileInput = InputFileStream(archivePath);
      InputStream? tarInput;
      try {
        tarInput = GZipDecoder().decodeLazy(fileInput);
        TarDecoder().decodeStream(
          tarInput,
          keepEntries: false,
          callback: (entry) {
            _extractEntryToDisk(entry, canonicalDest, pendingLinks);
          },
        );
      } finally {
        tarInput?.closeSync();
        fileInput.closeSync();
      }
    } else {
      throw Exception('Unsupported archive format for $archivePath');
    }

    _createAndVerifySymlinks(canonicalDest, pendingLinks);
  }
}

class SecurityException implements Exception {
  final String message;
  const SecurityException(this.message);

  @override
  String toString() => 'SecurityException: $message';
}
