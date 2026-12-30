// The Scripts section inside Knowledge: lists .zsh and .sh files in hub/scripts/ with syntax-highlighted preview, Copy, and Send to Terminal.
import SwiftUI
import HubvessaCore

struct ScriptsPick { var chosen: String?, query = "" }

extension AppModel {
    var scripts: [HubScript] {
        let w = Words(scriptsPick.query)
        return (records?.scripts ?? []).filter { s in
            w.isEmpty || w.areIn("\(s.name)\n\(s.path)\n\(s.body)")
        }
    }
    var script: HubScript? { scripts.first { $0.id == scriptsPick.chosen } ?? scripts.first }
}

struct ScriptsSide: View {
    @ObservedObject var m: AppModel
    var body: some View {
        SideList() {
            Head("SCRIPTS")
            if m.scripts.isEmpty {
                Note("No scripts found", .muted)
            } else {
                ForEach(m.scripts) { s in
                    SideRow(lit: m.script?.id == s.id) { m.scriptsPick.chosen = s.id } _:{
                        Dot(.cyan)
                        Name(s.name)
                        Spacer(minLength: 4)
                        Note(s.language.title, .muted)
                    }.copyLink(m, DeepLink.knowledge("scripts", s.name))
                }
            }
        }
    }
}

struct ScriptsStrip: View {
    @ObservedObject var m: AppModel
    var body: some View {
        Pill(.cyan, "HUB/SCRIPTS"); Pill(.plain, "STAGED · NEVER AUTO-RUN")
        Spacer()
        Field("Search scripts…", $m.scriptsPick.query, mono: false).frame(width: 180)
        Btn("Copy") {
            if let s = m.script { Clip.copy(s.body); m.say("Copied \(s.name)") }
        }.disabled(m.script == nil)
        Btn("Send to Terminal", .primary) {
            if let s = m.script { m.sendToTerminal(CodeBlock(s.language, s.body), from: s) }
        }.disabled(m.script == nil)
    }
}

struct ScriptsTab: View {
    @ObservedObject var m: AppModel
    var body: some View {
        if m.records?.scripts.isEmpty != false {
            Panel("SCRIPTS", "hub/scripts", fill: true) {
                Waiting(m: m, title: "No scripts on \(HubNames.machine) yet", text: "Add .zsh or .sh files to hub/scripts. They appear here with Copy and Send to Terminal.")
            }
        } else {
            Halves("scripts", 0.34) {
                Panel("SCRIPTS", "\(m.scripts.count) files", fill: true) {
                    if m.scripts.isEmpty {
                        Vacant("No matches", "Every word has to be in the script.")
                    } else {
                        Rows([Col("Script", 2.0), Col("Shell", 0.7)], m.scripts, chosen: m.script?.id) { m.scriptsPick.chosen = $0.id } cells: {
                            [.name($0.name), .text($0.language.title)]
                        }.links(m) { DeepLink.knowledge("scripts", $0.name) }
                    }
                }
            } right: {
                if let s = m.script {
                    Panel("SELECTED", s.name) {
                        Pair("Path", s.path)
                        Pair("Shell", s.language.title)
                        Pair("SHA-256", String(s.sha256.prefix(16)))
                    }
                    Panel("PREVIEW", "staged into Terminal Drawer, never auto-run", fill: true) {
                        ScrollView {
                            CodeCard(block: CodeBlock(s.language, s.body))
                                .environment(\.handoff, Handoff(model: m, script: s))
                        }
                    }.copyLink(m, DeepLink.knowledge("scripts", s.name))
                } else {
                    Panel("PREVIEW", "", fill: true) {
                        Vacant("Select a script", "Choose a .zsh or .sh file on the left to inspect, copy, or stage it.")
                    }
                }
            }
        }
    }
}
