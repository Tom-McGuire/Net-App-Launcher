import 'dart:io';

import 'package:scout_launcher/cli/scout_cli_runner.dart';

/// Thin entrypoint trampoline for the unified `scout` CLI binary.
///
/// Compile to a native pure-Dart AOT executable via:
/// `dart compile exe bin/scout.dart -o scout`
Future<void> main(List<String> args) async {
  exitCode = await runScoutCli(args);
}
