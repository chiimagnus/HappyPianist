// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "HappyPianistCore",
    platforms: [
        .visionOS(.v26),
        .macOS(.v15),
    ],
    products: [
        .library(name: "Practice", targets: ["Practice"]),
        .library(name: "Library", targets: ["Library"]),
        .library(name: "HappyPianistTestFixtures", targets: ["HappyPianistTestFixtures"]),
    ],
    dependencies: [
        .package(path: "../MusicCore"),
        .package(path: "../MusicXML"),
        .package(path: "../MIDIFile"),
        .package(path: "../PianoNotation"),
        .package(path: "../PianoPerformance"),
        .package(url: "https://github.com/weichsel/ZIPFoundation", from: "0.9.0"),
    ],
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
        .target(
            name: "Practice",
            dependencies: [
                .product(name: "MIDIFile", package: "MIDIFile"),
                .product(name: "MusicCore", package: "MusicCore"),
                .product(name: "ScorePerformance", package: "PianoPerformance"),
                "CPianoContactQP",
                .product(name: "MusicXML", package: "MusicXML"),
            ]
        ),
        .target(
            name: "Library",
            dependencies: [
                .product(name: "MusicCore", package: "MusicCore"),
                .product(name: "MusicXML", package: "MusicXML"),
                "Practice",
            ]
        ),
        .target(
            name: "HappyPianistTestFixtures",
            resources: [
                .copy("Resources/Fixtures"),
            ]
        ),
        .testTarget(
            name: "PracticeTests",
            dependencies: [
                .product(name: "ScorePerformance", package: "PianoPerformance"),
                .product(name: "MusicCore", package: "MusicCore"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
                "Practice",
                .product(name: "MusicXML", package: "MusicXML"),
                "HappyPianistTestFixtures",
            ]
        ),
        .testTarget(
            name: "NotationIntegrationTests",
            dependencies: [
                .product(name: "ScorePerformance", package: "PianoPerformance"),
                .product(name: "MusicCore", package: "MusicCore"),
                .product(name: "PianoNotation", package: "PianoNotation"),
                .product(name: "MusicXML", package: "MusicXML"),
                "Practice",
                "HappyPianistTestFixtures",
            ]
        ),
        .testTarget(
            name: "LibraryTests",
            dependencies: [
                .product(name: "MusicCore", package: "MusicCore"),
                "Library",
                .product(name: "MusicXML", package: "MusicXML"),
                "Practice",
                "HappyPianistTestFixtures",
            ]
        ),
    ]
)
