# Syncer

A native macOS app built in [Blood](https://github.com/anomalyco/blood) for manually syncing Git repositories over SSH between a remote Linux machine and your Mac.

## Features

- **SSH ControlMaster Multiplexing** — Connects once per remote host (`ControlPersist=10m`), shares the session across all repos on that host, and cleans up sockets on quit.
- **Safe Manual Pull (Linux → Mac)** — Clones missing repos automatically, pauses pulls when local uncommitted edits exist, auto-unshallows shallow clones, and fast-forwards with `git merge --ff-only`.
- **Safe Manual Push (Mac → Linux)** — Initializes missing remote repositories on demand, sets `receive.denyCurrentBranch updateInstead`, and pushes the checked-out branch.
- **Standalone Folder Sync (`rsync` over SSH)** — Sync arbitrary directories (datasets, model weights, backups, media) right alongside Git repos over the same SSH ControlMaster session, with **Dry-Run Preview** (`--dry-run --itemize-changes`), exclude patterns, and optional mirror delete (`--delete`).
- **SSH Auth + macOS Keychain** — Uses SSH keys / `ssh-agent` first; falls back to an in-app password prompt via `SSH_ASKPASS` with optional macOS Keychain storage.
- **Native macOS Integration** — Dark & Light themes, SF Symbols, native folder picker, Reveal in Finder, desktop notifications, Dock badge while syncing, custom Dock icon, and a Menu Bar status icon with quick actions.
- **Local Configuration** — Repositories and preferences are stored locally in `~/.config/syncer/repos.json` (no personal hosts or paths in source).

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
| `⌘↓` | Pull selected repository (Linux → Mac) |
| `⌘↑` | Push selected repository (Mac → Linux) |
| `⌘R` | Refresh selected repository status |
| `⇧⌘R` | Refresh all repositories |
| `⌘N` | Add repository |
| `⌥⌘↑` / `⌥⌘↓` | Move selected repository up / down (or drag rows in the sidebar) |

## Requirements

- macOS 15+ (Apple Silicon `arm64`)
- [Blood](https://github.com/anomalyco/blood) (`v0.0.26`)
- `git` and `ssh` (OpenSSH 8.4+)

## Build & Run

```bash
# Typecheck, test, and lint
blood check && blood test && blood lint

# Build native binary and package Syncer.app
./scripts/build-app.sh

# Launch
open Syncer.app
```
