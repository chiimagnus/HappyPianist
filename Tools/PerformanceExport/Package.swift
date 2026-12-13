// swift-tools-version: 6.2
import PackageDescription

// An offline macOS developer tool; this does not change the app's visionOS deployment target.
let package = Package(
    name: "PerformanceExport",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "../../Packages/HappyPianistCore"),
        .package(path: "../../Packages/MusicCore"),
        .package(path: "../../Packages/MusicXML"),
        .package(path: "../../Packages/PianoPerformance"),
    ],
    targets: [.executableTarget(name: "PerformanceExport", dependencies: [
        .product(name: "MusicCore", package: "MusicCore"),
        .product(name: "ScorePerformance", package: "PianoPerformance"),
        .product(name: "PianoPerformance", package: "PianoPerformance"),
        .product(name: "ScorePreparation", package: "HappyPianistCore"),
        .product(name: "RecitalAssets", package: "HappyPianistCore"),
        .product(name: "MusicXML", package: "MusicXML"),
    ])]
)
