import MusicCore
import Testing

@Test func writtenArticulationKeepsItsMusicalShapeAndPresentation() {
    for written in ScoreWrittenArticulation.allCases {
        for placement: ScorePlacement? in [nil, .above, .below] {
            for visible in [true, false] {
                let style = ScoreWrittenStyle(position: .init(defaultX: 4), color: 0xFF123456, placement: placement)
                let sign = ScoreArticulationAppearance(writtenArticulation: written, style: style,
                    isPrintObjectVisible: visible)
                #expect(sign.writtenArticulation == written)
                #expect(sign.style == style)
                #expect(sign.isPrintObjectVisible == visible)
                #expect(sign.style.placement == placement)
            }
        }
    }
    for articulation in ScoreArticulation.allCases {
        #expect(ScoreArticulationAppearance(articulation: articulation).writtenArticulation != nil)
    }
}
