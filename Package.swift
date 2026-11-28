// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LayoutFix",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LayoutFixCore"),
        .executableTarget(name: "LayoutFix", dependencies: ["LayoutFixCore"]),
        .testTarget(name: "LayoutFixCoreTests", dependencies: ["LayoutFixCore"])
    ]
)
