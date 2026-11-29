// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MusicNotch",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Auto-updates. build.sh copies Sparkle.framework into Contents/Frameworks.
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.1"),
    ],
    targets: [
        .executableTarget(
            name: "MusicNotch",
            dependencies: [.product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/MusicNotch",
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(
            name: "MusicNotchTests",
            dependencies: ["MusicNotch"],
            path: "Tests/MusicNotchTests"
        ),
    ]
)
