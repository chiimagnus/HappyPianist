// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "HappyPianistCore",
    platforms: [
        .visionOS(.v26),
        .macOS(.v15),
    ],
    products: [
        .library(name: "ScorePreparation", targets: ["ScorePreparation"]),
        .library(name: "Library", targets: ["Library"]),
        .library(name: "RecitalAssets", targets: ["RecitalAssets"]),
        .library(name: "HappyPianistTestFixtures", targets: ["HappyPianistTestFixtures"]),
    ],
    dependencies: [
        .package(path: "../MusicCore"),
        .package(path: "../MusicXML"),
        .package(path: "../PianoNotation"),
        .package(path: "../PianoPerformance"),
        .package(url: "https://github.com/weichsel/ZIPFoundation", from: "0.9.0"),
    ],
    targets: [
        .target(name: "RecitalAssets"),
        .testTarget(name: "RecitalAssetsTests", dependencies: ["RecitalAssets"]),
        .target(
            name: "ScorePreparation",
            dependencies: [
                .product(name: "MusicCore", package: "MusicCore"),
                .product(name: "ScorePerformance", package: "PianoPerformance"),
                .product(name: "MusicXML", package: "MusicXML"),
            ]
        ),
        .target(
            name: "Library",
            dependencies: [
                .product(name: "MusicXML", package: "MusicXML"),
            ]
        ),
        .target(
            name: "HappyPianistTestFixtures",
            resources: [
                .copy("Resources/Fixtures"),
            ]
        ),
        .testTarget(
            name: "ScorePreparationTests",
            dependencies: [
                .product(name: "PianoPerformance", package: "PianoPerformance"),
                .product(name: "ScorePerformance", package: "PianoPerformance"),
                .product(name: "MusicCore", package: "MusicCore"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
                "ScorePreparation",
                .product(name: "MusicXML", package: "MusicXML"),
                "HappyPianistTestFixtures",
            ]
        ),
        .target(
            name: "NotationRasterTestSupport",
            path: "Tests/NotationRasterTestSupport",
            cSettings: [.unsafeFlags(["-O3"], .when(configuration: .debug))]
        ),
        .testTarget(
            name: "NotationIntegrationTests",
            dependencies: [
                .product(name: "PianoPerformance", package: "PianoPerformance"),
                .product(name: "ScorePerformance", package: "PianoPerformance"),
                .product(name: "MusicCore", package: "MusicCore"),
                .product(name: "PianoNotation", package: "PianoNotation"),
                .product(name: "MusicXML", package: "MusicXML"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
                "ScorePreparation",
                "HappyPianistTestFixtures",
                "NotationRasterTestSupport",
            ]
        ),
        .testTarget(
            name: "LibraryTests",
            dependencies: [
                "Library",
                .product(name: "MusicXML", package: "MusicXML"),
                "HappyPianistTestFixtures",
            ]
        ),
    ]
)
