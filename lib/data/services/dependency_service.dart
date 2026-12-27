import 'dart:async';
import 'dart:io';
import 'package:network_suite_shared/network_suite_shared_core.dart';
import '../../domain/models/dependency_info.dart';

class DependencyService {
  static const Duration defaultProcessTimeout = Duration(seconds: 5);

  DependencyService({
    CaptureBinaryLocator? captureLocator,
    this.processTimeout = defaultProcessTimeout,
  }) : _captureLocator = captureLocator ?? CaptureBinaryLocator();

  final CaptureBinaryLocator _captureLocator;
  final Duration processTimeout;
  final Map<String, DependencyInfo> _cache = {};

  void clearCache() => _cache.clear();

  static CaptureTool? _matchCaptureTool(String binaryId) {
    final normalized = binaryId.trim().toLowerCase();
    for (final tool in CaptureTool.values) {
      if (tool.executableName == normalized) {
        return tool;
      }
    }
    return null;
  }

  /// Checks whether a required external CLI utility is installed on the host system.
  ///
  /// For packet capture binaries (`tshark`, `dumpcap`, `tcpdump`), delegates to
  /// [CaptureBinaryLocator] so standard OS install directories and capture-tool
  /// version flags are handled consistently across platforms.
  Future<DependencyInfo> checkDependency({
    required String id,
    required String name,
    required String installCommand,
    bool forceRefresh = false,
  }) async {
    final cacheKey = id.trim().toLowerCase();
    if (!forceRefresh && _cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    final captureTool = _matchCaptureTool(id);
    if (captureTool != null) {
      CaptureBinaryInfo? info;
      try {
        info = await _captureLocator
            .locateBinary(captureTool, fetchVersion: true)
            .timeout(processTimeout);
      } catch (_) {
        info = null;
      }
      final result = DependencyInfo(
        id: id,
        name: name,
        isInstalled: info != null,
        version: info?.version,
        installCommand: installCommand,
      );
      _cache[cacheKey] = result;
      return result;
    }

    final binary = cacheKey;
    String? version;
    bool isInstalled = false;

    try {
      // 1. Check path resolution with timeout
      final whichCmd = Platform.isWindows ? 'where.exe' : 'which';
      final pathResult = await Process.run(whichCmd, [binary]).timeout(processTimeout);

      if (pathResult.exitCode == 0) {
        isInstalled = true;

        // 2. Query version string with timeout
        try {
          final verResult = await Process.run(binary, ['--version']).timeout(processTimeout);
          if (verResult.exitCode == 0) {
            final output = verResult.stdout.toString().split('\n').first.trim();
            version = output;
          }
        } catch (_) {
          // Binary exists even if --version is unrecognized or times out
        }
      }
    } catch (_) {
      isInstalled = false;
    }

    final result = DependencyInfo(
      id: id,
      name: name,
      isInstalled: isInstalled,
      version: version,
      installCommand: installCommand,
    );
    _cache[cacheKey] = result;
    return result;
  }

  /// Diagnoses OS packet-capture permissions for [tool] via [CaptureBinaryLocator].
  Future<CapturePermissionResult> checkCapturePermissions(
    CaptureTool tool, {
    String? customPath,
  }) {
    return _captureLocator.checkCapturePermissions(
      tool,
      customPath: customPath,
    );
  }
}
