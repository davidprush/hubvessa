// Stage 4: the five roles from the locked roles diagram. They describe work that already happens; they are not new bots.
import Foundation

public struct Role: Identifiable, Equatable, Sendable {
    public var name, about, maps, detail: String
    public var id: String { name }
    public init(_ name: String, _ about: String, _ maps: String, _ detail: String) { self.name = name; self.about = about; self.maps = maps; self.detail = detail }
}

public enum Roles {
    public static let all: [Role] = [
        Role("CHIEF", "The only bot you talk to. Routes, never builds.", HubNames.bot, "You talk to \(HubNames.bot). It routes work to the right builder and does not build the apps itself."),
        Role("OPS", "The manager: board, standup, playbook.", "\(HubNames.bot), with the roadmap and daily plan", "The roadmap is the board, the daily checklist is the standup, and the shared skills and templates are the playbook. No separate OPS bot exists today."),
        Role("CHECKER", "Proof before \"done\".", "Independent check on \(HubNames.machine)", "A build is checked independently on \(HubNames.machine) before it goes to you for a desk soak. A pass needs evidence, not a claim."),
        Role("SPECIALIST", "One domain, its own memory. Does the work.", "One fresh builder bot per app", "Each app gets its own dedicated builder, such as the builder for one notes app or one calendar app. Builders stay on their own app."),
        Role("MISC", "Side questions and one-off requests. Keeps the specialists clean.", HubNames.bot, "Side questions and one-off requests go to \(HubNames.bot), so builders are not pulled off their app."),
    ]
    /// How a request moves through the roles.
    public static let flow: [(who: String, what: String)] = [
        ("You", "ask in Hub Messages"), ("CHIEF · \(HubNames.bot)", "routes the request"), ("SPECIALIST · builder", "builds its own app"),
        ("CHECKER · independent", "proof before done"), ("You", "desk soak and decision"),
    ]
    public static let notes = ["OPS keeps the board, standup and playbook current.", "MISC takes side requests away from builders.", "A failed check goes back to the builder with evidence."]
    public static var limits: String { "Roles are a way to describe work that already happens. They are not new bots. Guardrails still apply: your confirmations stay as you set them, changes that write wait for your approval, and no local models ever run on \(HubNames.machine)." }
}

/// Guardrails shown in Planning. Each one says what it protects.
public struct Guardrail: Identifiable, Equatable, Sendable {
    public var name, detail, state: String
    public var id: String { name }
    public init(_ n: String, _ d: String, _ s: String) { name = n; detail = d; state = s }
}
public enum Guardrails {
    public static let all: [Guardrail] = [
        Guardrail("Changes that write wait for your approval", "A proposed edit to the roadmap or a plan is only a proposal. It is written when you press Approve, and never before.", "waits for you"),
        Guardrail("Rejected or unanswered proposals write nothing", "Rejecting a proposal, or leaving it, leaves the stored roadmap and plans exactly as they were.", "unchanged"),
        Guardrail("Your confirmations stay as you set them", "Hubvessa does not add, remove or skip a confirmation you set.", "as you set them"),
        Guardrail("No local models ever run on \(HubNames.machine)", "The hard rule. Hubvessa has no model and runs none.", "none"),
        Guardrail("Rules stay read-only", "Rules change only when you say so. Nothing in this app can change them.", "read-only"),
        Guardrail("Skills stay read-only", "A skill changes only when you say so. A proposed change waits for you.", "read-only"),
        Guardrail("History stays append-only", "History entries are never edited or deleted from here.", "append-only"),
        Guardrail("A changed file is not overwritten", "If the roadmap or plan changed after a proposal was made, approving it writes nothing and asks for a new proposal.", "checked"),
    ]
}

/// MCP connections shown in the app. Nothing here contacts an outside service or reads a credential.
public struct Connection: Identifiable, Equatable, Sendable {
    public enum Reach: String, Sendable { case reads, writesWithApproval = "writes only with approval", notConnected = "not connected" }
    public var name, what, state, detail: String, reach: Reach
    public var id: String { name }
    public init(_ n: String, _ w: String, _ s: String, _ d: String, _ r: Reach) { name = n; what = w; state = s; detail = d; reach = r }
}
public enum Connections {
    /// online: whether the app's own link to HubMachine is up. helper: whether HubMachine's helper knows stage 4.
    public static func all(online: Bool, link: String, helper: Bool) -> [Connection] {
        [
            Connection("\(HubNames.machine) messages", "Threads, replies and attachments between you and \(HubNames.bot)", online ? "connected" : "not connected", "The app's own link to \(HubNames.machine): \(link). Sending a message is the one write you make yourself, with Send.", .reads),
            Connection("\(HubNames.machine) hub files", "Roadmap, plans, history, files, rules and skills", online ? "connected · read-only" : "not connected", "Read-only requests. This connection cannot change the hub.", .reads),
            Connection("Planning proposals", "Propose an edit, then approve or reject it", !online ? "not connected" : helper ? "connected · writes only with approval" : "needs the updated helper on \(HubNames.machine)", "A proposal is kept beside the hub. The roadmap or plan is written only when you press Approve.", .writesWithApproval),
            Connection("Outside MCP services", "Any MCP server outside \(HubNames.machine)", "not connected", "Not connected: showing a live outside service would need credentials or contacting it. Hubvessa does not contact outside services.", .notConnected),
            Connection("Desk Macs", "The desk Macs", "not connected", "Hubvessa does not install or connect anything on the desk Macs.", .notConnected),
        ]
    }
}
