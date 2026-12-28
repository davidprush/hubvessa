// The bots beside the conversations, the question cards, and what appears while @ or / is typed.
import SwiftUI
import HubvessaCore

struct BotRows: View {
    @ObservedObject var m: AppModel
    let roster: Roster
    var body: some View {
        let all = (roster.coordinator.map { [$0] } ?? []) + roster.others.sorted { a, b in let t = now; return (a.isWorking(at: t) ? 0 : 1, a.name) < (b.isWorking(at: t) ? 0 : 1, b.name) }
        VStack(alignment: .leading, spacing: 6) {
            Head("BOTS · \(all.count)")
            ViewThatFits(in: .vertical) { ForEach([12, 8, 6, 4, 3, 2], id: \.self) { n in list(all, n) } }
        }
    }
    var now: Double { m.clock().timeIntervalSince1970 }
    func list(_ all: [Bot], _ n: Int) -> some View {
        let few = all.count > n
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(few ? Array(all.prefix(n - 1)) : all) { b in
                SideRow(lit: false) { m.talk(to: b) } _: { Dot(b.isWorking(at: now) ? .good : b.role == .coordinator ? .accent : .plain); Name(b.name); Spacer(minLength: 4); RoleBadge(bot: b) }.help([b.about, b.doing.flatMap { b.isWorking(at: now) ? "working: \($0)" : nil } ?? b.presence(at: now)].filter { !$0.isEmpty }.joined(separator: "\n"))
            }
            if few { SideRow(lit: false) { m.tab = .settings; m.section = AppModel.hubSection; m.hubPart = .bots } _: { Note("\(all.count - n + 1) more…", .muted) } }
        }
    }
}
struct RoleBadge: View {
    @Environment(\.pal) private var p
    let bot: Bot
    var body: some View { let c = p.tone(bot.role == nil ? .warn : bot.role == .coordinator ? .accent : .plain); Text((bot.role?.title ?? "confirm").lowercased()).font(p.label(10, .semibold)).foregroundStyle(c).lineLimit(1).fixedSize().padding(.horizontal, 6).padding(.vertical, 1.5).overlay(Capsule().strokeBorder(c.opacity(0.5), lineWidth: p.native ? 0.75 : 1)) }
}
extension AppModel {
    /// The Coordinator is written to directly; another bot is named with @, and the Coordinator passes it on.
    func talk(to b: Bot) { open(roster?.coordinator == nil ? thread : HubNames.key); tab = .messages; if b.role != .coordinator, !typed.contains("@\(b.name)") { typed = typed.isEmpty ? "@\(b.name) " : typed + (typed.hasSuffix(" ") ? "" : " ") + "@\(b.name) " }; replyAsked += 1 }

    // MARK: Questions

    /// The owner's reply to a question. Whichever way it was given, the card then shows it.
    func answer(to x: Message) -> Message? { snap.messages.last { $0.from == .owner && $0.replyTo == x.id } }
    func pickList(_ x: Message) -> [Picked] { picks[x.id] ?? (x.questions ?? []).map { _ in Picked() } }
    func pick(_ x: Message, _ i: Int, _ label: String) {
        guard let q = x.questions?[i] else { return }; var l = pickList(x)
        if q.many { if let k = l[i].labels.firstIndex(of: label) { l[i].labels.remove(at: k) } else { l[i].labels.append(label) } } else { l[i].labels = l[i].labels == [label] ? [] : [label]; l[i].other = "" }; picks[x.id] = l
    }
    func write(_ x: Message, _ i: Int, _ t: String) { var l = pickList(x); l[i].other = t; if x.questions?[i].many == false, !t.isEmpty { l[i].labels = [] }; picks[x.id] = l }
    func isAnswered(_ x: Message) -> Bool { guard let q = x.questions else { return false }; return zip(q, pickList(x)).allSatisfy { !$1.all(in: $0).isEmpty } }
    func sendAnswer(_ x: Message) {
        guard let q = x.questions, isAnswered(x), online, !answering.contains(x.id) else { return }; var l = pickList(x); let id = l[0].id; l[0].id = id; picks[x.id] = l; answering.insert(x.id); problem = nil
        // The same id is used when it is sent again, so an answer is never stored twice.
        var r = Request(.send); r.message = Message(id: id, thread: x.thread, from: .owner, name: me, body: Question.answer(q, zip(q, l).map { $1.all(in: $0) }), replyTo: x.id)
        Task { do { _ = try await hub.call(r); picks[x.id] = nil } catch { problem = "\(error.localizedDescription) Your answer is kept on the card." }; answering.remove(x.id); await refresh() }
    }

