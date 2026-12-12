import Foundation
import MusicCore
import ScorePerformance
@testable import MusicXML
@testable import Practice
@testable import HappyPianistAVP
import Testing

@Test
func despacitoFixtureBuildsGuidesWithGapAndRetrigger() throws {
    let fixtureURL = testFixtureURL("DESPACITOHighlightRegression.musicxml")

    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: fixtureURL)
    let expressivity = MusicXMLExpressivityOptions()
    let plan = makeTestScorePerformancePlan(from: score, expressivity: expressivity)
    let guides = PianoHighlightGuideBuilderService().buildGuides(plan: plan)

    let c4Triggers = guides.filter { guide in
        guide.kind == .trigger && guide.triggeredNotes.contains(where: { $0.midiNote == 60 })
    }
    #expect(c4Triggers.count == 2)
    #expect(Set(c4Triggers.map(\.tick)) == [0, ScoreTimebase.ticksPerQuarter * 3 / 2])

    let gapOrRelease = guides.first { guide in
        guide.tick == ScoreTimebase.ticksPerQuarter && (guide.kind == .gap || guide.kind == .release)
    }
    #expect(gapOrRelease?.releasedMIDINotes.contains(60) == true)
    #expect(gapOrRelease?.highlightedMIDINotes.contains(60) == false)

    let chordTrigger = guides.first { guide in
        guide.kind == .trigger && guide.tick == ScoreTimebase.ticksPerQuarter * 3 / 2
    }
    #expect(chordTrigger?.highlightedMIDINotes == [60, 64])

    let g4Triggers = guides.filter { guide in
        guide.kind == .trigger && guide.triggeredNotes.contains(where: { $0.midiNote == 67 })
    }
    #expect(g4Triggers.count == 1)
}
