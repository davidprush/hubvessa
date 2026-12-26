// Sees a key before the focused field does. The handler says whether it took it.
import SwiftUI
import AppKit

struct KeyWatch: NSViewRepresentable {
    let take: (NSEvent, NSWindow) -> Bool
    final class Probe: NSView {
        var take: (NSEvent, NSWindow) -> Bool = { _, _ in false }
        private var watch: Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let watch { NSEvent.removeMonitor(watch) }; watch = nil
            if window != nil { watch = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.handle(e) == true ? nil : e } }
        }
        func handle(_ e: NSEvent) -> Bool { guard let window, e.window === window else { return false }; return take(e, window) }
    }
    func makeNSView(context: Context) -> Probe { let v = Probe(); v.take = take; return v }
    func updateNSView(_ v: Probe, context: Context) { v.take = take }
}
extension NSEvent {
    /// No Command, Option, Control or Shift.
    var isBare: Bool { modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty }
}
extension NSWindow {
    var isEditingText: Bool { firstResponder is NSText }
    /// True while an input method is still putting a character together.
    var isComposingText: Bool { (firstResponder as? NSTextView)?.hasMarkedText() ?? false }
}
