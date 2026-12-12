// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PianoPerformance",
    platforms: [.visionOS(.v26), .macOS(.v15)],
    products: [.library(name: "ScorePerformance", targets: ["ScorePerformance"])],
    dependencies: [.package(path: "../MusicCore")],
    targets: [
        .target(name: "ScorePerformance", dependencies: [
            .product(name: "MusicCore", package: "MusicCore"),
        ]),
        .testTarget(name: "ScorePerformanceTests", dependencies: [
            "ScorePerformance",
            .product(name: "MusicCore", package: "MusicCore"),
        ]),
    ]
)
