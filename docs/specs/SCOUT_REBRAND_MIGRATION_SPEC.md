# Specification: Scout Suite Rebrand Support & Legacy Upgrade Compatibility (`Net-App-Launcher`)

> **Execute This First:** Implement this specification in `Net-App-Launcher` **before** renaming the 5 suite apps on GitHub so the Launcher seamlessly discovers, launches, and upgrades both old and new versions during the transition.

---

## 1. Rebrand Mapping Table

Five applications in `SuiteConstants.catalog` are being renamed under the `-Scout` naming convention (Option 2: Full Clean Rename):

| Legacy ID | New ID | New Display Name | Legacy GitHub Repo | New GitHub Repo | Legacy Binary | New Binary |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `packet-inspector` | `packet-scout` | **Packet Scout** | `Packet-Inspector` | `Packet-Scout` | `packet_inspector` | `packet_scout` |
| `syslog-server` | `syslog-scout` | **Syslog Scout** | `Syslog-Server` | `Syslog-Scout` | `syslog_server` | `syslog_scout` |
| `igmp-tester` | `multicast-scout` | **Multicast Scout** | `IGMP-Tester` | `Multicast-Scout` | `igmp_tester` | `multicast_scout` |
| `net-bench` | `bench-scout` | **Bench Scout** | `Net-Bench` | `Bench-Scout` | `net_bench` | `bench_scout` |
| `net-services` | `service-scout` | **Service Scout** | `Net-Services` | `Service-Scout` | `net_services` | `service_scout` |

*(Unchanged: `ARP-Scout`, `Socket-Scout`, `Net-Route-Scout`, `IP-Switcher`, `Net-Design`, `TShark-Interface`, `Net-Router`.)*

---

## 2. Implementation Requirements

### 2.1 Extend `AppCatalogDefinition` (`lib/core/constants.dart`)
Add optional legacy compatibility metadata fields to `AppCatalogDefinition`:
```dart
class AppCatalogDefinition {
  final String id;
  final String name;
  final String repoName;
  final String defaultExecutableName;
  final String? legacyId;
  final String? legacyRepoName;
  final String? legacyExecutableName;
  // ... existing fields
}
```
Update the 5 catalog entries above to use the new `id`, `name`, `repoName`, and `defaultExecutableName` while populating `legacyId`, `legacyRepoName`, and `legacyExecutableName` with their previous values.

### 2.2 Dual-Repo GitHub Release Resolution (`SuiteRepository` / `GithubService`)
When checking GitHub releases for an `AppCatalogDefinition`:
1. Query `Tom-McGuire/<repoName>` first.
2. If that returns `404` (meaning the repository has not been renamed on GitHub yet) **and** `legacyRepoName != null`, automatically fall back to `Tom-McGuire/<legacyRepoName>`.
3. Once a repo *is* renamed on GitHub, `repoName` succeeds directly with zero fallback overhead.

### 2.3 Legacy Local Installation Discovery & Clean Migration (`LocalAppRegistry` & `SuiteRepository`)
In `lib/data/services/local_app_registry.dart` and `lib/data/repositories/suite_repository.dart`:
1. **Detection**: When resolving local install state for an app, check `registry[def.id]` first; if absent and `def.legacyId != null`, check `registry[def.legacyId!]`.
   - If a legacy install exists, display the app as **Installed** (with its installed version so `hasUpdate` compares cleanly against the latest GitHub release!).
2. **Updating / Installing**:
   - When `installOrUpdateApp` runs for a renamed app, pass both `defaultExecutableName` and `legacyExecutableName` (`List<String> candidateExecutableNames`) to executable discovery so **both** pre-rename releases (e.g., `packet_inspector.exe`) and post-rename releases (`packet_scout.exe`) are detected and launched properly.
   - After successfully installing under the new `def.id` folder (`apps/<newId>`), if a `legacyId` entry exists in `installed_apps.json` or `apps/<legacyId>`, automatically remove the old legacy record and delete the stale `apps/<legacyId>` folder so users never end up with duplicate copies.
3. **Uninstalling**:
   - If uninstalling an app that was only installed under `legacyId`, remove the `legacyId` record and directory cleanly.

### 2.4 Testing & Verification
- Add unit tests in `test/` verifying:
  - GitHub release lookup falling back to `legacyRepoName` when `repoName` returns 404.
  - `LocalAppRegistry` recognizing an existing `legacyId` installation and migrating/cleaning it up on update.
  - `AppInstallerService` finding either `defaultExecutableName` or `legacyExecutableName` inside extracted archives.
- Run `flutter analyze` and `flutter test` with zero errors.
