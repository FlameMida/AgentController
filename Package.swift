// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "AgentController",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "AgentController",
            path: "Sources/AgentController"
        ),
    ]
)
