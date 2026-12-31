# Changelog

## 2.2.3 — 2026-12-30 (Helper update)

- Builds 31 and 32: On the first connection, an older hub helper on the same protocol is updated with the helper this app carries, and the earlier helper is kept beside it. If that update fails, Settings shows the reason and an Update helper button. Connection errors name the account and host that were tried. scripts/preflight_desk_keys.zsh checks, read-only, that every desk public key listed in private config is authorized for the hub account, and names any missing key.
- Build 32: The image-cache test now uses a deterministic bounded cache and also checks that every picture is recovered from disk after the memory cache drops it.
- Build 32: The first start and Settings > Macs let people add their own Macs, with ordered addresses, an account for each hub, and a role: hub, build host, desk client or read-only monitor. A new public installation starts without any Macs. PublicAgnostic223Tests checks the public release for a preset fleet.

## 2.2.2 — 2026-12-30 (Fleet Fix)

- The edition profile now supplies the default hub connection and moves saved connections from an earlier hub once, keeping a backup of the old settings. Helper updates, moves, and terminal sessions use the SSH settings of the machine they reach.

- Build 30: Added ordered multi-address fallback per hub (LAN/.local and Tailscale) with clear all-failed diagnostics mentioning Tailscale and ProtonVPN LAN access. Added optional per-machine SSH identity file, HostKeyAlias, and account selection while respecting ~/.ssh/config by default. Made machine roles and primary/fallback builder targets configurable and independent of which Mac hosts the hub, and updated Telemetry to show all configured desks/machines. Deduplicated symlinked SSH keys in ThisMac.keys, preferring the current Mac's name. Maintained full backwards compatibility when decoding older profiles, preferences, sources and telemetry payloads.

## 2.2.1 — 2026-12-30 (Polish)

- Build 29: Roadmap flags fenced code blocks and front matter as not shown, the same way Today does.

- Build 28: Restored compatibility with older 2.x helpers when Stage.order or newer Records fields are absent, while keeping decoded stage ids unique. History flags escaping symlinks and invalid UTF-8 entries using the existing unreadable entry mechanism. Roadmap keeps direct bullets under ## Stages alongside ### subsections, plain prose inside stages, and bullet-only ## Projects sections. Today flags fenced code blocks and front matter, and avoids swallowing leading --- dividers that are not real front matter. Terminal glyph and session tests register host Nerd Fonts in-process with .process scope or skip explicitly when none is available.

- Build 27: Roadmap keeps every row of a Next Priorities table, even when rows share a label such as Next or Later, and each stage has its own id. Today lists (Decisions waiting, Waiting on, Log and Note), Plan subheadings, and Roadmap stages, stage points and notes keep lines in every bullet style, numbered lines and prose. Text under the title, a file that is not valid UTF-8, and a link that leads outside the hub are named as not shown instead of being passed over.

- Build 26: The long-thread outline check waits until the outline is on screen and the conversation has scrolled, before the outline fades. launch_check.sh finds the app by its executable name and confirms the full path, so a path with regex characters is matched literally. The 2.2.1 tests use a temporary fixture and neutral names.

- Build 25: Today, Roadmap and History keep every line. A line that cannot be parsed is shown, or named as unreadable, instead of being dropped. Plain, nested, unknown-checkbox, prose and table lines under a plan stay visible. Setext and level-5 headings are read. A Waiting on heading is read whichever name it uses. History accepts CRLF, a BOM, fractional seconds and a space-separated date, and shows a damaged line as unreadable.
- Reminders: a reminder whose time passed while it was open is marked Missed, including after wake and after the app was quit. Wake and time-zone changes schedule future reminders again. Notification times are stored as UTC instants, so a time-zone or DST change does not move them. Denied notification permission is shown on the Reminders panel.
- Scripts: build_dmg.sh quotes its build flags and reads library paths line by line.


## 2.2.0 — 2026-12-28 (Polish)

