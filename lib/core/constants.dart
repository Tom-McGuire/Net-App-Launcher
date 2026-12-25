import 'package:material_ui/material_ui.dart';

class SuiteConstants {
  static const String appTitle = 'Scout Launcher';
  static const String currentVersion = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: 'v1.0.1',
  );
  static const String launcherRepoName = 'Scout-Launcher';
  static const String legacyLauncherRepoName = 'Net-App-Launcher';
  static const String defaultGithubOwner = 'Tom-McGuire';

  /// Standard apps storage directory path under %LOCALAPPDATA%\NetworkSuite\apps
  static const String appDirectoryName = 'NetworkSuite';

  /// Known applications in the Network Suite.
  /// All are checked against GitHub Releases API; only publicly released apps
  /// (or locally installed ones) are displayed in the launcher catalogue.
  static const List<AppCatalogDefinition> catalog = [
    AppCatalogDefinition(
      id: 'arp-scout',
      name: 'ARP & Subnet Scout',
      repoName: 'ARP-Scout',
      defaultExecutableName: 'arp_scout',
      category: 'Discovery & Topology',
      summary: 'L2/L3 active subnet discovery, ARP table cache auditing, and duplicate IP/MAC conflict triage.',
      icon: Icons.radar,
    ),
    AppCatalogDefinition(
      id: 'packet-scout',
      name: 'Packet Scout',
      repoName: 'Packet-Scout',
      defaultExecutableName: 'packet_scout',
      legacyId: 'packet-inspector',
      legacyRepoName: 'Packet-Inspector',
      legacyExecutableName: 'packet_inspector',
      category: 'Traffic & Analysis',
      summary: 'High-density packet decoder, stream reconstructor, and hex byte inspector for PCAP and live traffic.',
      icon: Icons.analytics,
    ),
    AppCatalogDefinition(
      id: 'service-scout',
      name: 'Service Scout',
      repoName: 'Service-Scout',
      defaultExecutableName: 'service_scout',
      legacyId: 'net-services',
      legacyRepoName: 'Net-Services',
      legacyExecutableName: 'net_services',
      category: 'Services & Config',
      summary: 'Configurable standalone DHCP, DNS, and NTP network servers for isolated lab testing.',
      icon: Icons.dns,
    ),
    AppCatalogDefinition(
      id: 'syslog-scout',
      name: 'Syslog Scout',
      repoName: 'Syslog-Scout',
      defaultExecutableName: 'syslog_scout',
      legacyId: 'syslog-server',
      legacyRepoName: 'Syslog-Server',
      legacyExecutableName: 'syslog_server',
      category: 'Monitoring & Health',
      summary: 'RFC 3164 / 5424 high-speed UDP/TCP syslog collector with structured filtering and SQLite storage.',
      icon: Icons.receipt_long,
    ),
    AppCatalogDefinition(
      id: 'tshark-interface',
      name: 'TShark Interface',
      repoName: 'TShark-Interface',
      defaultExecutableName: 'tshark_interface',
      category: 'Traffic & Analysis',
      summary: 'Modern GUI capture engine and real-time frontend for Wireshark TShark.',
      icon: Icons.terminal,
      dependencyId: 'tshark',
      dependencyName: 'Wireshark / TShark',
      dependencyInstallCmd: 'winget install -e --id WiresharkFoundation.Wireshark',
    ),
    AppCatalogDefinition(
      id: 'bench-scout',
      name: 'Bench Scout',
      repoName: 'Bench-Scout',
      defaultExecutableName: 'bench_scout',
      legacyId: 'net-bench',
      legacyRepoName: 'Net-Bench',
      legacyExecutableName: 'net_bench',
      category: 'Traffic & Analysis',
      summary: 'Bandwidth, latency, and packet loss benchmarking with integrated iPerf3 client/server.',
      icon: Icons.speed,
      dependencyId: 'iperf3',
      dependencyName: 'iPerf3',
      dependencyInstallCmd: 'winget install -e --id ar51an.iPerf3',
    ),
    AppCatalogDefinition(
      id: 'multicast-scout',
      name: 'Multicast Scout',
      repoName: 'Multicast-Scout',
      defaultExecutableName: 'multicast_scout',
      legacyId: 'igmp-tester',
      legacyRepoName: 'IGMP-Tester',
      legacyExecutableName: 'igmp_tester',
      category: 'Traffic & Analysis',
      summary: 'IGMPv1/v2/v3 multicast group simulation, query injection, and multicast stream diagnostics.',
      icon: Icons.settings_input_antenna,
    ),
    AppCatalogDefinition(
      id: 'net-router',
      name: 'Net Router',
      repoName: 'Net-Router',
      defaultExecutableName: 'net_router',
      category: 'Services & Config',
      summary: 'Virtual L3 software router, static route routing table tester, and NAT emulator.',
      icon: Icons.alt_route,
    ),
    AppCatalogDefinition(
      id: 'route-scout',
      name: 'Route Scout',
      repoName: 'Route-Scout',
      defaultExecutableName: 'route_scout',
      legacyId: 'net-route-scout',
      legacyRepoName: 'Net-Route-Scout',
      legacyExecutableName: 'net_route_scout',
      category: 'Discovery & Topology',
      summary: 'Visual multi-hop network topology discovery and traceroute mapper with shared device identity integration.',
      icon: Icons.hub,
    ),
    AppCatalogDefinition(
      id: 'ip-setter',
      name: 'IP Setter',
      repoName: 'IP-Switcher',
      defaultExecutableName: 'ip_setter',
      category: 'Services & Config',
      summary: 'One-click network adapter preset switching (Static IPv4, DHCP, Gateway, DNS, alias IPs) with live NIC telemetry and rollback.',
      icon: Icons.tune,
    ),
    AppCatalogDefinition(
      id: 'socket-scout',
      name: 'Socket Scout',
      repoName: 'Socket-Scout',
      defaultExecutableName: 'socket_scout',
      linuxApplicationId: 'com.networksuite.socket_scout',
      category: 'Discovery & Topology',
      summary: 'Switch Port Identifier (LLDP & CDP listener) for mapping physical wall sockets to switch ports, VLANs, and device identities.',
      icon: Icons.lan,
    ),
    AppCatalogDefinition(
      id: 'design-scout',
      name: 'Design Scout',
      repoName: 'Design-Scout',
      defaultExecutableName: 'design_scout',
      linuxApplicationId: 'com.tommcguire.design_scout',
      legacyId: 'net-design',
      legacyRepoName: 'Net-Design',
      legacyExecutableName: 'net_design',
      category: 'Discovery & Topology',
      summary: 'Vendor-neutral network topology canvas, VLAN/STP simulation, and subnet planning design sandbox.',
      icon: Icons.account_tree,
    ),
    AppCatalogDefinition(
      id: 'show-scout',
      name: 'Show Scout',
      repoName: 'Show-Scout',
      defaultExecutableName: 'show_scout',
      linuxApplicationId: 'com.tommcguire.show_scout',
      category: 'Monitoring & Health',
      summary: 'Live production & AV network health monitor with SNMPv2c switch telemetry, Syslog correlation, and baseline diffing.',
      icon: Icons.monitor_heart,
    ),
    AppCatalogDefinition(
      id: 'power-scout',
      name: 'Power Scout',
      repoName: 'Power-Scout',
      defaultExecutableName: 'power_scout',
      linuxApplicationId: 'com.tommcguire.power_scout',
      category: 'Monitoring & Health',
      summary: 'Fluke power quality and troubleshooting analyzer for voltage, harmonics, load profiling, and event diagnostics.',
      icon: Icons.bolt,
    ),
    AppCatalogDefinition(
      id: 'console-scout',
      name: 'Console Scout',
      repoName: 'Console-Scout',
      defaultExecutableName: 'console_scout',
      category: 'Services & Config',
      summary: 'Line-buffered, character-paced serial and SSH console terminal for configuring switches, routers, and AV hardware.',
      icon: Icons.cable,
    ),
  ];
}

class AppCatalogDefinition {
  final String id;
  final String name;
  final String repoName;
  final String defaultExecutableName;
  final String? linuxApplicationId;
  final String? legacyId;
  final String? legacyRepoName;
  final String? legacyExecutableName;
  final String category;
  final String summary;
  final IconData icon;
  final String? dependencyId;
  final String? dependencyName;
  final String? dependencyInstallCmd;
  final String? manualUrl;

  const AppCatalogDefinition({
    required this.id,
    required this.name,
    required this.repoName,
    required this.defaultExecutableName,
    this.linuxApplicationId,
    this.legacyId,
    this.legacyRepoName,
    this.legacyExecutableName,
    required this.category,
    required this.summary,
    required this.icon,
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
      'https://raw.githubusercontent.com/${SuiteConstants.defaultGithubOwner}/$repoName/main/USER_MANUAL.pdf';

  /// Effective candidate URL for this app's PDF manual.
  String get effectiveManualUrl =>
      (manualUrl != null && manualUrl!.trim().isNotEmpty)
          ? manualUrl!.trim()
          : defaultManualUrl;
}
