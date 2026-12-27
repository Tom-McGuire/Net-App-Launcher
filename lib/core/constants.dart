import 'package:material_ui/material_ui.dart';

import 'app_catalog_metadata.dart';

export 'app_catalog_metadata.dart';

class SuiteConstants {
  static const String appTitle = SuiteMetadataConstants.appTitle;
  static const String currentVersion = SuiteMetadataConstants.currentVersion;
  static const String launcherRepoName =
      SuiteMetadataConstants.launcherRepoName;
  static const String legacyLauncherRepoName =
      SuiteMetadataConstants.legacyLauncherRepoName;
  static const String defaultGithubOwner =
      SuiteMetadataConstants.defaultGithubOwner;

  /// Standard apps storage directory path under %LOCALAPPDATA%\NetworkSuite\apps
  static const String appDirectoryName =
      SuiteMetadataConstants.appDirectoryName;

  static const Map<String, IconData> _iconByAppId = {
    'arp-scout': Icons.radar,
    'packet-scout': Icons.analytics,
    'service-scout': Icons.dns,
    'syslog-scout': Icons.receipt_long,
    'tshark-interface': Icons.terminal,
    'bench-scout': Icons.speed,
    'multicast-scout': Icons.settings_input_antenna,
    'net-router': Icons.alt_route,
    'route-scout': Icons.hub,
    'ip-setter': Icons.tune,
    'socket-scout': Icons.lan,
    'design-scout': Icons.account_tree,
    'show-scout': Icons.monitor_heart,
    'power-scout': Icons.bolt,
    'console-scout': Icons.cable,
  };

  /// Known applications in the Network Suite (with GUI [IconData] attached).
  /// All are checked against GitHub Releases API; only publicly released apps
  /// (or locally installed ones) are displayed in the launcher catalogue.
  static final List<AppCatalogDefinition> catalog = List.unmodifiable(
    SuiteCatalogMetadata.catalog.map(
      (meta) => AppCatalogDefinition.fromMetadata(
        meta,
        icon: _iconByAppId[meta.id] ?? Icons.apps,
      ),
    ),
  );
}

class AppCatalogDefinition extends AppCatalogMetadata {
  final IconData icon;

  const AppCatalogDefinition({
    required super.id,
    String? alias,
    required super.name,
    required super.repoName,
    required super.defaultExecutableName,
    String? workerExecutableName,
    super.controlPort = 0,
    super.linuxApplicationId,
    super.legacyId,
    super.legacyRepoName,
    super.legacyExecutableName,
    required super.category,
    required super.summary,
    required this.icon,
    super.dependencyId,
    super.dependencyName,
    super.dependencyInstallCmd,
    super.manualUrl,
  }) : super(
          alias: alias ?? id,
          workerExecutableName:
              workerExecutableName ?? '${defaultExecutableName}_cli',
        );

  factory AppCatalogDefinition.fromMetadata(
    AppCatalogMetadata meta, {
    required IconData icon,
  }) {
    return AppCatalogDefinition(
      id: meta.id,
      alias: meta.alias,
      name: meta.name,
      repoName: meta.repoName,
      defaultExecutableName: meta.defaultExecutableName,
      workerExecutableName: meta.workerExecutableName,
      controlPort: meta.controlPort,
      linuxApplicationId: meta.linuxApplicationId,
      legacyId: meta.legacyId,
      legacyRepoName: meta.legacyRepoName,
      legacyExecutableName: meta.legacyExecutableName,
      category: meta.category,
      summary: meta.summary,
      icon: icon,
      dependencyId: meta.dependencyId,
      dependencyName: meta.dependencyName,
      dependencyInstallCmd: meta.dependencyInstallCmd,
      manualUrl: meta.manualUrl,
    );
  }
}
