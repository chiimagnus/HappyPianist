import MusicCore
@testable import PianoNotation
import Testing

@Test
func writtenOrnamentShapesHaveDistinctMeasuredGlyphs() {
    let expected: [(ScoreWrittenOrnament, UInt32)] = [
        (.trill, 0xE566), (.mordent, 0xE56D), (.invertedMordent, 0xE56C),
        (.turn, 0xE567), (.invertedTurn, 0xE568), (.slashedTurn, 0xE569),
        (.verticalTurn, 0xE56A), (.invertedVerticalTurn, 0xE56B),
        (.tremblement, 0xE56E),
        (.haydn, 0xE56F),
        (.shake3, 0xE582),
        (.shakeMuffat1, 0xE584),
        (.schleifer, 0xE587),
        (.pinceCouperin, 0xE588),
        (.tremblementCouperin, 0xE589),
        (.precompSlide, 0xE5B0),
        (.precompDescendingSlide, 0xE5B1),
        (.precompAppoggTrill, 0xE5B2),
        (.precompAppoggTrillSuffix, 0xE5B3),
        (.precompTurnTrillDAnglebert, 0xE5B4),
        (.precompSlideTrillDAnglebert, 0xE5B5),
        (.precompSlideTrillMarpurg, 0xE5B6),
        (.precompTurnTrillBach, 0xE5B7),
        (.precompSlideTrillBach, 0xE5B8),
        (.precompSlideTrillMuffat, 0xE5B9),
        (.precompSlideTrillSuffixMuffat, 0xE5BA),
        (.precompTrillSuffixDandrieu, 0xE5BB),
        (.precompPortDeVoixMordent, 0xE5BC),
        (.precompTrillWithMordent, 0xE5BD),
        (.precompCadence, 0xE5BE),
        (.precompCadenceWithTurn, 0xE5BF),
        (.precompDoubleCadenceLowerPrefix, 0xE5C0),
        (.precompCadenceUpperPrefix, 0xE5C1),
        (.precompCadenceUpperPrefixTurn, 0xE5C2),
        (.precompDoubleCadenceUpperPrefix, 0xE5C3),
        (.precompDoubleCadenceUpperPrefixTurn, 0xE5C4),
        (.precompMordentRelease, 0xE5C5),
        (.precompMordentUpperPrefix, 0xE5C6),
        (.precompInvertedMordentUpperPrefix, 0xE5C7),
        (.precompTrillLowerSuffix, 0xE5C8),
    ]
    #expect(Set(expected.map { $0.0 }) == Set(ScoreWrittenOrnament.allCases))
    #expect(Set(expected.map { $0.0.glyphToken }).count == expected.count)
    for (shape, code) in expected {
        #expect(shape.glyphToken.smuflCodePoint == code)
        #expect(ScoreWrittenOrnament(smuflName: shape.glyphToken.rawValue) == shape)
        let bounds = GrandStaffEngravingMetrics().bounds(for: shape.glyphToken)
        #expect((bounds?.width ?? 0) > 0)
        #expect((bounds?.height ?? 0) > 0)
    }
}
