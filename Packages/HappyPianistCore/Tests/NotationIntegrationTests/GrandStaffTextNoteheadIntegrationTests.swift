import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

@Test(arguments: ["4", "4-extended-label"])
func writtenNoteheadTextChangesOnlyMeasuredNotation(suffix: String) throws {
    let label = """
    <notehead-text><display-text font-weight="bold">C</display-text><accidental-text>sharp</accidental-text><display-text>\(suffix)</display-text></notehead-text>
    """
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><alter>1</alter><octave>4</octave></pitch><duration>1</duration><type>quarter</type><dot/><accidental>sharp</accidental><stem>up</stem><notehead parentheses="yes">normal</notehead>\(label)</note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(of: label, with: "").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let controlExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: controlExpanded)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    let controlProjection = try ScoreNotationProjection(sourceScore: control)
        .associatingPerformance(plan: controlPlan, sourceScore: control, performedScore: controlExpanded)
    #expect(projection.fallbacks.isEmpty)
    #expect(projection.sourceNotes.first?.appearance.noteheadTextRuns.map(\.text) == ["C", "sharp", suffix])
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000)
    let plain = GrandStaffNotationLayoutService().makeLayout(projection: controlProjection, measureSpans: controlExpanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000)
    #expect(layout.items.count == 4)
    #expect(layout.items.map(\.occurrenceID) == plain.items.map(\.occurrenceID))
    let metrics = GrandStaffEngravingMetrics()
    for (index, item) in layout.items.enumerated() {
        let controlItem = plain.items[index]
        if index.isMultiple(of: 2) {
            guard case let .text(ink) = item.noteheadInk else {
                Issue.record("Written text did not reach the measured notehead")
                continue
            }
            let bounds = try #require(item.noteheadBounds(metrics: metrics))
            let controlBounds = try #require(controlItem.noteheadBounds(metrics: metrics))
            #expect(ink.runs.count == 3)
            #expect(ink.runs.allSatisfy { !$0.path.isEmpty })
            print("NOTATION_TEXT_HEAD_WIDTH|\(suffix)|\(bounds.width)|\(controlBounds.width)")
            // Short labels can fit without widening; extended labels must
            // reserve their actual ink width instead of overlapping neighbours.
            if suffix != "4" {
                #expect(bounds.width > controlBounds.width)
            }
            #expect(bounds.width >= ink.bounds.width)
            #expect(bounds.height >= ink.bounds.height)
        } else {
            #expect(item.noteheadInk == controlItem.noteheadInk)
        }
    }
}

@Test(arguments: ["accidentalSharp", "accidentalSharpOneArrowUp", "accSagittal5CommaUp", "medRenFlatHardB",
    "medRenNatural", "medRenSharpCroix", "kievanAccidentalFlat", "accSagittalUnused1", "accidentalNotARealGlyph", "noteheadBlack"])
