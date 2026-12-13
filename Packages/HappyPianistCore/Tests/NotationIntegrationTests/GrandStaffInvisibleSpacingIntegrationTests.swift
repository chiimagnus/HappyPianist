import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func invisibleSpacingReservesOnlyTheRequestedRhythmicColumnsAcrossRepeats() throws {
    let choices: [String?] = [nil, "yes", "no"]
    func attribute(_ key: String, _ value: String?) -> String {
        value.map { " \(key)=\"\($0)\"" } ?? ""
    }
    func xml(rest: Bool, body: String?, dots: String?, spacing: String?) -> String {
        let content = rest
            ? "<rest><display-step>B</display-step><display-octave>4</display-octave></rest>"
            : "<pitch><step>B</step><octave>4</octave></pitch>"
        let attrs = attribute("print-object", body) + attribute("print-dot", dots)
            + attribute("print-spacing", spacing)
        return """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1">
        <attributes><divisions>8</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
        <clef><sign>G</sign><line>2</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>eighth</type></note>
        <note\(attrs)>\(content)<duration>14</duration><voice>1</voice><type>quarter</type><dot/><dot/></note>
        <note><pitch><step>A</step><octave>4</octave></pitch><duration>14</duration><voice>1</voice><type>quarter</type><dot/><dot/></note>
        <barline location="right"><repeat direction="backward"/></barline>
        </measure></part></score-partwise>
        """
    }
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let expander = MusicXMLStructureExpander()
    let service = GrandStaffNotationLayoutService()
    for rest in [false, true] {
        let reference = try parser.parse(data: Data(xml(rest: rest, body: nil, dots: nil, spacing: nil).utf8))
        let referenceExpanded = expander.expandRepeatAndEndingIfPossible(score: reference)
        let referenceEvents = makeTestScorePerformancePlan(from: referenceExpanded).noteEvents
        for body in [nil, "yes", "no"] as [String?] {
            for dots in choices {
                var gaps: [[Double]] = []
                for spacing in choices {
                    let source = try parser.parse(data: Data(xml(rest: rest, body: body, dots: dots, spacing: spacing).utf8))
                    let performed = expander.expandRepeatAndEndingIfPossible(score: source)
                    let plan = makeTestScorePerformancePlan(from: performed)
                    #expect(plan.noteEvents == referenceEvents)
                    let projection = try ScoreNotationProjection(sourceScore: source)
                        .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
                    let layout = service.makeLayout(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure),
                        viewportWidthStaffSpaces: 240, scrollTick: 0)
                    let first = try #require(projection.sourceNotes.first)
                    let middle = try #require(projection.sourceNotes.dropFirst().first)
                    let last = try #require(projection.sourceNotes.last)
                    let starts = projection.performedOccurrences.filter { $0.sourceNoteID == first.id }
                    let middles = projection.performedOccurrences.filter { $0.sourceNoteID == middle.id }
                    let ends = projection.performedOccurrences.filter { $0.sourceNoteID == last.id }
                    #expect(starts.count == 2 && middles.count == 2 && ends.count == 2)
                    let bodyVisible = body != "no"
                    let dotVisible = dots.map { $0 == "yes" } ?? bodyVisible
                    for visit in middles {
                        let item = layout.items.first { $0.id == visit.id.description }
                        let restItem = layout.rests.first { $0.id == visit.id.description }
                        if rest {
                            #expect((restItem != nil) == (bodyVisible || dotVisible))
                            #expect((restItem?.glyphToken != nil) == bodyVisible)
                        } else {
                            #expect((item != nil) == (bodyVisible || dotVisible))
                            #expect((item?.noteheadInk != nil) == bodyVisible)
                        }
                    }
                    gaps.append(try zip(starts, ends).map { start, end in
                        let left = try #require(layout.items.first { $0.id == start.id.description })
                        let right = try #require(layout.items.first { $0.id == end.id.description })
                        return right.xPosition - left.xPosition
                    })
                }
                #expect(gaps[0] == gaps[1])
                if body != "no" || dots == "yes" {
                    #expect(gaps[1] == gaps[2])
                } else {
                    for (reserved, collapsed) in zip(gaps[1], gaps[2]) {
                        #expect(reserved > collapsed)
                    }
                }
            }
        }
    }
}
