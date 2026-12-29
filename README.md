# Scout Launcher — Desktop Hub for Portable Network Tools & Shared MAC Device Inventory

Juggling a dozen standalone diagnostic utilities, hunting through GitHub Releases for the latest builds, guessing whether `tshark` or `iperf3` is installed on a field laptop, and re-typing the same switch and console nicknames in every tool wastes time during live troubleshooting. **Scout Launcher** solves this by giving you a single desktop hub to **manage portable network tools on Windows, macOS, and Linux**, run a **one-click update diagnostic suite**, and maintain a **shared MAC device inventory** (`shared_devices.db`) plus fixture power library (`fixture_power.db`) synced automatically across every Scout application.

> **Documentation:** Read the full [**User Manual (`USER_MANUAL.pdf`)**](USER_MANUAL.pdf) for installation walkthroughs, shared database details, and per-app integration guides.
> **Downloads:** Get the latest installers and portable archives from the [**Scout Launcher Releases**](https://github.com/Tom-McGuire/Net-App-Launcher/releases) page in [`Tom-McGuire/Net-App-Launcher`](https://github.com/Tom-McGuire/Net-App-Launcher).

![Scout Launcher Apps Dashboard](docs/images/scout-launcher-overview.png)

---

## Quick Tour (5-Second Demo)

Switch between Dark and Light themes synced suite-wide, browse the Apps Store, manage your shared MAC device inventory, and inspect the shared Fixture Power Library:

![Scout Launcher 5-Second Walkthrough](docs/images/scout-launcher-demo.gif)

---

## Download & Suite Hub

Download **Scout Launcher** from the [**GitHub Releases page**](https://github.com/Tom-McGuire/Net-App-Launcher/releases) (`https://github.com/Tom-McGuire/Net-App-Launcher`):

| Platform | Recommended Installer | Portable Archive | Notes |
| --- | --- | --- | --- |
| **Windows (x64)** | `ScoutLauncher_windows_x64_Setup.exe` | `Net-App-Launcher_windows_x64.zip` | Per-user (`%LOCALAPPDATA%\Programs\ScoutLauncher`, no admin) or all-users (`C:\Program Files\ScoutLauncher`). Supports silent in-app self-updates. |
| **macOS (Universal)** | `Net-App-Launcher_macos.dmg` | `Net-App-Launcher_macos.zip` | Open the `.dmg` and drag **Scout Launcher** into `/Applications`. |
| **Linux (x64)** | `Net-App-Launcher_linux_amd64.deb` | `Net-App-Launcher_linux_x64.tar.gz` | Install with `sudo dpkg -i Net-App-Launcher_linux_amd64.deb` for desktop entry + `/usr/bin/scout` CLI integration. |

> **Windows SmartScreen & macOS Gatekeeper Notes:**
> These tools are free, independent projects and are not yet signed with commercial code-signing certificates:
> - **Windows:** If SmartScreen appears, click **"More info"** → **"Run anyway"**.
> - **macOS:** Right-click the `.app` bundle, select **Open**, and confirm the prompt (or run `xattr -c "Scout Launcher.app"` in Terminal).

---

## What Scout Launcher Solves

### 1. One-Click Update Diagnostic Suite (Portable & Atomic)
- Dynamically discovers public releases across the Scout Network Suite via GitHub Releases (`ARP Scout`, `Packet Scout`, `Service Scout`, `Syslog Scout`, `TShark Interface`, `Bench Scout`, `Multicast Scout`, `Route Scout`, `Net Router`, `IP Setter`, `Socket Scout`, `Design Scout`, `Show Scout`, `Power Scout`, and `Console Scout`).
- Downloads the matching OS archive, verifies size and SHA-256 checksums, extracts to a staging folder, and atomically swaps installations so interrupted updates never break a working tool.
- Passes your chosen **Default Network Interface (NIC)** directly to launched apps and prevents duplicate instances.
- Stores portable app installs under `<data_dir>/apps/<app_id>/` and tracks versions in `<data_dir>/installed_apps.json`:
  - **Windows:** `%LOCALAPPDATA%\NetworkSuite`
  - **macOS:** `~/Library/Application Support/NetworkSuite`
  - **Linux:** `$XDG_DATA_HOME/NetworkSuite` (defaults to `~/.local/share/NetworkSuite`)

### 2. Shared MAC Device Inventory (`shared_devices.db`)
- Connected directly to `<data_dir>/shared_devices.db` (cross-process SQLite in WAL mode).
- Keys every device permanently by **MAC address** rather than volatile DHCP IP addresses, so device names, categories, and vendors survive subnet changes.
- Rename or categorize a switch, console, or media server once and see the update reflected immediately across every Scout app.
- Supports search, category filtering, multi-select batch delete, and CSV / JSON import & export.

![Scout Launcher Shared Device Identity Manager](docs/images/scout-launcher-devices.png)

### 3. Shared Fixture Power Library (`fixture_power.db`)
- Centralizes fixture load telemetry (standby/full-load watts, power factor, crest factor, inrush peak) shared with **Power Scout** and **Design Scout**.
- Supports voltage-band filtering (`110-120V`, `230-240V`, `277V`), conflict-aware `.fixturepack.json` imports, and CSV / JSON exports.

### 4. Unified `scout` CLI & MCP Server
- Ships with the native **`scout`** CLI binary (`scout version`, `scout status`, `scout capabilities`, `scout apps list|install|remove|launch`, `scout deps check`, `scout devices ...`, `scout fixtures ...`).
- Dynamically dispatches `scout <alias> <subcommand>` to installed headless `<app>_cli` workers or running GUI instances over loopback `SuiteControlServer` (ports `44101`–`44118`; Launcher on `44107`).
- Includes `scout mcp`, a stdio JSON-RPC 2.0 MCP server that exposes suite and app capabilities to AI coding assistants.

---

## Dependencies & Requirements

- **Scout Launcher itself has no external runtime dependencies.** Download and run it directly on Windows, macOS, or Linux.
- **Optional external CLI tools** (automatically detected by Scout Launcher's built-in dependency diagnostics with copyable install commands):
  - **`tshark` / Wireshark** (+ **Npcap** on Windows, `dumpcap` capture permissions on Linux) — required for **TShark Interface** and **Multicast Scout** IGMP query sniffing.
  - **`iperf3`** — required for **Bench Scout** bandwidth, jitter, and packet-loss benchmarking.

---

## Standalone Resilience

Every application in the suite shares [`network_suite_shared`](https://github.com/Tom-McGuire/network-suite-shared). Even if Scout Launcher is never installed or opened, any individual Scout app can create, read, and write `shared_devices.db` and `fixture_power.db` on its own.

---

## Project Structure

```text
Net-App-Launcher/
├── bin/
│   └── scout.dart             # Unified `scout` CLI entrypoint
├── docs/images/               # README screenshots and demo GIF
├── lib/
│   ├── cli/                   # Direct CLI commands, dynamic <alias> dispatcher, MCP server
│   ├── core/                  # Pure-Dart catalog metadata, AppTheme tokens, constants
│   ├── data/
│   │   ├── repositories/      # Suite, device, and fixture power coordination
│   │   └── services/          # GitHub API, atomic installer, runner, deps, registry, export
│   ├── domain/                # Data models (SuiteApp, ReleaseInfo, DependencyInfo, NICs)
│   ├── ui/
│   │   ├── view_models/       # MVVM state management (Provider)
│   │   └── views/             # Apps Store, Shared Devices, Power Library, dialogs
│   └── main.dart              # GUI entrypoint + SuiteControlServer (port 44107)
├── test/                      # Unit, widget, and CLI/MCP/control-server tests
└── USER_MANUAL.pdf            # Full user manual & shared database architecture guide
```

---

## Building from Source

```bash
flutter pub get
flutter test
flutter build linux --release   # or windows / macos
dart build cli --target=bin/scout.dart -o build/scout_cli
```
