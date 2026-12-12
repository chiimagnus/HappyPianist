import MusicCore
import Testing

@Test func otherOrnamentNamesUseTheCanonicalGlyphCatalog() {
    #expect(ScoreOrnamentGlyph(smuflName: "ornamentPrecompTrillLowerSuffix") == .precompTrillLowerSuffix)
    #expect(ScoreOrnamentGlyph(smuflName: "ornamentShake3") == .shake3)
    #expect(ScoreOrnamentGlyph(smuflName: "accidentalSharp") == nil)
    #expect(ScoreOrnamentGlyph(smuflName: "ornamentUnknown") == nil)
    #expect(ScoreOrnamentGlyph(smuflName: "") == nil)
}
