# GROK_CONTEXT — Hubvessa

Machine-oriented context for future Grok Bot sessions evaluating, testing, or extending `davidprush/hubvessa`.

## Project Identity
- **App:** Hubvessa (native macOS Apple Silicon local-first AI messaging & operations hub)
- **Current Release State:** `v2.2.3` (build `32`, public edition)
- **Language / Toolchain:** Swift 6.2 (`swift-tools-version: 6.2`), macOS 15+ (`arm64`), SwiftUI + AppKit + AVFoundation + PDFKit + Metal + CoreText + system SQLite (zero third-party Swift packages; no direct WebKit or AVKit link)
- **License:** MIT (`LICENSE`, `NOTICE`, `LICENSES/` — bundled inside `Hubvessa.app`)

## Module Architecture
- `HubvessaCore`: SQLite WAL store, forgiving Markdown parsers (`Roadmap.swift`, `Day.swift`), SHA-256-checked 1 GB media preview cache (`Preview/MediaPreview.swift`), `hub/reminders` store, `hubvessa://` deep-link router, hub move/export SHA-256 verification, 18-tool scoped MCP loopback bridge, `hubvessactl` backend.
- `HubvessaUI`: 7-tab interface (`Messages`, `Plan`, `Projects`, `Records`, `Fleet`, `Knowledge`, `Settings`), `Records → Files` media previews (images, GIFs, AVFoundation video/audio, PDFKit pages, SVG source, thumbnail grid), `Knowledge → Scripts`, `Plan → Today → Reminders`, persistent bottom `Terminal Drawer` with safe bracketed-paste staging, top-right native `ⓘ` Info Popovers, Metal 3D view, interactive Graph, and locked `Theme.swift`.
- `HubvessaApp`: Native macOS app entry point and `hubvessa://` URL handler.
- `hubvessactl`: Bundled CLI helper (`Hubvessa.app/Contents/Helpers/hubvessactl`).

## Fleet and Setup in 2.2.3
- **First Run:** The public edition has no preset fleet. `WelcomeView` and **Settings → Macs** share `MachineSetupView`. User-configured Macs are stored locally in the app's `machines.json`; roles are `hub`, `build host`, `desk client` and `read-only monitor`.
- **Fleet since 2.2.2:** Ordered Tailscale/local addresses are tried until one answers. Each hub has its own account and optional SSH identity and `HostKeyAlias`; `~/.ssh/config` is respected by default. Edition profiles can apply a default connection and migrate an earlier saved connection once with a backup. Builder roles are independent of the hub, Telemetry lists configured machines, and symlinked SSH keys are deduplicated.
- **Helper Updates:** On first connection, an older helper using the same protocol is replaced by the bundled helper; the previous helper is retained. Failures appear in Settings with **Update helper**. Connection errors include `account@host`. A read-only monitor does not update the helper.
- **Release Checklist:** Run `scripts/preflight_desk_keys.zsh /path/to/private/profile.json` on the chosen hub account before handing over an install. Run both full test suites, self-checks, and `env -u HUBVESSA_PROFILE HUBVESSA_PUBLIC_APP=/path/to/Hubvessa.app swift test -j 2 --filter PublicAgnostic223Tests`. The public download is named `Hubvessa-2.2.3-public-release.dmg`.

## Build, Test & Release Contract
- **Unit Tests:** `swift test -j 2` (always use `-j 2` on 16 GB build hosts to stay strictly under the 2 GB swap cap).
- **Public Release DMG:** `env -u HUBVESSA_PROFILE ./scripts/build_dmg.sh` (builds release at `-j 2` with `-file-prefix-map` and `-gnone`). **Only the public edition (without `profile.json`) is ever published to GitHub.**
- **Self-Checks:** `Hubvessa --self-check` (15/15) and `hubvessactl --self-check` (11/11).
- **DMG Mounting on macOS 27+:** Prefer `diskutil image attach --mountOptions nobrowse --readOnly --mountPoint <dir> <dmg>` (fallback to `hdiutil attach`).

## Hard Invariants & Rules
1. **Public vs Personal Boundary:** Never publish personal-edition defaults, `profile.json`, private hostnames, Tailscale/LAN IPs, `/Users/<name>` paths, or real tokens. Demo captures must use generic labels (`HubMachine`, `DEMO-STUDIO`, `Demo Desk Left/Right`, `Strategist`).
2. **Theme Lock:** Preserve `Sources/HubvessaUI/Theme.swift` color palette and blurred transparency across all themes (`System`, `HUDdy`, `HUDdy Slate`).
3. **Safe Terminal Handoff:** **Send to Terminal** stages code blocks and scripts into the bottom Terminal Drawer using bracketed paste and never auto-executes.
4. **Pre-Push Gates:** Full-history `gitleaks` (0), `trufflehog` (0), private-string sweep (0), binary `strings` check (0), EXIF/OCR check on all `docs/screenshots/*.png` (0), and noreply commit/tagger identity (`davidprush@users.noreply.github.com`).
