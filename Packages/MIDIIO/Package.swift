// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "MIDIIO",
    platforms: [.visionOS(.v26), .macOS(.v15)],
    products: [.library(name: "MIDIIO", targets: ["MIDIIO"])],
    targets: [
        .target(name: "MIDIIO"),
        .testTarget(name: "MIDIIOTests", dependencies: ["MIDIIO"]),
    ]
)
