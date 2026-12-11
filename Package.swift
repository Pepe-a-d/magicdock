// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MagicDock",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MagicDock",
            path: "Sources/MagicDock"
        )
    ]
)
