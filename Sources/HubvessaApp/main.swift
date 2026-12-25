// Starts Hubvessa: one window, one link to HubMachine.
import SwiftUI
import AppKit
import HubvessaCore
import HubvessaUI

final class Delegate: NSObject, NSApplicationDelegate {
    @MainActor static var model: AppModel?
    @MainActor static var appearance: Appearance?
    func applicationDidFinishLaunching(_ n: Notification) { NSApp.setActivationPolicy(.regular); NSApp.activate(); if let m = Delegate.model { Delegate.appearance = Appearance(m); m.start() } }
    /// Closing the window leaves Hubvessa in the Dock, so a reply can still be announced.
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { false }
    @MainActor func applicationWillTerminate(_ n: Notification) { Delegate.model?.finish() }
}
struct HubvessaApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @StateObject private var model: AppModel
    init() { let m = AppModel(files: .standard(), announce: Notifier.announce); Delegate.model = m; _model = StateObject(wrappedValue: m) }
    var body: some Scene {
        Window("Hubvessa", id: "main") { RootView(model).frame(minWidth: 1200, minHeight: 700).ignoresSafeArea() }
            .windowStyle(.hiddenTitleBar).defaultSize(width: 1400, height: 780).commands { HubvessaCommands(model) }
    }
}
HubvessaApp.main()
