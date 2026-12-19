# NectereBar

A lightweight native macOS menu bar monitor and operator console for [Nectere](https://github.com/WillBeebe/nectere) Comlink meshes (and optional Antigravity `agy` model quotas).

Zero third-party Swift dependencies — built purely with SwiftUI, AppKit, and Foundation on macOS 14+.

## What's Inside

NectereBar sits in the macOS menu bar and opens a compact 4-tab popover:

1. **Quotas** *(optional `agy` CLI + Comlink bucket headroom)*
   - **Local**: Remaining model quota bars, reset countdowns, and expandable bucket details via `agy usage --json`.
   - **Mesh Router**: Cross-node quota comparison by model bucket (`3P Models` for Claude & OpenAI, `Pro Next`, `Flash`, etc.) with a configurable local floor slider, one-click spillover to `Prefer Mesh`, and per-peer `Avoid` (`PreferNoSchedule`) toggles.
   - If `agy` is not installed, NectereBar still renders live mesh peer counts (`M online/total`) in the menu bar and all mesh tabs work normally.

2. **Mesh** *(Comlink federation, version drift, maintenance, and caches)*
   - **Summary & Placement Policy**: Live peer/slot/bridge status plus one-click `Auto` / `Mesh` / `Local` / `Mesh Only` policy switcher (`POST /api/prefs`) and instant bridge reconnect (`POST /api/comlink/reconnect`).
   - **Local & Per-Node Versions**: Tracks running Nectere runtime version & git SHA for this Mac and each mesh peer, highlights drift against upstream `origin/main`, and triggers updates locally or remotely.
   - **Safe Maintenance Pipeline**: Expand any peer for `Normal` / `Avoid` / `Drain` scheduling overrides (`node-labels.json`) and a guided 4-step **Drain → Update / Restart → Verify → Restore** workflow that waits for active workers to reach 0 before running maintenance and leaves the node drained if anything fails.
   - **Cache Matrix**: Sub-view showing warm repo fingerprints (resolved against local `~/repos/*` and `NECTERE_COMLINK_REPO_ROOTS`), Go build cache warmth, and one-click `Warm` (`git fetch --all --prune`).

3. **System** *(daemon memory, local disk, worktrees, and peer storage pressure)*
   - Local `dag-runner` Go heap vs `GOMEMLIMIT`, goroutines, GC cycles, and internal cache counts (`GET /api/debug/memory`).
   - Current Mac APFS disk usage bar (available vs used/total, purgeable space, and low-space alert thresholds).
   - Managed git worktree counts with one-click `Prune` (`POST /api/worktrees/prune`).
   - Per-peer disk free space, swap usage, RAM, and Linux CPU PSI pressure sorted by risk, with quick `Avoid` toggles and copyable SSH disk checks.

4. **Exp** *(experiments, JEV shadow scorecard, and shared history)*
   - Active A/B rollout list (`GET /api/telemetry/experiments`) with treatment percentage sliders and `Pause` / `Activate` controls.
   - JEV shadow model comparison scorecard (`GET /api/telemetry/jev`).
   - Shared history & graph mutation counters (`GET /api/telemetry/graphs`) plus inline runtime epoch bump.

## Requirements

- macOS 14 (Sonoma) or newer
- Xcode Command Line Tools (`swift` / `swiftc`)
- A running local [Nectere](https://github.com/WillBeebe/nectere) daemon (`runtime.json` in standard Antigravity, Codex, Cursor, Claude, or `~/.local/share/nectere` plugin data paths)
- Optional: `agy` CLI in `~/.local/bin` or `PATH` for local Antigravity quota monitoring

## Quick Start

Build and install `NectereBar.app` into `~/Applications`:

```zsh
./build.sh
open ~/Applications/NectereBar.app
```

To install into a custom destination:

```zsh
./build.sh /Applications/NectereBar.app
```

Enable **Launch at Login** from **Options → Launch at Login** (or right-click the menu bar item). This writes a user LaunchAgent at `~/Library/LaunchAgents/fyi.nectere.bar.plist`.

## Configuration (`~/.config/nectere-bar/config.json`)

NectereBar works out of the box with generic defaults. To customize SSH binaries, host aliases, update/restart scripts, ignored peers, or an external watchdog status file, copy [`examples/config.example.json`](examples/config.example.json) to `~/.config/nectere-bar/config.json` (or choose **Options → Open Config…**):

| Key | Description | Default |
|---|---|---|
| `ssh_binary` | Path to `ssh` binary | `/usr/bin/ssh` |
| `local_repo_dir` | Local Nectere git checkout | `~/repos/nectere` |
| `local_plugin_dir` | Local plugin install directory (auto-detected from `/api/health` when available) | `~/.gemini/config/plugins/nectere` |
| `upstream_repo_url` | HTTPS upstream URL for `git ls-remote` drift checks | `https://github.com/WillBeebe/nectere.git` |
| `upstream_branch` | Upstream branch name | `main` |
| `plugin_data_roots` | Extra directories to scan for `runtime.json` | `[]` |
| `remote_plugin_dirs` | Remote plugin directories to probe over live SSH muxes | Standard Nectere paths |
| `host_aliases` | Map peer `host_label` / `profile_name` to an SSH config alias | `{}` |
| `ignored_peers` | Peer labels to exclude from counts and degraded badges | `[]` |
| `local_update_command` | Custom bash snippet for local updates (`$REPO` and `$PLUGIN` exported) | Built-in `git pull` + `make` + atomic swap |
| `remote_update_command` | Single-line remote command for peer updates | `git pull --ff-only` + `make build` |
| `remote_restart_command` | Single-line remote command for **Drain → Restart** | `dag-ctl daemon restart` / `nectere.service` |
| `remote_disk_check_command` | Remote command for **Copy disk check** | `df -h "$HOME"; free -h` |
| `watchdog_state_path` | Optional external watchdog JSON status file (`last_status`, `updated_at`) | *(disabled)* |
| `watchdog_plist_path` | Optional LaunchAgent plist to read `--ignore-peers` from | *(disabled)* |
| `watchdog_dry_run_command` | Optional watchdog dry-run command surfaced in Options & error banners | *(disabled)* |
| `bridge_recovery_label` / `bridge_recovery_command` | Custom copyable bridge recovery action | `dag-ctl daemon status` |
| `multi_peer_recovery_label` / `multi_peer_recovery_command` | Optional recovery action shown when 2+ peers are offline | *(disabled)* |
| `peer_recovery_label` / `peer_recovery_command` | Per-peer recovery command (`{host}` placeholder) | `ssh '<host>' true` |
| `terminal_app` | Interactive SSH terminal: `"auto"`, `"kitty"`, or `"terminal"` | `"auto"` (Kitty if installed, else Terminal.app) |

## SSH & Security-Key Safety

NectereBar is designed to never trigger unexpected SSH password, passphrase, or hardware security key (FIDO2/Touch) prompts in the background:

- Automatic telemetry polling talks strictly to the local loopback daemon (`127.0.0.1`) with proxy bypass enabled.
- Background version probes run `<ssh> -O check <host>` first and pass `-o BatchMode=yes -o ControlMaster=no -o PubkeyAuthentication=no -o KbdInteractiveAuthentication=no -o PasswordAuthentication=no -o NumberOfPasswordPrompts=0`, strictly reusing an already-open `ControlMaster` and failing fast otherwise.
- When you explicitly click **Update**, **Warm**, or **Drain → Update / Restart** for a peer without an active `ControlMaster`, NectereBar hands the command off to an interactive terminal window (Kitty or macOS Terminal.app) so you can authenticate interactively.

## NectereKit Library & Tests

The core client, models, configuration loader, scheduling store, and version/maintenance helpers live in the standalone `NectereKit` SwiftPM library (`Package.swift`):

```zsh
swift test
```

*(If `xcode-select -p` points to Command Line Tools rather than Xcode, run `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`.)*

## License

Apache License 2.0 — see [LICENSE](LICENSE).
