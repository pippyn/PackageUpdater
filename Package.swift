// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "PackageUpdater",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "UpdaterCore"),
        .executableTarget(name: "PackageUpdater", dependencies: ["UpdaterCore"]),
        .testTarget(name: "UpdaterCoreTests", dependencies: ["UpdaterCore"]),
    ],
    swiftLanguageModes: [.v5]
)