- Forgiving Markdown parser: Roadmap and Today accept alternate headings (Completed, In Progress, Active Workstreams, Done, Next) alongside the canonical headings without changing how existing files parse.
- Reminders: Create, toggle and remove reminders (title, time, optional script or link) stored in hub/reminders/reminders.json, scheduled as native macOS UserNotifications, shown in Plan → Today → Reminders using existing row components.
- Scripts: New Scripts section inside Knowledge listing .zsh and .sh files from hub/scripts/, with syntax-highlighted preview, Copy, and Send to Terminal into the Terminal Drawer (staged, never auto-run).
- Media previews: Records → Files previews images, animated GIFs, video, audio and PDF pages in the PREVIEW pane, with a thumbnail grid for image folders, SVG source text, size limits and a SHA-256-checked 1 GB cache.
- Deep links: hubvessa:// links open tabs, files, folders, skills, scripts and roadmap stages, are clickable in Markdown and messages, and can be copied with Copy Link.
- Build 24: Removed an unused preview-cache value so the release build has no Hubvessa warnings. The version stays 2.2.0.
- Hub problem routing: openFolder() and readTelemetry() no longer set or clear hubProblem; only the hub check sets or clears that banner.

## 2.1.1 — 2026-12-28 (File sync)

- Build 22: Automatic file sync no longer sets or clears the hub problem banner, so a successful file listing cannot hide a problem reported by the hub check.
- Records → Files and Fleet → 3D view and Graph re-read their folders on the existing hub check, so added, renamed and removed files and folders appear within a few seconds without Refresh.
- A file or folder that disappears is removed from the list, the tree and the selected preview.
- Top-level project folders inside the archive source are listed beside the named sources, without editing sources.json.

## 2.1.0 — 2026-12-28 (Interface Overhaul)

- **7-tab consolidation (14 → 7 top-level tabs, zero dropped features):**
  - `Messages` (with a compact collapsible Attachments strip under the composer freeing the right column)
  - `Plan` (segmented switcher: `Today | Roadmap | Planning`)
  - `Projects` (standalone)
  - `Records` (segmented switcher: `History | Files`)
  - `Fleet` (segmented switcher: `Telemetry | 3D view | Graph`)
  - `Knowledge` (segmented switcher: `Rules | Skills`, keeping `HARD RULE` on canvas)
  - `Settings` (standalone)
- **Bottom Terminal Drawer beneath all 7 tabs:** Header toggle (`Terminal Drawer` / `Hide Terminal`), `⌘J` toggle and `⌘2` open, draggable resize handle up to 55% window height (persisted across launches), live shells preserved across collapse and tab switches.
- **Messages `Send to Terminal`:** Stages cleaned paste blocks at the prompt without auto-running and opens the bottom Terminal Drawer right beneath Messages without leaving the thread.
- **Native macOS `ⓘ` info popovers:** Consistent trailing `ⓘ` button on every tab's action bar and in the Terminal Drawer header holding static reference/safety notes, with 0-byte diff to `Theme.swift` and all themes and blurred transparency unchanged.

## 2.0.0, your own hub

- First start: Hubvessa asks where your hub should be and builds it on this Mac or another one, with the helper, the folders, the rules and guides, and a check of everything.
- Settings, Hub & Bots: the hub and its health, the bots with their roles and one Coordinator, the ways in, and moving the hub.
- Ways in: the hub connector gives a bot 18 tools for hub work and no shell, with a key of its own, on this Mac and its Tailscale address only. The full shell is a separate switch, off on a new hub. An upgraded hub keeps the shell it had.
- Move hub: every file is compared by SHA-256 before the new Mac takes over, the old hub stays read-only for 14, 30 or 90 days, and a cut connection leaves exactly one hub in use.
- Messages: bots with role badges beside the conversations, question cards, `@` for bots and `/` for skills.
- Projects: a new tab with goals, checks and proof, corrections, the weekly review, and skills and scripts. Twelve habits can be turned on; all are off at first.
- Wake: a message that holds only files wakes the Coordinator too. A failed delivery is tried again under the same number.
- hubvessactl 2.0.0: setup, check, guard, bots, wake, connector, shell, ask, project, correction, routine, script, review, remove-retired and `--self-check`. A copy of the message store is kept before two tables are added.
- Roadmap and Today read Markdown that is written a little differently. The form in the guide still means exactly the same. In Today, long rows no longer overlap.
- Rules: soaks take 24 hours. On an upgraded hub, Hub & Bots offers to change a rule that says 72, and keeps the earlier file.
- Fourteen tabs fit a window of 1200 by 700, where the header now has the same margins as in a larger window.
- Themes, type and every other tab look as they did in 1.2.0.

## 1.2.0, signs, ligatures and sessions

