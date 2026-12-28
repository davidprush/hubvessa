// What the app asks the hub about projects and habits, and what is chosen in the Projects tab.
import SwiftUI
import HubvessaCore

enum ProjectList: Int, CaseIterable { case works, corrections, review, skills; var title: String { switch self { case .works: "Projects"; case .corrections: "Corrections"; case .review: "Weekly review"; case .skills: "Skills and scripts" } } }
struct ProjectPick { var list = ProjectList.works, id: String?, form: Work?, editing: String?, problem: String?, open: Bool? }

extension AppModel {
    var works: [Work] { (board?.works ?? []).filter { projectPick.open == nil || ($0.finished == nil) == projectPick.open! } }
    var work: Work? { works.first { $0.id == projectPick.id } ?? works.first }
    @discardableResult func tellBoard(_ q: BoardAsk) async -> Bool {
        var r = Request(.board); r.board = q; let at = round; if q.step != .list { projectPick.problem = nil }
        do { let b = try await hub.call(r).board; guard at == round else { return false }; if let b, b != board { board = b }; return b != nil } catch { guard at == round else { return false }; projectPick.problem = error.localizedDescription; return false }
    }
    func loadBoard() async { guard online, hubIsNew else { return }; await tellBoard(BoardAsk(.list)) }
    func setHabit(_ h: Habit, _ on: Bool) { var q = BoardAsk(.habit); q.habit = h; q.on = on; Task { await tellBoard(q) } }
    func newProject() { projectPick.problem = nil; projectPick.editing = nil; projectPick.list = .works; projectPick.form = Work(from: me) }
    func editProject(_ w: Work) { projectPick.problem = nil; projectPick.editing = w.id; projectPick.form = w }
    func keepProject() {
        guard let w = projectPick.form else { return }; var q = BoardAsk(projectPick.editing == nil ? .propose : .edit, projectPick.editing ?? ""); q.work = w; let name = w.name.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        Task { if await tellBoard(q) { projectPick.form = nil; projectPick.id = board?.works.first { $0.name.lowercased() == name }?.id } }
    }
    func onWork(_ s: BoardAsk.Step, _ w: Work) { Task { await tellBoard(BoardAsk(s, w.id)) } }
    func finish(_ w: Work) {
        let gaps = w.unchecked.isEmpty ? "" : " " + w.unchecked.map { $0.line + "." }.joined(separator: " ")
        dialog = Dialog(title: "Finish \(w.name)?", text: (w.checks.isEmpty ? "It has no check, so it is marked finished without proof." : "\(w.checks.filter(\.ok).count) of \(w.checks.count) checks passed.") + gaps, ok: "Finish") { self.onWork(.finish, w) }
    }
    func removeProject(_ w: Work) { dialog = Dialog(title: "Remove \(w.name)?", text: "The project with its checks leaves this list. Messages and files stay. This can't be undone.", ok: "Remove", bad: true) { self.onWork(.remove, w) } }
    func setTrust(_ b: Bot, _ t: BotTrust) { var q = BotAsk(.trust, b.id); q.trust = t; Task { hubTask.problem = nil; if await tellBots(q) == nil { projectPick.problem = hubTask.problem; hubTask.problem = nil } else { projectPick.problem = nil } } }
}
