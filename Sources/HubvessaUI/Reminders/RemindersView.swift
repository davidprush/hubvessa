// Reminders inside Plan -> Today, built strictly from existing row and control components.
import SwiftUI
import HubvessaCore

struct ReminderForm: Equatable {
    var title = ""
    var when = ""
    var script = ""
    var link = ""
}

extension AppModel {
    var reminders: [Reminder] { reminderList ?? records?.reminders ?? [] }

    /// Parses either "YYYY-MM-DD HH:mm", "HH:mm" (today), or "+Nm" / "+Nh" relative to clock().
    func parseReminderTime(_ raw: String) -> Double? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = clock()
        if t.isEmpty { return now.timeIntervalSince1970 + 3600 }
        if let m = t.wholeMatch(of: /\+(\d+)([mhMH])/) {
            let n = Double(m.1) ?? 0
            let mult: Double = m.2.lowercased() == "h" ? 3600 : 60
            return n > 0 ? now.timeIntervalSince1970 + n * mult : nil
        }
        let cal = Calendar.current
        if let m = t.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})\s+(\d{1,2}):(\d{2})/) {
            var c = DateComponents()
            c.year = Int(m.1); c.month = Int(m.2); c.day = Int(m.3); c.hour = Int(m.4); c.minute = Int(m.5)
            return cal.date(from: c)?.timeIntervalSince1970
        }
        if let m = t.wholeMatch(of: /(\d{1,2}):(\d{2})/) {
            var c = cal.dateComponents([.year, .month, .day], from: now)
            c.hour = Int(m.1); c.minute = Int(m.2)
            return cal.date(from: c)?.timeIntervalSince1970
        }
        return nil
    }

    func addReminder() async {
        let title = reminderForm.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { reminderProblem = "Enter a reminder title."; return }
        guard let at = parseReminderTime(reminderForm.when) else { reminderProblem = "Use YYYY-MM-DD HH:mm, HH:mm, or +30m."; return }
        reminderProblem = nil
        let item = Reminder(title: title, at: at, script: reminderForm.script, link: reminderForm.link)
        var q = Request(.reminders); q.reminder = ReminderAction(.add, reminder: item)
        do {
            let a = try await hub.call(q)
            if let list = a.reminders {
                reminderList = list
                reminderForm = ReminderForm()
                await reminderScheduler.sync(list, now: clock()); reminderPermissionDenied = reminderScheduler.permissionDenied
            }
        } catch { reminderProblem = error.localizedDescription }
    }

    func toggleReminder(_ r: Reminder) async {
        var q = Request(.reminders); q.reminder = ReminderAction(.toggle, id: r.id, done: !r.done)
        if let list = (try? await hub.call(q))?.reminders {
            reminderList = list
            await reminderScheduler.sync(list, now: clock()); reminderPermissionDenied = reminderScheduler.permissionDenied
        }
    }

    func removeReminder(_ r: Reminder) async {
        var q = Request(.reminders); q.reminder = ReminderAction(.remove, id: r.id)
        if let list = (try? await hub.call(q))?.reminders {
            reminderList = list
            reminderScheduler.cancel(r.id)
            await reminderScheduler.sync(list, now: clock()); reminderPermissionDenied = reminderScheduler.permissionDenied
        }
    }
}

struct RemindersPanel: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    var body: some View {
        Panel("REMINDERS", "\(m.reminders.count) stored in hub/reminders", fill: true) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Field("Reminder title…", $m.reminderForm.title, mono: false) { Task { await m.addReminder() } }
                    Field("Time (+30m or HH:mm)", $m.reminderForm.when).frame(width: 220)
                }
                HStack(spacing: 6) {
                    Field("Optional script (e.g. scripts/check.zsh)", $m.reminderForm.script)
                    Field("Optional link (https://…)", $m.reminderForm.link)
                    Btn("Add", .primary) { Task { await m.addReminder() } }.disabled(!m.online)
                }
                if let err = m.reminderProblem { Note(err, .bad, wraps: true) }
                if m.reminderPermissionDenied { Note("Notifications are off for Hubvessa. Reminders stay listed, and a missed one is marked Missed.", .warn, wraps: true) }
            }.padding(.bottom, 4)
            if m.reminders.isEmpty {
                Vacant("No reminders yet", "Add a reminder above. Hubvessa stores it in hub/reminders and schedules a macOS notification.")
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(m.reminders) { r in
                            ReminderRow(m: m, reminder: r)
                        }
                    }
                }
            }
        }
    }
}

private struct ReminderRow: View {
    @Environment(\.pal) private var p
    @ObservedObject var m: AppModel
    let reminder: Reminder
    var body: some View {
        HStack(spacing: 9) {
            Button { Task { await m.toggleReminder(reminder) } } label: {
                RoundedRectangle(cornerRadius: p.native ? 3.5 : 0)
                    .strokeBorder(reminder.done ? p.ac : p.t2, lineWidth: 1.3)
                    .background(RoundedRectangle(cornerRadius: p.native ? 3.5 : 0).fill(reminder.done ? p.ac.opacity(p.native ? 1 : 0) : .clear))
                    .frame(width: 13, height: 13)
                    .overlay {
                        if reminder.done {
                            if p.native { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white) }
                            else { p.ac.frame(width: 7, height: 7) }
                        }
                    }
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(reminder.done ? "Mark open" : "Mark done")
            Text(reminder.title).font(.ui(13)).strikethrough(reminder.done).foregroundStyle(reminder.done ? p.mu : p.tx).lineLimit(1).layoutPriority(1)
            if ReminderScheduler.isMissed(reminder, now: m.clock()) || m.reminderWake < 0 { Pill(.warn, "Missed") }
            if let s = reminder.script { Pill(.cyan, s) }
            if let l = reminder.link { Pill(.plain, l) }
            Spacer(minLength: 8)
            Note(When.short(reminder.at), reminder.done ? .muted : .plain)
            Btn("Remove") { Task { await m.removeReminder(reminder) } }
        }
        .frame(height: 30)
        .overlay(alignment: .bottom) { p.faint.frame(height: p.hair) }
    }
}
