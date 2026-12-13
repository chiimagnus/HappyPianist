import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func printoutControlsSuppressOnlyRequestedComponentsAcrossRepeats() throws {
    let xml = try String(contentsOf: testFixtureURL("NotationFidelity/ReferenceScores/printout-notation.musicxml"), encoding: .utf8)
    let controlXML = xml.replacingOccurrences(of: "print-dot=\"no\"", with: "print-dot=\"yes\"")
        .replacingOccurrences(of: "print-leger=\"no\"", with: "print-leger=\"yes\"")
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let source = try parser.parse(data: Data(xml.utf8))
    let control = try parser.parse(data: Data(controlXML.utf8))
    let expander = MusicXMLStructureExpander()
    let expanded = expander.expandRepeatAndEndingIfPossible(score: source)
    let expandedControl = expander.expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: expandedControl)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(source.notes.map(\.writtenRhythm) == control.notes.map(\.writtenRhythm))
    #expect(source.notes.map { $0.appearance.note.sourceAttributes.sourceValue(for: "print-dot") } == ["no", "no", nil, nil, nil])
    #expect(source.notes.map { $0.appearance.note.sourceAttributes.sourceValue(for: "print-leger") } == ["no", nil, nil, "no", "no"])
    #expect(expanded.notes.map(\.appearance) == source.notes.map(\.appearance) + source.notes.map(\.appearance))
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let controlProjection = try ScoreNotationProjection(sourceScore: control)
        .associatingPerformance(plan: controlPlan, sourceScore: control, performedScore: expandedControl)
    #expect(projection.sourceNotes.map(\.appearance) == source.notes.map { MusicXMLCoreMapping.noteAppearance($0.appearance) })
    let service = GrandStaffNotationLayoutService()
    let layout = service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 240, scrollTick: 0)
    let positive = service.makeLayout(projection: controlProjection, measureSpans: expandedControl.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 240, scrollTick: 0)
    #expect(layout.items.count == 6 && layout.rests.count == 4)
    #expect(layout.items.map(\.id) == positive.items.map(\.id))
    #expect(layout.items.map(\.staffStep) == positive.items.map(\.staffStep))
    #expect(layout.items.map(\.dotCount) == [0, 0, 0, 0, 0, 0])
    #expect(positive.items.map(\.dotCount) == [2, 0, 0, 2, 0, 0])
    #expect(layout.rests.map(\.dotCount) == [0, 0, 0, 0])
    #expect(positive.rests.map(\.dotCount) == [2, 0, 2, 0])
    let singleTicks = Set(layout.items.filter { item in
        layout.items.filter { $0.tick == item.tick }.count == 1
    }.map(\.tick))
    #expect(layout.ledgerLines.allSatisfy { !singleTicks.contains($0.tick) })
    #expect(layout.ledgerLines.count == 4)
    #expect(layout.ledgerLines.allSatisfy { $0.staffStep <= 12 })
    #expect(positive.ledgerLines.count == 10)
    #expect(layout.rests.filter(\.isMeasureRest).allSatisfy { $0.glyphToken == .restWholeLegerLine })
    #expect(layout.rests.map(\.glyphToken) == positive.rests.map(\.glyphToken))
}

