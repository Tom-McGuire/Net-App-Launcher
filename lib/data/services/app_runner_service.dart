import 'dart:async';
import 'dart:io';
import 'local_app_registry.dart';

class AppRunnerService {
  final Map<String, Process> _runningProcesses = {};
  final Map<String, String> _macOsBundlePaths = {};

  bool isAppRunning(String appId) => _runningProcesses.containsKey(appId);

  /// Launches an application process and tracks its running state.
  ///
  /// Throws a [StateError] if [appId] is already running to prevent duplicate
  /// instances from overwriting process tracking or contending for sockets.
  Future<Process> launchApp({
    required String appId,
    required String executablePath,
    List<String> arguments = const [],
    void Function()? onExited,
  }) async {
    if (isAppRunning(appId)) {
      throw StateError('Application "$appId" is already running.');
    }

    if (!LocalAppRegistry.executableExists(executablePath)) {
      throw Exception('Target executable does not exist at $executablePath');
    }

    late final Process process;
    final isMacBundleLaunch = Platform.isMacOS &&
        executablePath.toLowerCase().endsWith('.app') &&
        Directory(executablePath).existsSync();

    if (isMacBundleLaunch) {
      process = await Process.start(
        'open',
        ['-W', '-a', executablePath, if (arguments.isNotEmpty) ...['--args', ...arguments]],
        mode: ProcessStartMode.normal,
      );
    } else {
      final file = File(executablePath);
      process = await Process.start(
        executablePath,
        arguments,
        mode: ProcessStartMode.normal,
        workingDirectory: file.parent.path,
      );
    }

    // Drain stdout and stderr streams so child process never blocks on full OS pipes
    process.stdout.drain<void>().catchError((_) {});
    process.stderr.drain<void>().catchError((_) {});

    _runningProcesses[appId] = process;
    if (isMacBundleLaunch) {
      _macOsBundlePaths[appId] = executablePath;
    }

    void handleExit() {
      if (identical(_runningProcesses[appId], process)) {
        _runningProcesses.remove(appId);
        _macOsBundlePaths.remove(appId);
        onExited?.call();
      }
    }

    // Track exit
    process.exitCode.then((_) => handleExit()).catchError((_) => handleExit());

    return process;
  }

  /// Terminates a launched process if tracked and waits for it to exit
  /// (escalating to SIGKILL after [timeout]) so file locks are released before
  /// updates or uninstalls modify the install directory.
  Future<void> terminateApp(
    String appId, {
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final process = _runningProcesses[appId];
    if (process == null) return;

    final macBundlePath = _macOsBundlePaths[appId];
    if (Platform.isMacOS && macBundlePath != null) {
      // Request graceful quit for apps started through `open -W -a`
      try {
        await Process.run('osascript', [
          '-e',
          'tell application "${macBundlePath.replaceAll('"', '\\"')}" to quit',
        ]).timeout(const Duration(seconds: 2));
      } catch (_) {}
    }

    process.kill(ProcessSignal.sigterm);

    try {
      await process.exitCode.timeout(timeout);
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
      try {
        await process.exitCode.timeout(const Duration(seconds: 2));
      } catch (_) {}
    } catch (_) {
      // Process may already have exited
    } finally {
      if (identical(_runningProcesses[appId], process)) {
        _runningProcesses.remove(appId);
        _macOsBundlePaths.remove(appId);
      }
    }
  }
}