func namedAccidentalTextRetainsItsSourceAndReportsUnsupportedNames(name: String) throws {
    let written = "<accidental-text smufl=\"\(name)\">sharp</accidental-text>"
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead>normal</notehead>
    <notehead-text><display-text>C</display-text>\(written)</notehead-text></note>
    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
    """
    func prepared(_ xml: String) throws -> (MusicXMLScore, ScorePerformancePlan, ScoreNotationProjection, GrandStaffNotationLayout) {
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
        let plan = makeTestScorePerformancePlan(from: expanded)
        let projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
        return (source, plan, projection, GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000))
    }
    let (native, plan, projection, layout) = try prepared(xml)
    let (_, controlPlan, _, control) = try prepared(xml.replacingOccurrences(of: written, with: ""))
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    let source = try #require(projection.sourceNotes.first)
    let run = try #require(source.appearance.noteheadTextRuns.last)
    #expect(run.text == "sharp" && native.notes.first?.appearance.noteheadTextRuns.last?.style.sourceAttributes.sourceValue(for: "smufl") == name)
    #expect(run.style.smuflName == name)
    let supported = ScoreNamedAccidentalGlyph(name: name)
    #expect(run.writtenAccidental == supported.map(ScoreWrittenAccidental.named))
    if supported == nil {
        #expect(projection.fallbacks.count == 1)
        let fallback = try #require(projection.fallbacks.first)
        #expect(fallback.sourceKindToken == name && fallback.reason == .unsupportedAccidentalToken && fallback.placeholderPolicy == .omit)
    } else {
        #expect(projection.fallbacks.isEmpty)
    }
    #expect(layout.items.count == 2 && control.items.count == 2)
    #expect(layout.items.map(\.occurrenceID) == control.items.map(\.occurrenceID))
    for (item, other) in zip(layout.items, control.items) {
        guard case let .text(ink) = item.noteheadInk else {
            Issue.record("Named accidental text lost its head")
            continue
        }
        #expect(ink.runs.count == (supported == nil ? 1 : 2))
        #expect((item.noteheadInk == other.noteheadInk) == (supported == nil))
    }
}

@Test(arguments: ["rectangle", "square", "oval", "circle", "bracket", "inverted-bracket", "triangle", "diamond",
    "pentagon", "hexagon", "heptagon", "octagon", "nonagon", "decagon"])
func writtenTextFormattingReachesBothOccurrencesWithoutChangingMusic(enclosure: String) throws {
    let attributes = "justify=\"right\" halign=\"right\" valign=\"baseline\" rotation=\"45\" line-height=\"180\""
    let text = "WW\nI"
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead>normal</notehead>
    <notehead-text><display-text \(attributes) enclosure="\(enclosure)">\(text)</display-text><accidental-text>sharp</accidental-text></notehead-text></note>
    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
    """
    func prepared(_ xml: String) throws -> (MusicXMLScore, ScorePerformancePlan, ScoreNotationProjection, GrandStaffNotationLayout) {
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
        let plan = makeTestScorePerformancePlan(from: expanded)
        let projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
        let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000)
        return (source, plan, projection, layout)
    }
    let (native, plan, projection, layout) = try prepared(xml)
    let (_, controlPlan, _, controlLayout) = try prepared(xml.replacingOccurrences(of: "enclosure=\"\(enclosure)\"", with: "enclosure=\"none\""))
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(plan.controllerEvents == controlPlan.controllerEvents)
    #expect(plan.tempoEvents == controlPlan.tempoEvents)
    #expect(projection.fallbacks.isEmpty)
    let sourceRun = try #require(projection.sourceNotes.first?.appearance.noteheadTextRuns.first)
    #expect(sourceRun.text == text)
    let nativeRun = try #require(native.notes.first?.appearance.noteheadTextRuns.first)
    #expect(nativeRun.style.sourceAttributes == MusicXMLOpaqueAttributes(["justify": "right", "halign": "right", "valign": "baseline", "rotation": "45", "line-height": "180", "enclosure": enclosure]))
    #expect(sourceRun == MusicXMLCoreMapping.textRun(nativeRun))
    #expect(layout.items.count == 2 && controlLayout.items.count == 2)
    #expect(layout.items.map(\.occurrenceID) == controlLayout.items.map(\.occurrenceID))
    for (item, control) in zip(layout.items, controlLayout.items) {
        guard case let .text(ink) = item.noteheadInk, case let .text(plain) = control.noteheadInk else {
            Issue.record("Formatted runs did not reach the native measured notehead")
            continue
        }
        #expect(ink.runs.count == 2 && plain.runs.count == 2)
        #expect(ink.runs[0].path != plain.runs[0].path)
        #expect(ink.bounds.width > 0 && ink.bounds.height > 0)
        #expect(ink.runs.allSatisfy { !$0.path.isEmpty })
    }
}

@MainActor
@Test(arguments: [ScoreNoteSize.full, .cue, .graceCue, .large])
func positionedTextUsesGlobalTenthsAcrossStavesAndRepeats(size: ScoreNoteSize) throws {
    let label = "<notehead-text><display-text default-x=\"7.5\" relative-x=\"2.5\" default-y=\"35\" relative-y=\"5\" halign=\"right\" valign=\"top\">C4</display-text><accidental-text color=\"#0000FF\" relative-x=\"-2\" relative-y=\"3\">sharp</accidental-text></notehead-text>"
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>1</divisions><staves>2</staves>
    <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
    <barline location="left"><repeat direction="forward"/></barline>
    <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type size="\(size.rawValue)">quarter</type><notehead>normal</notehead>\(label)<staff>1</staff></note>
    <note><pitch><step>F</step><octave>3</octave></pitch><duration>1</duration><voice>1</voice><type size="\(size.rawValue)">quarter</type><notehead>normal</notehead>\(label)<staff>2</staff></note>
    <barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(of: label, with: "").utf8))
    let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
    let controlExpanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: expanded)
    let controlPlan = makeTestScorePerformancePlan(from: controlExpanded)
    #expect(plan.noteEvents == controlPlan.noteEvents && plan.controllerEvents == controlPlan.controllerEvents && plan.tempoEvents == controlPlan.tempoEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
    #expect(projection.fallbacks.isEmpty)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure)))
    let layout = service.makeLayout(prepared: prepared, overlay: .empty, context: nil, viewportWidthStaffSpaces: 1000, scrollTick: 0)
    #expect(layout.items.count == 4)
    #expect(Set(layout.items.map(\.staffNumber)) == [1, 2])
    let metrics = GrandStaffEngravingMetrics()
    let scale = metrics.glyphScale(size: size)
    for item in layout.items {
        guard case let .text(ink) = item.noteheadInk else { Issue.record("Missing positioned text"); continue }
        let box = ink.runs[0].path.cgPath.boundingBoxOfPath
        let body = ink.body.cgPath.boundingBoxOfPath
        #expect(item.noteSize == size)
        #expect(abs((box.maxX - body.minX) * scale - 1) < 0.0001)
        #expect(abs(box.maxY * scale - (Double(8 - item.staffStep) / 2 + 4)) < 0.0001)
        #expect(prepared.staffExtentSteps.contains { $0.tick == item.tick && $0.staffNumber == item.staffNumber && $0.step >= 16 })
    }
    let viewModel = GrandStaffNotationPresentationViewModel()
    let initial = viewModel.makePresentation(size: .init(width: 480, height: 320), lineSpacing: 22,
        prepared: prepared, overlay: .empty, context: nil, focusedHand: nil, scrollTick: 0)
    let later = viewModel.makePresentation(size: .init(width: 480, height: 320), lineSpacing: 22,
        prepared: prepared, overlay: .empty, context: nil, focusedHand: nil, scrollTick: Double(expanded.measures.last?.startTick ?? 0))
    #expect(initial.viewportLayout.requiredHeight == later.viewportLayout.requiredHeight)
    #expect(initial.viewportLayout.canvasYOffset == later.viewportLayout.canvasYOffset)
}