- Terminal: the signs of prompts such as Powerlevel10k are drawn from the Nerd Fonts on this Mac instead of as empty boxes. An installed MesloLGS, JetBrainsMono, Hack or FiraCode Nerd Font also draws the text, with the others and Symbols Nerd Font behind it. Without one, separators and the usual signs are still drawn.
- Terminal: `->`, `=>`, `!==`, `>=` and others like them are shown as ligatures, with a font's own when it has them. Every character keeps its place, and copying gives what was typed.
- Terminal: + Local and + SSH add sessions, the pencil renames one, and the bin deletes one that was added. Deleting asks first when a command still runs, and ends the shell. Local zsh and HubMachine SSH can be renamed and never deleted. The list is kept when Hubvessa quits.
- Terminal: text on a coloured segment can be read in every theme.
- Fixed: another session is shown at once when it is chosen, not a few seconds later.
- Fixed: the mark behind a block that was sent to Terminal follows it when the screen is cleared right after other output.

## 1.1.0, Terminal

- Terminal: a new tab between Messages and Roadmap with a real terminal in the theme's colours. Local zsh is chosen at first; HubMachine SSH uses the address, account and key from Settings, Connection. Clear, Reset Shell and ⌃C are at the top.
- Messages: every code card has Send to Terminal beside Copy. It puts the block at the prompt as a marked paste without a return, so nothing runs until you press Return. Clear Prompt takes it away, and Back to message goes to where it came from.
- Keys: ⌘1 is Messages and ⌘2 is Terminal. ⌘K clears the terminal while it has the keyboard and opens the quick switcher everywhere else; ⇧⌘K opens the switcher from the terminal.
- No shell starts before the tab is opened, and none is left behind by Reset Shell, by changing the session or by quitting.
- The terminal is Hubvessa's own code on Apple's frameworks. There are still no third-party packages and no web view.

## 1.0.1, read when looked at

- Messages: opening a conversation, coming back to the Messages tab, or bringing Hubvessa to the front marks the open conversation read, and so does a reply that arrives while it is being looked at. The sidebar badge and the UNREAD count in the status bar clear at once, and HubMachine is told with the same mark-read request as before. Other conversations keep their unread badges, and nothing is marked while Hubvessa is behind another app, hidden, or showing another tab.
- Messages: the Mark read button in the upper right and ⇧⌘U still mark the open conversation read by hand.

## 1.0.0, own the library

- Export: Settings, Export & Library, ⇧⌘E or ⌘K copies messages, attachments, plans, roadmap, skills, rules and history to a folder that reads without the app or HubMachine, with an index, a page for each conversation, JSON and a SQLite copy. Each part can be left out, and a ZIP can be made too.
- Export: SHA256SUMS.txt lists every file. Each one is read back and compared before the export is put in place, and the number of files, their size and the result are shown. Verify existing export checks again later and names every changed, missing or added file.
- Messages: without a connection a message is queued on this Mac with its files, shown as Queued with Retry and Cancel, and sent in order when HubMachine is back. Each is stored once.
- Messages: search can be narrowed to Code, Images, Decisions, Questions and Pinned, with words or without.
- Messages: clicking a pinned message scrolls smoothly to it and outlines it for a moment; ⇧⌘P goes to the next.
- Messages: shell code shows the first characters of the SHA-256 of what Copy paste block copies, and the whole one when pointed at. Shell code without a language name gets the same button.
- Messages: decisions carry a receipt with status, time, author and the versions and commits named. The Decisions conversation lists them.
- ⌘K opens a quick switcher for tabs, conversations, pinned messages, settings and actions. ⌘F searches. ↑ in an empty composer replies to the newest message.
- Settings: Access says what the other tabs do now, and Privacy shows the version.
- hubvessactl: new command export, with --out, --include, --zip and --verify, and search --type. The store is not changed. The app works with an older helper, without the SQLite copy.

## 0.7.0, interact and status

- Messages: react to any message with 👍, 👎 or ❤️, from the bar that appears when you point at it or click the line under it, or from the right-click menu. Reactions are shown below the message with their number, and yours are outlined. Clicking one adds or takes back your own.
- Messages: Reply answers one message, also your own. A bar above the composer shows who and what is being answered; × or Esc takes it away, and it survives quitting. A reply carries the quoted line, and clicking that goes to the original and outlines it for a moment, loading older messages when needed.
- Messages: your messages show Sent, Read or Replied, with the time. Point at the line for every exact time.
- Messages: "Strategist is working…" is shown at the end of the conversation, with what it is doing, while Strategist says so. It ends with Strategist's next message there, after 10 minutes unless another time was given, and while HubMachine is not connected.
- Messages: the newest message stays in view when the reply bar, the activity line or a reaction takes some of the room.
- hubvessactl: new commands react, mark-read, activity set and activity clear, and send --reply-to. show also prints quoted lines and reactions, and status prints the store's schema and running activities. Something that is not an id no longer matches a message by the hexadecimal letters in it.
- Quoting your own message does not change any receipt. Answering the other side's still marks it read and replied.
- Store: schema 2 adds the tables reactions and activity, and changes nothing that was there. A 0.6.0 helper can still use the store, and either version of the app works with either version of the helper; the new parts need both at 0.7.0.

