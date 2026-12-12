// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "MusicXML",
    platforms: [.visionOS(.v26), .macOS(.v15)],
    products: [.library(name: "MusicXML", targets: ["MusicXML"])],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation", from: "0.9.0"),
    ],
    targets: [
        .target(
            name: "MusicXML",
            dependencies: [
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ]
        ),
        .testTarget(
            name: "MusicXMLTests",
            dependencies: [
                "MusicXML",
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ]
        ),
    ]
)
