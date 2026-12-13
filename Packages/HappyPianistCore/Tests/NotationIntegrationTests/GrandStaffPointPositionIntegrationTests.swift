import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test
func writtenPointPositionsRespectNoteAndStaffOriginsAcrossRepeats() throws {
    let metrics = GrandStaffEngravingMetrics()
    let service = GrandStaffNotationLayoutService()
    for staff in [1, 2] {
        for side in ["above", "below"] {
            for rest in [false, true] {
                func snapshot(_ attributes: String, auxiliary: Bool = false) throws -> (ScorePerformancePlan, GrandStaffNotationLayout) {
                    let placement = " placement=\"\(side)\""
                    let bodies = [
                        "<fermata type=\"\(side == "above" ? "upright" : "inverted")\" \(attributes)>double-angled</fermata>",
                        "<articulations><accent\(placement) \(attributes)/></articulations>",
                        "<articulations><breath-mark\(placement) \(attributes)>comma</breath-mark></articulations>",
                        "<articulations><caesura\(placement) \(attributes)>curved</caesura></articulations>",
                        "<ornaments><turn\(placement) \(attributes)/></ornaments>",
                        "<ornaments><mordent\(placement) \(attributes) long=\"yes\" approach=\"above\" departure=\"below\"/></ornaments>",
                        "<accidental-mark\(placement) \(attributes) parentheses=\"yes\">sharp</accidental-mark>",
                        "<ornaments><turn\(placement) \(auxiliary ? "" : attributes)/><accidental-mark\(placement) \(auxiliary ? attributes : "")>flat</accidental-mark></ornaments>"
                    ]
                    let xml = """
                    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                    <barline location="left"><repeat direction="forward"/></barline>
                    \(bodies.map { body in "<note>\(rest ? "<rest/>" : "<pitch><step>G</step><octave>\(staff == 1 ? 4 : 2)</octave></pitch>")<duration>1</duration><voice>1</voice><type>quarter</type>\(rest ? "" : "<stem>none</stem>")<staff>\(staff)</staff><notations>\(body)</notations></note>" }.joined())
                    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
                    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
                    """
                    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
                    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
                    let plan = makeTestScorePerformancePlan(from: expanded)
                    let projection = try ScoreNotationProjection(sourceScore: source)
                        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
                    #expect(projection.fallbacks.isEmpty)
                    return (plan, service.makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure),
                        viewportWidthStaffSpaces: 2_000, scrollTick: 0))
                }
                func marks(_ layout: GrandStaffNotationLayout) -> [GrandStaffNotationMark] {
                    layout.marks.filter { mark in
                        switch mark.kind {
                        case .fermata, .articulation, .ornament, .accidentalMark: true
                        default: false
                        }
                    }
                }
                func owner(_ mark: GrandStaffNotationMark, layout: GrandStaffNotationLayout) throws -> (Double, Double) {
                    if rest {
                        let owner = try #require(layout.rests.first { $0.tick == mark.tick && $0.staffNumber == staff })
                        let bounds = try #require(owner.glyphToken.flatMap(metrics.bounds))
                        return (owner.xPosition, bounds.minX * metrics.glyphScale(size: owner.noteSize))
                    }
                    let item = try #require(layout.items.first { $0.tick == mark.tick && $0.staffNumber == staff })
                    let bounds = try #require(item.noteheadBounds(metrics: metrics))
                    let scale = metrics.glyphScale(size: item.noteSize)
                    return (item.xPosition, (item.noteheadXOffset * metrics.noteheadColumnWidth + bounds.minX) * scale)
                }
                let (referencePlan, reference) = try snapshot("")
                let (relativePlan, relative) = try snapshot("relative-x=\"20\" relative-y=\"15\"")
                let (absolutePlan, absolute) = try snapshot("default-x=\"30\" default-y=\"80\" relative-x=\"-10\" relative-y=\"-15\"")
                let (_, direct) = try snapshot("default-x=\"20\" default-y=\"65\"")
                for plan in [relativePlan, absolutePlan] {
                    #expect(plan.noteEvents == referencePlan.noteEvents)
                    #expect(plan.tempoEvents == referencePlan.tempoEvents)
                    #expect(plan.controllerEvents == referencePlan.controllerEvents)
                }
                let a = marks(reference), b = marks(relative), c = marks(absolute), d = marks(direct)
                #expect(a.count == 16 && b.count == 16 && c.count == 16 && d.count == 16)
                #expect(a.map(\.id) == b.map(\.id) && b.map(\.id) == c.map(\.id) && c.map(\.id) == d.map(\.id))
                for index in a.indices {
                    let original = a[index], shifted = b[index], written = c[index], equivalent = d[index]
                    let oldOwner = try owner(original, layout: reference), newOwner = try owner(shifted, layout: relative)
                    let absoluteOwner = try owner(written, layout: absolute)
                    let oldX = (original.xPosition - oldOwner.0) * 2_000 + (original.rightOffsetStaffSpaces ?? 0)
                    #expect(abs((shifted.xPosition - newOwner.0) * 2_000 - oldX - 2) < 1e-8)
                    #expect(abs((written.xPosition - absoluteOwner.0) * 2_000 - absoluteOwner.1 - 2) < 1e-8)
                    #expect(written.xPosition == equivalent.xPosition)
                    if let y = original.measuredInkBaselineFromStaffBottom(metrics: metrics) {
                        #expect(abs((shifted.measuredInkBaselineFromStaffBottom(metrics: metrics) ?? 0) - y + 1.5) < 1e-8)
                        #expect(abs((written.measuredInkBaselineFromStaffBottom(metrics: metrics) ?? 0) + 10.5) < 1e-8)
                    }
                }
                let (_, movedAuxiliary) = try snapshot("relative-x=\"20\" relative-y=\"15\"", auxiliary: true)
                // Only the last ornament in each visit uses the auxiliary's attributes.
                let originalGroups = a.compactMap(\.ornamentInk).filter { !$0.accidentals.isEmpty }
                let movedGroups = marks(movedAuxiliary).compactMap(\.ornamentInk).filter { !$0.accidentals.isEmpty }
                #expect(originalGroups.count == 2 && movedGroups.count == 2)
                for (old, new) in zip(originalGroups, movedGroups) {
                    #expect(abs(new.accidentals[0].x - old.accidentals[0].x - 2) < 1e-8)
                    #expect(abs(new.accidentals[0].y - old.accidentals[0].y - 1.5) < 1e-8)
                }
            }
        }
    }
}