## 0.6.0, read and look

- Section titles on every tab no longer start with a blue square. Titles line up with what is in their panel. HUDdy and HUDdy Slate keep their corner marks.
- Messages: Markdown is drawn as native text in both bubbles and all four themes: headings, bold, italic, strikethrough, lists, task lists, code, tables, quotes, rules and links. Plain messages look as before, with their line breaks. Only web and mail links can be clicked.
- Messages: code has its own card with the language, Wrap or Scroll, and Copy, which copies exactly the code. For shell code the button reads Copy paste block. Zsh, Bash, Swift, JSON, Python, Markdown and diffs are coloured.
- Messages: pictures are shown below the text, three across, with +N for the rest. A click opens a viewer with zoom, arrows and Save, which checks the SHA-256 and asks before replacing a file. Other files keep their row and Download button, and the attachments list is unchanged.
- Messages: ⌘V attaches a copied picture or copied files. Attach from Clipboard in the Messages menu does the same.
- Messages: a long conversation draws only what is near the window, so it takes less memory. Pictures in memory are limited to 32 MB, and read text and colours to 8 MB.
- Messages: How a reply arrives now says whether live wake is on, as reported by HubMachine. It says so plainly when live wake is off, failing or not known.
- hubvessactl status has a wake line. Messages are stored as before: the store stays at version 1 and proposals at format 2. An older helper still works with this app, which then says the wake status is not known.
- The app and the DMG carry LICENSE, NOTICE and LICENSES.

## 0.5.7, stage 4 UI polish

- Planning: the proposals table gives the File column more room again, so a long name such as Garden-Roadmap-2.1.0.md is shown in full at the smallest window, as it nearly was in 0.5.5. The Change and From columns keep only the room their words need, and the columns sit a little closer together. "rejected, nothing written", "file changed", "waiting for you", "Add a line", "Change a line" and "Strategist" are still shown in full in Light, Dark, HUDdy and HUDdy Slate.
- The wrapped error banner and outcome line, and the Dismiss button on the compose panel, stay as they were in 0.5.6.

## 0.5.6, stage 4 UI fixes

- Planning: a failed approval, rejection or proposal shows its whole reason. The error banner and the outcome line above it wrap onto more lines, in the proposal panel and in the compose panel, so nothing ends in an ellipsis at the smallest window in any theme.
- Planning: the State column of the proposals table is wider, so "rejected, nothing written" is shown in full in HUDdy and HUDdy Slate as well as in Light and Dark. The other columns stay readable.
- Planning: the compose panel's error banner has a Dismiss button, like the proposal panel's.

## 0.5.5, stage 4 UI polish

- Planning: when an approval or a rejection fails, the reason stays on screen after the proposals are read again, and through the regular refresh. It goes away when you start another approval or rejection, send a proposal, press Dismiss, or a decision succeeds.
- Planning: a proposal that was closed because the file was edited by something else is labelled "file changed", which matches its outcome "Not approved cleanly", instead of "rejected, nothing written". A proposal you rejected yourself is still labelled "rejected, nothing written".

## 0.5.4, stage 4 caveat fixes

- Planning: the clean-up after a stopped helper removes only files that helper made. Each temporary file is tagged with its own name and file number, and the approval note says which two files are changing places. If another file was put there in the last instant and the helper was stopped before it could undo that, the next run puts the other file back in its place.
- Planning: if something else edits the file while an approval's state cannot be saved, that edit is kept and the proposal is closed as "Not approved cleanly", at once or as soon as the proposals can be saved. It no longer stays waiting, and it cannot be approved again.
- Planning: on a disk that cannot exchange two files in one step (anything but APFS), an approval is refused with the reason and nothing changes. A plain rename could lose an edit saved at the same moment.
- Planning: `proposals/.format-version` says which form the proposals have and what this helper last saved. Proposals from a newer helper are not changed. A change by an older helper is reported before the next change goes ahead, and one made during an approval is not written over. A proposals file that cannot be read is not written over either.
- hubvessactl: `status` also shows the helper's version and anything that needs a look.

