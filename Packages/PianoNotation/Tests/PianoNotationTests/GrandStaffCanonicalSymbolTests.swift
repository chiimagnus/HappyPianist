import CoreText
import MusicCore
import Testing
@testable import PianoNotation

@Test(arguments: [
    "gClef", "noteheadBlack", "articAccentAbove", "accidentalSharp",
    "miscEyeglasses", "stringsHarmonic", "analyticsHauptstimme", "analyticsNebenstimme",
    "analyticsStartStimme", "analyticsEndStimme",
    "staffDivideArrowDown", "staffDivideArrowUp", "staffDivideArrowUpDown",
    "arrowBlackDownRight", "arrowheadWhiteUp"
])
func canonicalSMuFLNamesProduceNativeInk(name: String) throws {
    let source = ScoreWrittenPointMark(
        owner: .direction(.init(
            sourceID: .init(partID: "P1", sourceMeasureIndex: 0,
                            sourceMeasureNumberToken: "1", sourceOrdinal: 0),
            occurrenceIndex: 0)),
        sourceElementOrdinal: 0, horizontalOriginTick: 0, style: .init(),
        runs: [.symbol(name)])
    let ink = try #require(GrandStaffPointInk.make(source: source, kind: .text))
    #expect(!ink.path.isEmpty)
}

@Test(arguments: [
    ("articAccentAbove", UInt32(0xE4A0)), ("miscEyeglasses", 0xEC62),
    ("stringsHarmonic", 0xE614), ("analyticsHauptstimme", 0xE860),
    ("analyticsNebenstimme", 0xE861), ("analyticsStartStimme", 0xE862),
    ("analyticsEndStimme", 0xE863), ("staffDivideArrowDown", 0xE00B),
    ("staffDivideArrowUp", 0xE00C), ("staffDivideArrowUpDown", 0xE00D),
    ("caesuraSingleStroke", 0xE4D7), ("4stringTabClefSerif", 0xF40D)
])
func canonicalSMuFLMappingUsesThePublishedCodepoint(name: String, codepoint: UInt32) throws {
    let value = try #require(PianoNotationSMuFL.character(named: name))
    #expect(value.unicodeScalars.map(\.value) == [codepoint])
    let font = CTFontCreateWithName(PianoNotationFont.postScriptName as CFString, 64, nil)
    var character = try #require(UInt16(exactly: codepoint))
    var glyph: CGGlyph = 0
    #expect(CTFontGetGlyphsForCharacters(font, &character, &glyph, 1))
    #expect(glyph != 0)
    #expect(CTFontCreatePathForGlyph(font, glyph, nil)?.isEmpty == false)
}

@Test(arguments: [
    "", "GClef", " gClef ", "articulationAccentAbove", "pictEyeglasses",
    "uniE050", ".notdef", "notARealSMuFLGlyph",
    "accSagittalUnused1", "accSagittalUnused2", "accSagittalUnused3", "accSagittalUnused4"
])
func canonicalSMuFLUnknownOrUnmappedNamesDoNotManufactureInk(name: String) {
    #expect(PianoNotationSMuFL.character(named: name) == nil)
}
