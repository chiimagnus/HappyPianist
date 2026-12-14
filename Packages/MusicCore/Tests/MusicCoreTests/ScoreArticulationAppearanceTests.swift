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

@Test func pitchGestureIsWrittenDataWithoutAddingPlaybackArticulation() {
    let omitted = ScorePitchGestureAppearance()
    #expect(omitted.shape == nil && omitted.length == nil && omitted.lineType == nil)
    #expect(omitted != ScorePitchGestureAppearance(shape: .curved, length: .medium, lineType: .solid))
    let gesture = ScorePitchGestureAppearance(shape: .straight, length: .long,
        lineType: .dashed, dashLength: 5.5, spaceLength: 3.25)
    for written in ScoreWrittenArticulation.allCases {
        let mark = ScoreArticulationAppearance(writtenArticulation: written, pitchGesture: gesture)
        #expect(mark.pitchGesture == (written.isPitchGesture ? gesture : nil))
        #expect(!written.isPitchGesture || !written.isPause)
    }
    for playback in ScoreArticulation.allCases {
        #expect(ScoreArticulationAppearance(articulation: playback).pitchGesture == nil)
    }
}
