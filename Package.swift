// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tallow",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "TallowCore"),
        .executableTarget(name: "Tallow", dependencies: ["TallowCore"], exclude: ["Resources"]),
        .testTarget(name: "TallowCoreTests", dependencies: ["TallowCore"]),
    ]
)
