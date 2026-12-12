// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "MIDIFile",
    platforms: [.visionOS(.v26), .macOS(.v15)],
    products: [.library(name: "MIDIFile", targets: ["MIDIFile"])],
    targets: [
        .target(name: "MIDIFile"),
        .testTarget(name: "MIDIFileTests", dependencies: ["MIDIFile"]),
    ]
)
