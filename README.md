# Hubvessa

A native macOS app for texting with Strategist through HubMachine and for looking at the plan, the files and the builds there, without a browser. It runs on any Apple Silicon Mac with macOS 15 or later.

Current version: 0.7.0, build 14.

![Hubvessa, Messages tab in Dark, with made-up messages](docs/screenshots/v060-messages-dark.png)

The screenshots use made-up sample data only. Those that start with `v060-` show 0.6.0, drawn without the desktop behind the window. The others were taken with 0.5.7. The 0.7.0 changes are in Messages: reactions, replies to one message, and the line under your messages.

**HubMachine** is the name used here for the always-on Mac that keeps the messages and the project files, and **Strategist** is the assistant that reads and answers them from a shell there. Both are placeholders; you choose the real address and account in Settings, Connection.

This is stage 4: Messages and Settings work; Roadmap, Today, History, Files, Telemetry, Rules and Skills can be viewed, searched and downloaded; the 3D Metal view and the Graph show the fleet, projects, processes and how they relate, read-only; and Planning lets you propose edits to the roadmap and daily plans, which are written only after you approve them, and shows the roles, MCP connections and guardrails.

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [How it works](#how-it-works)
- [Reactions, replies and what Strategist is doing](#reactions-replies-and-what-strategist-is-doing)
- [The read-only hub](#the-read-only-hub)
- [Screenshots](#screenshots)
- [Themes](#themes)
- [Set up HubMachine](#set-up-hubmachine)
- [Set up a desk Mac](#set-up-a-desk-mac)
- [For Strategist](#for-strategist)
- [Build and test](#build-and-test)
- [Repository layout](#repository-layout)
- [License](#license)

## Features

- **Messages** with replies, attachments, decisions, search, reactions, replies to one message, and a state for each message.
- **A read-only hub**: Roadmap, Today, History, Files, Telemetry, Rules and Skills, with checked downloads.
- **3D view and Graph**, drawn with Metal, of machines, projects and how they relate.
- **Planning**: propose an edit to a plan. It is written only after you approve it.
- **Your own SSH key** for the link. Nothing listens on the network, and no background service is installed.
- **No model** runs in the app or on HubMachine.

## Requirements

Two Macs with Apple Silicon and macOS 15 or later: one that stays on and keeps the messages, with Remote Login turned on, and the one you sit at. No administrator password is needed for the app.

## How it works

1. The app opens one SSH connection to HubMachine with this Mac's own key and starts `hubvessactl serve` there. It ends when the app disconnects.
2. `hubvessactl` keeps the messages in `~/Hubvessa/store`: `messages.sqlite` for text and delivery times, and `attachments/` for files.
3. Strategist reads and answers with the same `hubvessactl` from a shell on HubMachine.
4. The app looks for changes every 4 seconds and shows them in the thread.

Nothing listens on the network for Hubvessa, the app installs no background service, and no model runs on HubMachine.

Strategist can be woken as soon as a message is stored, by a LaunchAgent named `com.hubvessa.webhook-wake` that is set up on HubMachine separately. `hubvessactl status` has a `wake` line that says whether it is loaded, and the Messages tab shows the same. Without it, messages wait until Strategist looks.

Under each of your messages the app shows how far it has come. Point at it to see every exact time.

| Shown | State in the store | Meaning |
| --- | --- | --- |
| Sending… | sent | on its way from this Mac, not yet confirmed |
| Sent | stored | HubMachine has it |
| Read | read | Strategist marked it read, with the time |
| Replied | replied | Strategist answered it, with the time |

If HubMachine can't be reached, the app says why and keeps what you typed, also after quitting.

## What a message can hold

- Markdown: headings, bold, italic, strikethrough, bullet, numbered and task lists, `code`, tables, quotes, rules and links. Line breaks stay as typed. Only web and mail links can be clicked, and nothing is loaded from the web.
- Code between ``` lines gets a card with its language, Wrap or Scroll, and a button that copies exactly the code. Zsh, Bash, Swift, JSON, Python, Markdown and diffs are coloured.
- Pictures (PNG, JPEG, HEIC, WebP, GIF, TIFF) are shown three across below the text, with `+N` for the rest. Click one to see it large; zoom by pinching or with ⌘+, ⌘− and ⌘0, use ← and → for the others, and press Save to download it with its SHA-256 checked.
- ⌘V in Messages attaches a copied picture or files copied in Finder. Copied text is pasted as text.

## Reactions, replies and what Strategist is doing

- Point at a message, or click the line under it, for 👍, 👎, ❤️ and Reply. The same is in the right-click menu. Reactions are shown below the message with their number; yours are outlined, and a click adds or takes back your own.
- Reply puts a bar with the quoted line above the composer. × or Esc takes it away, and it is kept with what you typed when you quit. Any message in the conversation can be answered, also your own. In the thread, click the quoted line to go to the original, which is outlined for a moment; older messages are loaded when needed.
- "Strategist is working…" appears at the end of the conversation while Strategist says so. It ends when Strategist stores a message there, and by itself after 10 minutes unless another time was given.

A reaction does not wake Strategist and does not mark a message as read.

## Pictures on this Mac

Each picture is fetched once and kept in `~/Library/Caches/app.hubvessa.Hubvessa/pictures`, 512 MB at most. In memory, small copies take 32 MB at most.

## The read-only hub

The app asks `hubvessactl` for these files and never changes one. They sit in `~/Hubvessa/hub` on HubMachine, and Strategist keeps them.

| Tab | Read from |
| --- | --- |
| Roadmap | `hub/roadmap/*roadmap*-1.2.3.md`, newest version first |
| Today | `hub/plans/daily/2026-01-31.md` |
| History | `hub/history/*.jsonl`, messages marked as decisions, and the build records |
| Files | everything in `hub`, and the folders named in `sources.json` |
| Telemetry | macOS's own counters on HubMachine, the build records, soak logs, and one swap reading a minute while an app is connected, kept in `~/Hubvessa/telemetry` |
| Rules | `hub/rules/rules.md` |
| Skills | `hub/skills/NAME/SKILL.md`, with `CHANGES.md` beside it, and `hub/skills/proposals.md` |

`~/Hubvessa/sources.json` is optional and says what else on HubMachine to read:

```json
{ "folders": [{ "name": "archive", "path": "/path/to/archive" }], "jobs": "/path/to/job-records", "soaks": ["/path/to/logs"], "desks": ["Left desk"] }
```

- `jobs` is a folder with one `ID.json` per job (`command`, `cwd`, `started`, `pid`), and `ID.exit` and `ID.log` when it has ended. A job counts as failed when its log ends with failed tests. Only the project's folder name, the kind of job, times and result are shown; commands stay on HubMachine.
- `soaks` are folders where files with "soak" in their name are looked for, two levels deep.
- `desks` are names only. Desk Macs are not read: that would need something installed there. The app reads the Mac it runs on by itself.

Hidden files, keys, password files and anything outside these folders are never listed or sent. A download is kept only when its SHA-256 matches HubMachine's.

### How the files are written

Roadmap: `## Stages` with `### Stage 1 · Name`, lines such as `Status:`, `Summary:`, `Depends on:`, `Changes data:`, `Models needed:`, `Done when:`, and bullets; `## Projects` with a table of project, state, last change and next step; `## Notes` with bullets.

Day: `## Plan` with `- [ ] Text · high` or `- [x] Text · done 8:05 AM`; `## Decisions waiting`, `## Waiting on Strategist` and `## Log` with bullets; `## Note`.

History, one line per entry: `{"when":"2026-01-31T09:00:00-05:00","project":"Name","kind":"decision","event":"What happened","by":"Who","text":"More","links":["Roadmap 1.2.3"]}`

Rules: `## Hard rule` with `Rule:` and `Why:`; tables under `## Standing rules`, `## Approval gates`, `## Deny rules` and `## Who may approve`.

Skill: a heading of `title`, `description`, `library`, `used by`, `changed`, `changed by` and `version` between `---` lines, then the text.

`Sources/HubvessaCore/Hub/HubDemo.swift` writes a made-up example of each.

## Screenshots

| Dark | Light |
| --- | --- |
| ![Messages, Dark](docs/screenshots/v060-messages-dark.png) | ![Messages, Light](docs/screenshots/v060-messages-light.png) |

| Planning | Roadmap |
| --- | --- |
| ![Planning, Dark](docs/screenshots/v060-planning-dark.png) | ![Roadmap, Light](docs/screenshots/v060-roadmap-light.png) |

| Roadmap, 0.5.7 | Today |
| --- | --- |
| ![Roadmap, Dark](docs/screenshots/dark-02-roadmap.png) | ![Today, Dark](docs/screenshots/dark-04-today.png) |

| Graph | Settings |
| --- | --- |
| ![Graph, Dark](docs/screenshots/dark-09-graph.png) | ![Settings, Dark](docs/screenshots/dark-12-settings.png) |

## Themes

Settings, Appearance offers System (default), Dark, Light, HUDdy and HUDdy Slate. System follows macOS and uses only Dark or Light. Dark and Light use macOS's blurred materials, so the desktop shows through softly; Reduce Transparency in macOS makes them solid.

## Set up HubMachine

Turn on Remote Login there, and allow the desk Mac's public key for the account that keeps the messages. Then, from the source folder:

```sh
scripts/build_dmg.sh && scripts/install_store.sh
```

A built app also carries the helper at `Hubvessa.app/Contents/Helpers/hubvessactl`. Copy it to `~/Hubvessa/bin/` and run `~/Hubvessa/bin/hubvessactl init`. Keep `~/Hubvessa` on an APFS disk, because approvals need it, and use only one version of the helper at a time.

## Set up a desk Mac

1. Download `Hubvessa-0.7.0-public.dmg` and `SHA256SUMS` from the [latest release](../../releases), and check them with `shasum -a 256 -c SHA256SUMS`. Open the DMG and drag Hubvessa to Applications. The app is signed ad hoc and not notarized, so the first time, open it from System Settings, Privacy & Security.
2. In Settings, Connection, choose Find and pick HubMachine, or choose SSH and type a name, address or ssh alias.
3. Enter the account that keeps the messages, then press Test connection.

If this Mac has never connected to HubMachine under that name, run `ssh account@name` once in Terminal and confirm the fingerprint.

## For Strategist

```sh
~/Hubvessa/bin/hubvessactl inbox --json
~/Hubvessa/bin/hubvessactl read ID
~/Hubvessa/bin/hubvessactl reply ID "Text"
printf '%s' "Longer text" | ~/Hubvessa/bin/hubvessactl reply ID - --attach ~/file.md
~/Hubvessa/bin/hubvessactl mark-read ID                       # or a conversation, such as strategist
~/Hubvessa/bin/hubvessactl activity set strategist "Text"     # add --ttl 1800 for half an hour
~/Hubvessa/bin/hubvessactl activity clear strategist
~/Hubvessa/bin/hubvessactl react ID 👍                         # again to take it back
~/Hubvessa/bin/hubvessactl send strategist "Text" --reply-to ID
~/Hubvessa/bin/hubvessactl help
```

Looking at the inbox does not mark anything as read. `mark-read strategist` marks everything waiting there, also what arrived after the inbox was read; give the id to mark only what was seen.

### The store's form

Version 0.7.0 adds two tables, `reactions` and `activity`, the first time its helper opens a store, and changes nothing that was there. `meta` then holds `schema` 2. Its `version` stays 1, the oldest form whose helpers can still use the store, so a 0.6.0 helper can read and write it if it has to be put back.

## Build and test

```sh
swift test -j 4
scripts/build_dmg.sh
```

Set `HUBVESSA_RENDERS` to a folder to keep pictures of the window, drawn from made-up messages. Add `HUBVESSA_SCREEN=1` to take the standard-size pictures from the screen, with the real blur over a coloured test backdrop; that needs Screen Recording permission. Set `HUBVESSA_RETINA` to a folder to keep two-times pictures of the conversation and the picture viewer.

## Repository layout

| Path | What |
| --- | --- |
| `Sources/` | The app, its core and the `hubvessactl` helper |
| `Tests/` | Tests, with made-up data |
| `Resources/` | Icon and Info.plist |
| `scripts/` | Build the DMG, set up the message store, check a launch |
| `docs/screenshots/` | Screenshots used in this README |

## License

MIT. See LICENSE, NOTICE and LICENSES.
