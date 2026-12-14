// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "PianoNotation",
    platforms: [.visionOS(.v26), .macOS(.v15)],
    products: [.library(name: "PianoNotation", targets: ["PianoNotation"])],
    dependencies: [.package(path: "../MusicCore")],
    targets: [
        .target(
            name: "PianoNotation",
            dependencies: [.product(name: "MusicCore", package: "MusicCore")],
            resources: [.copy("Resources/Bravura.otf"), .copy("Resources/Bravura-OFL.txt"),
                .copy("Resources/Bravura-SMuFL.json"),
                .copy("Resources/SMuFL-Attribution.txt")]
        ),
        .testTarget(
            name: "PianoNotationTests",
            dependencies: ["PianoNotation", .product(name: "MusicCore", package: "MusicCore")]
        ),
    ]
)
