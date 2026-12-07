// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "HappyPianistCore",
    platforms: [
        .visionOS(.v26),
    ],
    products: [
        .library(name: "Diagnostics", targets: ["Diagnostics"]),
        .library(name: "MusicXML", targets: ["MusicXML"]),
        .library(name: "MIDI", targets: ["MIDI"]),
        .library(name: "Practice", targets: ["Practice"]),
        .library(name: "Notation", targets: ["Notation"]),
        .library(name: "Library", targets: ["Library"]),
        .library(name: "HappyPianistTestFixtures", targets: ["HappyPianistTestFixtures"]),
    ],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation", from: "0.9.0"),
    ],
    targets: [
        .target(
            name: "Diagnostics",
            dependencies: [
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ]
        ),
        .testTarget(
            name: "DiagnosticsTests",
            dependencies: [
                "Diagnostics",
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ]
        ),
        .target(
            name: "MusicXML",
            dependencies: [
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ]
        ),
        .target(
            name: "MIDI",
            dependencies: [
                "Diagnostics",
            ]
        ),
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
                "CPianoContactQP",
                "Diagnostics",
                "MusicXML",
                "MIDI",
            ]
        ),
        .target(
            name: "Notation",
            dependencies: [
                "MusicXML",
                "Practice",
            ]
        ),
        .target(
            name: "Library",
            dependencies: [
                "Diagnostics",
                "MusicXML",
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
            name: "MusicXMLTests",
            dependencies: [
                "MusicXML",
                "HappyPianistTestFixtures",
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ]
        ),
        .testTarget(
            name: "MIDITests",
            dependencies: [
                "MIDI",
                "Diagnostics",
            ]
        ),
        .testTarget(
            name: "PracticeTests",
            dependencies: [
                "Practice",
                "Diagnostics",
                "MusicXML",
                "HappyPianistTestFixtures",
            ]
        ),
        .testTarget(
            name: "NotationTests",
            dependencies: [
                "Notation",
                "MusicXML",
                "Practice",
                "HappyPianistTestFixtures",
            ]
        ),
        .testTarget(
            name: "LibraryTests",
            dependencies: [
                "Library",
                "Diagnostics",
                "MusicXML",
                "Practice",
                "HappyPianistTestFixtures",
            ]
        ),
    ]
)
