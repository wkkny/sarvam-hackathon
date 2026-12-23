// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Vox",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", from: "2.3.0")
    ],
    targets: [
        .target(name: "VoxCore"),
        .executableTarget(
            name: "VoxApp",
            dependencies: ["VoxCore", "KeyboardShortcuts"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .executableTarget(name: "vox", dependencies: ["VoxCore"]),
        // Runs WAV files through the live speech and routing pipeline, without the app.
        .executableTarget(name: "voxprobe", dependencies: ["VoxCore"]),
        .testTarget(name: "VoxCoreTests", dependencies: ["VoxCore"]),
    ]
)
