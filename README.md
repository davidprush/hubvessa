# Hubvessa

A native macOS app for texting with Strategist through HubMachine and for looking at the plan, the files and the builds there, without a browser. It runs on any Apple Silicon Mac with macOS 15 or later.

Current version: 1.2.0, build 18.

![Hubvessa 1.2.0, Terminal tab in Dark, with prompt signs, ligatures and a made-up session](docs/screenshots/v120-terminal-dark.png)

The screenshots use made-up sample data only. Those that start with `v120-` show 1.2.0. Earlier screenshots stay below for the tabs that 1.2.0 did not change.

**HubMachine** is the name used here for the always-on Mac that keeps the messages and the project files, and **Strategist** is the assistant that reads and answers them from a shell there. Both are placeholders; you choose the real address and account in Settings, Connection.

This is 1.2.0. The Terminal tab draws the signs of prompts such as Powerlevel10k from the Nerd Fonts on this Mac, shows programming ligatures on the cell grid, and lets you add, rename and delete terminal sessions. Local zsh and HubMachine SSH stay, and cannot be deleted. A Terminal tab sits between Messages and Roadmap, and Send to Terminal on a code card puts that block at the prompt without running it. Messages and Settings work; Roadmap, Today, History, Files, Telemetry, Rules and Skills can be viewed, searched and downloaded; the 3D Metal view and the Graph show the fleet, projects, processes and how they relate, read-only; and Planning lets you propose edits to the roadmap and daily plans, which are written only after you approve them. Everything in it can be exported to a folder that you can read without the app and without HubMachine.

## Contents

