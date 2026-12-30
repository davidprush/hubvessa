// The Messages tab: side list, strip, conversation, composer and details.
import SwiftUI
import AppKit
import HubvessaCore

enum When {
    static func time(_ t: Double) -> String { Date(timeIntervalSince1970: t).formatted(Date.FormatStyle(locale: Locale(identifier: "en_US")).hour().minute()) .replacingOccurrences(of: "\u{202F}", with: " ") }
    static func day(_ t: Double) -> String { let d = Date(timeIntervalSince1970: t), s = Date.FormatStyle(locale: Locale(identifier: "en_US")); return (d.formatted(s.weekday(.wide)) + " · " + d.formatted(s.month(.abbreviated).day())).uppercased() }
    static func size(_ n: Int) -> String { n < 1024 ? "\(n) B" : n < 1 << 20 ? "\(Int((Double(n) / 1024).rounded())) KB" : String(format: "%.1f MB", Double(n) / 1_048_576) }
}
struct MessagesSide: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let list = m.snap.threads.isEmpty ? [Conversation(id: HubNames.key, title: HubNames.bot)] : m.snap.threads
        VStack(alignment: .leading, spacing: 6) {
            Head("CONVERSATIONS · \(list.count)")
            ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                SideRow(lit: c.id == m.thread) { m.open(c.id) } _: {
                    Dot([Tone.accent, .cyan, .plum][i % 3]); Name(c.title); Spacer(minLength: 4); Note(c.unread > 0 ? "\(c.unread) new" : "thread")
                }
            }
            if let r = m.roster { BotRows(m: m, roster: r) }
            Head("PINNED")
            if m.snap.pinned.isEmpty { Note("Right-click a message to pin it", .muted, size: 11).padding(.horizontal, 1) }
            ForEach(m.snap.pinned.prefix(5)) { x in SideRow(lit: false) { m.reveal(x) } _: { Note(x.preview) }.help(x.body) }
            Head("SEARCH · FULL-TEXT")
            SearchBox(m: m)
            Spacer(minLength: 0)
        }
    }
}
struct MessagesStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(.accent, "THREAD · \(m.title.uppercased())"); Pill(.good, "NO BROWSER NEEDED"); Pill(.plain, "STORED ON \(HubNames.machine.uppercased())")
        Spacer()
        Segments(["All", "Files", "Decisions"], m.showing.rawValue) { m.showing = Showing(rawValue: $0)! }
        Btn("Mark read") { m.markRead() }.disabled((m.current?.unread ?? 0) == 0 || !m.online)
        InfoButton("messages", label: "Messages", m: m) {
            InfoSection("THREAD DETAILS") {
                VStack(spacing: 0) {
                    Pair("With", HubNames.bot)
                    Pair("Messages today", "\(m.today)")
                    Pair("Attachments", "\(m.threadFiles.count)")
                    Pair("Stored on", HubNames.machine)
                    Pair("Search", "full-text")
                }
            }
            Divider()
            InfoSection("HOW A REPLY ARRIVES") {
                Para("1. You send from any desk Mac.\n2. \(HubNames.machine) stores the message.\n\(m.wakeStep)\n4. \(HubNames.bot) reads it and writes a reply.\n5. The reply appears in this thread.")
                let w = m.wakeNote
                HStack(alignment: .firstTextBaseline, spacing: 6) { Dot(w.tone); Para(w.text, w.tone) }.padding(.top, 2)
            }
            Divider()
            InfoSection("DELIVERY") {
                Para("Sent → stored on \(HubNames.machine) → read by \(HubNames.bot) → reply stored → shown here.")
                Wrap { Pill(.good, "sent"); Pill(.good, "stored"); Pill(.accent, "read"); Pill(.cyan, "replied") }
            }
        }
    }
}
struct MessagesTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        GeometryReader { g in
            let side: CGFloat = m.showsReceipts ? max(280, (g.size.width - 12) * 0.32) : 0
            HStack(spacing: m.showsReceipts ? 12 : 0) {
                Panel(m.found == nil ? m.title.uppercased() : "SEARCH", m.found.map { "\($0.count) found" } ?? "conversation", fill: true) {
                    if let f = m.found {
                        if let t = m.searchNote { Note(t, .warn, size: 11.5, wraps: true) }
                        Found(m: m, found: f)
                    } else {
                        Timeline(m: m, width: max(320, g.size.width - side - (m.showsReceipts ? 34 : 22)))
                        if let a = m.working { ActivityRow(activity: a) }
                        Composer(m: m)
                        AttachmentsStrip(m: m)
                    }
                }
                if m.showsReceipts {
                    Fits("decision receipts") { ReceiptList(m: m) }.frame(width: side)
                }
            }
        }
    }
}
private struct Extent: Equatable { let room, whole: CGFloat, end: Bool }
struct Timeline: View {
    @Environment(\.pal) private var p
    @Environment(\.accessibilityReduceMotion) private var calm
    @ObservedObject var m: AppModel
    let width: CGFloat
    var body: some View {
        let list = m.shown
        if list.isEmpty {
            switch m.link {
            case .looking: Vacant("Connecting to \(HubNames.machine)", "Messages appear here in a moment.")
            case .offline(let t): Vacant("\(HubNames.machine) is not connected", t)
            case .online: Vacant(m.showing == .all ? "No messages yet" : m.showing == .files ? "No attachments here" : "No decisions here", m.showing == .all ? "Write the first one below. It is stored on \(HubNames.machine) for \(HubNames.bot) to read." : m.showing == .files ? "Messages with attachments are listed here." : "Right-click a message to mark it as a decision.")
            }
        } else {
            ScrollViewReader { r in
                ScrollView {
                    LazyVStack(spacing: 7) { // only what is near the window is built
                        if m.hasEarlier { Btn("Show earlier messages") { m.showEarlier() } }
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, x in
                            VStack(spacing: 7) {
                                if i == 0 || When.day(list[i - 1].sent) != When.day(x.sent) { Text(When.day(x.sent)).font(p.label(10.5, .semibold)).kerning(p.kern(0.4)).foregroundStyle(p.mu).padding(.vertical, 1) }
                                Bubble(m: m, x: x, width: width)
                            }.id(x.id)
                        }
                    }.frame(maxWidth: .infinity).padding(.bottom, 2)
                }
                .defaultScrollAnchor(.bottom)
                // At the end stays at the end when the reply bar, the activity line or a reaction takes some of the room.
                .onScrollGeometryChange(for: Extent.self) { Extent(room: $0.containerSize.height, whole: $0.contentSize.height, end: $0.visibleRect.maxY >= $0.contentSize.height - 4) } action: { a, b in
                    if a.end, a.room != b.room || m.focus == nil && a.whole != b.whole, let id = m.shown.last?.id { Task { r.scrollTo(id, anchor: .bottom) } } // once this layout is done
                }
                .onChange(of: list.last?.id) { _, new in if let new { let f = m.focus; go(r, new, .bottom) { m.shown.last?.id == new && m.focus == f } } }
                .onChange(of: m.focus) { _, id in if let id { go(r, id, .center, smooth: true) { m.focus == id } } }
            }.frame(maxHeight: .infinity)
        }
    }
    /// Rows that were never drawn have a guessed height, so the place is corrected once they are.
    private func go(_ r: ScrollViewProxy, _ id: String, _ a: UnitPoint, smooth: Bool = false, still: @escaping @MainActor () -> Bool) {
        if smooth, !calm { withAnimation(.easeInOut(duration: 0.32)) { r.scrollTo(id, anchor: a) } } else { r.scrollTo(id, anchor: a) }
        Task { for _ in 0..<2 { try? await Task.sleep(for: .milliseconds(380)); if still() { r.scrollTo(id, anchor: a) } } }
    }
}
struct Bubble: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    @State private var over = false
    let x: Message, width: CGFloat
    var body: some View {
        let mine = x.from == .owner, waits = m.outbox[x.id], away = x.id == m.sending?.id || waits != nil, acts = (over || m.acting == x.id) && !away, counts = ReactionCount.of(x), blue = mine && p.native, ink = blue ? Color.white : p.tx, tag = blue ? Color.white : p.cy
        let pictures = waits == nil ? x.files.filter(\.isPicture) : [], others = x.files.filter { waits != nil || !$0.isPicture }, gap = width * (!pictures.isEmpty || MarkdownCache.document(id: x.id, body: x.body).wide ? 0.12 : 0.22)
        HStack(spacing: 0) {
            if mine { Spacer(minLength: gap) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 2) {
                VStack(alignment: .leading, spacing: 5) {
                    if let q = m.quote(of: x) { QuoteHeader(quote: q, ink: BubbleInk(p, mine: mine)) { m.jump(to: q.id) } }
                    if !x.body.isEmpty { MessageBody(id: x.id, text: x.body, mine: mine).equatable().environment(\.handoff, Handoff(model: m, message: x)) }
                    if x.questions != nil { QuestionCard(m: m, x: x, width: width - gap - 22) }
                    if !pictures.isEmpty { GalleryStrip(m: m, files: pictures, width: width - gap - 22) }
                    if !x.cites.isEmpty { Wrap(gap: 3) { ForEach(Array(x.cites.enumerated()), id: \.offset) { _, c in Text(c).font(p.label(10.5, .semibold)).foregroundStyle(tag).padding(.horizontal, 5).padding(.vertical, 1).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(tag.opacity(0.55), lineWidth: p.native ? 0.75 : 1)) } } }
                    ForEach(others) { f in
                        HStack(spacing: 8) {
                            Text(f.kind).font(p.label(12.5)).foregroundStyle(tag); Text("\(f.name) · \(When.size(f.size))").font(.ui(13)).foregroundStyle(ink).lineLimit(1).truncationMode(.middle)
                            if waits == nil { Btn(m.fetching.contains(f.id) ? "Saving…" : "Download") { m.download(f) }.disabled(m.fetching.contains(f.id) || away) }
                        }.padding(.leading, 8).padding(.trailing, 5).padding(.vertical, 5).background(RoundedRectangle(cornerRadius: p.native ? 8 : 6).fill(blue ? .white.opacity(0.18) : p.native ? p.knob : p.card)).overlay(RoundedRectangle(cornerRadius: p.native ? 8 : 6).strokeBorder(blue ? .white.opacity(0.25) : p.bd, lineWidth: p.hair))
                    }
                }
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(shape(mine).fill(mine ? p.sel : p.theirs)).overlay(shape(mine).strokeBorder(m.focus == x.id ? (p.native ? p.tx : p.ac) : p.native ? .clear : mine ? p.bs : p.bd, lineWidth: m.focus == x.id ? 2 : 1).animation(.easeOut(duration: 0.3), value: m.focus))
                if !counts.isEmpty { ReactionPills(counts: counts) { m.react(x, $0) }.disabled(away).padding(.top, 2) }
                if x.decision, waits == nil { DecisionCard(receipt: DecisionReceipt(x)).padding(.top, 2) }
                if let waits { QueueLine(m: m, q: waits) } else {
                // This line always has the bar's height, so nothing moves when the pointer comes or goes.
                HStack(spacing: 8) {
                    if mine, acts { bar }
                    MetaLine(x: x, away: away).onTapGesture { m.acting = m.acting == x.id ? nil : x.id }
                    if !mine, acts { bar }
                }.frame(height: 20)
                }
            }
            if !mine { Spacer(minLength: gap) }
        }
        .contentShape(Rectangle()).onHover { over = $0 }
        .contextMenu {
            Button("Reply") { m.reply(to: x) }.disabled(away || m.sending != nil)
            ForEach(Reaction.all, id: \.self) { e in Button(x.reacted(.owner, e) ? "Take back \(e)" : "React with \(e)") { m.react(x, e) }.disabled(away) }
            Divider()
            Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(x.body, forType: .string) }
            Button(x.pinned ? "Unpin" : "Pin") { m.pin(x) }.disabled(away)
            Button(x.decision ? "Not a decision" : "Mark as decision") { m.decide(x) }.disabled(away)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Reply") { m.reply(to: x) }
    }
    private var bar: some View { ActionBar(x: x, react: { m.react(x, $0) }, reply: { m.reply(to: x) }) }
    func shape(_ mine: Bool) -> UnevenRoundedRectangle { { let r: CGFloat = p.native ? 15 : 12, s: CGFloat = p.native ? 5 : 4; return UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: mine ? r : s, bottomTrailingRadius: mine ? s : r, topTrailingRadius: r, style: .continuous) }() }
}
struct Composer: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    @FocusState private var typing: Bool
    var body: some View {
        let writing = typing
        VStack(alignment: .leading, spacing: 8) {
            p.bd.frame(height: p.hair)
            OutboxBar(m: m)
            if let t = m.problem {
                HStack(alignment: .top, spacing: 8) {
                    Dot(.bad).padding(.top, 4); Text(t).font(.ui(12.5)).foregroundStyle(p.rd).fixedSize(horizontal: false, vertical: true).textSelection(.enabled); Spacer(minLength: 0)
                    if !m.online { Btn("Connection") { m.tab = .settings; m.section = "Connection" } }
                    Btn("Dismiss") { m.problem = nil }
                }
            }
            if !m.draft.files.isEmpty || m.draft.decision {
                Wrap {
                    if m.draft.decision { chip("decision") { m.draft.decision = false } }
                    ForEach(m.draft.files) { f in chip(f.name) { m.draft.files.removeAll { $0.id == f.id }; m.clearPasted() } }
                }
            }
            ReplyBar(m: m)
            HintList(m: m)
            HStack(spacing: 8) {
                Pick("＋", label: "More") { Button("Attach files…") { m.chooseFiles() }; Button(m.draft.decision ? "Send as a normal message" : "Send as a decision") { m.draft.decision.toggle() } }.disabled(m.sending != nil)
                TextField("", text: Binding(get: { m.typed }, set: { m.typed = $0 }), prompt: Text("Message \(m.title)…").foregroundStyle(p.mu), axis: .vertical).lineLimit(1...5)
                    .textFieldStyle(.plain).font(.ui(12.5)).foregroundStyle(p.tx).focused($typing).onSubmit { if !m.takeHint() { m.send() }; typing = true }
                    .onKeyPress(.tab) { m.takeHint() ? .handled : .ignored }.onKeyPress(.upArrow) { m.moveHint(-1) ? .handled : .ignored }.onKeyPress(.downArrow) { m.moveHint(1) ? .handled : .ignored }.onChange(of: m.typed) { m.readyHints() }
                    .onKeyPress(.escape) { if m.closeHints() { return .handled }; guard m.draft.replyTo != nil, m.sending == nil else { return .ignored }; m.cancelReply(); return .handled }
                    .onChange(of: m.replyAsked) { typing = true }.disabled(m.sending != nil).accessibilityLabel("Message")
                    .padding(.horizontal, 10).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: p.native ? 7 : 5).fill(p.field)).overlay(RoundedRectangle(cornerRadius: p.native ? 7 : 5).strokeBorder(p.native ? p.bd : p.bs, lineWidth: p.hair))
                Btn("Attach") { m.chooseFiles() }.disabled(m.sending != nil)
                Btn(m.sending == nil ? "Send" : "Sending…", .primary) { m.send() }.disabled(!m.canSend)
            }
        }
        .background(PasteCatcher { m.dialog == nil && m.lightbox == nil && m.switcher == nil && m.paste() })
        .background(KeyWatch { e, w in !m.desk.focused && !(w.firstResponder is TerminalView) && e.keyCode == 126 && e.isBare && !w.isComposingText && m.hints.isEmpty && m.composeUp(typing: writing, inText: w.isEditingText) })
        .dropDestination(for: URL.self) { u, _ in m.attach(u); return true }
    }
    func chip(_ t: String, _ remove: @escaping () -> Void) -> some View {
        HStack(spacing: 6) { Note(t, .cyan, size: 11).frame(maxWidth: 260); Button(action: remove) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(p.t2) }.buttonStyle(.plain).disabled(m.sending != nil).accessibilityLabel("Remove \(t)") }
            .fixedSize().padding(.horizontal, 8).padding(.vertical, 3).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(p.bd, lineWidth: 1))
    }
}
struct Found: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let found: [Message]
    var body: some View {
        if found.isEmpty { Vacant("No matches", m.kinds.isEmpty ? "Search looks for every word, in messages and attachment names." : "No message has " + (m.query.isEmpty ? "" : "every word and ") + "all of: \(SearchKind.allCases.filter(m.kinds.contains).map { $0.title.lowercased() }.joined(separator: ", ")).") }
        else {
            ScrollView { LazyVStack(spacing: 0) { ForEach(found) { x in
                Button { m.reveal(x) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(x.body.isEmpty ? x.preview : x.body).font(.ui(13)).foregroundStyle(p.tx).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        Note("\(m.snap.threads.first { $0.id == x.thread }?.title ?? x.thread) · \(x.name) · \(When.day(x.sent).capitalized), \(When.time(x.sent))", .muted, size: 10.5)
                    }.padding(.vertical, 7).overlay(alignment: .bottom) { p.faint.frame(height: p.hair) }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            } } }.frame(maxHeight: .infinity)
        }
    }
}
/// Compact collapsible Attachments strip under the composer so downloads stay one click away while freeing the right column.
struct AttachmentsStrip: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let files = m.threadFiles
        VStack(alignment: .leading, spacing: 5) {
            p.bd.frame(height: p.hair)
            HStack(spacing: 6) {
                Button { m.attachmentsOpen.toggle() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: m.attachmentsOpen ? "chevron.down" : "chevron.right").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(p.t2)
                        Image(systemName: "paperclip").font(.system(size: 10.5, weight: .medium)).foregroundStyle(p.cy)
                        Text("ATTACHMENTS · \(files.count)").font(p.label(10.5, .semibold)).kerning(p.kern(0.4)).foregroundStyle(p.t2)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(m.attachmentsOpen ? "Collapse attachments" : "Expand attachments")
                if !m.attachmentsOpen && !files.isEmpty {
                    Note("click to show \(files.count) \(files.count == 1 ? "file" : "files")", .muted, size: 10.5)
                }
                Spacer(minLength: 0)
            }
            if m.attachmentsOpen {
                if files.isEmpty {
                    Note("Files sent in this conversation appear here for one-click download.", .muted, size: 11)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(files) { f in
                                Button { m.download(f) } label: {
                                    HStack(spacing: 6) {
                                        Text(f.kind).font(p.label(10.5, .semibold)).foregroundStyle(p.cy)
                                        Text(f.name).font(.ui(12)).foregroundStyle(p.tx).lineLimit(1).truncationMode(.middle).frame(maxWidth: 190)
                                        Note(When.size(f.size), .muted, size: 10.5)
                                    }
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background(RoundedRectangle(cornerRadius: p.native ? 6 : 3).fill(p.tx.opacity(p.dark ? 0.05 : 0.035)))
                                    .overlay(RoundedRectangle(cornerRadius: p.native ? 6 : 3).strokeBorder(p.bd, lineWidth: p.hair))
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain).help("Download \(f.name)").accessibilityLabel("Download \(f.name)")
                            }
                        }
                    }.frame(height: 28)
                }
            }
        }
        .padding(.top, 2)
    }
}
