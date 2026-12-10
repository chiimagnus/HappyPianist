// swift-tools-version: 6.2
import PackageDescription

// An offline macOS developer tool; this does not change the app's visionOS deployment target.
let package = Package(
    name: "PerformanceExport",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(path: "../../../../Packages/HappyPianistCore"),
        .package(path: "../../../../Packages/MusicCore"),
        .package(path: "../../../../Packages/MusicXML"),
    ],
    targets: [.executableTarget(name: "PerformanceExport", dependencies: [
        .product(name: "MusicCore", package: "MusicCore"),
        .product(name: "Practice", package: "HappyPianistCore"),
        .product(name: "MusicXML", package: "MusicXML"),
        .product(name: "Diagnostics", package: "HappyPianistCore"),
    ])]
)