- [Features](#features)
- [Requirements](#requirements)
- [How it works](#how-it-works)
- [Reactions, replies and what Strategist is doing](#reactions-replies-and-what-strategist-is-doing)
- [Terminal](#terminal)
- [Messages while HubMachine is away](#messages-while-hubmachine-is-away)
- [Search, pins and keys](#search-pins-and-keys)
- [Your library as files](#your-library-as-files)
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
- **Terminal**: a tab between Messages and Roadmap with a real terminal, Local zsh or HubMachine SSH, and Send to Terminal on every code card, which puts the block at the prompt and never runs it. Prompt signs such as those of Powerlevel10k are drawn from the Nerd Fonts on this Mac, programming ligatures stay on the cell grid, and sessions can be added, renamed and deleted. Local zsh and HubMachine SSH can be renamed and never deleted.
- **Read when looked at:** opening a conversation, coming back to Messages or to the front, and a reply that arrives while it is being looked at mark the open conversation read. Other conversations keep their unread badges. The Mark read button stays.
- **Own the library**: export everything to a folder you can read without the app and without HubMachine, with a SHA-256 for every file.
- **Search filters, pinned-message jump, decision receipts, a quick switcher, and an offline compose queue.**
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

If HubMachine can't be reached, a message you send is queued; see below.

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

## Terminal

The tab between Messages and Roadmap is a real terminal in Hubvessa's own colours. Local zsh runs `/bin/zsh -l` on this Mac; HubMachine SSH runs `ssh` with the address, the account and the key from Settings, Connection. These two are always there and can't be deleted. A shell starts when the tab is first opened and goes on while you look at other tabs.

- Send to Terminal on a code card opens the tab with that block at the prompt. It is put there as a marked paste without a return, so nothing runs until you press Return. Line breaks at the end and control characters are left out; the side list says when there were any of the latter.
- The block waits while a command runs, and until the prompt says that it takes marked pastes, which zsh and newer versions of bash do. The bash 3.2 that comes with macOS does not, so a block is never put there; copy it instead.
- If something is already typed at the prompt, that line is given up first, as ⌃C does, so the block never joins it.
- Clear Prompt takes the block away without running it. Back to message goes to the message it came from.
- + Local adds another zsh, and + SSH another ssh session, to the address in Settings, Connection or to a host you name. The pencil renames a session: Return keeps the name, Esc leaves the old one. The bin deletes a session that was added, ends its shell, and asks first when a command still runs there. The list is kept in `terminals.json` with the app's other files.
- One shell runs at a time. Changing to another session ends the one you leave, and asks first when a command still runs there. A block that has not been run goes along. Reset Shell and quitting end the shell and what runs in it without asking.
- Programs can't read or change the clipboard. The last 5000 lines are kept, in memory only. The mouse selects text; programs don't receive it.
- The signs of prompts such as Powerlevel10k come from the Nerd Fonts on this Mac. The first of MesloLGS, JetBrainsMono, Hack and FiraCode that is there also draws the text, and the others and Symbols Nerd Font stand behind it. Without one the text is in SF Mono, separators are still drawn, common signs become macOS symbols, and the rest a dot.
- `->` `<-` `=>` `<=` `>=` `==` `!=` `===` and `!==` are shown as one sign over the same places. A font's own ligatures are used when it has them. The text itself does not change: copying gives the characters that were typed, and the cursor shows them one by one.
- Text on a coloured segment turns black or white when its own colour could hardly be read there.

## Messages while HubMachine is away

A message sent without a connection is kept on this Mac in `outbox.json`, with copies of its files, and shown in the conversation as Queued. It survives quitting. When HubMachine answers again the messages go out by themselves, oldest first, and each is stored once, also when an answer was lost on the way.

Retry looks for HubMachine at once. Cancel takes a message out of the queue and puts its words back in the composer. If HubMachine turns one down, it stays with the reason, and the others go on.

## Search, pins and keys

- Code, Images, Decisions, Questions and Pinned under the search field narrow a search. They work with words or alone, and several together must all match.
- Click a pinned message to scroll to it. It is outlined for a moment, its conversation is opened, and older messages are loaded when needed.
- A code card for a shell shows `sha256:` and the first eight characters of the SHA-256 of exactly what Copy paste block copies. Point at it for the whole hash. Copied is shown only when the clipboard holds just that.
- A message marked as a decision carries a receipt: recorded, approved, declined, open or answered, with the exact time, who wrote it, and the versions and commits it names. A line such as `Status: approved` says it outright. Otherwise a question is open until it is answered, and only words at the start, such as "Approved" or "Not approved", count. The Decisions conversation lists all receipts at the side.

| Keys | What they do |
| --- | --- |
| ⌘1, ⌘2 | Messages, Terminal |
| ⌘K | go to a tab, a conversation, a pinned message or an action by typing part of its name. While the terminal has the keyboard it clears the terminal, and ⇧⌘K opens this |
| ⌘F | search messages |
| ⇧⌘P | next pinned message |
| ⇧⌘E | export the library |
| ↑ | in an empty composer, reply to the newest message; from the conversation, go to the composer. In text it moves the cursor |

## Your library as files

Settings, Export & Library, or ⇧⌘E, copies everything to `Documents/Hubvessa Library`, or a folder you choose:

```
index.html, INDEX.md            start here
manifest.json                   what the export holds
SHA256SUMS.txt                  every other file with its SHA-256
messages/NAME.md                one page for each conversation
messages/messages.json, .sqlite the same as data
attachments/
plans/ roadmap/ projects/ history/ skills/ rules/ scripts/
```

- Each part can be left out, and a ZIP can be made beside the folder.
- Every file is read back and compared with its SHA-256 before the export is put in place. Verify existing export does it again whenever you like, without HubMachine; so does `shasum -a 256 -c SHA256SUMS.txt` in the folder.
- It only reads HubMachine. An earlier export is replaced only when it is unchanged; one you added to is put aside with the time in its name. A folder with anything else in it is refused.
- Files from the hub that hold a private key are left out and listed. Messages are exported as they are, so treat the folder like the messages themselves.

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

| Terminal, Dark, 1.2.0 | Terminal, Light, 1.2.0 |
| --- | --- |
| ![Terminal, Dark, 1.2.0](docs/screenshots/v120-terminal-dark.png) | ![Terminal, Light, 1.2.0](docs/screenshots/v120-terminal-light.png) |

| Sessions, Dark | Sessions, Light |
| --- | --- |
| ![Sessions with prompt signs and ligatures, Dark](docs/screenshots/v120-sessions-dark.png) | ![Sessions with prompt signs and ligatures, Light](docs/screenshots/v120-sessions-light.png) |

| Rename a session, Dark | Rename a session, Light |
| --- | --- |
| ![Rename a session, Dark](docs/screenshots/v120-sessions-rename-dark.png) | ![Rename a session, Light](docs/screenshots/v120-sessions-rename-light.png) |

| Terminal, Dark, 1.1.0 | Terminal, Light, 1.1.0 |
| --- | --- |
| ![Terminal, Dark, 1.1.0](docs/screenshots/v110-terminal-dark.png) | ![Terminal, Light, 1.1.0](docs/screenshots/v110-terminal-light.png) |

| Send to Terminal on a code card | A block staged from Messages |
| --- | --- |
| ![Send to Terminal on a code card, Dark](docs/screenshots/v110-messages-handoff-dark.png) | ![A block staged from Messages, Dark](docs/screenshots/v110-terminal-staged-dark.png) |

| A block staged from Messages, Light | Send to Terminal on a code card, Light |
| --- | --- |
| ![A block staged from Messages, Light](docs/screenshots/v110-terminal-staged-light.png) | ![Send to Terminal on a code card, Light](docs/screenshots/v110-messages-handoff-light.png) |

| Messages, Dark | Messages, Light |
| --- | --- |
| ![Messages, Dark](docs/screenshots/v100-conversation-dark.png) | ![Messages, Light](docs/screenshots/v100-conversation-light.png) |

| Export and library, Dark | Export and library, Light |
| --- | --- |
| ![Export and library, Dark](docs/screenshots/v100-export-dark.png) | ![Export and library, Light](docs/screenshots/v100-export-light.png) |

| Search filters | Decision receipts |
| --- | --- |
| ![Search filters, Dark](docs/screenshots/v100-search-filters-dark.png) | ![Decision receipts, Dark](docs/screenshots/v100-decision-receipts-dark.png) |

| Quick switcher | Offline queue |
| --- | --- |
| ![Quick switcher, Dark](docs/screenshots/v100-quickswitcher-dark.png) | ![Offline queue, Dark](docs/screenshots/v100-offline-queue-dark.png) |

| Pinned message, Light | Earlier Messages, Dark |
| --- | --- |
| ![Pinned message, Light](docs/screenshots/v100-pinned-jump-light.png) | ![Messages, Dark, 0.6.0](docs/screenshots/v060-messages-dark.png) |

| Planning, 0.6.0 | Roadmap, 0.6.0 |
| --- | --- |
| ![Planning, Dark](docs/screenshots/v060-planning-dark.png) | ![Roadmap, Light](docs/screenshots/v060-roadmap-light.png) |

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

1. Download `Hubvessa-1.2.0-public.dmg` and `SHA256SUMS.txt` from the [latest release](../../releases), and check them with `shasum -a 256 -c SHA256SUMS.txt`. Open the DMG and drag Hubvessa to Applications. The app is signed ad hoc and not notarized, so the first time, open it from System Settings, Privacy & Security.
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
~/Hubvessa/bin/hubvessactl search --type decisions --type questions   # or with words; also code, images, pinned
~/Hubvessa/bin/hubvessactl export --out ~/library --zip       # add --include messages,plans for less
~/Hubvessa/bin/hubvessactl export --verify ~/library          # fails and names every file that differs
~/Hubvessa/bin/hubvessactl help
```

Looking at the inbox does not mark anything as read. `mark-read strategist` marks everything waiting there, also what arrived after the inbox was read; give the id to mark only what was seen.

### The store's form

Version 0.7.0 adds two tables, `reactions` and `activity`, the first time its helper opens a store, and changes nothing that was there. `meta` then holds `schema` 2. Its `version` stays 1, the oldest form whose helpers can still use the store, so a 0.6.0 helper can read and write it if it has to be put back. Version 1.0.0 changes nothing in the store. With an older helper, the app narrows searches by itself and leaves `messages.sqlite` out of an export.

## Build and test

```sh
swift test -j 4
scripts/build_dmg.sh
```

Set `HUBVESSA_FONTS` to a folder with font files to test the terminal with them too; they are not installed. Set `HUBVESSA_RENDERS` to a folder to keep pictures of the window, drawn from made-up messages. Add `HUBVESSA_SCREEN=1` to take the standard-size pictures from the screen, with the real blur over a coloured test backdrop; that needs Screen Recording permission. Set `HUBVESSA_RETINA` to a folder to keep two-times pictures of the conversation, search, ⌘K, the queue, receipts and the export.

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
