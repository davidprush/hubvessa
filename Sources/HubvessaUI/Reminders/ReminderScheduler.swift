// Schedules native macOS notifications for Hubvessa reminders using UserNotifications.
import Foundation
@preconcurrency import UserNotifications
import HubvessaCore

public protocol ReminderCenter: Sendable {
    func requestAuthorization() async -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func removePending(identifiers: [String])
}

public struct SystemReminderCenter: ReminderCenter {
    public init() {}
    private var canUseCenter: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }
    public func requestAuthorization() async -> Bool {
        guard canUseCenter else { return false }
        return (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true
    }
    public func add(_ request: UNNotificationRequest) async throws {
        guard canUseCenter else { return }
        try await UNUserNotificationCenter.current().add(request)
    }
    public func removePending(identifiers: [String]) {
        guard canUseCenter, !identifiers.isEmpty else { return }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
    }
}

@MainActor public final class ReminderScheduler {
    public let center: any ReminderCenter
    private var known = Set<String>()
    /// True when the last sync could not schedule because notification permission was denied.
    public private(set) var permissionDenied = false

    public static func isMissed(_ reminder: Reminder, now: Date = Date()) -> Bool {
        !reminder.done && reminder.at <= now.timeIntervalSince1970
    }

    public init(center: any ReminderCenter = SystemReminderCenter()) {
        self.center = center
    }

    public static func identifier(for id: String) -> String { "hubvessa.reminder.\(id)" }

    public static func makeRequest(for reminder: Reminder, now: Date = Date(), calendar: Calendar = .current) -> UNNotificationRequest? {
        guard !reminder.done, reminder.at > now.timeIntervalSince1970 else { return nil }
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.subtitle = "Hubvessa Reminder"
        var parts: [String] = []
        if let s = reminder.script, !s.isEmpty { parts.append("Script: \(s)") }
        if let l = reminder.link, !l.isEmpty { parts.append("Link: \(l)") }
        content.body = parts.isEmpty ? "Scheduled for \(When.short(reminder.at))" : parts.joined(separator: " · ")
        content.sound = .default
        var info: [String: String] = ["reminderId": reminder.id]
        if let s = reminder.script { info["script"] = s }
        if let l = reminder.link { info["link"] = l }
        content.userInfo = info
        let fireDate = Date(timeIntervalSince1970: reminder.at)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        var comps = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        return UNNotificationRequest(identifier: identifier(for: reminder.id), content: content, trigger: trigger)
    }

    public func sync(_ reminders: [Reminder], now: Date = Date()) async {
        let active = reminders.compactMap { r -> (String, UNNotificationRequest)? in
            guard let req = Self.makeRequest(for: r, now: now) else { return nil }
            return (req.identifier, req)
        }
        let activeIDs = Set(active.map(\.0))
        let inactiveIDs = Set(reminders.map { Self.identifier(for: $0.id) }).subtracting(activeIDs)
        let droppedIDs = known.subtracting(activeIDs).union(inactiveIDs)
        if !droppedIDs.isEmpty { center.removePending(identifiers: Array(droppedIDs).sorted()) }
        known = activeIDs
        guard !active.isEmpty else { permissionDenied = false; return }
        guard await center.requestAuthorization() else { permissionDenied = true; return }
        permissionDenied = false
        for (_, req) in active { try? await center.add(req) }
    }

    public func cancel(_ id: String) {
        let ident = Self.identifier(for: id)
        known.remove(ident)
        center.removePending(identifiers: [ident])
    }
}
