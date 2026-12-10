import MusicCore
@testable import PianoNotation
import Testing

@Test
func commonWrittenOrnamentShapesHaveDistinctMeasuredGlyphs() {
    let expected: [(ScoreWrittenOrnament, UInt32)] = [
        (.trill, 0xE566), (.mordent, 0xE56D), (.invertedMordent, 0xE56C),
        (.turn, 0xE567), (.invertedTurn, 0xE568), (.slashedTurn, 0xE569),
        (.verticalTurn, 0xE56A), (.invertedVerticalTurn, 0xE56B)
    ]
    #expect(Set(expected.map { $0.0 }) == Set(ScoreWrittenOrnament.allCases))
    #expect(Set(expected.map { $0.0.glyphToken }).count == expected.count)
    for (shape, code) in expected {
        #expect(shape.glyphToken.smuflCodePoint == code)
        let bounds = GrandStaffEngravingMetrics().bounds(for: shape.glyphToken)
        #expect((bounds?.width ?? 0) > 0)
        #expect((bounds?.height ?? 0) > 0)
    }
}
