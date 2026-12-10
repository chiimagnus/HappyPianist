import CoreText
import CryptoKit
import Foundation
@testable import PianoNotation
import Testing

@Test func bundledBravuraIsRegisteredAndContainsAllCatalogGlyphs() throws {
    let url = try #require(PianoNotationFont.resourceURL)
    let digest = SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    #expect(digest == "dca2d90c88437a701b1c2e71fa54e76f9fa41d7deee935d74dc871ea66ecfdd2")
    try PianoNotationFont.register()
    try PianoNotationFont.register()
    let font = CTFontCreateWithName(PianoNotationFont.postScriptName as CFString, 64, nil)
    #expect(CTFontCopyPostScriptName(font) as String == PianoNotationFont.postScriptName)
    let characters = GrandStaffGlyphToken.allCases.map { UniChar(truncatingIfNeeded: $0.smuflCodePoint) }
    var glyphs = Array(repeating: CGGlyph(), count: characters.count)
    #expect(CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count))
    #expect(glyphs.allSatisfy { $0 != 0 })
}

@Test func missingAndCorruptFontResourcesAreRejected() throws {
    #expect(throws: PianoNotationFont.FontError.missingResource) {
        try PianoNotationFont.registerFont(at: nil)
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("Bravura.otf")
    try Data([0, 1, 2, 3]).write(to: url)
    #expect(throws: PianoNotationFont.FontError.invalidResource) {
        try PianoNotationFont.registerFont(at: url)
    }
}
