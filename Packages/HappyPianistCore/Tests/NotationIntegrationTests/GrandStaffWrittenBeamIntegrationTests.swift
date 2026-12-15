import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenBeamStylesSurviveHiddenStartsCrossStaffRepeatsAndClipping() throws {
    let url = testFixtureURL("NotationFidelity/ReferenceScores/cross-measure-beam-notation.musicxml")
    let xml = try String(contentsOf: url, encoding: .utf8)
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let expander = MusicXMLStructureExpander()
    let service = GrandStaffNotationLayoutService()
    let original = try parser.parse(data: Data(xml.utf8))
    let originalExpanded = expander.expandRepeatAndEndingIfPossible(score: original)
    let originalPlan = makeTestScorePerformancePlan(from: originalExpanded)
    let originalProjection = try ScoreNotationProjection(sourceScore: original)
        .associatingPerformance(plan: originalPlan, sourceScore: original, performedScore: originalExpanded)
    let originalLayout = service.makeLayout(projection: originalProjection, measureSpans: originalExpanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 2_000, scrollTick: 0)
    let styles: [(String, String, [UInt32?])] = [
        ("#FF0000", "#0000FF", [0xFFFF0000, 0xFF0000FF]),
        ("#80FF0000", "#000000FF", [0x80FF0000, 0x000000FF]),
        ("#0000FF", "#FF0000", [0xFF0000FF, 0xFFFF0000]),
        ("#INVALID", "#FF0000", [nil, 0xFFFF0000]),
    ]
    for (primary, secondary, expected) in styles {
        let styledXML = xml.replacingOccurrences(of: "<beam number=\"1\" fan=\"accel\">begin</beam>",
            with: "<beam number=\"1\" fan=\"accel\" color=\"\(primary)\" id=\"primary-beam\">begin</beam>")
            .replacingOccurrences(of: "<beam number=\"2\">begin</beam>",
            with: "<beam number=\"2\" color=\"\(secondary)\" id=\"secondary-beam\">begin</beam>")
        let styled = try parser.parse(data: Data(styledXML.utf8))
        let expanded = expander.expandRepeatAndEndingIfPossible(score: styled)
        let plan = makeTestScorePerformancePlan(from: expanded)
        let projection = try ScoreNotationProjection(sourceScore: styled)
            .associatingPerformance(plan: plan, sourceScore: styled, performedScore: expanded)
        #expect(plan.noteEvents == originalPlan.noteEvents)
        #expect(styled.notes[0].beams != original.notes[0].beams)
        #expect(styled.notes[0].beams.map(\.colorToken) == [primary, secondary])
        #expect(styled.notes[0].beams.map(\.idToken) == ["primary-beam", "secondary-beam"])
        #expect(styled.notes.dropFirst().flatMap(\.beams).allSatisfy { $0.colorToken == nil && $0.idToken == nil })
        #expect(projection.sourceNotes[0].beams != originalProjection.sourceNotes[0].beams)
        #expect(projection.sourceNotes[0].beams.map(\.color) == expected)
        #expect(projection.sourceNotes[0].beams.map(\.idToken) == ["primary-beam", "secondary-beam"])
        #expect(expanded.notes.map(\.beams) == styled.notes.map(\.beams) + styled.notes.map(\.beams))
        let layout = service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
            viewportWidthStaffSpaces: 2_000, scrollTick: 0)
        #expect(layout.items.count == originalLayout.items.count)
        #expect(layout.beams.count == 2)
        #expect(layout.beams != originalLayout.beams)
        for beam in layout.beams {
            #expect(beam.chordIDs.count == 7)
            #expect(beam.segments.map(\.level) == [1, 2])
            #expect(beam.segments.map(\.argb) == expected)
            #expect(beam.chordIDs == originalLayout.beams.first { $0.id == beam.id }?.chordIDs)
            #expect(beam.fanSpacingByChordID == originalLayout.beams.first { $0.id == beam.id }?.fanSpacingByChordID)
        }
        let staticLayout = service.makeLayout(projection: ScoreNotationProjection(sourceNotes: projection.sourceNotes),
            measureSpans: styled.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 2_000, scrollTick: 0)
        #expect(staticLayout.beams.count == 1)
        #expect(staticLayout.beams.first?.segments.map(\.argb) == expected)
        var sawClippedBeam = false
        for item in layout.items {
            let clipped = service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
                viewportWidthStaffSpaces: 18, scrollTick: Double(item.tick))
            for beam in clipped.beams {
                let full = try #require(layout.beams.first { $0.id == beam.id })
                let visible = Set(clipped.chords.map(\.id)).intersection(full.chordIDs)
                let offscreen = Set(clipped.offscreenChords.map(\.id))
                if !visible.isEmpty && visible.count < full.chordIDs.count { sawClippedBeam = true }
                #expect(beam.chordIDs == full.chordIDs)
                #expect(beam.segments == full.segments)
                #expect(beam.fanSpacingByChordID == full.fanSpacingByChordID)
                #expect(Set(full.chordIDs).subtracting(visible).isSubset(of: offscreen))
                #expect(visible.isDisjoint(with: offscreen))
                #expect(beam.segments.allSatisfy { $0.argb == expected[$0.level - 1] })
            }
        }
        #expect(sawClippedBeam)
    }
}

@Test
func writtenBeamStylesRespectEveryLevelAndHookIdentity() throws {
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let service = GrandStaffNotationLayoutService()
    let colors: [UInt32] = [0xFFFF0000, 0xFF0000FF, 0x8000AA00, 0x000000FF, 0xFF00FF00, 0xFFFF8800, 0xFFAB00AB, 0xFF112233]
    let url = testFixtureURL("NotationFidelity/ReferenceScores/written-beam-notation.musicxml")
    let xml = try String(contentsOf: url, encoding: .utf8)
    let plainXML = xml.replacingOccurrences(of: #" color="[^"]+""#, with: "", options: .regularExpression)
    let plain = try parser.parse(data: Data(plainXML.utf8))
    let score = try parser.parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    #expect(plan.noteEvents == makeTestScorePerformancePlan(from: plain).noteEvents)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let ids = projection.sourceNotes.flatMap(\.beams).compactMap(\.idToken)
    #expect(ids.count == 16 && Set(ids).count == 16)
    #expect(score.notes.last?.beams.first?.colorToken == "#123456")
    #expect(projection.sourceNotes.last?.beams.first?.color == 0xFF123456)
    let layout = service.makeLayout(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 240, scrollTick: 0)
    let beam = try #require(layout.beams.first)
    #expect(layout.beams.count == 1)
    #expect(beam.segments.count == 9)
    for segment in beam.segments {
        if segment.hookDirection == .backward {
            #expect(segment.level == 8 && segment.argb == 0xffff8800)
        } else {
            #expect(segment.argb == colors[segment.level - 1])
        }
    }
}
