# GROK_CONTEXT — Hubvessa

> Concise, public-safe technical orientation for Grok Bot and other AI coding agents evaluating or extending Hubvessa.

## 1. Project Identity

- **Name:** Hubvessa (`app.hubvessa.Hubvessa`)
- **Current Release:** `v2.0.0` (build `19`)
- **Platform:** Native macOS 15+ on Apple Silicon (`arm64`)
- **Language & Frameworks:** Swift 6.2, SwiftUI, AppKit, Metal, CoreText, SQLite3 (system library), OpenSSH. **Zero third-party SwiftPM dependencies.**
- **Purpose:** Local-first macOS command center and messaging hub connecting a user on one or more Macs to a Coordinator bot and specialist bots through a single hub Mac (`HubMachine`).

## 2. Target & Module Architecture

Defined in `Package.swift`:

| Target | Kind | Role |
| :--- | :--- | :--- |
| `HubvessaCore` | Library | SQLite WAL message store (`Store/`), hub folder & move engine (`Hub/`, `Setup/`), bot registry & 18-tool MCP connector (`Bots/`), project/check/habit engine (`Projects/`), forgiving Markdown/JSONL parsers (`Roadmap/`, `Today/`, `History/`, `Rules/`, `Skills/`, `Planning/`), terminal PTY/grid (`Terminal/`), syntax highlighter (`Highlight/`), Metal scene data (`Scene3D/`), graph data (`Graph/`), CLI service (`Service/`), SSH/local link (`Link/`). |
| `HubvessaUI` | Library | 14-tab SwiftUI workspace (`Messages`, `Terminal`, `Roadmap`, `Planning`, `Today`, `History`, `Files`, `Telemetry`, `3D view`, `Graph`, `Rules`, `Skills`, `Projects`, `Settings`), `HubAndBots` setup/move UI, themes, and reusable components (`Parts/`, `Shell/`). |
| `HubvessaApp` | Executable | Thin macOS application entry point (`Sources/HubvessaApp/main.swift`). |
| `hubvessactl` | Executable | Bundled CLI helper (`Hubvessa.app/Contents/Helpers/hubvessactl`) that manages the hub store, serves the app over stdio/SSH, runs the MCP connector, and executes `--self-check`. |
| `HubvessaTests` | Test Target | 37 test files covering store schema, forgiving parsers, terminal glyphs/sessions, hub moves, MCP connector, and UI/window checks. |

## 3. Data Paths & Storage Contracts

- **Hub root:** `~/Hubvessa/` (override store via `HUBVESSA_STORE`).
- **Message store:** `~/Hubvessa/store/messages.sqlite` (SQLite WAL, schema v3 in `2.0.0`; automatic backup taken before schema upgrades).
- **Hub workspace files:** `~/Hubvessa/hub/`
  - `roadmap/*roadmap*-<semver>.md` — Versioned roadmaps (highest numeric semver shown as current; up to 20 versions loaded).
  - `plans/daily/YYYY-MM-DD.md` — Daily plan checklists (latest 35 days loaded).
  - `history/*.jsonl` — Append-only timeline entries (JSON lines: `when` ISO-8601, `event`, optional `project`, `kind`, `by`, `text`, `links`).
  - `rules/`, `skills/`, `projects/` — Workspace rules, skills, and project goal/check records.
- **Move hub contract:** Copies files to the destination Mac, verifies every file by SHA-256 before cutover, keeps the previous hub read-only for `14`, `30`, or `90` days, and guarantees a cut connection leaves at most one active hub.

## 4. Forgiving Markdown Parser Schemas (`2.0.0`)

### Roadmap (`Sources/HubvessaCore/Roadmap/Roadmap.swift`)
- **Canonical headings:** `## Stages` (with `### Label · Title` subsections supporting `Status`, `Summary`, `Depends on`, `Changes data`, `Models needed`, `Done when`, and bullets), `## Projects` (Markdown table with columns `Project`, `State`, `Last change`, `Next step` or synonyms), `## Notes`.
- **Fallback headings (used only when `## Stages` is absent):**
  - `In Progress` / `Active Workstreams` → status `in progress`
  - `Later` / `Parked` / `Backlog` → status `later`
  - `Completed` / `Done` / `Shipped` → status `done`
- Any unparsed top-level headings are surfaced in `Roadmap.unread` so nothing is silently dropped.

### Today (`Sources/HubvessaCore/Today/Day.swift`)
- **Canonical headings:** `## Plan` (or `## Checklist`), `## Decisions waiting`, `## Waiting on <Coordinator>`, `## Note`, `## Log`.
- **Checklist item format:** `- [ ] Text · optional note` or `- [x] Text · optional note`.
- **Fallback headings:** `Today's Plan` / `Tasks` / `To Do` / `In Progress` / `Active Workstreams` (unchecked), `Completed` / `Done` / `Shipped` (checked), `Needs you` / `Open decisions`, `Daily Note` / `Summary`, `Timeline` / `Activity`.

### History (`Sources/HubvessaCore/History/Entry.swift`)
- Read-only merge of `hub/history/*.jsonl`, messages flagged `decision=1` in SQLite, and build/soak job records, sorted descending by timestamp (capped at 500 search results).

## 5. Bot Access Modes & Security Boundaries

1. **Scoped Hub Connector (default on new hubs):** `hubvessactl connector serve` exposes 18 structured MCP hub tools with a per-hub bearer key, bound only to local loopback and the Mac's Tailscale address, with **no shell execution**.
2. **Full SSH Shell (opt-in):** Separate toggle in `Settings → Hub & Bots → Ways in`. Off by default on new hubs; preserved on upgraded hubs.
3. **Terminal Safety:** Sending a code card from `Messages` to `Terminal` uses bracketed paste at the prompt without a trailing Return—never auto-runs commands.

## 6. Build, Test & Packaging Commands

```bash
# Debug build and full test suite
swift build
swift test

# Release build (must compile with 0 warnings)
swift build -c release

# End-to-end 11-check CLI verification (isolated temp hub)
.build/release/hubvessactl --self-check

# Build ad-hoc signed universal-free arm64 DMG
./scripts/build_dmg.sh
```

## 7. Visual & Design Lock

- **14-tab top bar** must fit cleanly at minimum window size `1200 × 700` across all four themes (`System` Light, `System` Dark, `HUDdy`, `HUDdy Slate`).
- **Locked appearance:** Preserve blurred transparency, established color tokens, and layout chrome; only modify UI where required by a targeted fix or approved feature.
- **Public edition naming:** Public source, tests, docs, and DMGs use sanitized names (`HubMachine`, `Strategist`, `DEMO-STUDIO`) and must pass `gitleaks`, `trufflehog`, and full-history privacy/EXIF scans before any push.

## 8. Explicit Non-Goals

- No local LLM inference or model bundling inside Hubvessa (the hub stays lightweight and strictly enforces host memory/swap guards).
- No embedded WebView/Electron shell—Markdown, code highlighting, image lightbox, terminal emulation, and 3D views are all native Swift/Apple frameworks.
- No cloud relay or mandatory third-party account—all state remains on the user's own Macs.