@Test
func independentPrintoutControlsIncludeHiddenBodiesAcrossRepeats() throws {
    let choices: [String?] = [nil, "yes", "no"]
    func attribute(_ key: String, _ value: String?) -> String {
        value.map { " \(key)=\"\($0)\"" } ?? ""
    }
    func scoreXML(rest: Bool, attributes: String) -> String {
        let content = rest
            ? "<rest><display-step>C</display-step><display-octave>6</display-octave></rest>"
            : "<pitch><step>C</step><alter>1</alter><octave>6</octave></pitch>"
        return """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1">
        <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time>
        <clef><sign>G</sign><line>2</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <note\(attributes)>\(content)<duration>6</duration><voice>1</voice><type>quarter</type><dot/>\(rest ? "" : "<accidental>sharp</accidental>")</note>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>8</duration><voice>1</voice><type>half</type></note>
        <note><pitch><step>A</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>eighth</type></note>
        <barline location="right"><repeat direction="backward"/></barline>
        </measure></part></score-partwise>
        """
    }
    let parser = MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter)
    let expander = MusicXMLStructureExpander()
    let service = GrandStaffNotationLayoutService()
    for rest in [false, true] {
        let reference = try parser.parse(data: Data(scoreXML(rest: rest, attributes: "").utf8))
        let referenceExpanded = expander.expandRepeatAndEndingIfPossible(score: reference)
        let referenceEvents = makeTestScorePerformancePlan(from: referenceExpanded).noteEvents
        for body in choices {
            for dots in choices {
                for ledger in choices {
                    let attributes = attribute("print-object", body)
                        + attribute("print-dot", dots) + attribute("print-leger", ledger)
                    let source = try parser.parse(data: Data(scoreXML(rest: rest, attributes: attributes).utf8))
                    let expanded = expander.expandRepeatAndEndingIfPossible(score: source)
                    let plan = makeTestScorePerformancePlan(from: expanded)
                    #expect(plan.noteEvents == referenceEvents)
                    let projection = try ScoreNotationProjection(sourceScore: source)
                        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
                    let first = try #require(projection.sourceNotes.first)
                    let visits = projection.performedOccurrences.filter { $0.sourceNoteID == first.id }
                    #expect(visits.count == 2)
                    let layout = service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
                        viewportWidthStaffSpaces: 240, scrollTick: 0)
                    let bodyVisible = body != "no"
                    let dotsVisible = dots.map { $0 == "yes" } ?? bodyVisible
                    let ledgerVisible = !rest && (ledger.map { $0 == "yes" } ?? bodyVisible)
                    for visit in visits {
                        let item = layout.items.first { $0.id == visit.id.description }
                        let restItem = layout.rests.first { $0.id == visit.id.description }
                        let lines = layout.ledgerLines.filter { $0.tick == visit.writtenOnTick }
                        if rest {
                            #expect(item == nil)
                            #expect((restItem != nil) == (bodyVisible || dotsVisible))
                            #expect((restItem?.glyphToken != nil) == bodyVisible)
                            #expect((restItem?.dotCount ?? 0) == (dotsVisible ? 1 : 0))
                        } else {
                            #expect(restItem == nil)
                            #expect((item != nil) == (bodyVisible || dotsVisible || ledgerVisible))
                            #expect((item?.noteheadInk != nil) == bodyVisible)
                            #expect((item?.displayedAccidental != nil) == bodyVisible)
                            #expect((item?.chordID != nil) == bodyVisible)
                            #expect((item?.dotCount ?? 0) == (dotsVisible ? 1 : 0))
                            #expect((item?.augmentationDots.isEmpty == false) == dotsVisible)
                        }
                        #expect(lines.map(\.staffStep) == (ledgerVisible ? [10, 12] : []))
                        let owningChords = layout.chords.filter { $0.itemIDs.contains(visit.id.description) }
                        #expect(owningChords.count == (!rest && bodyVisible ? 1 : 0))
                    }
                }
            }
        }
    }
}

@Test
func visibleChordGeometryIgnoresHiddenBodiesWithExplicitComponents() throws {
    for sameChord in [true, false] {
        func scoreXML(printComponents: Bool) -> String {
            let controls = printComponents ? " print-dot=\"yes\" print-leger=\"yes\"" : ""
            let hidden = """
            <note print-object="no"\(controls)>\(sameChord ? "<chord/>" : "")
            <pitch><step>C</step><alter>1</alter><octave>6</octave></pitch>
            <duration>6</duration><voice>\(sameChord ? 1 : 2)</voice><type>quarter</type><dot/><accidental>sharp</accidental></note>
            """
            return """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>4</divisions>
            <time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
            <note><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch><duration>6</duration>
            <voice>1</voice><type>quarter</type><dot/><accidental>sharp</accidental></note>
            \(sameChord ? hidden : "")
            <note><pitch><step>G</step><octave>4</octave></pitch><duration>8</duration><voice>1</voice><type>half</type></note>
            <note><pitch><step>A</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>eighth</type></note>
            \(sameChord ? "" : "<backup><duration>16</duration></backup>" + hidden + "<forward><duration>10</duration><voice>2</voice></forward>")
            </measure></part></score-partwise>
            """
        }
        func layout(printComponents: Bool) throws -> GrandStaffNotationLayout {
            let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(scoreXML(printComponents: printComponents).utf8))
            let projection = try ScoreNotationProjection(sourceScore: score)
                .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
            return GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
                viewportWidthStaffSpaces: 240, scrollTick: 0)
        }
        let control = try layout(printComponents: false)
        let actual = try layout(printComponents: true)
        let reference = try #require(control.items.first { $0.tick == 0 })
        let visible = try #require(actual.items.first { $0.id == reference.id })
        let hidden = actual.items.filter { $0.tick == 0 && $0.id != reference.id }
        #expect(hidden.count == 1)
        #expect(hidden.allSatisfy { $0.noteheadInk == nil && $0.chordID == nil && $0.displayedAccidental == nil && $0.dotCount == 1 })
        #expect(actual.ledgerLines.filter { $0.tick == 0 }.map(\.staffStep) == [10, 12])
        #expect(actual.chords.filter { $0.tick == 0 }.map(\.stem) == control.chords.filter { $0.tick == 0 }.map(\.stem))
        #expect(actual.chords.filter { $0.tick == 0 }.map(\.itemIDs) == control.chords.filter { $0.tick == 0 }.map(\.itemIDs))
        #expect(visible.noteheadXOffset == reference.noteheadXOffset)
        #expect(visible.accidentalLayout == reference.accidentalLayout)
        #expect(visible.noteheadInk == reference.noteheadInk)
    }
}