    // MARK: @ and /

    struct Hint: Identifiable, Equatable { var id: String, name: String, about: String, insert: String }
    /// What fits the word that is being typed: bots after @, and skills after a / at the start.
    var hints: [Hint] {
        let t = typed; guard sending == nil, t != hintsClosed else { return [] }
        if t.hasPrefix("/"), !t.contains(where: \.isWhitespace) {
            let k = t.dropFirst().lowercased(); return (records?.skills ?? []).map { s in let n = s.path.split(separator: "/").dropLast().last.map(String.init) ?? s.name; return Hint(id: s.path, name: n, about: s.about, insert: "/\(n) ") }.filter { k.isEmpty || $0.name.lowercased().contains(k) }.sorted { ($0.name.lowercased().hasPrefix(k) ? 0 : 1, $0.name) < ($1.name.lowercased().hasPrefix(k) ? 0 : 1, $1.name) }
        }
        guard let r = roster, let at = t.lastIndex(of: "@"), at == t.startIndex || !(t[t.index(before: at)].isLetter || t[t.index(before: at)].isNumber) else { return [] }
        let k = t[t.index(after: at)...].lowercased(); guard k.count <= 40, !k.contains("\n"), !r.bots.contains(where: { k == $0.name.lowercased() || k.hasPrefix($0.name.lowercased() + " ") }) else { return [] }
        return r.bots.filter { $0.missing != true && (k.isEmpty || $0.name.lowercased().hasPrefix(k) || $0.name.lowercased().split(separator: " ").contains { $0.hasPrefix(k) }) }.map { Hint(id: $0.id, name: $0.name, about: $0.about.or($0.role?.title ?? ""), insert: String(t[..<at]) + "@\($0.name) ") }
    }
    func take(_ h: Hint) { typed = h.insert; hintAt = 0; hintsClosed = nil }
    /// True when a key was used for the list.
    func moveHint(_ d: Int) -> Bool { let n = min(hints.count, 6); guard n > 0 else { return false }; hintAt = (min(hintAt, n - 1) + d + n) % n; return true }
    func takeHint() -> Bool { let h = hints.prefix(6); guard !h.isEmpty else { return false }; take(h[min(hintAt, h.count - 1)]); return true }
    func closeHints() -> Bool { guard !hints.isEmpty else { return false }; hintsClosed = typed; return true }
    /// Skills are read once a / is typed, so nothing more is asked for in Messages than is needed.
    func readyHints() { hintAt = 0; if let c = hintsClosed, c != typed { hintsClosed = nil }; guard typed.hasPrefix("/"), records == nil, online, !reading else { return }; reading = true; Task { defer { reading = false }; if let a = await ask(Request(.records)), let r = a.records { records = r; mark = a.mark } } }
}
/// What was picked for one question.
struct Picked: Equatable { var id = UUID().uuidString, labels: [String] = [], other = ""
    func all(in q: Question) -> [String] { let o = other.trimmingCharacters(in: .whitespacesAndNewlines); return q.options.map(\.label).filter(labels.contains) + (o.isEmpty ? [] : [o]) }
}
struct HintList: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        let h = Array(m.hints.prefix(6)), at = min(m.hintAt, h.count - 1)
        if !h.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(h.enumerated()), id: \.element.id) { i, x in
                    Button { m.take(x) } label: { HStack(spacing: 9) { Text(x.insert.hasPrefix("/") ? "/\(x.name)" : "@\(x.name)").font(.ui(12.5, .semibold)).foregroundStyle(i == at ? p.ac : p.tx).lineLimit(1).fixedSize(); Note(x.about, .muted, size: 11); Spacer(minLength: 0) }.padding(.horizontal, 10).padding(.vertical, 5).background(i == at ? p.sel.opacity(p.native ? 0.18 : 1) : .clear).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(x.name).accessibilityHint(x.about)
                }
                HStack { Note("↑ ↓ choose · Return or Tab takes it · Esc closes", .muted, size: 10.5); Spacer() }.padding(.horizontal, 10).padding(.vertical, 4)
            }.background(RoundedRectangle(cornerRadius: p.control).fill(p.card)).overlay(RoundedRectangle(cornerRadius: p.control).strokeBorder(p.bs, lineWidth: p.hair)).clipShape(RoundedRectangle(cornerRadius: p.control))
        }
    }
}
struct QuestionCard: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let x: Message, width: CGFloat
    var body: some View {
        let q = x.questions ?? [], done = m.answer(to: x), l = m.pickList(x)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(q.enumerated()), id: \.offset) { i, q in
                VStack(alignment: .leading, spacing: 5) {
                    if q.text != x.body { Text(q.text).font(.ui(13.5, .semibold)).foregroundStyle(p.tx).fixedSize(horizontal: false, vertical: true) }
                    if done == nil {
                        ForEach(q.options, id: \.label) { o in let on = l[i].labels.contains(o.label)
                            Button { m.pick(x, i, o.label) } label: { HStack(alignment: .firstTextBaseline, spacing: 9) { Image(systemName: q.many ? on ? "checkmark.square.fill" : "square" : on ? "largecircle.fill.circle" : "circle").font(.system(size: 12)).foregroundStyle(on ? p.ac : p.mu); VStack(alignment: .leading, spacing: 1) { Text(o.label).font(.ui(13, on ? .semibold : .medium)).foregroundStyle(p.tx); if let d = o.detail { Text(d).font(.ui(11.5)).foregroundStyle(p.t2).fixedSize(horizontal: false, vertical: true) } }; Spacer(minLength: 0) }.padding(.horizontal, 10).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: p.control).fill(p.knob)).overlay(RoundedRectangle(cornerRadius: p.control).strokeBorder(on ? p.ac : p.bd, lineWidth: on ? 1.3 : p.hair)).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(o.label).accessibilityAddTraits(on ? .isSelected : [])
                        }
                        if q.other { Field(q.options.isEmpty ? "Your answer" : "Something else…", Binding(get: { m.pickList(x)[i].other }, set: { m.write(x, i, $0) }), mono: false) { m.sendAnswer(x) } }
                    }
                }
            }
            if let done { HStack(spacing: 8) { Pill(.good, "answered"); Note(done.preview, .text).truncationMode(.tail) } }
            else { HStack(spacing: 9) { if q.contains(where: \.many) { Note("More than one may be picked", .muted, size: 11) }; Spacer(minLength: 0); Btn(m.answering.contains(x.id) ? "Sending…" : "Send answer", .primary) { m.sendAnswer(x) }.disabled(!m.isAnswered(x) || !m.online || m.answering.contains(x.id)) } }
        }.padding(11).frame(width: min(width, 440), alignment: .leading).background(RoundedRectangle(cornerRadius: p.control + 2).fill(p.card)).overlay(RoundedRectangle(cornerRadius: p.control + 2).strokeBorder(done == nil ? p.ac.opacity(0.6) : p.bd, lineWidth: p.hair)).accessibilityElement(children: .contain).accessibilityLabel("Question")
    }
}
