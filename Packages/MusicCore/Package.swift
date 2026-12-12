// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "MusicCore",
    platforms: [.visionOS(.v26), .macOS(.v15)],
    products: [.library(name: "MusicCore", targets: ["MusicCore"])],
    targets: [
        .target(name: "MusicCore"),
        .testTarget(name: "MusicCoreTests", dependencies: ["MusicCore"]),
    ]
)
