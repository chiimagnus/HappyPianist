import Testing
@testable import MusicCore

@Test
func writtenBarlineStyleIsIndependentOfRepeatDirection() {
    let measure = ScoreMeasureOccurrenceID(
        sourceMeasureID: .init(partID: "P1", sourceMeasureIndex: 2, sourceNumberToken: "3"),
        occurrenceIndex: 1
    )

    func make(_ style: String?, _ repeatDirection: ScoreWrittenBarline.RepeatDirection?) -> ScoreWrittenBarline {
        .init(measureOccurrenceID: measure, sourceOrdinal: 1, tick: 100,
              staff: 2, locationToken: "middle", styleToken: style,
              colorToken: "#80FF0000", repeatDirection: repeatDirection)
    }

    #expect(make(nil, nil).style == .regular)
    #expect(make(nil, .forward).repeatWing == .none)
    #expect(make(nil, .forward).style == .heavyLight)
    #expect(make(nil, .backward).style == .lightHeavy)
    for style in ScoreWrittenBarline.Style.allCases {
        let fact = make(style.rawValue, .backward)
        #expect(fact.style == style)
        #expect(fact.repeatDirection == .backward)
        #expect(fact.measureOccurrenceID == measure)
        #expect(fact.sourceOrdinal == 1)
        #expect(fact.staff == 2)
        #expect(fact.locationToken == "middle")
        #expect(fact.colorToken == "#80FF0000")
    }
}
