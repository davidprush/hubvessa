// Starts Hubvessa: one window, one link to HubMachine.
import SwiftUI
import AppKit
import HubvessaCore
import HubvessaUI

final class Delegate: NSObject, NSApplicationDelegate {
    @MainActor static var model: AppModel?
    @MainActor static var appearance: Appearance?
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.regular); NSApp.activate(); if let m = Delegate.model { Delegate.appearance = Appearance(m); m.greet(); m.start() }
        // 1.0.1: windows coming and going, being covered, or being put in the Dock change whether the conversation is being looked at.
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification, NSWindow.didBecomeKeyNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                // Closing is told before the window is gone, so look again once it is.
                DispatchQueue.main.async { MainActor.assumeIsolated { Delegate.look() } }
            }
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { Delegate.look() } }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { Delegate.model?.remindersDidWake() } }
        }
        NotificationCenter.default.addObserver(forName: NSNotification.Name.NSSystemTimeZoneDidChange, object: nil, queue: .main) { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { Delegate.model?.remindersDidWake() } }
        }
    }
    /// 1.0.1: the open conversation is marked read while Hubvessa is in front with its window on screen.
    func applicationDidBecomeActive(_ n: Notification) { lookSoon() }
    func applicationDidResignActive(_ n: Notification) { lookSoon() }
    func applicationDidHide(_ n: Notification) { lookSoon() }
    func applicationDidUnhide(_ n: Notification) { lookSoon() }
    func lookSoon() { DispatchQueue.main.async { MainActor.assumeIsolated { Delegate.look() } } }
    @MainActor static func look() {
        guard let m = Delegate.model else { return }
        let shown = NSApp.windows.contains { $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) && $0.contentView != nil }
        m.watchMessages(NSApp.isActive && !NSApp.isHidden && shown)
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            for u in urls { Delegate.model?.openDeepLink(u, source: "app") }
        }
    }
    /// Closing the window leaves Hubvessa in the Dock, so a reply can still be announced.
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
    @MainActor func applicationWillTerminate(_ n: Notification) { Delegate.model?.finish() }
}
struct HubvessaApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @StateObject private var model: AppModel
    init() { let m = AppModel(files: .standard(), announce: Notifier.announce, profile: HubProfile.edition()); Delegate.model = m; _model = StateObject(wrappedValue: m) }
    var body: some Scene {
        Window("Hubvessa", id: "main") { DeepLinkHost(model) }
            .handlesExternalEvents(matching: ["*"])
            .windowStyle(.hiddenTitleBar).defaultSize(width: 1400, height: 780).commands { HubvessaCommands(model) }
    }
}
if CommandLine.arguments.contains("--self-check") { Task.detached { let s = await AppCheck.run(); print(SelfCheck.report(s)); exit(s.allSatisfy(\.ok) ? 0 : 1) }; dispatchMain() }
if CommandLine.arguments.contains("--first-run-check") { Task { @MainActor in exit(await FirstRunCheck.run()) }; RunLoop.main.run() }
HubvessaApp.main()