## 0.5.3, stage 4 caveat fixes

- Planning: a helper that is stopped part way through a write no longer leaves a hidden temporary file behind for good. The next time any helper runs, it removes them from roadmap/, plans/daily/ and proposals/. A link, or a file still being written, is left alone.
- Planning: an approval exchanges the new file with the old one in one step and then checks that the file that came out is the one that was checked. If a link or another file was put there in the last instant, it is put back and the approval is refused. Folders on the way are opened one at a time, and none may be a link.
- Planning: the file and the proposal's state change together. The state is written out before the file is touched; if it still cannot be saved, the old file itself is put back and the proposal stays waiting. If the helper is stopped between the two, the next run finishes the record.
- Planning: only one helper changes the proposals at a time.

## 0.5.2, stage 4 fixes

- Planning: an approval writes the new text to a new file in the same folder and swaps it in only when it is complete, as 0.5.0 did. A write that fails leaves the roadmap or plan exactly as it was.
- Planning: a hard link, a file that also has another name, is refused as a proposal target, when the proposal is made and again when it is approved. The file that is replaced must be the same one that was checked.

## 0.5.1, stage 4 fixes

- Planning: a proposal target is checked after every symlink is resolved, when the proposal is made and again when it is approved. A link that leads outside the roadmap and the daily plans is refused, and approving never replaces a link or writes through one.
- Planning: the sidebar shows PROPOSALS above FILES, so the proposals list is fully in view at the smallest window size.

## 0.4.1, Graph fix

- Graph: the SELECTED pill moved from the top right of the graph into the strip, so it no longer covers the "Search the seed list" label. A test reads the drawn window and checks that both are readable and do not overlap, in every theme and at every size.

## 0.5.0, stage 4: Planning, roles, MCP connections and guardrails

- Planning works. Propose an edit to a roadmap or a daily plan: change, add or remove one line. A proposal is kept in proposals/ beside the hub and changes nothing.
- A proposal shows the file, the change and the lines it would change, with Approve and Reject. Both ask first.
- Only Approve writes, and only to that roadmap or plan, and only if the file has not changed since the proposal was made. Rejecting or leaving a proposal leaves the stored roadmap and plans as they were.
- Only roadmap files and daily plans can be proposed for. Rules, skills and history stay read-only.
- Roles: CHIEF, OPS, CHECKER, SPECIALIST and MISC, with how a request moves through them. They describe work that already happens; they are not new bots.
- MCP connections: the app's link to HubMachine, the read-only hub files, and Planning proposals. Outside MCP services and the desk Macs are shown as not connected.
- Guardrails: what waits for approval and what stays read-only.
- HubMachine's helper hubvessactl needs this version for Planning. With an older helper, Planning says so and nothing can be written.

## 0.4.0, stage 3: 3D Metal view and Graph

- 3D view drawn with Metal: fleet Macs, projects, processes and message flow, with layer switches, filters, Spin, Reset camera and a Test list
- Drag to rotate, option-drag to pan, scroll to zoom, click a node for its details, its process and links to Roadmap, History, Files, Telemetry and Messages
- A list instead of the 3D view when Metal is not available
- Graph of machines, projects, bots, roadmap items, rules and skills, with Find a node, Fit and Reset, and the links, messages, files and history of the chosen node
- Both views are read-only and use only what the other tabs already read from HubMachine
- Planning still says that it comes later


## 0.3.0, stage 2: read-only hub

- Roadmap, Today, History, Files, Telemetry, Rules and Skills, all read-only
- Downloads from HubMachine are kept only when their SHA-256 matches
- Plain full-text search over files, history, rules and skills
- HubMachine's processor, memory and swap, with its build and soak records
- Ask about this prepares a message to Strategist and sends nothing by itself
- Planning, 3D view and Graph still say that they come later
- Update `hubvessactl` on HubMachine for the new tabs. Messages keeps working between 0.2.0 and 0.3.0 either way

## 0.2.0, themes

- System is the default theme and follows macOS: the new Dark or the new Light
- Dark and Light use the system typeface and macOS's own blurred materials
- HUDdy and HUDdy Slate stay available
- The theme is chosen only in Settings, Appearance; the title-bar switch is gone

## 0.1.0, stage 1: messaging

- Messages tab: conversations, thread, composer, attachments, downloads, pins, decisions and full-text search
- Delivery states: sent, stored, read, replied
- `hubvessactl`, the small message store helper for HubMachine
- Settings for theme, connection, messages and downloads
- HUDdy and HUDdy Slate
