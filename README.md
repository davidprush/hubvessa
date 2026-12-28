# Hubvessa

Native macOS command center and local-first messaging hub for coordinating AI bots, roadmaps, daily plans, projects, and terminal sessions across your Apple Silicon Macs.

![Version](https://img.shields.io/github/v/release/davidprush/hubvessa?label=Version)
![Platform](https://img.shields.io/badge/Platform-macOS%2015%2B%20Apple%20Silicon-0A84FF)
![Stack](https://img.shields.io/badge/Stack-Swift%206%20%7C%20SwiftUI-F05138)
![License](https://img.shields.io/github/license/davidprush/hubvessa?label=License)

![Hubvessa Messages with bot roster and interactive question card (Dark)](docs/screenshots/hero-messages-dark.png)

## At a Glance

| Field | Value |
| :--- | :--- |
| **Current Release** | `v2.0.0` |
| **Platform** | macOS 15+ (Apple Silicon / `arm64`) |
| **Stack** | Swift 6.2, SwiftUI, AppKit, Metal, CoreText, SQLite (zero third-party packages) |
| **CLI Helper** | `hubvessactl` (bundled in `Hubvessa.app/Contents/Helpers/hubvessactl`) |
| **Local Data Path** | `~/Hubvessa/` (store: `~/Hubvessa/store`, hub files: `~/Hubvessa/hub`) |
| **License** | MIT (`LICENSE`, `NOTICE`, `LICENSES/`) |

## Why Hubvessa

Working with multiple AI assistants across several Macs usually means juggling browser tabs, scattered chat logs, and ad-hoc markdown files. Hubvessa replaces that sprawl with a single native macOS app backed by one Mac acting as your hub (`HubMachine`). Messages, attachments, roadmaps, daily plans, project proofs, rules, skills, and append-only history live on your own machine in plain Markdown, JSONL, and SQLite—searchable offline, exportable with SHA-256 manifests, and portable between Macs without cloud lock-in.

## Features

- **First-Run Guided Hub Setup & Portable Hub Moves:** Create a new hub on this Mac or a dedicated always-on Mac in one flow, and move your hub between Macs later with per-file SHA-256 verification, 14/30/90-day read-only retention on the old host, and cut-connection safety.
- **Native Messaging & Interactive Question Cards:** Multi-thread messaging (`Strategist`, `Decisions`, `Daily plan`) with bot roster and role badges, `@` bot mentions, `/` skill triggers, Markdown rendering, syntax-highlighted code cards, inline image viewer, reactions, quoted replies, read receipts, full-text search, and offline queueing.
- **Projects & Opt-In Habits (`2.0.0`):** Track project goals, done criteria, verifiable checks with proof, corrections, weekly reviews, and scripts—plus 12 optional workflow habits (all off by default).
- **Dual Bot Access Modes (`Settings → Hub & Bots`):** Expose 18 scoped MCP hub tools over local/Tailscale loopback with a dedicated bearer key and no shell access, or enable full SSH shell access separately (off by default on new hubs).
- **Native Terminal with Nerd Fonts & Ligatures:** Built-in `Local zsh` and `HubMachine SSH` sessions with custom sessions, Nerd Font fallback chains, programming ligatures, and safe bracketed-paste handoff from Messages code cards (never auto-executes).
- **14-Tab Operations Workspace:** `Messages`, `Terminal`, `Roadmap`, `Planning`, `Today`, `History`, `Files`, `Telemetry`, `3D view` (Metal), `Graph`, `Rules`, `Skills`, `Projects`, and `Settings`, with `System` (macOS Light/Dark), `HUDdy`, and `HUDdy Slate` themes.
- **Forgiving Markdown & Own-Your-Library Exports:** Tolerant parsers for versioned roadmaps and daily plans, plus verified library exports with `SHA256SUMS.txt`.

## Screenshots

| Projects (Light) | Hub & Bots (Dark) |
| :---: | :---: |
| ![Projects tab in Light mode](docs/screenshots/projects-light.png) | ![Settings Hub and Bots in Dark mode](docs/screenshots/hub-bots-dark.png) |

| Move Hub (Light) | Native Terminal (Dark) |
| :---: | :---: |
| ![Move Hub with SHA-256 verification in Light mode](docs/screenshots/hub-move-light.png) | ![Native Terminal tab in Dark mode](docs/screenshots/terminal-dark.png) |

| Roadmap Board (Light) |
| :---: |
| ![Roadmap Board in Light mode](docs/screenshots/roadmap-light.png) |

## Requirements & Installation

- **Requirements:** Apple Silicon Mac (`arm64`) running **macOS 15.0 or later**.
- **Install from Release DMG:**
  1. Download `Hubvessa-2.0.0-public.dmg` and `SHA256SUMS` from [GitHub Releases](https://github.com/davidprush/hubvessa/releases/latest).
  2. Verify the checksum before opening:
     ```bash
     shasum -a 256 -c SHA256SUMS --ignore-missing
     ```
  3. Open the DMG and drag `Hubvessa.app` into `/Applications`. Because the public DMG is ad-hoc signed rather than notarized, see `OPEN-ANYWAY.md` if macOS Gatekeeper prompts on first launch.
- **Build from Source:**
  ```bash
  git clone https://github.com/davidprush/hubvessa.git
  cd hubvessa
  swift build -c release
  swift test
  ```

## Quick Start & Usage

Run the bundled CLI helper's built-in end-to-end self-check (creates a temporary isolated hub, verifies setup, messaging, question cards, bot roles, project checks, and a full move-away/move-back SHA-256 round trip without touching `~/Hubvessa`):

```bash
/Applications/Hubvessa.app/Contents/Helpers/hubvessactl --self-check
```

Expected output:

```text
ok   Mac                arm64, macOS 15.0
ok   Helper             2.0.0
ok   New hub            schema 3, full shell off, soaks 24 hours
ok   Hub connector      refused without a key, answered with one
ok   First message      sent, seen, answered with a question card
ok   Bots and roles     2 reported, roles confirmed, one Coordinator
ok   Habits             12, all off at first, each can be turned on
ok   One project        goal agreed, check recorded with proof, finished
ok   Move away          10 files, every SHA-256 matches, old hub read-only for 14 days
ok   Move back          10 files, every SHA-256 matches, old hub read-only for 14 days
ok   After both moves   the first message is there and new ones are stored
PASS  11 of 11 checks
```

Common daily CLI commands:

```bash
hubvessactl setup                                   # Initialize ~/Hubvessa on this Mac
hubvessactl check                                   # Verify hub health + message/file round trip
hubvessactl status                                  # Counts, unread, store path, wake & notices
hubvessactl inbox --json                            # Read unread messages without marking them read
hubvessactl send strategist "Ready for today's run" # Post a message to the Coordinator thread
hubvessactl export --out ~/Documents/hub-backup     # Export full library with SHA256SUMS.txt
```

## Architecture & Repository Layout

Hubvessa is a zero-dependency Swift 6.2 SwiftPM workspace split into four targets: `HubvessaCore` (SQLite WAL message store, Markdown/JSONL parsers, MCP connector, hub setup/migration, syntax highlighter, and terminal PTY/grid engine), `HubvessaUI` (all 14 SwiftUI views, Metal 3D scene, Graph canvas, and four locked themes), `HubvessaApp` (the macOS application entry point), and `hubvessactl` (the standalone CLI helper that runs on the hub Mac and serves the app over SSH or local stdio).

```text
hubvessa/
├── Package.swift                  # Swift 6.2 manifest (4 targets, zero third-party deps)
├── README.md                      # Unified Native macOS README Standard v2
├── GROK_CONTEXT.md                # Fast technical orientation for AI agents / Grok Bot
├── CONTRIBUTING.md                # Coding, test, and public-sanitization guidelines
├── CHANGELOG.md                   # Release history (0.5.5 through 2.0.0)
├── OPEN-ANYWAY.md                 # First-launch Gatekeeper guide for ad-hoc signed DMGs
├── LICENSE / NOTICE / LICENSES/   # MIT license and Portora theme attribution
├── Resources/                     # Info.plist and AppIcon assets
├── scripts/                       # build_dmg.sh, install_store.sh, launch_check.sh, make_icon.sh
├── docs/screenshots/              # Curated Retina Light/Dark screenshots
├── Sources/
│   ├── HubvessaCore/              # Store, Hub, Bots, Projects, Roadmap, Today, History, Terminal, Scene3D, Graph
│   ├── HubvessaUI/                # 14 tab views, HubAndBots, Messages, Projects, Terminal, Parts, Shell
│   ├── HubvessaApp/               # macOS app entry point
│   └── hubvessactl/               # CLI helper entry point
└── Tests/HubvessaTests/           # 37 Swift Testing / XCTest suites covering core, UI, and CLI
```

## Configuration

- **Hub Location:** Defaults to `~/Hubvessa/` (`~/Hubvessa/store` for SQLite messages and attachments, `~/Hubvessa/hub` for Markdown/JSONL workspace files). Override the store path for CLI commands with `HUBVESSA_STORE=/path/to/store`.
- **Appearance:** `Settings → Appearance` defaults to `System` (follows macOS Light/Dark automatically); `HUDdy` and `HUDdy Slate` remain selectable.
- **Bot Access & Wake:** Configure the scoped 18-tool MCP connector, optional SSH shell access, and webhook wake rules in `Settings → Hub & Bots` or via `hubvessactl connector`, `hubvessactl shell`, and `hubvessactl wake`.

## Contributing

Contributions, bug reports, and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a PR—especially the zero-dependency rule, test requirements, and public-sanitization checklist. For AI-assisted development and fast codebase orientation, see [GROK_CONTEXT.md](GROK_CONTEXT.md).

## Roadmap & Acknowledgments

- **Release History:** See [CHANGELOG.md](CHANGELOG.md) for the full progression from `0.5.5` through `2.0.0`.
- **Acknowledgments:** Window chrome conventions and the optional `HUDdy` and `HUDdy Slate` color palettes follow [Portora](LICENSES/Portora-MIT.txt) (MIT licensed). Built purely on Apple macOS frameworks (SwiftUI, AppKit, Metal, CoreText, SQLite, OpenSSH).

## License

MIT License — see [LICENSE](LICENSE), [NOTICE](NOTICE), and [LICENSES/](LICENSES/) for full terms and attribution.
