import Testing
@testable import MusicCore

@Test
func writtenBarlineStyleIsIndependentOfRepeatDirection() {
    let measure = ScoreMeasureOccurrenceID(
        sourceMeasureID: .init(partID: "P1", sourceMeasureIndex: 2, sourceNumberToken: "3"),
        occurrenceIndex: 1
    )

    func make(_ style: ScoreWrittenBarline.Style, _ repeatDirection: ScoreWrittenBarline.RepeatDirection?) -> ScoreWrittenBarline {
        .init(measureOccurrenceID: measure, sourceOrdinal: 1, tick: 100,
              staff: 2, location: .middle, style: style,
              color: 0x80FF0000, repeatDirection: repeatDirection)
    }

    #expect(make(.heavyLight, .forward).repeatWing == .none)
    for style in ScoreWrittenBarline.Style.allCases {
        let fact = make(style, .backward)
        #expect(fact.style == style)
        #expect(fact.repeatDirection == .backward)
        #expect(fact.measureOccurrenceID == measure)
        #expect(fact.sourceOrdinal == 1)
        #expect(fact.staff == 2)
        #expect(fact.location == .middle)
        #expect(fact.color == 0x80FF0000)
    }
}
