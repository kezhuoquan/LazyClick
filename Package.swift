// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LazyClick",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "LazyClick", targets: ["LazyClick"]),
        .library(name: "LazyClickCore", targets: ["LazyClickCore"]),
        .executable(name: "RemoteVoiceDecode", targets: ["RemoteVoiceDecode"]),
        .executable(name: "LazyClickMicFeed", targets: ["LazyClickMicFeed"]),
    ],
    targets: [
        .executableTarget(
            name: "LazyClick",
            dependencies: ["LazyClickCore", "CLazyClickTouch"],
            path: "LazyClick",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                .enableUpcomingFeature("InferIsolatedConformances"),
                .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            ]
        ),
        .target(
            name: "CLazyClickTouch",
            path: "Sources/CLazyClickTouch",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedFramework("CoreFoundation"),
            ]
        ),
        .target(
            name: "LazyClickCore",
            path: "LazyClickCore/Sources/LazyClickCore"
        ),
        .target(
            name: "CMicRing",
            path: "Mic/Shared",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "LazyClickMicFeed",
            dependencies: ["LazyClickCore", "CMicRing"],
            path: "Mic/Feed"
        ),
        .executableTarget(
            name: "RemoteVoiceDecode",
            dependencies: ["LazyClickCore"],
            path: "LazyClickCore/Sources/RemoteVoiceDecode"
        ),
        .testTarget(
            name: "LazyClickCoreTests",
            dependencies: ["LazyClickCore"],
            path: "LazyClickCore/Tests/LazyClickCoreTests",
            resources: [.process("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
