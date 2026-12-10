import CoreText
import MusicCore

/// One measured glyph and its editorial enclosures for ordinary and auxiliary accidentals.
struct GrandStaffAccidentalInk: Equatable, Sendable {
    let glyph: String
    let glyphName: String
    let enclosures: [GrandStaffGlyphEnclosure]
    let enclosed: GrandStaffEnclosedGlyph

    var bounds: GrandStaffGlyphBounds { enclosed.bounds }

    init?(_ written: ScoreWrittenAccidental, enclosures: [GrandStaffGlyphEnclosure], metrics: GrandStaffEngravingMetrics) {
        guard let glyph = written.glyph else { return nil }
        let name: String
        let base: GrandStaffGlyphBounds?
        switch written {
        case let .standard(kind):
            guard let token = kind.glyphToken else { return nil }
            name = token.rawValue
            base = metrics.bounds(for: token)
        case let .named(named):
            name = named.name
            if let token = GrandStaffGlyphToken(rawValue: name) {
                base = metrics.bounds(for: token)
            } else {
                base = Self.namedBounds[named]
            }
        }
        guard let base else { return nil }
        self.glyph = glyph
        self.glyphName = name
        self.enclosures = enclosures
        self.enclosed = metrics.enclosing(base, with: enclosures)
    }

    // Measured from the bundled face once, in the same staff-space units as the catalog.
    private static let namedBounds: [ScoreNamedAccidentalGlyph: GrandStaffGlyphBounds] = {
        guard (try? PianoNotationFont.register()) != nil else { return [:] }
        let font = CTFontCreateWithName(PianoNotationFont.postScriptName as CFString, 4, nil)
        return Dictionary(uniqueKeysWithValues: ScoreNamedAccidentalGlyph.allCases.compactMap { named in
            guard GrandStaffGlyphToken(rawValue: named.name) == nil,
                  let scalar = UnicodeScalar(named.codePoint) else { return nil }
            let characters = Array(String(scalar).utf16)
            guard characters.count == 1 else { return nil }
            var glyph = CGGlyph()
            guard CTFontGetGlyphsForCharacters(font, characters, &glyph, 1), glyph != 0 else { return nil }
            var advance = CGSize.zero
            CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
            let rect = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1)
            guard !rect.isEmpty else { return nil }
            return (named, GrandStaffGlyphBounds(minX: rect.minX - advance.width / 2, minY: rect.minY,
                maxX: rect.maxX - advance.width / 2, maxY: rect.maxY))
        })
    }()
}
