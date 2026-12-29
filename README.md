# Syncer

A native macOS app built in [Blood](https://github.com/anomalyco/blood) for manually syncing **Git repositories** and **arbitrary folders (`rsync`)** over SSH between remote machines and your local machine.

<p align="center">
  <img src="docs/screenshot.png" alt="Syncer — Dark Mode Git repository sync view" width="900" />
</p>

## Quick Install

Requires macOS 15+ (Apple Silicon), [Blood](https://github.com/anomalyco/blood), `git`, `ssh`, and `rsync`. Clone, build, and install to `~/Applications`:

```bash
git clone https://github.com/sivteck/syncer.git ~/syncer && \
cd ~/syncer && \
./scripts/build-app.sh && \
mkdir -p ~/Applications && \
rm -rf ~/Applications/Syncer.app && \
cp -R Syncer.app ~/Applications/Syncer.app && \
open ~/Applications/Syncer.app
```

*(Prefer a system-wide install? Replace `~/Applications` with `/Applications`.)*

To update later after pulling new commits:

```bash
cd ~/syncer && git pull && ./scripts/build-app.sh && rm -rf ~/Applications/Syncer.app && cp -R Syncer.app ~/Applications/Syncer.app
```

## Highlights

- **Menu Bar Popover & Background Mode** — Click the menu bar icon to open (or click again to close) a compact floating sync panel directly over any app or full-screen Space: check or uncheck individual repos and folders (`All` / `None`, persisted across restarts), trigger **Pull (`N`)** or **Push (`N`)** for just the selected entries, or one-click sync any single row. Closing the main window hides Syncer to the menu bar and keeps it running quietly in the background (toggleable via **Bg On / Off**; `⌘Q` or **Quit** exits completely).
- **Built-in MCP Server (`Syncer --mcp`)** — Exposes Syncer's safe Git & `rsync` workflows to AI coding agents (Antigravity, Claude Code, Cursor, Codex) over stdio JSON-RPC 2.0 using the exact same `repos.json`, SSH keys, and macOS Keychain credentials — with zero config-editing tools and an opt-in `--read-only` mode.
- **SSH ControlMaster Multiplexing** — Connects once per unique remote host (`ControlPersist=10m`), shares the session across all repos and folders on that host, coalesces concurrent multi-repo auth retries cleanly, and tears down all sockets on exit.
- **Safe Manual Git Sync & Divergence Resolution**
  - **Pull (Remote → Local):** Clones missing repos automatically, pauses pulls when local uncommitted edits exist, auto-unshallows shallow clones, and fast-forwards with `git merge --ff-only`.
  - **Push (Local → Remote):** Validates checked-out branch & commits, initializes missing remote repositories on demand, configures `receive.denyCurrentBranch=updateInstead`, and pushes `HEAD:refs/heads/<branch>`.
  - **Diverged Branches Card:** Displays common ancestor and side-by-side local-only vs remote-only commits with safe one-click **Backup & Use Remote** (creates a `backup-local-*` branch first), **Discard & Use Remote** (with explicit confirmation), **Rebase**, and **Merge** (auto-aborting on conflicts).
- **Customizable Machine Names** — Defaults to neutral **Local / Remote** labels and lets you rename this machine and your default remote machine (plus optional per-entry remote names like `Linux`, `Workstation`, `Mac Studio`, or `GPU Box`) directly in the app.
- **Standalone Folder Sync (`rsync` over SSH)** — Sync datasets, model weights, media, or backups right alongside Git repos over the same SSH session, with **Dry-Run Preview** (`--dry-run --itemize-changes`), custom exclude patterns, and opt-in mirror delete (`--delete`).
- **Git & `rsync` Stats & Charts** — Dedicated **Stats** tab showing KPI cards (commits, branches, tracked files, disk size), a 14-day Commit Activity bar chart, Top Contributors & File Extension breakdowns for Git repos, and Transfer Size, stacked Added/Updated/Deleted breakdown bar, Largest Items on Disk, and Session Sync History for `rsync` folders.
- **Native macOS Experience** — Metal-rendered UI with SF Symbols, high-contrast **Light & Dark themes**, sidebar drag-and-drop reordering, native folder picker, Reveal in Finder, desktop notifications, Dock badge while syncing, and custom macOS Dock icon.
- **Hardened Security**
  - Uses SSH keys / `ssh-agent` first; falls back to an in-app password prompt (auto-revealing the main window if triggered from the background) with optional **macOS Keychain** storage.
  - Passwords never enter `argv` or any process environment — `SSH_ASKPASS` reads a one-shot mode-`0600` file (`O_CREAT | O_EXCL | O_NOFOLLOW`) inside a private `0700` runtime directory, verifies UID & permissions, zero-wipes (`memset_s`), and immediately unlinks it.
  - Strict validation on hosts, paths, branch names, and exclude patterns; `--` option terminators on `ssh`, `git`, and `rsync`; `ClearAllForwardings=yes`, `ForwardAgent=no`, `ForwardX11=no`, `PermitLocalCommand=no`, and `StrictHostKeyChecking=accept-new`.

## Screenshots

### Menu Bar Popover (Selective Pull / Push & Background Mode)

<p align="center">
  <img src="docs/screenshot-tray.png" alt="Syncer — Compact Menu Bar popover with selective Pull/Push checkboxes" width="380" />
</p>

### High-Contrast Light Mode

<p align="center">
  <img src="docs/screenshot-light.png" alt="Syncer — High-contrast Light Mode view" width="900" />
</p>

### Git & `rsync` Stats & Charts

<p align="center">
  <img src="docs/screenshot-stats.png" alt="Syncer — Git & rsync Stats tab with 14-day Commit Activity bar chart" width="900" />
</p>

### Folder Sync (`rsync`) & Dry-Run Preview

<p align="center">
  <img src="docs/screenshot-rsync.png" alt="Syncer — Standalone Folder Sync (rsync) with Dry-Run Preview" width="900" />
</p>

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘↓` | Pull selected repository or folder (Remote → Local) |
| `⌘↑` | Push selected repository or folder (Local → Remote) |
| `⌥⌘↑` / `⌥⌘↓` | Move selected entry up / down (or drag rows in the sidebar) |
| `⌘R` | Refresh selected entry status |
| `⇧⌘R` | Refresh all entries & SSH sessions |
| `⌘N` | Add repository or folder sync |
| `⌘W` | Hide main window to menu bar (when Background mode is On) |
| `⌘Q` | Quit Syncer and close active SSH sessions |

## MCP Server (`Syncer --mcp`)

Syncer ships with a native stdio **Model Context Protocol (MCP)** server built right into the app binary (no Node.js or Python runtime required). Add it to your MCP client (Antigravity, Claude Code, Cursor, etc.):

```json
{
  "mcpServers": {
    "syncer": {
      "command": "/Users/<you>/Applications/Syncer.app/Contents/MacOS/Syncer",
      "args": ["--mcp"]
    }
  }
}
```

*(Pass `"args": ["--mcp", "--read-only"]` to restrict agents to read-only inspection and dry-run previews.)*

### Exposed MCP Tools & Resources

| Tool | Mode | Description |
|---|---|---|
| `list_entries` | Read-only | Lists all pre-configured Git repos & `rsync` folders with live local status. |
| `get_status` | Read-only | Detailed local branch, commits, dirty files, or folder info for one entry ID. |
| `preview_sync` | Read-only | Dry-run preview (`rsync --dry-run --itemize-changes` or Git `ls-remote` diff) without modifying files. |
| `check_ssh` | Read-only | Checks SSH ControlMaster / key / macOS Keychain connectivity for configured host(s). |
| `pull` | Sync | Pulls selected entry IDs (or all) from Remote → Local. Refuses dirty Git trees; `rsync --delete` entries return a preview unless `confirm_delete: true` is passed. |
| `push` | Sync | Pushes selected entry IDs (or all) from Local → Remote (auto-init + `updateInstead` for Git; `confirm_delete: true` guard for `rsync --delete`). |

- **Resources:** `syncer://entries` and `syncer://entries/{id}/status` (`application/json`).
- **Security:** Configuration cannot be edited via MCP; tools only operate on pre-configured entry IDs and hosts from `~/.config/syncer/repos.json`, and Keychain credentials are never returned to agents.

## Configuration

All entries and preferences are stored locally at `~/.config/syncer/repos.json` (private `0700` directory, no hardcoded hosts or personal paths in source):

```json
{
  "version": 1,
  "theme": "dark",
  "desktop_notifications": true,
  "run_in_background": true,
  "local_name": "Local",
  "remote_name": "Remote",
  "repos": [
    {
      "id": "api-server",
      "name": "api-server",
      "remote_host": "dev@linux-box.lan",
      "remote_name": "Linux",
      "remote_repo": "/home/dev/api-server",
      "local_repo": "/Users/dev/api-server",
      "kind": "git"
    },
    {
      "id": "ml-datasets",
      "name": "ml-datasets",
      "remote_host": "dev@linux-box.lan",
      "remote_repo": "/home/dev/ml-datasets",
      "local_repo": "/Users/dev/ml-datasets",
      "kind": "rsync",
      "excludes": [".DS_Store", "*.tmp"],
      "delete_extra": true
    }
  ]
}
```

## Requirements

- macOS 15+ (Apple Silicon `arm64`)
- [Blood](https://github.com/anomalyco/blood) (`v0.0.26`)
- `git`, `ssh` (OpenSSH 8.4+), and `rsync`

## Build, Verify & Run

```bash
# Typecheck, run all tests + model checker + property tests, and lint
blood check && blood test && blood lint

# Build native arm64 binary and package Syncer.app (with AppIcon.icns)
./scripts/build-app.sh

# Launch
open Syncer.app

# Regenerate README screenshots offscreen at 2x Retina
blood run syncer.tools.main
```

## Verification

Syncer includes a [`pkg/verify`](syncer_verify_tests.blood) verification suite run by `blood test`:

- **Exhaustive BFS Model Checker** proving 5 safety invariants and deadlock freedom across all reachable repo/SSH/auth states.
- **Temporal Liveness Proofs** (`IsBusy ~> IsIdle` and `AuthOpen ~> AuthClosed`) under weak and strong fairness.
- **Live SUT Conformance** driving every reachable edge of the formal model directly through the real `AppState` and `update_app` handlers, including UI password-scrubbing assertions.
- **Shrinking Property Tests** covering POSIX shell quoting bijection, host/path/branch/exclude injection resistance, macOS `sun_path` socket bounds, `rsync` argument safety, trailing-slash normalization, and list reordering permutations.
- **Behavior & UI Tests** covering multi-repo `PullAll` SSH auth fan-in, selective taskbar Pull/Push & persisted checkbox state, background-mode hide & auth auto-reveal, MCP protocol handshake / tool surface / security guards, and Dark/Light rendering.
- **Live Integration Tests** exercising real `git`, `rsync` (dry-run, excludes, additive, `--delete`), and `0700`/`0600` POSIX secret file wiping.