@Test
func displacedPointInkRemainsVisibleWhenItsOwnerLeavesTheViewport() throws {
    let metrics = GrandStaffEngravingMetrics()
    let service = GrandStaffNotationLayoutService()
    for staff in [1, 2] {
        for rest in [false, true] {
            for attached in [false, true] {
                let body = attached
                    ? "<ornaments><turn default-y=\"160\"/><accidental-mark relative-x=\"300\">sharp</accidental-mark></ornaments>"
                    : "<accidental-mark relative-x=\"300\" default-y=\"160\">sharp</accidental-mark>"
                let xml = """
                    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
                    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
                    <note>\(rest ? "<rest/>" : "<pitch><step>G</step><octave>\(staff == 1 ? 4 : 2)</octave></pitch>")<duration>1</duration><type>quarter</type><staff>\(staff)</staff><notations>\(body)</notations></note>
                    <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
                    </measure></part></score-partwise>
                    """
                let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
                let projection = try ScoreNotationProjection(sourceScore: score)
                    .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
                let prepared = service.prepare(input: .init(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure)))
                let view = GrandStaffNotationPresentationViewModel()
                func snapshot(tick: Double) -> GrandStaffNotationPresentation {
                    view.makePresentation(size: .init(width: 360, height: 320), lineSpacing: 22,
                        prepared: prepared, overlay: .empty, context: nil, focusedHand: nil, scrollTick: tick)
                }
                let start = snapshot(tick: 0)
                let end = snapshot(tick: Double(ScoreTimebase.ticksPerQuarter))
                let mark = try #require(end.notationLayout.marks.first)
                #expect(mark.staffNumber == staff)
                #expect(end.notationLayout.items.allSatisfy { $0.tick > 0 } && end.notationLayout.rests.isEmpty)
                #expect(start.viewportLayout.requiredHeight == end.viewportLayout.requiredHeight)
                let layout = end.viewportLayout
                let bounds = try #require(mark.pointInkBounds(metrics: metrics))
                let x = layout.xPosition(mark.xPosition, clamped: false)
                #expect(x + bounds.maxX * layout.lineSpacing > layout.contentMinX)
                #expect(x + bounds.minX * layout.lineSpacing < layout.contentMaxX)
                if attached { #expect(mark.xPosition < -0.2 && x < layout.xPosition(mark.xPosition)) }
                let bottom = staff == 1 ? layout.trebleBottomLineY : layout.bassBottomLineY
                let baseline = bottom + mark.pointBaselineFromStaffBottom(metrics: metrics) * layout.lineSpacing
                #expect(baseline + layout.canvasYOffset - bounds.maxY * layout.lineSpacing >= 0)
                #expect(baseline + layout.canvasYOffset - bounds.minY * layout.lineSpacing <= layout.requiredHeight)
            }
        }
    }
}

@Test
func absolutePointPositionsFollowDisplacedChordMembersAndWrittenSizes() throws {
    let metrics = GrandStaffEngravingMetrics()
    for size in [ScoreNoteSize.full, .cue, .graceCue, .large] {
        let xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type size="\(size.rawValue)">quarter</type><stem>up</stem><notations><articulations><accent default-x="20" default-y="50"/></articulations></notations></note>
            <note><chord/><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type size="\(size.rawValue)">quarter</type><stem>up</stem><notations><fermata default-x="20" default-y="50"/></notations></note>
            </measure></part></score-partwise>
            """
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
        let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
            viewportWidthStaffSpaces: 2_000, scrollTick: 0)
        #expect(layout.items.count == 2 && layout.marks.count == 2)
        #expect(Set(layout.items.map(\.noteheadXOffset)).count == 2)
        for mark in layout.marks {
            let item = try #require(layout.items.first { $0.id == mark.attachedItemID })
            let bounds = try #require(item.noteheadBounds(metrics: metrics))
            let left = (item.noteheadXOffset * metrics.noteheadColumnWidth + bounds.minX) * metrics.glyphScale(size: item.noteSize)
            #expect(abs((mark.xPosition - item.xPosition) * 2_000 - left - 2) < 1e-8)
            #expect(mark.pointBaselineFromStaffBottom(metrics: metrics) == -9)
        }
    }
}
