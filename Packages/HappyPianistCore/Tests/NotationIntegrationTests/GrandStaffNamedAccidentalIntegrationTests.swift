import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test(arguments: ["other", "sharp"], ["accSagittal5CommaUp", "medRenNatural", "accidentalNotARealGlyph", "accSagittalUnused1"])
func namedAccidentalsReachOrdinaryAndAuxiliaryInk(value: String, name: String) throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>G</step><alter>1</alter><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
    <accidental smufl="\(name)" parentheses="yes">\(value)</accidental>
    <notations><ornaments><turn/><accidental-mark smufl="\(name)" placement="above" bracket="yes">\(value)</accidental-mark></ornaments>
    <accidental-mark smufl="\(name)" placement="below" size="cue">\(value)</accidental-mark></notations></note>
    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
    """
    func prepared(_ xml: String) throws -> (ScorePerformancePlan, ScoreNotationProjection, GrandStaffNotationLayout, MusicXMLScore) {
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
        let plan = makeTestScorePerformancePlan(from: expanded)
        let projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
        let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
            viewportWidthStaffSpaces: 1000, scrollTick: 0)
        return (plan, projection, layout, source)
    }
    let (plan, projection, layout, source) = try prepared(xml)
    let (controlPlan, _, controlLayout, _) = try prepared(xml.replacingOccurrences(of: " smufl=\"\(name)\"", with: ""))
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    let supported = ScoreNamedAccidentalGlyph(name: name) != nil
    let note = try #require(projection.sourceNotes.first)
    let nativeNote = try #require(source.notes.first)
    #expect(nativeNote.appearance.accidental.style.sourceAttributes.sourceValue(for: "smufl") == name)
    #expect(note.appearance == MusicXMLCoreMapping.noteAppearance(nativeNote.appearance))
    #expect(note.appearance.accidentalStyle.smuflName == name)
    #expect(note.performanceNotations.filter { $0.kind == .accidentalMark }.count == 2)
    #expect(layout.items.count == 2 && controlLayout.items.count == 2)
    #expect(layout.items.map(\.occurrenceID) == controlLayout.items.map(\.occurrenceID))
    #expect(layout.items.allSatisfy { ($0.accidentalLayout != nil) == supported })
    #expect(layout.marks.compactMap(\.ornamentInk).flatMap(\.accidentals).count == (supported ? 2 : 0))
    #expect(layout.marks.filter { if case .accidentalMark = $0.kind { return true }; return false }.count == (supported ? 2 : 0))
    #expect(projection.fallbacks.count == (supported ? 0 : 3))
    if supported {
        let named = try #require(ScoreNamedAccidentalGlyph(name: name))
        #expect(layout.items.allSatisfy { $0.displayedAccidental?.written == .named(named) && $0.displayedAccidental?.ink.glyphName == name })
        let attached = layout.marks.compactMap(\.ornamentInk).flatMap(\.accidentals).map(\.ink)
        let standalone = layout.marks.compactMap { mark -> GrandStaffAccidentalMarkInk? in
            if case let .accidentalMark(ink) = mark.kind { return ink }; return nil
        }
        #expect((attached + standalone).allSatisfy { $0.appearance.accidental == .named(named) && $0.glyphInk.glyphName == name })
        #expect(layout.items.map(\.accidentalLayout?.xOffsetStaffSpaces) != controlLayout.items.map(\.accidentalLayout?.xOffsetStaffSpaces))
    } else {
        #expect(projection.fallbacks.allSatisfy { $0.sourceKindToken == name && $0.placeholderPolicy == .omit })
    }
}
