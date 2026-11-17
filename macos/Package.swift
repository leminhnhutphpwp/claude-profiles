// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ClaudeProfiles",
    platforms: [.macOS(.v13)],
    targets: [
        // Profile discovery, process detection, session scan and import. No UI.
        .target(name: "ProfilesCore"),
        // SwiftUI window + `--check` command line mode.
        .executableTarget(name: "ClaudeProfiles", dependencies: ["ProfilesCore"]),
    ]
)
