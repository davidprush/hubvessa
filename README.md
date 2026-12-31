# Hubvessa

Native macOS command center and local-first messaging hub for coordinating AI bots, plans, projects, records, media previews, reminders, scripts, fleet telemetry, and terminal sessions across your Apple Silicon Macs.

![Version](https://img.shields.io/github/v/release/davidprush/hubvessa?label=Version)
![Platform](https://img.shields.io/badge/Platform-macOS%2015%2B%20Apple%20Silicon-0A84FF)
![Stack](https://img.shields.io/badge/Stack-Swift%206%20%7C%20SwiftUI-F05138)
![License](https://img.shields.io/github/license/davidprush/hubvessa?label=License)

![Hubvessa 2.2.3 Fleet Telemetry (Light)](docs/screenshots/hubvessa-2.2.3-public-telemetry-light.png)

## At a Glance

| Field | Value |
| :--- | :--- |
| **Current Release** | `v2.2.3` (build `32`, public edition) |
| **Platform** | macOS 15+ (Apple Silicon / `arm64`) |
| **Stack** | Swift 6.2, SwiftUI, AppKit, AVFoundation, PDFKit, Metal, CoreText, SQLite (zero third-party packages) |
| **CLI Helper** | `hubvessactl` (bundled in `Hubvessa.app/Contents/Helpers/hubvessactl`) |
| **Local Data Path** | `~/Hubvessa/` (store: `~/Hubvessa/store`, hub files: `~/Hubvessa/hub`) |
| **License** | MIT (`LICENSE`, `NOTICE`, `LICENSES/`) |

## Why Hubvessa

Working with multiple AI assistants across several Macs usually means juggling browser tabs, scattered chat logs, and ad-hoc markdown files. Hubvessa replaces that sprawl with a single native macOS app backed by one Mac acting as your hub (`HubMachine`). Messages, attachments, media previews, reminders, scripts, roadmaps, daily plans, project proofs, rules, skills, and append-only history live on your own machine in plain Markdown, JSONL, and SQLite—searchable offline, exportable with SHA-256 manifests, and portable between Macs without cloud lock-in.

## Features

- **Start with Your Own Macs (`2.2.3`):** The public edition starts with no preset fleet. At the first start, choose **Add your own Macs** to add a hub and other Macs by name or address. Enter addresses in the order to try them, mixing Tailscale and local network addresses, choose the account for each hub, and give each Mac a role: **Hub**, **Build host**, **Desk client** or **Read-only monitor**. Change this list later in **Settings → Macs**. A read-only monitor reads the hub without changing it.
- **Automatic Helper Updates (`2.2.3`):** On the first connection, Hubvessa updates an older hub helper that uses the same protocol and keeps the earlier helper beside it. If the update fails, **Settings → Connection** shows why and offers **Update helper**. Newer helpers are left unchanged.
- **Clear Connection Errors (`2.2.3`):** Connection errors name each account and address tried, such as `hubuser@home-hub.local`.
- **Fleet Connections (`2.2.2`):** Each hub can have ordered fallback addresses, an optional SSH identity file and a `HostKeyAlias`, while respecting `~/.ssh/config` by default. An edition profile can supply its default hub connection and move a saved connection from an earlier hub once, keeping a backup. Helper updates, hub moves and terminal sessions use the SSH settings of the machine they reach. Build roles are independent of which Mac hosts the hub, and Telemetry shows all configured machines. Symlinked SSH keys are detected only once, with a key named after this Mac preferred.

- **Complete Plans, Roadmaps and Missed Reminders (`2.2.1`):** `Plan → Today` keeps every bullet style, numbered line and Plan subheading, `Plan → Roadmap` keeps every Next Priorities row, and reminders whose time has passed are marked **Missed**.
- **Native Media Previews & Thumbnail Grid (`2.2.0`):** `Records → Files` previews images, animated GIFs, video (via `AVFoundation`), audio, multi-page PDFs (via `PDFKit`), and SVG source text right in the `PREVIEW` pane, with a thumbnail grid for media folders, size-limit guards (`Load preview` for large files), and a SHA-256-checked 1 GB cache—with no `WebKit` or `AVKit` dependencies.
- **`hubvessa://` Deep Links (`2.2.0`):** Open tabs, files, folders, skills, scripts, and roadmap stages directly with `hubvessa://` URLs. Links are clickable in Markdown and messages and can be copied with **Copy Link**.
- **Reminders with Native Notifications (`2.2.0`):** `Plan → Today → Reminders` creates, completes, and removes reminders stored in `hub/reminders`, with optional script or URL links and native macOS notifications.
- **Knowledge → Scripts (`2.2.0`):** Browse `.zsh` and `.sh` files in `hub/scripts/` with syntax-highlighted previews, SHA-256 display, **Copy**, and **Send to Terminal** into the Terminal Drawer (staged via bracketed paste, never auto-executed).
- **7-Tab Unified Workspace & Persistent Terminal Drawer:** Top navigation (`Messages`, `Plan`, `Projects`, `Records`, `Fleet`, `Knowledge`, `Settings`) with native `ⓘ` info popovers, automatic folder-sync updates, a persistent bottom Nerd Font + ligature Terminal Drawer (`Local zsh`, `HubMachine SSH`, custom sessions), and `System` / `HUDdy` / `HUDdy Slate` themes.
- **Native Messaging & Interactive Question Cards:** Multi-thread messaging (`Strategist`, `Decisions`, `Daily plan`) with bot roster and role badges, `@` mentions, `/` skill triggers, Markdown and code cards, inline image viewer, reactions, quoted replies, auto-mark-read, full-text search, and offline queueing.
- **Guided Hub Setup, Portable Moves & Scoped Bot Access:** Create or move a hub between Macs with per-file SHA-256 verification and read-only retention, and expose 18 scoped MCP hub tools over local/Tailscale loopback with a bearer key (optional SSH shell access stays off by default on new hubs).

## Screenshots

All screenshots use a synthesized demo hub and the public edition.

| Fleet → Telemetry (Light) | Fleet → Telemetry (Dark) |
| :---: | :---: |
| ![Hubvessa 2.2.3 Fleet → Telemetry (Light)](docs/screenshots/hubvessa-2.2.3-public-telemetry-light.png) | ![Hubvessa 2.2.3 Fleet → Telemetry (Dark)](docs/screenshots/hubvessa-2.2.3-public-telemetry-dark.png) |

| Settings → Connection (Light) | Settings → Connection (Dark) |
| :---: | :---: |
| ![Hubvessa 2.2.3 Settings → Connection (Light)](docs/screenshots/hubvessa-2.2.3-public-settings-light.png) | ![Hubvessa 2.2.3 Settings → Connection (Dark)](docs/screenshots/hubvessa-2.2.3-public-settings-dark.png) |

| Plan → Today (Light) | Plan → Roadmap (Dark) |
| :---: | :---: |
| ![Hubvessa 2.2.3 Plan → Today (Light)](docs/screenshots/hubvessa-2.2.3-public-today-light.png) | ![Hubvessa 2.2.3 Plan → Roadmap (Dark)](docs/screenshots/hubvessa-2.2.3-public-roadmap-dark.png) |

## Requirements & Installation

- **Requirements:** Apple Silicon Mac (`arm64`), macOS 15.0 or later.
- **Prebuilt Public DMG:** Download `Hubvessa-2.2.3-public-release.dmg` and `Hubvessa-2.2.3-public-release.dmg.sha256` from [GitHub Releases](https://github.com/davidprush/hubvessa/releases), verify the checksum, and drag `Hubvessa.app` into `/Applications`.

```zsh
shasum -a 256 -c Hubvessa-2.2.3-public-release.dmg.sha256
```

## Quick Start & Usage

Build and run the full test suite from source on Apple Silicon (using `-j 2` to stay memory-friendly on 16 GB Macs):

```zsh
swift test -j 2
```

**Expected output:**

```text
Test Suite 'All tests' passed ...
Executed 428 tests, with 6 tests skipped and 0 failures (0 unexpected) ...
```

Build the standalone public `Hubvessa.dmg` (leave `HUBVESSA_PROFILE` unset for the public edition):

```zsh
env -u HUBVESSA_PROFILE ./scripts/build_dmg.sh
```

**Expected output:** `dist/Hubvessa.dmg` and `dist/Hubvessa.dmg.sha256` created, ad-hoc signed, verified with `hdiutil verify`, with `hubvessactl`, `LICENSE`, `NOTICE`, `LICENSES/`, `README.md`, and `OPEN-ANYWAY.md` bundled inside `Hubvessa.app`.

## Architecture & Repository Layout

```text
Hubvessa/
├── Package.swift                 # Swift 6.2 manifest (zero external package dependencies)
├── Sources/
│   ├── HubvessaCore/             # SQLite store, Markdown/JSONL parsers, media cache, reminders, deep links, MCP server
│   ├── HubvessaUI/               # 7-tab SwiftUI workspace, media previews, Scripts, Reminders, Terminal Drawer, Metal 3D & Graph
│   ├── HubvessaApp/              # Native macOS app entry point and hubvessa:// URL handler
│   └── hubvessactl/              # Bundled CLI helper for hub setup, self-check, and scripting
├── Tests/HubvessaTests/          # Unit, parser, terminal, media preview, deep link, reminder, and UI suites
├── Resources/                    # Info.plist (version 2.2.3, build 32, hubvessa:// scheme) & AppIcon.icns
├── scripts/                      # build_dmg.sh (-j 2 release build cap) & verification helpers
├── docs/screenshots/             # Curated 2.2.3 Light/Dark Retina (2800×1640) screenshots
├── LICENSE, NOTICE, LICENSES/    # MIT license & bundled attribution records
├── CHANGELOG.md                  # Release history through 2.2.3 build 32
├── CONTRIBUTING.md               # Contribution & verification standards
└── GROK_CONTEXT.md               # Machine-oriented architecture & agent context
```

## Configuration

- **Appearance:** `Settings → Appearance` (`System` default follows macOS Light/Dark; `HUDdy` and `HUDdy Slate` are optional).
- **Hub & Bots:** `Settings → Hub & Bots` configures local vs remote hub paths, scoped MCP loopback access, and optional SSH access (off by default on new hubs).
- **Deep Links & Scripts:** `hubvessa://` links open directly inside the running window; **Send to Terminal** stages scripts or code cards into the bottom Terminal Drawer without auto-running them.

## Release Checklist

- [ ] Before handing over an installer or an install block, run the read-only desk-key preflight against the chosen hub account: `scripts/preflight_desk_keys.zsh /path/to/private/profile.json`. The private configuration lists each desk's public key in `deskKeys`. The script checks those keys against the hub account's `~/.ssh/authorized_keys`, writes nothing, and names any missing desk. Do not continue until every key is present.
- [ ] Run the full test suite for the public and personal editions with `-j 2`. Run app and helper self-checks.
- [ ] Public-agnostic check: run `env -u HUBVESSA_PROFILE HUBVESSA_PUBLIC_APP=/path/to/Hubvessa.app swift test -j 2 --filter PublicAgnostic223Tests`. It starts with an empty configuration in a temporary home as another user, checks the first-run window, every Settings page, defaults, both executables and every plist and resource, and adds two Macs with roles and address fallback. Do not publish unless it passes without skipping.
- [ ] Publish only the public edition, uploaded as `Hubvessa-2.2.3-public-release.dmg` with its `.sha256` file.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for Swift build/test instructions, theme preservation rules, privacy scan requirements, and PR guidelines.

## Roadmap & Acknowledgments

- Built in pure Swift 6, SwiftUI, AppKit, AVFoundation, PDFKit, Metal, CoreText, and system SQLite with zero third-party Swift package dependencies.
- See `NOTICE` and `LICENSES/` for bundled asset and font attributions.

## License

MIT License — see [LICENSE](LICENSE), [NOTICE](NOTICE), and [LICENSES/](LICENSES/).
