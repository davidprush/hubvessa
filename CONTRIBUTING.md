# Contributing to Hubvessa

Thank you for your interest in contributing to Hubvessa. This guide covers development setup, coding standards, testing expectations, and the public-privacy rules every commit must satisfy.

## Development Setup

- **Platform:** Apple Silicon Mac (`arm64`) running **macOS 15.0+**.
- **Toolchain:** Xcode / Swift **6.2+** (`swift-tools-version: 6.2`).
- **Build & Test:**
  ```zsh
  swift build -j 2
  swift test -j 2
  ```
- **Release DMG Packaging (Public Edition):**
  ```zsh
  env -u HUBVESSA_PROFILE ./scripts/build_dmg.sh
  ```

## Architecture & Coding Standards

1. **Zero Third-Party Dependencies:** Hubvessa intentionally uses only Apple system frameworks (SwiftUI, AppKit, AVFoundation, PDFKit, Metal, CoreText, Foundation, SQLite3, OpenSSH). Do not add external Swift packages or link WebKit/AVKit without explicit maintainer discussion.
2. **Strict Module Boundaries:**
   - `HubvessaCore`: Headless logic, SQLite store, Markdown/JSONL parsers, media preview cache, reminders store, `hubvessa://` deep-link parser, MCP connector, hub migration, syntax highlighting, terminal PTY/grid. Must not import SwiftUI or AppKit windowing.
   - `HubvessaUI`: SwiftUI views, media preview panes, thumbnail grid, Scripts and Reminders views, Metal 3D renderer, Graph canvas, and themes.
   - `HubvessaApp`: Thin macOS app entry point and URL-scheme handler.
   - `hubvessactl`: Thin CLI entry point delegating to `HubvessaCore`.
3. **Visual & Theme Preservation:** Hubvessa's themes (`System` Light/Dark, `HUDdy`, `HUDdy Slate`) and blurred-transparency chrome are locked. Do not alter established color palettes, window backgrounds, or section styling unless a change explicitly targets a UI bug or approved feature.
4. **Zero Compiler Warnings:** All new code must build cleanly with `swift build -c release -j 2` and zero Hubvessa warnings under Swift 6 strict concurrency.

## Testing Requirements

- Add or update unit/UI tests in `Tests/HubvessaTests/` for every behavioral change or bug fix.
- Run `swift test -j 2`, `Hubvessa --self-check` (15/15 checks), and `hubvessactl --self-check` (11/11 checks) before submitting a PR.
- For UI changes, verify layout at the minimum window size (`1200 × 700`) in both Light and Dark mode without clipping or overlapping controls.

## Privacy & Public-Sanitization Rules

Never commit private or environment-specific data to this repository:
- No API keys, bearer tokens, private SSH keys, or webhook URLs/secrets.
- No real private IPv4/IPv6 addresses (use loopback `127.0.0.1`/`::1` or RFC 5737 documentation ranges such as `192.0.2.0/24`).
- No personal usernames, home-directory paths (`/Users/<name>`), real hostnames, or personal email addresses.
- Use sanitized placeholder names in demo fixtures, tests, and screenshots (e.g., `HubMachine`, `Strategist`, `DEMO-STUDIO`).
- Ensure committed screenshots contain no EXIF/XMP/location metadata or private paths.

## Licensing

By contributing to Hubvessa, you agree that your contributions will be licensed under the **MIT License** (see [LICENSE](LICENSE)). Any third-party attribution requirements must be documented in [NOTICE](NOTICE) and `LICENSES/`.