@Test(arguments: ["primitive", "square", "round", "fixed", "component"], [false, true])
func writtenLabelsPreserveSharedClusterIdentityAndMemberPositions(family: String, allLabels: Bool) throws {
    let names: [String?]
    switch family {
    case "square": names = Array(repeating: "noteheadClusterSquareWhite", count: 3)
    case "round": names = Array(repeating: "noteheadClusterRoundBlack", count: 3)
    case "fixed": names = Array(repeating: "noteheadClusterHalf2nd", count: 2)
    case "component": names = ["noteheadClusterHalfBottom", "noteheadClusterHalfMiddle", "noteheadClusterHalfTop"]
    default: names = Array(repeating: nil, count: 3)
    }
    let pitches = names.count == 2 ? ["C", "D"] : ["C", "D", "G"]
    func xml(labels: Bool) -> String {
        let notes = names.indices.map { index -> String in
            let head = names[index].map { "<notehead smufl=\"\($0)\">other</notehead>" } ?? "<notehead>cluster</notehead>"
            let label = labels && (allLabels || index == 1)
                ? "<notehead-text><display-text color=\"#0000FF\">\(index == 1 ? "EXTENDED" : "C\(index)")</display-text><accidental-text color=\"#00FF00\">sharp</accidental-text></notehead-text>" : ""
            return "<note>\(index == 0 ? "" : "<chord/>")<pitch><step>\(pitches[index])</step><octave>4</octave></pitch><duration>2</duration><type>half</type><stem>up</stem>\(head)\(label)</note>"
        }.joined()
        return """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>\(notes)<barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
        """
    }
    func prepared(_ xml: String) throws -> (MusicXMLScore, ScorePerformancePlan, ScoreNotationProjection, GrandStaffNotationLayout) {
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
        let plan = makeTestScorePerformancePlan(from: expanded)
        let projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
        return (source, plan, projection, GrandStaffNotationLayoutService().makeLayout(projection: projection,
            measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000))
    }
    let (native, plan, projection, layout) = try prepared(xml(labels: true))
    let (_, plainPlan, _, plain) = try prepared(xml(labels: false))
    #expect(plan.noteEvents == plainPlan.noteEvents)
    #expect(plan.tempoEvents == plainPlan.tempoEvents)
    #expect(plan.controllerEvents == plainPlan.controllerEvents)
    #expect(projection.fallbacks.isEmpty)
    #expect(layout.items.map(\.id) == plain.items.map(\.id))
    #expect(layout.items.count == names.count * 2)
    #expect(layout.chords.count == 2)
    let metrics = GrandStaffEngravingMetrics()
    for (item, control) in zip(layout.items, plain.items) {
        #expect(item.noteheadInk?.clusterSpan == control.noteheadInk?.clusterSpan)
        #expect(item.noteheadInk?.clusterSpan != nil)
        guard case let .text(ink) = item.noteheadInk else {
            Issue.record("The shared cluster must expose the same combined ink at every member")
            continue
        }
        let expectedLabels = allLabels ? names.count : 1
        #expect(ink.runs.count == expectedLabels * 2)
        let span = try #require(item.noteheadInk?.clusterSpan)
        let owner = try #require(layout.items.first { $0.id == span.ownerID })
        guard case let .text(ownerInk) = owner.noteheadInk else { continue }
        let shift = Double(item.staffStep - owner.staffStep) / 2
        #expect(item.noteheadXOffset == owner.noteheadXOffset)
        #expect(abs(ink.bounds.minY + shift - ownerInk.bounds.minY) < 0.000001)
        #expect(abs(ink.bounds.maxY + shift - ownerInk.bounds.maxY) < 0.000001)
        #expect(ink.bounds.minX == ownerInk.bounds.minX && ink.bounds.maxX == ownerInk.bounds.maxX)
        #expect(ink.body.cgPath.boundingBoxOfPath.height >= (control.noteheadBounds(metrics: metrics)?.height ?? 0) - 0.01)
        if item.id == owner.id {
            let members = layout.items.filter { $0.noteheadInk?.clusterSpan?.ownerID == span.ownerID }.sorted { $0.staffStep < $1.staffStep }
            let labeled = allLabels ? members : Array(members.dropFirst().prefix(1))
            for (index, member) in labeled.enumerated() {
                let text = ink.runs[index * 2]
                #expect(text.argb == 0xFF0000FF)
                #expect(ink.runs[index * 2 + 1].argb == 0xFF00FF00)
                let midpoint = text.path.cgPath.boundingBoxOfPath.midY + Double(owner.staffStep) / 2
                #expect(abs(midpoint - Double(member.staffStep) / 2) < 0.25)
            }
        }
    }
}

