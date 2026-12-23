// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AgentDock",
    platforms: [.macOS("15.0")],
    targets: [
        .target(name: "AgentDockShared"),
        .executableTarget(name: "AgentDock", dependencies: ["AgentDockShared"]),
        .executableTarget(name: "AgentDockHook", dependencies: ["AgentDockShared"]),
        .testTarget(name: "AgentDockTests", dependencies: ["AgentDock", "AgentDockHook", "AgentDockShared"]),
    ]
)
