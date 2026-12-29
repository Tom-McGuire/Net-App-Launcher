import 'package:network_suite_shared/network_suite_shared_core.dart';

/// Pure-Dart suite-level constants shared by both the Flutter GUI and the
/// compiled `scout` CLI binary (zero Flutter / `material_ui` dependencies).
abstract final class SuiteMetadataConstants {
  static const String appId = 'scout-launcher';
  static const String appTitle = 'Scout Launcher';
  static const String currentVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: 'v1.1.2',
  );
  static const String launcherRepoName = 'Scout-Launcher';
  static const String legacyLauncherRepoName = 'Net-App-Launcher';
  static const String defaultGithubOwner = 'Tom-McGuire';

  /// Standard apps storage directory path under `<rootDataDir>/apps`.
  static const String appDirectoryName = 'NetworkSuite';
}

/// Pure-Dart metadata entry for an application in the Scout Desktop Suite.
///
/// Extended by `AppCatalogDefinition` in `lib/core/constants.dart` to attach a
/// Flutter `IconData` for the GUI without pulling `material_ui` into `scout`.
class AppCatalogMetadata {
  final String id;
  final String alias;
  final String name;
  final String repoName;
  final String defaultExecutableName;
  final String workerExecutableName;
  final int controlPort;
  final String? linuxApplicationId;
  final String? legacyId;
  final String? legacyRepoName;
  final String? legacyExecutableName;
  final String category;
  final String summary;
  final String? dependencyId;
  final String? dependencyName;
  final String? dependencyInstallCmd;
  final String? manualUrl;

  const AppCatalogMetadata({
    required this.id,
    required this.alias,
    required this.name,
    required this.repoName,
    required this.defaultExecutableName,
    required this.workerExecutableName,
    required this.controlPort,
    this.linuxApplicationId,
    this.legacyId,
    this.legacyRepoName,
    this.legacyExecutableName,
    required this.category,
    required this.summary,
    this.dependencyId,
    this.dependencyName,
    this.dependencyInstallCmd,
    this.manualUrl,
  });

  /// Candidate executable basenames in priority order (new name first, then legacy).
  List<String> get candidateExecutableNames => [
        defaultExecutableName,
        if (legacyExecutableName != null && legacyExecutableName!.isNotEmpty)
          legacyExecutableName!,
      ];

  /// Default GitHub raw URL for this app's PDF user manual on `main`.
  String get defaultManualUrl =>
      'https://raw.githubusercontent.com/${SuiteMetadataConstants.defaultGithubOwner}/$repoName/main/USER_MANUAL.pdf';

  /// Effective candidate URL for this app's PDF manual.
  String get effectiveManualUrl =>
      (manualUrl != null && manualUrl!.trim().isNotEmpty)
          ? manualUrl!.trim()
          : defaultManualUrl;
}