@Test(arguments: [ScoreNoteSize.full, .cue, .graceCue, .large], ["normal", "cluster"])
func explicitTextSizeRatiosSurviveRepeatsAndSharedBodies(size: ScoreNoteSize, head: String) throws {
    func xml(_ firstSize: String, _ secondSize: String) -> String {
        let glyph = "<accidental-text font-size=\"\(firstSize)\" color=\"#0000FF\">sharp</accidental-text>"
            + "<accidental-text font-size=\"\(secondSize)\" color=\"#00FF00\">sharp</accidental-text>"
        let notes = ["C", "G"].enumerated().map { index, pitch in
            "<note>\(index == 0 ? "" : "<chord/>")<pitch><step>\(pitch)</step><octave>4</octave></pitch><duration>1</duration><type size=\"\(size.rawValue)\">quarter</type><notehead>\(head)</notehead><notehead-text>\(glyph)</notehead-text></note>"
        }.joined()
        return """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>G</sign><line>2</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>\(notes)<barline location="right"><repeat direction="backward"/></barline></measure></part></score-partwise>
        """
    }
    func prepared(_ xml: String) throws -> (MusicXMLScore, ScorePerformancePlan, ScoreNotationProjection, GrandStaffNotationLayout) {
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let expanded = MusicXMLStructureExpander().expandRepeatAndEndingIfPossible(score: source)
        let plan = makeTestScorePerformancePlan(from: expanded)
        let projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: expanded)
        return (source, plan, projection, GrandStaffNotationLayoutService().makeLayout(projection: projection,
            measureSpans: expanded.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 1000))
    }
    let (native, plan, projection, layout) = try prepared(xml("4.5", "18"))
    let (_, controlPlan, _, control) = try prepared(xml("9", "9"))
    #expect(plan.noteEvents == controlPlan.noteEvents && plan.tempoEvents == controlPlan.tempoEvents && plan.controllerEvents == controlPlan.controllerEvents)
    #expect(projection.fallbacks.isEmpty && layout.items.count == 4)
    #expect(layout.items.map(\.id) == control.items.map(\.id))
    #expect(native.notes.allSatisfy { $0.appearance.noteheadTextRuns.map { $0.style.sourceAttributes.sourceValue(for: "font-size") } == ["4.5", "18"] })
    #expect(projection.sourceNotes.allSatisfy { $0.appearance.noteheadTextRuns.map { $0.style.fontSize } == [.points(4.5), .points(18)] })
    for (item, other) in zip(layout.items, control.items) {
        guard case let .text(ink) = item.noteheadInk, case let .text(normal) = other.noteheadInk else {
            Issue.record("Missing formatted text ink"); continue
        }
        #expect(item.noteSize == size)
        #expect(item.noteheadInk?.clusterSpan == other.noteheadInk?.clusterSpan)
        #expect(ink.runs.count == (head == "cluster" ? 4 : 2))
        for index in ink.runs.indices {
            let a = ink.runs[index].path.cgPath.boundingBoxOfPath
            let b = normal.runs[index].path.cgPath.boundingBoxOfPath
            let expected = index % 2 == 0 ? 0.5 : 2.0
            #expect(abs(a.height / b.height - expected) < 0.005)
            #expect(abs(a.width / b.width - expected) < 0.005)
            #expect(a.minX >= ink.bounds.minX - 0.000001 && a.maxX <= ink.bounds.maxX + 0.000001)
        }
    }
}
