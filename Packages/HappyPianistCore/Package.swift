// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "HappyPianistCore",
    platforms: [
        .visionOS(.v26),
    ],
    products: [
        .library(name: "Diagnostics", targets: ["Diagnostics"]),
        .library(name: "MIDI", targets: ["MIDI"]),
        .library(name: "Practice", targets: ["Practice"]),
        .library(name: "Notation", targets: ["Notation"]),
        .library(name: "Library", targets: ["Library"]),
        .library(name: "HappyPianistTestFixtures", targets: ["HappyPianistTestFixtures"]),
    ],
    dependencies: [
        .package(path: "../MusicCore"),
        .package(path: "../MusicXML"),
        .package(path: "../MIDIFile"),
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
                .product(name: "MIDIFile", package: "MIDIFile"),
                .product(name: "MusicCore", package: "MusicCore"),
                "CPianoContactQP",
                "Diagnostics",
                .product(name: "MusicXML", package: "MusicXML"),
                "MIDI",
            ]
        ),
        .target(
            name: "Notation",
            dependencies: [
                .product(name: "MusicCore", package: "MusicCore"),
            ]
        ),
        .target(
            name: "Library",
            dependencies: [
                .product(name: "MusicCore", package: "MusicCore"),
                "Diagnostics",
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
            name: "MIDITests",
            dependencies: [
                "MIDI",
                "Diagnostics",
            ]
        ),
        .testTarget(
            name: "PracticeTests",
            dependencies: [
                .product(name: "MusicCore", package: "MusicCore"),
                "Practice",
                "Diagnostics",
                .product(name: "MusicXML", package: "MusicXML"),
                "HappyPianistTestFixtures",
            ]
        ),
        .testTarget(
            name: "NotationTests",
            dependencies: [
                .product(name: "MusicCore", package: "MusicCore"),
                "Notation",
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
                "Diagnostics",
                .product(name: "MusicXML", package: "MusicXML"),
                "Practice",
                "HappyPianistTestFixtures",
            ]
        ),
    ]
)