/// Pure-Dart catalog of all known Scout Suite applications.
abstract final class SuiteCatalogMetadata {
  static const List<AppCatalogMetadata> catalog = [
    AppCatalogMetadata(
      id: 'arp-scout',
      alias: 'arp',
      name: 'ARP & Subnet Scout',
      repoName: 'ARP-Scout',
      defaultExecutableName: 'arp_scout',
      workerExecutableName: 'arp_scout_cli',
      controlPort: SuiteControlPorts.arpScout,
      category: 'Discovery & Topology',
      summary:
          'L2/L3 active subnet discovery, ARP table cache auditing, and duplicate IP/MAC conflict triage.',
    ),
    AppCatalogMetadata(
      id: 'packet-scout',
      alias: 'packet',
      name: 'Packet Scout',
      repoName: 'Packet-Scout',
      defaultExecutableName: 'packet_scout',
      workerExecutableName: 'packet_scout_cli',
      controlPort: SuiteControlPorts.packetScout,
      legacyId: 'packet-inspector',
      legacyRepoName: 'Packet-Inspector',
      legacyExecutableName: 'packet_inspector',
      category: 'Traffic & Analysis',
      summary:
          'High-density packet decoder, stream reconstructor, and hex byte inspector for PCAP and live traffic.',
    ),
    AppCatalogMetadata(
      id: 'service-scout',
      alias: 'service',
      name: 'Service Scout',
      repoName: 'Service-Scout',
      defaultExecutableName: 'service_scout',
      workerExecutableName: 'service_scout_cli',
      controlPort: SuiteControlPorts.serviceScout,
      legacyId: 'net-services',
      legacyRepoName: 'Net-Services',
      legacyExecutableName: 'net_services',
      category: 'Services & Config',
      summary:
          'Configurable standalone DHCP, DNS, and NTP network servers for isolated lab testing.',
    ),
    AppCatalogMetadata(
      id: 'syslog-scout',
      alias: 'syslog',
      name: 'Syslog Scout',
      repoName: 'Syslog-Scout',
      defaultExecutableName: 'syslog_scout',
      workerExecutableName: 'syslog_scout_cli',
      controlPort: SuiteControlPorts.syslogScout,
      legacyId: 'syslog-server',
      legacyRepoName: 'Syslog-Server',
      legacyExecutableName: 'syslog_server',
      category: 'Monitoring & Health',
      summary:
          'RFC 3164 / 5424 high-speed UDP/TCP syslog collector with structured filtering and SQLite storage.',
    ),
    AppCatalogMetadata(
      id: 'tshark-interface',
      alias: 'tshark',
      name: 'TShark Interface',
      repoName: 'TShark-Interface',
      defaultExecutableName: 'tshark_interface',
      workerExecutableName: 'tshark_interface_cli',
      controlPort: SuiteControlPorts.tsharkInterface,
      category: 'Traffic & Analysis',
      summary:
          'Modern GUI capture engine and real-time frontend for Wireshark TShark.',
      dependencyId: 'tshark',
      dependencyName: 'Wireshark / TShark',
      dependencyInstallCmd:
          'winget install -e --id WiresharkFoundation.Wireshark',
    ),
    AppCatalogMetadata(
      id: 'bench-scout',
      alias: 'bench',
      name: 'Bench Scout',
      repoName: 'Bench-Scout',
      defaultExecutableName: 'bench_scout',
      workerExecutableName: 'bench_scout_cli',
      controlPort: SuiteControlPorts.benchScout,
      legacyId: 'net-bench',
      legacyRepoName: 'Net-Bench',
      legacyExecutableName: 'net_bench',
      category: 'Traffic & Analysis',
      summary:
          'Bandwidth, latency, and packet loss benchmarking with integrated iPerf3 client/server.',
      dependencyId: 'iperf3',
      dependencyName: 'iPerf3',
      dependencyInstallCmd: 'winget install -e --id ar51an.iPerf3',
    ),
    AppCatalogMetadata(
      id: 'multicast-scout',
      alias: 'multicast',
      name: 'Multicast Scout',
      repoName: 'Multicast-Scout',
      defaultExecutableName: 'multicast_scout',
      workerExecutableName: 'multicast_scout_cli',
      controlPort: SuiteControlPorts.multicastScout,
      legacyId: 'igmp-tester',
      legacyRepoName: 'IGMP-Tester',
      legacyExecutableName: 'igmp_tester',
      category: 'Traffic & Analysis',
      summary:
          'IGMPv1/v2/v3 multicast group simulation, query injection, and multicast stream diagnostics.',
    ),
    AppCatalogMetadata(
      id: 'net-router',
      alias: 'router',
      name: 'Net Router',
      repoName: 'Net-Router',
      defaultExecutableName: 'net_router',
      workerExecutableName: 'net_router_cli',
      controlPort: SuiteControlPorts.netRouter,
      category: 'Services & Config',
      summary:
          'Virtual L3 software router, static route routing table tester, and NAT emulator.',
    ),
    AppCatalogMetadata(
      id: 'route-scout',
      alias: 'route',
      name: 'Route Scout',
      repoName: 'Route-Scout',
      defaultExecutableName: 'route_scout',
      workerExecutableName: 'route_scout_cli',
      controlPort: SuiteControlPorts.routeScout,
      legacyId: 'net-route-scout',
      legacyRepoName: 'Net-Route-Scout',
      legacyExecutableName: 'net_route_scout',
      category: 'Discovery & Topology',
      summary:
          'Visual multi-hop network topology discovery and traceroute mapper with shared device identity integration.',
    ),
    AppCatalogMetadata(
      id: 'ip-setter',
      alias: 'ip',
      name: 'IP Setter',
      repoName: 'IP-Switcher',
      defaultExecutableName: 'ip_setter',
      workerExecutableName: 'ip_setter_cli',
      controlPort: SuiteControlPorts.ipSetter,
      category: 'Services & Config',
      summary:
          'One-click network adapter preset switching (Static IPv4, DHCP, Gateway, DNS, alias IPs) with live NIC telemetry and rollback.',
    ),
    AppCatalogMetadata(
      id: 'socket-scout',
      alias: 'socket',
      name: 'Socket Scout',
      repoName: 'Socket-Scout',
      defaultExecutableName: 'socket_scout',
      workerExecutableName: 'socket_scout_cli',
      controlPort: SuiteControlPorts.socketScout,
      linuxApplicationId: 'com.networksuite.socket_scout',
      category: 'Discovery & Topology',
      summary:
          'Switch Port Identifier (LLDP & CDP listener) for mapping physical wall sockets to switch ports, VLANs, and device identities.',
    ),
    AppCatalogMetadata(
      id: 'design-scout',
      alias: 'design',
      name: 'Design Scout',
      repoName: 'Design-Scout',
      defaultExecutableName: 'design_scout',
      workerExecutableName: 'design_scout_cli',
      controlPort: SuiteControlPorts.designScout,
      linuxApplicationId: 'com.tommcguire.design_scout',
      legacyId: 'net-design',
      legacyRepoName: 'Net-Design',
      legacyExecutableName: 'net_design',
      category: 'Discovery & Topology',
      summary:
          'Vendor-neutral network topology canvas, VLAN/STP simulation, and subnet planning design sandbox.',
    ),
    AppCatalogMetadata(
      id: 'show-scout',
      alias: 'show',
      name: 'Show Scout',
      repoName: 'Show-Scout',
      defaultExecutableName: 'show_scout',
      workerExecutableName: 'show_scout_cli',
      controlPort: SuiteControlPorts.showScout,
      linuxApplicationId: 'com.tommcguire.show_scout',
      category: 'Monitoring & Health',
      summary:
          'Live production & AV network health monitor with SNMPv2c switch telemetry, Syslog correlation, and baseline diffing.',
    ),
    AppCatalogMetadata(
      id: 'power-scout',
      alias: 'power',
      name: 'Power Scout',
      repoName: 'Power-Scout',
      defaultExecutableName: 'power_scout',
      workerExecutableName: 'power_scout_cli',
      controlPort: SuiteControlPorts.powerScout,
      linuxApplicationId: 'com.tommcguire.power_scout',
      category: 'Monitoring & Health',
      summary:
          'Fluke power quality and troubleshooting analyzer for voltage, harmonics, load profiling, and event diagnostics.',
    ),
    AppCatalogMetadata(
      id: 'console-scout',
      alias: 'console',
      name: 'Console Scout',
      repoName: 'Console-Scout',
      defaultExecutableName: 'console_scout',
      workerExecutableName: 'console_scout_cli',
      controlPort: SuiteControlPorts.consoleScout,
      category: 'Services & Config',
      summary:
          'Line-buffered, character-paced serial and SSH console terminal for configuring switches, routers, and AV hardware.',
    ),
  ];

  /// Looks up an [AppCatalogMetadata] by canonical `id`, short `alias`,
  /// `legacyId`, or `repoName` (case-insensitive).
  static AppCatalogMetadata? findByIdOrAlias(String idOrAlias) {
    final normalized = idOrAlias.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final entry in catalog) {
      if (entry.id == normalized ||
          entry.alias == normalized ||
          entry.repoName.toLowerCase() == normalized ||
          entry.legacyId?.toLowerCase() == normalized ||
          entry.legacyRepoName?.toLowerCase() == normalized) {
        return entry;
      }
    }
    return null;
  }
}
