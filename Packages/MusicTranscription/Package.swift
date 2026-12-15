// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "MusicTranscription",
    platforms: [.visionOS("27.2"), .macOS(.v15)],
    products: [.library(name: "MusicTranscription", targets: ["MusicTranscription"])],
    dependencies: [.package(path: "../MIDIFile"), .package(path: "../MusicCore")],
    targets: [
        .target(name: "MusicTranscription", dependencies: ["MIDIFile", "MusicCore"]),
        .testTarget(name: "MusicTranscriptionTests", dependencies: ["MusicTranscription", "MIDIFile", "MusicCore"]),
    ]
)
