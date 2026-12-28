// The short guides every hub carries in hub/guides, so a bot or a person finds out how the hub works on the hub itself.
import Foundation

public enum HubGuides {
    public static func files() -> [(String, String)] { [("hub/guides/coordinator.md", coordinator), ("hub/guides/ways-in.md", ways), ("hub/guides/moving-the-hub.md", moving)] }
    static var coordinator: String { """
        # Guide for the Coordinator

        A hub has one Coordinator. The owner writes to it, and it brings in the other bots.

        ## At the start
        1. Report every active bot with its name, what it does and the role you suggest. The owner confirms or changes the roles.
        2. Read the inbox. Looking does not mark a message as read; mark it when you act on it.
        3. Read hub/rules/rules.md and the habits the owner turned on.

        ## For each new project
        1. Say the goal, the problem and the limits back, with one sentence that says when it is done. Wait until the owner agrees.
        2. Give the work to one bot and say so with an activity.
        3. Record each check with its proof. What was not opened or run is recorded as not checked, with the reason.
        4. The owner finishes the project.

        ## Never
        - Send, publish, delete, install or spend without a yes from the owner.
        - Run a language model on the hub's Mac.
        - Call something done that was not checked.

        """ }
    static var ways: String { """
        # How bots reach the hub

        ## A. The hub connector
        A bot gets one address and one key of its own. It can read and answer messages, report bots and record checks. It can't run commands, read other files of the Mac or change settings. The connector listens on this Mac and on its Tailscale address only, never on the open network.

        ## B. The full shell
        A bot logs in over SSH and can do whatever this account can do. It is off on a new hub. The owner turns it on in Settings, Hub & Bots, and adds one public key for each bot. Keys that were there before are never changed.

        ## Taking access back
        Remove the bot's key in Settings, Hub & Bots. It stops working at once.

        """ }
    static var moving: String { """
        # Moving the hub

        1. Open Settings, Hub & Bots, and choose Move hub. Pick the other Mac.
        2. Hubvessa pauses the hub, copies it, and compares the SHA-256 of every file on both Macs.
        3. Only then does the other Mac become the hub. This copy stays, read-only, for 14 days unless you chose otherwise.
        4. Bots are given the new address. Their keys keep working.

        If anything stops half way, Hubvessa finishes the move or goes back to the old hub. Two hubs are never in use at once.

        """ }
}
