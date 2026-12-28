// The helper on HubMachine. It exits when its work is done; it is never a background service.
import Foundation
import HubvessaCore

let args = Array(CommandLine.arguments.dropFirst())
do {
    if args.first == "--self-check" { Task.detached { let s = await SelfCheck.hub(); print(SelfCheck.report(s)); exit(s.allSatisfy(\.ok) ? 0 : 1) }; dispatchMain() }
    else if args.first == "serve" { try Service(MessageStore(MessageStore.home())).serve() }
    else { print(try ShellCommands.run(args, store: { try MessageStore(MessageStore.home()) })) }
} catch { FileHandle.standardError.write(Data("hubvessactl: \(error.localizedDescription)\n".utf8)); exit(1) }
