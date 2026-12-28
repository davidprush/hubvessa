// Tells the person at this Mac about a new reply. It never contacts the Coordinator.
import AppKit
@preconcurrency import UserNotifications
import HubvessaCore

@MainActor public enum Notifier {
    public static func announce(_ m: Message, _ thread: String) {
        guard Bundle.main.bundleIdentifier != nil, Bundle.main.bundleURL.pathExtension == "app", !NSApp.isActive else { return }
        let c = UNMutableNotificationContent(); c.title = m.name; c.subtitle = thread; c.body = String(m.preview.prefix(180)); c.sound = .default
        let r = UNNotificationRequest(identifier: m.id, content: c, trigger: nil)
        Task { guard (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true else { return }; try? await UNUserNotificationCenter.current().add(r) }
    }
}
