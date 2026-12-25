// The languages a code card knows by name.
import Foundation

public enum CodeLanguage: String, CaseIterable, Sendable { case zsh, bash, shell, swift, json, python, markdown, diff, other
    /// Takes the word after the opening fence. Code without one is recognised by its first line when that names a shell or Python.
    public init(info: String, code: String = "") {
        let w = info.split(whereSeparator: { $0.isWhitespace || $0 == "{" || $0 == "," }).first?.lowercased() ?? ""
        switch w {
        case "zsh": self = .zsh
        case "bash": self = .bash
        case "sh", "shell", "console", "terminal", "shell-session": self = .shell
        case "swift": self = .swift
        case "json", "jsonl", "json5", "jsonc": self = .json
        case "python", "py", "python3": self = .python
        case "markdown", "md": self = .markdown
        case "diff", "patch": self = .diff
        case "":
            let first = code.prefix { !$0.isNewline }
            self = !first.hasPrefix("#!") ? .other : first.hasSuffix("zsh") ? .zsh : first.hasSuffix("bash") ? .bash : first.hasSuffix("/sh") ? .shell : first.contains("python") ? .python : .other
        default: self = .other
        }
    }
    public var isShell: Bool { [.zsh, .bash, .shell].contains(self) }
    public var title: String { switch self { case .zsh: "Zsh"; case .bash: "Bash"; case .shell: "Shell"; case .swift: "Swift"; case .json: "JSON"; case .python: "Python"; case .markdown: "Markdown"; case .diff: "Diff"; case .other: "Code" } }
    /// What the badge reads as a whole.
    public var badge: String { isShell ? "$ \(title)" : title }
    public var copyTitle: String { isShell ? "Copy paste block" : "Copy" }
}
