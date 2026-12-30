// ⌘V in Messages attaches a copied picture or copied files. Copied text is still pasted as text.
import SwiftUI
import AppKit
import HubvessaCore

enum PastedFiles {
    /// What can be attached from the clipboard. A picture without a file of its own is written to folder as a PNG.
    static func read(_ b: NSPasteboard, into folder: URL, now: Date = Date()) throws -> [URL] {
        if let u = b.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !u.isEmpty { return u }
        // Spreadsheets and word processors add a picture to copied text. The text is what was meant.
        if let t = b.string(forType: .string), !t.isEmpty { return [] }
        guard let d = png(b) else { return [] }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let name = "Pasted image \(f.string(from: now))"; var to = folder.appending(path: name + ".png"), n = 2
        while FileManager.default.fileExists(atPath: to.path) { to = folder.appending(path: "\(name) \(n).png"); n += 1 }
        try d.write(to: to, options: .atomic); try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: to.path)
        return [to]
    }
    private static func png(_ b: NSPasteboard) -> Data? {
        if let d = b.data(forType: .png), NSBitmapImageRep(data: d) != nil { return d }
        guard let t = b.data(forType: .tiff) ?? NSImage(pasteboard: b)?.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: t)?.representation(using: .png, properties: [:])
    }
}
extension AppModel {
    var pastedFolder: URL { files.folder.appending(path: "pasted") }
    /// Attaches what is on the clipboard and says whether there was anything to attach.
    @discardableResult func paste(from b: NSPasteboard = .general) -> Bool {
        guard sending == nil else { return false }
        do { let u = try PastedFiles.read(b, into: pastedFolder); attach(u); return !u.isEmpty } catch { problem = "The picture could not be pasted. \(error.localizedDescription)"; return true }
    }
    /// Removes pasted pictures that no draft holds any more. Only the app's own folder is touched.
    func clearPasted() {
        let used = Set(drafts.by.values.flatMap(\.files).map { URL(fileURLWithPath: $0.path).lastPathComponent })
        for f in (try? FileManager.default.contentsOfDirectory(at: pastedFolder, includingPropertiesForKeys: nil)) ?? [] where !used.contains(f.lastPathComponent) { try? FileManager.default.removeItem(at: f) }
    }
}
/// Sees ⌘V before the text field does, and only takes it when the clipboard holds something to attach.
struct PasteCatcher: NSViewRepresentable {
    let paste: () -> Bool
    final class Probe: NSView {
        var paste: () -> Bool = { false }
        private var watch: Any?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let watch { NSEvent.removeMonitor(watch) }; watch = nil
            if window != nil { watch = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.handle(e) == true ? nil : e } }
        }
        func handle(_ e: NSEvent) -> Bool {
            guard let window, e.window === window, !(window.firstResponder is TerminalView), e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, e.charactersIgnoringModifiers?.lowercased() == "v" else { return false }
            return paste()
        }
    }
    func makeNSView(context: Context) -> Probe { let v = Probe(); v.paste = paste; return v }
    func updateNSView(_ v: Probe, context: Context) { v.paste = paste }
}
