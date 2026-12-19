// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PianoPerformance",
    platforms: [.visionOS(.v26), .macOS(.v15)],
    products: [
        .library(name: "ScorePerformance", targets: ["ScorePerformance"]),
        .library(name: "PianoPerformance", targets: ["PianoPerformance"]),
    ],
    dependencies: [.package(path: "../MusicCore")],
    targets: [
        .target(
            name: "CPianoContactQP",
            exclude: ["Vendor"],
            sources: ["Guard.c", "Compiled"],
            publicHeadersPath: "include",
            cSettings: [
                .define("PROFILING"),
                .headerSearchPath("Vendor/include"),
                .headerSearchPath("Vendor/codegen"),
            ]
        ),
        .target(name: "PianoPerformance", dependencies: [
            "ScorePerformance", "CPianoContactQP",
            .product(name: "MusicCore", package: "MusicCore"),
        ]),
        .testTarget(name: "PianoPerformanceTests", dependencies: [
            "PianoPerformance", "ScorePerformance",
            .product(name: "MusicCore", package: "MusicCore"),
        ], resources: [.copy("Resources/PianoFullSurface")]),
        .target(name: "ScorePerformance", dependencies: [
            .product(name: "MusicCore", package: "MusicCore"),
        ]),
        .testTarget(name: "ScorePerformanceTests", dependencies: [
            "ScorePerformance",
            .product(name: "MusicCore", package: "MusicCore"),
        ]),
    ]
)
