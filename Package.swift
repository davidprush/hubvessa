// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Hubvessa",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "HubvessaCore", targets: ["HubvessaCore"]),
        .executable(name: "Hubvessa", targets: ["HubvessaApp"]),
        .executable(name: "hubvessactl", targets: ["hubvessactl"]),
    ],
    targets: [
        // The message store, the service that runs on HubMachine, and the link to it. No windows and no model.
        .target(name: "HubvessaCore", linkerSettings: [.linkedLibrary("sqlite3")]),
        .target(name: "HubvessaUI", dependencies: ["HubvessaCore"]),
        .executableTarget(name: "HubvessaApp", dependencies: ["HubvessaCore", "HubvessaUI"]),
        // The helper that keeps the messages on HubMachine.
        .executableTarget(name: "hubvessactl", dependencies: ["HubvessaCore"]),
        .testTarget(name: "HubvessaTests", dependencies: ["HubvessaCore", "HubvessaUI", "HubvessaApp", "hubvessactl"]),
    ]
)
