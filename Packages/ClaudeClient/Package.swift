// swift-tools-version:5.9
import PackageDescription

// A small client for the Claude Messages API with tool use and images. Foundation only.
let package = Package(
    name: "ClaudeClient",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "ClaudeClient", targets: ["ClaudeClient"])
    ],
    targets: [
        .target(name: "ClaudeClient"),
        .testTarget(name: "ClaudeClientTests", dependencies: ["ClaudeClient"])
    ]
)
