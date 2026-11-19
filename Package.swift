// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Caffeinate",
    platforms: [.macOS(.v13)],
    targets: [
        // Pure logic: parsing, formatting. No AppKit, fully unit-tested.
        .target(name: "CaffeinateCore"),
        // The menu bar app.
        .executableTarget(name: "Caffeinate", dependencies: ["CaffeinateCore"]),
        .testTarget(name: "CaffeinateCoreTests", dependencies: ["CaffeinateCore"]),
    ]
)
