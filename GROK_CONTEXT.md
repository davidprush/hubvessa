# GROK_CONTEXT — Hubvessa

Machine-oriented context for future Grok Bot sessions evaluating, testing, or extending `davidprush/hubvessa`.

## Project Identity
- **App:** Hubvessa (native macOS Apple Silicon local-first AI messaging & operations hub)
- **Current Release State:** `v2.2.1` (build `27`, public edition)
- **Language / Toolchain:** Swift 6.2 (`swift-tools-version: 6.2`), macOS 15+ (`arm64`), SwiftUI + AppKit + AVFoundation + PDFKit + Metal + CoreText + system SQLite (zero third-party Swift packages; no direct WebKit or AVKit link)
- **License:** MIT (`LICENSE`, `NOTICE`, `LICENSES/` — bundled inside `Hubvessa.app`)

## Module Architecture
- `HubvessaCore`: SQLite WAL store, forgiving Markdown parsers (`Roadmap.swift`, `Day.swift`), SHA-256-checked 1 GB media preview cache (`Preview/MediaPreview.swift`), `hub/reminders` store, `hubvessa://` deep-link router, hub move/export SHA-256 verification, 18-tool scoped MCP loopback bridge, `hubvessactl` backend.
- `HubvessaUI`: 7-tab interface (`Messages`, `Plan`, `Projects`, `Records`, `Fleet`, `Knowledge`, `Settings`), `Records → Files` media previews (images, GIFs, AVFoundation video/audio, PDFKit pages, SVG source, thumbnail grid), `Knowledge → Scripts`, `Plan → Today → Reminders`, persistent bottom `Terminal Drawer` with safe bracketed-paste staging, top-right native `ⓘ` Info Popovers, Metal 3D view, interactive Graph, and locked `Theme.swift`.
- `HubvessaApp`: Native macOS app entry point and `hubvessa://` URL handler.
- `hubvessactl`: Bundled CLI helper (`Hubvessa.app/Contents/Helpers/hubvessactl`).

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
