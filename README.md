# Scout Launcher

A centralized desktop hub built in Flutter for managing, downloading, launching, and updating tools in the Network Suite. Also acts as the primary inventory interface for the cross-process Shared Device Identity Library (`shared_devices.db`).

---

## Features

1. **GitHub Releases Dynamic Discovery**:
   - Queries `https://api.github.com/repos/Tom-McGuire/{repo}/releases/latest`.
   - Only displays tools that have published public releases (or tools already installed locally).
   - Private or unreleased repositories (returning 404) are automatically hidden by default.
   - Developer View toggle available to inspect the full catalog.

2. **One-Click Download & Launch**:
   - Downloads platform binaries matching OS (`*_windows_x64.zip`, `*_macos.zip`, `*_linux_x64.tar.gz`).
   - Verifies download size and SHA-256 checksums, extracts into a staging folder, and atomically swaps installations so failed updates never break working apps.
   - Stores installed applications under `<data_dir>/apps/<app_id>/` and tracks installed versions in `<data_dir>/installed_apps.json`:
     - **Windows:** `%LOCALAPPDATA%\NetworkSuite`
     - **macOS:** `~/Library/Application Support/NetworkSuite`
     - **Linux:** `$XDG_DATA_HOME/NetworkSuite` (or `~/.local/share/NetworkSuite` when `XDG_DATA_HOME` is unset)
   - Supports **Scout suite rebrand & legacy compatibility**: automatically falls back to legacy repository names (`Packet-Inspector`, `Net-Services`, `Syslog-Server`, `Net-Bench`, `IGMP-Tester`), detects legacy local installations and executables, and cleans up legacy directories on upgrade or uninstall.
   - Launches and tracks apps via `Process.start` with duplicate-instance protection and clean termination before updates or uninstalls.

3. **External Dependency Diagnostics**:
   - Checks host machine for external CLI binaries (e.g., `tshark` for TShark Interface, `iperf3` for Bench Scout).
   - Displays status badges and platform install commands.

4. **Shared Device Identity Manager**:
   - Connected directly to `<data_dir>/shared_devices.db` (SQLite in WAL mode, using the platform data directory paths above).
   - Permanent hardware identity keyed strictly by **MAC address**.
   - No volatile IP addresses stored (guaranteeing integrity across subnet changes and DHCP migrations).
   - Allows renaming devices at any point, with updates instantly reflected across all suite applications.
   - CSV & JSON import and export.

---

## Project Structure

```
net-app-launcher/
├── lib/
│   ├── core/                  # App theme (tokens from UI_AND_DESIGN_PRINCIPLES.md), constants
│   ├── data/
│   │   ├── repositories/      # Suite & device coordination
│   │   └── services/          # GitHub API, installer, runner, dependencies, registry, export
│   ├── domain/                # Data models (SuiteApp, ReleaseInfo, DependencyInfo)
│   ├── ui/
│   │   ├── view_models/       # MVVM State management (Provider)
│   │   └── views/             # 5-tier layout (Apps dashboard, Device manager table, Dialogs)
│   └── main.dart
├── specs/                     # Integration specifications for all suite apps
└── test/                      # Unit and widget test suite
```

---

## Standalone Resilience

Each application in the suite uses the shared library `network_suite_shared` (`https://github.com/Tom-McGuire/network-suite-shared`).
Even if this Launcher application is never installed or opened, any suite application can create, read, and write to `shared_devices.db` on its own.

---

## Installation & Updates

The launcher provides automated native installers and self-updating across desktop platforms:

- **Windows**:
  - **Installer (`ScoutLauncher_windows_x64_Setup.exe`)**: Offers a choice between per-user install (`%LOCALAPPDATA%\Programs\ScoutLauncher`, no admin rights required) or all-users install (`C:\Program Files\ScoutLauncher`, requires administrator privileges). Automatically creates Start Menu and Desktop shortcuts and registers in Windows Add/Remove Programs.
  - **In-App Auto-Update**: When a new version is released, clicking **"Install & Update"** downloads the setup package, runs it silently with `/SILENT /CLOSEAPPLICATIONS /RESTARTAPPLICATIONS`, and re-launches the updated application automatically.
  - **Portable Archive (`NetworkSuiteLauncher_windows_x64.zip`)**: Available for standalone or portable drive usage.

- **macOS**:
  - **Disk Image (`NetworkSuiteLauncher_macos.dmg`)**: Open the `.dmg` and drag the application to your `/Applications` folder.
  - **Portable Archive (`NetworkSuiteLauncher_macos.zip`)**: Universal binary archive.

- **Linux**:
  - **Debian Package (`NetworkSuiteLauncher_linux_amd64.deb`)**: Double-click or run `sudo dpkg -i NetworkSuiteLauncher_linux_amd64.deb` for full system menu and launcher integration.
  - **Portable Tarball (`NetworkSuiteLauncher_linux_x64.tar.gz`)**: Standalone binary bundle.

---

## Security & Code Signing Notes

> **Note on Windows / macOS Security Prompts:**
> These tools are free and independent projects and are not yet code-signed with expensive commercial certificates:
>
> - **Windows**: If SmartScreen appears, click **"More info"** → **"Run anyway"**.
> - **macOS**: Right-click the `.app` file, select **Open**, and confirm the prompt (or run `xattr -c <AppName>.app` in Terminal).

