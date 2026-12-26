// Reading Markdown and colouring code.
import XCTest
@testable import HubvessaCore

final class MarkdownTests: XCTestCase {
    func blocks(_ s: String) -> [MarkdownBlock] { Markdown.parse(s).blocks }
    func plain(_ i: [Inline]) -> String { i.map(\.text).joined() }

    func testPlainMessagesKeepTheirLines() {
        for t in ["Good. Keep the planting list read-only for now.", "First line\nsecond line\n  third, with a space before it", "2 * 3 * 4 = 24 and a_b_c", "#5 is done, 50% off, ~120 MB to ~200 MB", "Look in ~/Garden and ~/Notes", "It ran on\n2026. That was late", "C:\\Garden\\new & <name> stays", "日本語 — “quotes” 🙂\nok"] {
            let b = blocks(t); XCTAssertEqual(b.count, 1, t)
            guard case .paragraph(let r) = b[0] else { return XCTFail("\(t) is not a paragraph: \(b)") }
            XCTAssertEqual(plain(r), t); XCTAssertTrue(r.allSatisfy { !$0.bold && !$0.italic && !$0.strike && !$0.code && $0.link == nil }, "\(r)")
        }
        XCTAssertEqual(blocks("one\n\n\ntwo\r\nthree").count, 2); XCTAssertEqual(blocks("").count, 0); XCTAssertEqual(blocks(" \n\t\n").count, 0)
        guard case .paragraph(let r) = blocks("one\r\ntwo")[0] else { return XCTFail() }; XCTAssertEqual(plain(r), "one\ntwo")
    }
    func testHeadingsAndRules() {
        for n in 1...6 { XCTAssertEqual(blocks(String(repeating: "#", count: n) + " Title " + String(repeating: "#", count: n)), [.heading(n, [Inline("Title")])]) }
        XCTAssertEqual(blocks("####### Seven"), [.paragraph([Inline("####### Seven")])]); XCTAssertEqual(blocks("# C# notes"), [.heading(1, [Inline("C# notes")])])
        for r in ["---", "***", "___", "- - -", "----------"] { XCTAssertEqual(blocks("a\n\(r)\nb"), [.paragraph([Inline("a")]), .rule, .paragraph([Inline("b")])], r) }
        XCTAssertEqual(blocks("--"), [.paragraph([Inline("--")])])
    }
    func testBoldItalicStrikeCodeAndLinks() throws {
        XCTAssertEqual(Markdown.inline("a **b** *c* ~~d~~ `e*f` ***g***"), [Inline("a "), Inline("b", bold: true), Inline(" "), Inline("c", italic: true), Inline(" "), Inline("d", strike: true), Inline(" "), Inline("e*f", code: true), Inline(" "), Inline("g", bold: true, italic: true)])
        let u = try XCTUnwrap(URL(string: "https://example.com/a_b?c=1"))
        XCTAssertEqual(Markdown.inline("see **[the notes](https://example.com/a_b?c=1)**."), [Inline("see "), Inline("the notes", bold: true, link: u), Inline(".")])
        XCTAssertEqual(Markdown.inline("go to https://example.com/a_b?c=1, then"), [Inline("go to "), Inline("https://example.com/a_b?c=1", link: u), Inline(", then")])
        XCTAssertNil(Markdown.inline("`https://example.com`")[0].link, "an address in code is code")
        for bad in ["file:///etc/hosts", "javascript:alert(1)", "x-apple.systempreferences:", "ssh://host", "notes.md"] { let r = Markdown.inline("[open](\(bad))"); XCTAssertEqual(plain(r), "open"); XCTAssertTrue(r.allSatisfy { $0.link == nil }, bad) }
        XCTAssertEqual(Markdown.inline("**not closed"), [Inline("**not closed")])
    }
    func testLists() {
        guard case .list(let l) = blocks("- one\n  - two **b**\n    - three\n- four\n  more of four\n\n- five")[0] else { return XCTFail() }
        XCTAssertEqual(l.map(\.depth), [0, 1, 2, 0, 0]); XCTAssertEqual(l.map { plain($0.text) }, ["one", "two b", "three", "four\nmore of four", "five"]); XCTAssertTrue(l.allSatisfy { $0.marker == .bullet })
        guard case .list(let n) = blocks("3. a\n3. b\n   1. c\n   1. d\n3. e")[0] else { return XCTFail() }
        XCTAssertEqual(n.map(\.marker), [.number(3), .number(4), .number(1), .number(2), .number(5)])
        guard case .list(let t) = blocks("- [ ] open\n- [x] done\n* [X] also\n+ [y] not a task")[0] else { return XCTFail() }
        XCTAssertEqual(t.map(\.marker), [.task(false), .task(true), .task(true), .bullet]); XCTAssertEqual(plain(t[1].text), "done")
        XCTAssertEqual(blocks("Steps:\n1. a\n2. b").count, 2); XCTAssertEqual(blocks("1. a\n```\nx\n```\n2. b").count, 3)
        guard case .list(let after) = blocks("1. a\n```\nx\n```\n2. b")[2] else { return XCTFail() }; XCTAssertEqual(after[0].marker, .number(2), "a list goes on after a code block")
        XCTAssertEqual(blocks("-not a list"), [.paragraph([Inline("-not a list")])])
    }
    func testCodeBlocksKeepExactlyWhatIsInThem() {
        XCTAssertEqual(blocks("```zsh\nset -e\n\n  echo \"**no**\" # x\n```\nafter"), [.code(CodeBlock(.zsh, "set -e\n\n  echo \"**no**\" # x")), .paragraph([Inline("after")])])
        XCTAssertEqual(blocks("~~~\n```\n~~~"), [.code(CodeBlock(.other, "```"))]); XCTAssertEqual(blocks("````md\n```\na\n```\n````"), [.code(CodeBlock(.markdown, "```\na\n```"))])
        XCTAssertEqual(blocks("```swift\nlet a = 1"), [.code(CodeBlock(.swift, "let a = 1"))], "a block that is not closed runs to the end")
        XCTAssertEqual(blocks("  ```\n  a\n    b\n  ```"), [.code(CodeBlock(.other, "a\n  b"))])
        XCTAssertEqual(blocks("```one line```").count, 1); if case .code = blocks("```one line```")[0] { XCTFail("inline") }
    }
    func testTables() {
        guard case .table(let t) = blocks("| Bed | Use | Water |\n|:--|:-:|--:|\n| **Herbs** | a \\| b | 4 |\n| Roses |\n| `x|y` | 2 | 3 | 4 |\nafter")[0] else { return XCTFail() }
        XCTAssertEqual(t.header.map(plain), ["Bed", "Use", "Water"]); XCTAssertEqual(t.align, [.left, .center, .right]); XCTAssertEqual(t.rows.map { $0.map(plain) }, [["Herbs", "a | b", "4"], ["Roses", "", ""], ["x|y", "2", "3"]]); XCTAssertTrue(t.rows[0][0][0].bold)
        XCTAssertEqual(blocks("a | b\n--- | ---\nc | d").count, 1); XCTAssertEqual(blocks("a | b\nc | d"), [.paragraph([Inline("a | b\nc | d")])]); XCTAssertEqual(blocks("a | b\n---\nc").count, 3)
    }
    func testQuotes() {
        XCTAssertEqual(blocks("> a\n> - b\n>> c"), [.quote([.paragraph([Inline("a")]), .list([ListItem(depth: 0, marker: .bullet, text: [Inline("b")])]), .quote([.paragraph([Inline("c")])])])])
        XCTAssertEqual(blocks(String(repeating: ">", count: 50_000) + " deep").count, 1)
    }
    func testAwkwardTextNeverStopsIt() {
        for t in ["`", "**", "[", "](", "| |", "|\n|-", "```", ">", "- ", "1. ", "\\", "&", "<", "![](", "\u{0}", "#", "*\n*", "|-|\n|-|"] { for n in [1, 3, 400] { _ = Markdown.parse(String(repeating: t, count: n)); _ = Markdown.parse(String(repeating: t + "\n", count: n)) } }
        let big = String(repeating: "A line with **bold** and `code`.\n", count: 5000), from = Date(); XCTAssertEqual(Markdown.parse(big).blocks.count, 1); XCTAssertLessThan(Date().timeIntervalSince(from), 5)
    }
    func testTheCacheIsReusedAndStaysWithinItsLimit() {
        XCTAssertLessThanOrEqual(MarkdownCache.limit + HighlightCache.limit, 8 << 20)
        let c = BoundedCache<BodyKey, MarkdownDocument>(limit: 200_000); var made = 0
        func get(_ i: Int, _ body: String) -> MarkdownDocument { c.value(BodyKey(id: "\(i)", body: body), cost: \.cost) { made += 1; return Markdown.parse(body) } }
        _ = get(1, "one"); _ = get(1, "one"); XCTAssertEqual(made, 1); XCTAssertEqual(get(1, "# two").blocks, [.heading(1, [Inline("two")])], "a changed body is read again"); XCTAssertEqual(made, 2)
        for i in 0..<500 { _ = get(i, String(repeating: "word ", count: 400)); _ = get(1, "one") }
        XCTAssertLessThanOrEqual(c.cost, 200_000); XCTAssertGreaterThan(c.count, 10); let n = made; _ = get(1, "one"); XCTAssertEqual(made, n, "what is used stays")
        _ = get(9, String(repeating: "x", count: 300_000)); XCTAssertLessThanOrEqual(c.cost, 200_000); c.clear(); XCTAssertEqual(c.cost, 0)
    }
}
final class HighlightTests: XCTestCase {
    func of(_ c: String, _ l: CodeLanguage) -> [CodeToken] { let t = Highlighter.tokens(c, l); XCTAssertEqual(t.map(\.text).joined(), c, "nothing may be lost or added"); return t }
    func has(_ t: [CodeToken], _ k: CodeToken.Kind, _ s: String, line: UInt = #line) { XCTAssertTrue(t.contains { $0.kind == k && $0.text == s }, "no \(k) \(s) in \(t)", line: line) }

    func testNames() {
        let names: [(String, CodeLanguage, String, String)] = [("zsh", .zsh, "$ Zsh", "Copy paste block"), ("bash", .bash, "$ Bash", "Copy paste block"), ("swift", .swift, "Swift", "Copy"), ("JSON", .json, "JSON", "Copy"), ("py", .python, "Python", "Copy"), ("md", .markdown, "Markdown", "Copy"), ("diff", .diff, "Diff", "Copy"), ("ruby", .other, "Code", "Copy"), ("", .other, "Code", "Copy")]
        for (i, l, b, c) in names { let x = CodeLanguage(info: i); XCTAssertEqual(x, l); XCTAssertEqual(x.badge, b); if !x.isShell, x != .other { XCTAssertEqual(c, "Copy") }; XCTAssertEqual(PasteBlock(CodeBlock(x, "plain words")) != nil, c == "Copy paste block") }
        XCTAssertEqual(CodeLanguage(info: "", code: "#!/bin/zsh\nls"), .zsh); XCTAssertEqual(CodeLanguage(info: "swift title=x"), .swift)
    }
    func testZsh() {
        let t = of("set -euo pipefail\nlocal raw me # this Mac\nraw=\"$(scutil --get X 2>/dev/null || echo \"a b\")\"\ncase \"${raw:l}\" in\n  a) me='A' ;;\nesac\nif [[ -n $me ]]; then echo done 42; fi", .zsh)
        for (k, s) in [(CodeToken.Kind.keyword, "set"), (.flag, "-euo"), (.keyword, "local"), (.comment, "# this Mac"), (.variable, "raw"), (.string, "\"$(scutil --get X 2>/dev/null || echo \"a b\")\""), (.keyword, "case"), (.string, "\"${raw:l}\""), (.keyword, "in"), (.string, "'A'"), (.keyword, "esac"), (.variable, "$me"), (.keyword, "then"), (.number, "42"), (.keyword, "fi")] { has(t, k, s) }
        XCTAssertFalse(t.contains { $0.kind == .keyword && $0.text == "done" }, "an argument is not a keyword")
        let h = of("cat <<'END' > f\nif $x\nEND\necho $# a#b", .bash); has(h, .string, "if $x\nEND\n"); has(h, .variable, "$#"); XCTAssertFalse(h.contains { $0.kind == .comment })
        has(of("curl --max-time 5 -o a", .zsh), .flag, "--max-time")
    }
    func testSwift() {
        let t = of("import AppKit\n/* a /* b */ c */\n@MainActor func go(_ n: Int = 0x1F) -> String { \"a \\\"b\\\"\" } // end\nlet s = \"\"\"\n x\n \"\"\"; let r = #\"a\"b\"#; let k = .default", .swift)
        for (k, s) in [(CodeToken.Kind.keyword, "import"), (.type, "AppKit"), (.comment, "/* a /* b */ c */"), (.keyword, "@MainActor"), (.keyword, "func"), (.type, "Int"), (.number, "0x1F"), (.string, "\"a \\\"b\\\"\""), (.comment, "// end"), (.string, "\"\"\"\n x\n \"\"\""), (.string, "#\"a\"b\"#")] { has(t, k, s) }
        XCTAssertFalse(t.contains { $0.kind == .keyword && $0.text == "default" })
    }
    func testJSONPythonMarkdownAndDiff() {
        let j = of("{ \"a\": \"b\", \"n\": -1.5e3, \"t\": true }", .json); for (k, s) in [(CodeToken.Kind.key, "\"a\""), (.string, "\"b\""), (.number, "-1.5e3"), (.keyword, "true")] { has(j, k, s) }
        let p = of("@cache\ndef f(x): # note\n  return f\"{x}\" + '''a\nb''' + 3.5\nclass Bed: pass", .python); for (k, s) in [(CodeToken.Kind.keyword, "@cache"), (.keyword, "def"), (.comment, "# note"), (.string, "f\"{x}\""), (.string, "'''a\nb'''"), (.number, "3.5"), (.type, "Bed")] { has(p, k, s) }
        let m = of("# Title\n- item `c` **b**\n> q\n```\n# no\n```\n1. [a](b)", .markdown); for (k, s) in [(CodeToken.Kind.keyword, "# Title"), (.flag, "-"), (.string, "`c`"), (.type, "**b**"), (.comment, "> q"), (.string, "# no"), (.flag, "1."), (.variable, "[a](b)")] { has(m, k, s) }
        let d = of("diff --git a b\n--- a\n+++ b\n@@ -1 +1 @@\n-old\n+new\n same", .diff); for (k, s) in [(CodeToken.Kind.mark, "@@ -1 +1 @@"), (.removed, "-old"), (.added, "+new"), (.comment, "+++ b"), (.plain, "\n same")] { has(d, k, s) }
    }
    func testUnknownLanguagesAndAwkwardCode() {
        XCTAssertEqual(of("if x then \"y\"", .other), [CodeToken(.plain, "if x then \"y\"")]); XCTAssertEqual(Highlighter.tokens("", .swift), [])
        for l in CodeLanguage.allCases { for c in ["\"", "'", "$", "${", "$(", "\"$(\"$(", "<<", "<<'", "<<E", "/*", "\"\"\"", "#\"", "#", "@", "\\", "-", "```", "**", "[a](", "\r\n\"\r\n", "é🙂\"x", "1.", "0x", "r'"] { for n in [1, 2, 50] { _ = of(String(repeating: c, count: n), l); _ = of(String(repeating: c + "\n", count: n), l) } } }
        let long = String(repeating: "x", count: Highlighter.longest + 1); XCTAssertEqual(of(long, .swift).count, 1)
        let from = Date(); for l in CodeLanguage.allCases { _ = of(String(repeating: "let a = \"$(b)\" # c\n", count: 5000), l) }; XCTAssertLessThan(Date().timeIntervalSince(from), 20)
    }
}
final class WakeTests: Scratch {
    func testReadsWhatMacOSSays() {
        XCTAssertEqual(Wake.parse(code: 0, output: "x = {\n\tstate = not running\n\tlast exit code = 0\n}"), .on); XCTAssertEqual(Wake.parse(code: 0, output: "\tlast exit code = (never exited)"), .on); XCTAssertEqual(Wake.parse(code: 0, output: "\tlast exit code = 1"), .failing)
        XCTAssertEqual(Wake.parse(code: 113, output: "Bad request.\nCould not find service"), .off); XCTAssertEqual(Wake.parse(code: 1, output: "?"), .unknown); XCTAssertEqual(Wake.read(folder), .off, "no script, so nothing wakes")
    }
    func testStatusAndTheAppAreTold() throws {
        let s = try store(); XCTAssertTrue(try ShellCommands.run(["status"], store: { s }).contains("\nwake    off, com.hubvessa.webhook-wake is not loaded"))
        for w in [Wake.on, .failing, .off, .unknown] { XCTAssertEqual(Service(s, wake: { w }).answer(Request(.sync)).wake, w.rawValue) }
        var q = Request(.sync); q.rev = try s.rev; let r = Service(s, wake: { .on }).answer(q); XCTAssertNil(r.snapshot); XCTAssertEqual(r.wake, "on", "also when nothing else changed")
        XCTAssertNil(try JSONDecoder().decode(Reply.self, from: Data("{\"rev\":1}".utf8)).wake, "an older helper leaves it out")
        struct Old: Decodable { var rev: Int? }; XCTAssertEqual(try JSONDecoder().decode(Old.self, from: Wire.line(r)).rev, r.rev, "an older app passes over it")
    }
    func testMacOSIsNotAskedEveryFewSeconds() {
        final class Count: @unchecked Sendable { var n = 0 }; let c = Count(), w = WakeWatch(every: 30) { c.n += 1; return .on }
        for t in stride(from: 0.0, to: 60, by: 4) { XCTAssertEqual(w.now(t), .on) }; XCTAssertEqual(c.n, 2)
    }
}
