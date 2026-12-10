import CoreText
import MusicCore
@testable import PianoNotation
import Testing

@Test func everyNamedAccidentalUsesTheBundledFontAndSharedEnclosureBounds() throws {
    try PianoNotationFont.register()
    let font = CTFontCreateWithName(PianoNotationFont.postScriptName as CFString, 4, nil)
    let metrics = GrandStaffEngravingMetrics()
    for named in ScoreNamedAccidentalGlyph.allCases {
        let glyph = String(try #require(UnicodeScalar(named.codePoint)))
        var identifier = CGGlyph()
        #expect(CTFontGetGlyphsForCharacters(font, Array(glyph.utf16), &identifier, 1))
        var advance = CGSize.zero
        CTFontGetAdvancesForGlyphs(font, .horizontal, &identifier, &advance, 1)
        let rect = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &identifier, nil, 1)
        let ink = try #require(GrandStaffAccidentalInk(.named(named), enclosures: [], metrics: metrics))
        #expect(ink.glyph == glyph && ink.glyphName == named.name)
        #expect(abs(ink.bounds.minX - (rect.minX - advance.width / 2)) < 0.003)
        #expect(abs(ink.bounds.maxX - (rect.maxX - advance.width / 2)) < 0.003)
        #expect(abs(ink.bounds.minY - rect.minY) < 0.003)
        #expect(abs(ink.bounds.maxY - rect.maxY) < 0.003)
        for enclosures: [GrandStaffGlyphEnclosure] in [[.accidentalParentheses], [.accidentalBrackets], [.accidentalParentheses, .accidentalBrackets]] {
            let enclosed = try #require(GrandStaffAccidentalInk(.named(named), enclosures: enclosures, metrics: metrics))
            #expect(enclosed.enclosed == metrics.enclosing(ink.bounds, with: enclosures))
            #expect(enclosed.bounds.minX < ink.bounds.minX && enclosed.bounds.maxX > ink.bounds.maxX)
        }
    }
    for kind in ScoreAccidentalKind.allCases where kind != .unsupported {
        let token = try #require(kind.glyphToken)
        let standard = try #require(GrandStaffAccidentalInk(.standard(kind), enclosures: [], metrics: metrics))
        #expect(standard.bounds == metrics.bounds(for: token))
        let named = try #require(ScoreNamedAccidentalGlyph(name: token.rawValue))
        #expect(standard == GrandStaffAccidentalInk(.named(named), enclosures: [], metrics: metrics))
    }
}
