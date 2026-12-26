// A block of code: its language, Wrap or Scroll, and one click to copy exactly what is in it.
import SwiftUI
import AppKit
import HubvessaCore

enum Clip {
    /// Puts exactly this text on the clipboard.
    @discardableResult static func copy(_ t: String, to b: NSPasteboard = .general) -> Bool { b.clearContents(); return b.setString(t, forType: .string) }
}
struct CodeCard: View {
    @Environment(\.pal) private var p
    let block: CodeBlock
    var board = NSPasteboard.general
    @State private var wrap = false
    @State private var copied = false
    @State private var clear: Task<Void, Never>?
    var body: some View {
        let ink = CodeInk(p), r: CGFloat = p.native ? 9 : 4, paste = PasteBlock(block), copyTitle = paste == nil ? "Copy" : "Copy paste block"
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                HStack(spacing: 5) { if block.language.isShell { Text("$").foregroundStyle(ink.color(.string)) }; Text(block.language.title).foregroundStyle(ink.text) }
                    .font(.system(size: 12, weight: .semibold, design: p.native ? .default : .monospaced)).fixedSize().accessibilityElement(children: .ignore).accessibilityLabel(block.language.title)
                Button { wrap.toggle() } label: { Text(wrap ? "Scroll" : "Wrap").font(.ui(12)).foregroundStyle(ink.soft).padding(.vertical, 3).contentShape(Rectangle()) }
                    .buttonStyle(.plain).fixedSize().help(wrap ? "Keep long lines on one line" : "Wrap long lines").accessibilityLabel(wrap ? "Scroll long lines" : "Wrap long lines")
                Spacer(minLength: 0)
                if let paste {
                    HStack(spacing: 4) { Image(systemName: "number").font(.system(size: 8.5, weight: .bold)); Text(paste.badge).font(.system(size: 10.5, weight: .medium, design: .monospaced)) }
                        .foregroundStyle(ink.soft).padding(.horizontal, 7).padding(.vertical, 2.5).overlay(Capsule().strokeBorder(ink.line, lineWidth: p.native ? 0.75 : 1)).fixedSize()
                        .help("SHA-256 of exactly what is copied:\n\(paste.sha256)").accessibilityElement(children: .ignore).accessibilityLabel("SHA-256 \(paste.sha256)")
                }
                Button { copy(paste) } label: {
                    HStack(spacing: 5) {
                        if !copied { Image(systemName: "doc.on.doc").font(.system(size: 10.5)) }
                        Text(copied ? "Copied ✓" : copyTitle).font(.ui(12, .medium))
                    }.foregroundStyle(copied ? ink.color(.string) : ink.text).padding(.horizontal, 9).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: p.control).fill(ink.back.opacity(0.7))).overlay(RoundedRectangle(cornerRadius: p.control).strokeBorder(ink.line, lineWidth: p.hair)).contentShape(Rectangle())
                }.buttonStyle(.plain).fixedSize().accessibilityLabel(copied ? "Copied" : copyTitle)
            }.padding(.leading, 11).padding(.trailing, 6).frame(height: 32).background(ink.bar)
            ink.line.frame(height: p.hair)
            Group {
                if wrap { code(ink).fixedSize(horizontal: false, vertical: true) }
                else { ViewThatFits(in: .horizontal) { code(ink).fixedSize(); ScrollView(.horizontal) { code(ink).fixedSize().padding(.bottom, 6) } } }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(ink.back).clipShape(RoundedRectangle(cornerRadius: r)).overlay(RoundedRectangle(cornerRadius: r).strokeBorder(ink.line, lineWidth: p.native ? 0.75 : 1))
        .accessibilityElement(children: .contain).accessibilityLabel("\(block.language.title) code")
    }
    private func code(_ ink: CodeInk) -> some View {
        Text(Self.colored(HighlightCache.tokens(block), ink)).font(.system(size: 12, design: .monospaced)).lineSpacing(2.5).textSelection(.enabled).padding(.horizontal, 11).padding(.vertical, 9)
    }
    static func colored(_ t: [CodeToken], _ ink: CodeInk) -> AttributedString {
        t.reduce(into: AttributedString()) { out, k in var a = AttributedString(k.text); a.foregroundColor = ink.color(k.kind); out += a }
    }
    /// For a paste block, Copied is shown only when what is on the clipboard has the hash in the badge.
    private func copy(_ paste: PasteBlock?) {
        guard Clip.copy(block.code, to: board), paste?.isExactly(board.string(forType: .string)) ?? true else { return }
        copied = true; clear?.cancel()
        clear = Task { try? await Task.sleep(for: .seconds(1.5)); if !Task.isCancelled { copied = false } }
    }
}
