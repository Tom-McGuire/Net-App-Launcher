import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/app_catalog_metadata.dart';

/// Manages per-user Freedesktop `.desktop` entries under
/// `~/.local/share/applications/` on Linux so GNOME Shell (Wayland & X11) can
/// match running suite application windows to their bundled custom PNG icons
/// instead of falling back to the generic settings cog.
class LinuxDesktopEntryService {
  final String? _customApplicationsDir;
  final bool _isLinux;

  LinuxDesktopEntryService({
    String? customApplicationsDir,
    bool? isLinuxOverride,
  })  : _customApplicationsDir = customApplicationsDir,
        _isLinux = isLinuxOverride ?? Platform.isLinux;

  /// Resolves the canonical `APPLICATION_ID` for [definition].
  static String resolveApplicationId(AppCatalogMetadata definition) {
    final explicit = definition.linuxApplicationId?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit;
    }
    return 'io.github.tommcguire.${definition.defaultExecutableName}';
  }

  /// Resolves the target `~/.local/share/applications` directory.
  String? _resolveApplicationsDir() {
    if (_customApplicationsDir != null && _customApplicationsDir.isNotEmpty) {
      return _customApplicationsDir;
    }
    final xdgDataHome = Platform.environment['XDG_DATA_HOME'];
    if (xdgDataHome != null && xdgDataHome.trim().isNotEmpty) {
      return p.join(xdgDataHome.trim(), 'applications');
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.trim().isNotEmpty) {
      return p.join(home.trim(), '.local', 'share', 'applications');
    }
    return null;
  }

  /// Finds the bundled `app_icon.png` next to [executablePath], if present.
  static String? findBundledIconPath(String executablePath) {
    final bundleDir = p.dirname(executablePath);
    final candidates = [
      p.join(bundleDir, 'data', 'flutter_assets', 'assets', 'icons', 'app_icon.png'),
      p.join(bundleDir, 'assets', 'icons', 'app_icon.png'),
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) {
        return candidate;
      }
    }
    return null;
  }

  /// Writes or refreshes `~/.local/share/applications/<APPLICATION_ID>.desktop`
  /// on Linux. Returns the written file path, or `null` when skipped.
  String? registerApp({
    required AppCatalogMetadata definition,
    required String executablePath,
  }) {
    if (!_isLinux) return null;

    final appsDir = _resolveApplicationsDir();
    if (appsDir == null) return null;

    final appId = resolveApplicationId(definition);
    final iconPath = findBundledIconPath(executablePath);

    final dir = Directory(appsDir);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }

    final cleanName = _sanitizeDesktopValue(definition.name);
    final cleanComment = _sanitizeDesktopValue(definition.summary);
    final escapedExec = executablePath.replaceAll('"', '\\"');

    final lines = <String>[
      '[Desktop Entry]',
      'Type=Application',
      'Name=$cleanName',
      'Comment=$cleanComment',
      'Exec="$escapedExec" %U',
      if (iconPath != null) 'Icon=$iconPath',
      'StartupWMClass=$appId',
      'Terminal=false',
      'NoDisplay=true',
      'Categories=Network;Utility;',
      '',
    ];

    final desktopFilePath = p.join(appsDir, '$appId.desktop');
    File(desktopFilePath).writeAsStringSync(lines.join('\n'));
    return desktopFilePath;
  }

  /// Removes the per-user `.desktop` file created for [definition], if present.
  void unregisterApp(AppCatalogMetadata definition) {
    if (!_isLinux) return;

    final appsDir = _resolveApplicationsDir();
    if (appsDir == null) return;

    final appId = resolveApplicationId(definition);
    final desktopFile = File(p.join(appsDir, '$appId.desktop'));
    if (desktopFile.existsSync()) {
      desktopFile.deleteSync();
    }
  }

  static String _sanitizeDesktopValue(String value) {
    return value.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
  }
}
