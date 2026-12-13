// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "mac-cli",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "mac", path: "Sources/mac"),
        .testTarget(name: "macTests", dependencies: ["mac"])
    ]
)
