// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LazyClickCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "LazyClickCore", targets: ["LazyClickCore"])
    ],
    targets: [
        .target(name: "LazyClickCore"),
        .executableTarget(name: "RemoteVoiceDecode", dependencies: ["LazyClickCore"]),
        .testTarget(name: "LazyClickCoreTests", dependencies: ["LazyClickCore"])
    ]
)
