// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "TickBar",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "CMultitouch"),
        .executableTarget(name: "TickBar", dependencies: ["CMultitouch"]),
        .testTarget(name: "TickBarTests", dependencies: ["TickBar"]),
    ],
    swiftLanguageModes: [.v5]
)
