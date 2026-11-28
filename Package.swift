// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MusicNotch",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "MusicNotch",
            path: "Sources/MusicNotch"
        ),
        .testTarget(
            name: "MusicNotchTests",
            dependencies: ["MusicNotch"],
            path: "Tests/MusicNotchTests"
        ),
    ]
)
