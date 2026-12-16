import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

private enum EditorialDisplay: String, CaseIterable, Sendable {
    case ordinary, parentheses, brackets, both, cue

    var attributes: String {
        switch self {
        case .ordinary: ""
        case .parentheses: " parentheses=\"yes\""
        case .brackets: " bracket=\"yes\""
        case .both: " parentheses=\"yes\" bracket=\"yes\""
        case .cue: " parentheses=\"yes\" size=\"cue\""
        }
    }
}

private func editorialFixture(_ style: EditorialDisplay, timewise: Bool, visible: Bool = true) -> String {
    let level = "<level reference=\"yes\"\(style.attributes)>Original</level>"
    let referenceVisibility = visible ? "" : " print-object=\"no\""
    let first = """
        <attributes><divisions>4</divisions><key><fifths>0</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>16</duration><type>whole</type><staff>1</staff></note>
        """
    let second = """
        <attributes><key><fifths>-1</fifths></key></attributes>
        <attributes>\(level)<key\(referenceVisibility)><fifths>3</fifths></key><time\(referenceVisibility)><beats>2</beats><beat-type>8</beat-type></time><clef number="1"\(referenceVisibility)><sign>C</sign><line>3</line></clef><transpose><diatonic>1</diatonic><chromatic>2</chromatic></transpose></attributes>
        <direction placement="above"><direction-type><metronome\(referenceVisibility) color="#FF0000"><beat-unit>quarter</beat-unit><per-minute>180</per-minute></metronome></direction-type>\(level)<staff>1</staff><sound tempo="180"/></direction>
        <direction placement="below"><direction-type><dynamics color="#FF0000"><ff/></dynamics></direction-type>\(level)<staff>1</staff></direction>
        <direction placement="below"><direction-type><pedal type="start" line="yes" sign="yes"/></direction-type>\(level)<staff>1</staff></direction>
        <direction placement="above"><direction-type><octave-shift type="down" size="8"/></direction-type>\(level)<staff>1</staff></direction>
        <direction placement="below"><direction-type><wedge type="crescendo" number="1"/></direction-type>\(level)<staff>1</staff></direction>
        <note\(referenceVisibility) color="#0000FF"><pitch><step>D</step><octave>5</octave></pitch><duration>4</duration>\(level)<type>quarter</type><staff>1</staff></note>
        <note color="#FF0000"><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff><notations>\(level)<fermata>normal</fermata><articulations><accent/></articulations><ornaments><trill-mark/></ornaments><technical><fingering>3</fingering></technical></notations><lyric><text>edit</text>\(level)</lyric></note>
        <barline location="middle"><bar-style color="#884422">light-heavy</bar-style>\(level)<ending number="1" type="start">1.</ending><repeat direction="backward"/></barline>
        <note\(referenceVisibility) color="#0000FF"><rest/><duration>4</duration>\(level)<type>quarter</type><staff>1</staff></note>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <direction placement="below"><direction-type><wedge type="stop" number="1"/></direction-type>\(level)<staff>1</staff></direction>
        <direction placement="below"><direction-type><pedal type="stop" line="yes" sign="yes"/></direction-type>\(level)<staff>1</staff></direction>
        <direction placement="above"><direction-type><octave-shift type="stop" size="8"/></direction-type>\(level)<staff>1</staff></direction>
        <barline location="middle"><bar-style>none</bar-style>\(level)<ending number="1" type="stop"/></barline>
        <barline location="right"><repeat direction="backward"/></barline>
        """
    let final = """
        <note><pitch><step>B</step><octave>4</octave></pitch><duration>16</duration><type>whole</type><staff>1</staff></note>
        """
    let measures = [first, second, final].enumerated().map { index, measure in
        "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(measure)</part>" : measure) + "</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    let body = timewise ? measures : "<part id=\"P1\">\(measures)</part>"
    return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(body)</\(root)>"
}

@MainActor
private struct EditorialSnapshot {
    let score: MusicXMLScore
    let performed: MusicXMLScore
    let plan: ScorePerformancePlan
    let projection: ScoreNotationProjection
    let presentation: GrandStaffNotationPresentation
    let raster: NotationRasterInk
    let paper: [Data]

    init(_ style: EditorialDisplay, timewise: Bool, visible: Bool = true) async throws {
        score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(editorialFixture(style, timewise: timewise, visible: visible).utf8))
        performed = MusicXMLStructureExpander().expandStructureIfPossible(score: score).score
        plan = makeTestScorePerformancePlan(from: performed, expressivity: MusicXMLExpressivityOptions(wedgeEnabled: true, graceEnabled: true, fermataEnabled: true, arpeggiateEnabled: true, wordsSemanticsEnabled: true))
        projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: plan, sourceScore: score, performedScore: performed)
        let timeline = try MusicXMLCoreMapping.attributeTimeline(performed)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 3600, height: 1200), lineSpacing: 16, prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: timeline, atTick: 0), focusedHand: nil, scrollTick: 0)
        raster = try notationRasterInk(presentation)
        paper = try await GrandStaffScorePaperRenderer.openingPages(projection: projection,
            measureSpans: performed.measures.map(MusicXMLCoreMapping.measure), attributeTimeline: timeline, title: "Editorial",
            composer: "", size: .init(width: 1200, height: 1500), maximumPages: 2).map {
            try #require($0.dataProvider?.data) as Data
        }
        #expect(!paper.isEmpty)
    }
}

@MainActor
@Test(arguments: [false, true])
private func editorialReferenceInkAndPerformanceRemainIndependent(timewise: Bool) async throws {
    let ordinary = try await EditorialSnapshot(.ordinary, timewise: timewise)
    let hidden = try await EditorialSnapshot(.ordinary, timewise: timewise, visible: false)
    #expect(ordinary.performed.measures.map(\.sourceMeasureIndex) == [1, 2, 1, 2, 3])
    #expect(ordinary.plan.noteEvents.map(\.midiNote) == [60, 64, 67, 60, 64, 67, 71])
    #expect(ordinary.performed.dynamicEvents.isEmpty && ordinary.performed.pedalEvents.isEmpty)
    #expect(ordinary.performed.tempoEvents.isEmpty && ordinary.performed.octaveShiftEvents.isEmpty)
    #expect(ordinary.performed.fermataEvents.isEmpty && ordinary.performed.wedgeEvents.isEmpty)
    #expect(ordinary.plan.noteEvents == hidden.plan.noteEvents)
    #expect(ordinary.plan.tempoEvents == hidden.plan.tempoEvents)
    #expect(ordinary.plan.controllerEvents == hidden.plan.controllerEvents)
    #expect(ordinary.raster.hash != hidden.raster.hash)
    #expect(ordinary.paper != hidden.paper)
    let changes = ordinary.projection.attributeChanges.filter { $0.editorial?.isReference == true && $0.staff == 1 }
    #expect(changes.count == 2)
    #expect(changes.allSatisfy { $0.clef?.signToken == "C" && $0.keySignature?.fifths == 3 && $0.meter?.displayText == "2/8" })
    let renderedChanges = ordinary.presentation.notationLayout.attributeChanges.filter { $0.id.hasPrefix("reference-") && $0.staffNumber == 1 }
    #expect(renderedChanges.count == 2)
    #expect(renderedChanges.allSatisfy { !$0.clefPlacements.isEmpty && !$0.keyLayout.inline.isEmpty && $0.meterInk != nil })
    let effectiveChanges = ordinary.presentation.notationLayout.attributeChanges.filter {
        !$0.id.hasPrefix("reference-") && $0.staffNumber == 1
    }
    #expect(renderedChanges.allSatisfy { reference in
        effectiveChanges.contains { $0.tick == reference.tick && $0.xPosition < reference.xPosition }
    })
    #expect(ordinary.score.editorialRecords.flatMap(\.soundDeclarations).contains { $0["tempo"] == "180" })
    let referenceBarlineTicks = Set(ordinary.performed.writtenBarlines.filter { $0.editorial?.isReference == true && $0.sourceElement?.children.contains { $0.name == "repeat" } == true }.map(\.tick))
    #expect(referenceBarlineTicks.count == 2)
    let referenceSources = Set(ordinary.projection.writtenBarlines.filter {
        $0.editorial?.isReference == true && $0.repeatDirection == .backward
    }.map(\.sourceLocation))
    #expect(referenceSources.count == 2)
    func referenceBars(in snapshot: EditorialSnapshot) -> [GrandStaffNotationBarline] {
        snapshot.presentation.notationLayout.barlines.filter { bar in
            bar.staffAnchors.contains { $0.sourceLocation.map(referenceSources.contains) == true }
        }
    }
    let ordinaryBars = referenceBars(in: ordinary)
    #expect(Set(ordinaryBars.flatMap(\.staffAnchors).compactMap(\.sourceLocation)) == referenceSources)
    #expect(Set(ordinaryBars.map(\.tick)) == referenceBarlineTicks)
    #expect(ordinaryBars.flatMap(\.staffAnchors).count == 4)
    #expect(ordinaryBars.allSatisfy { $0.appearance.backward && !$0.appearance.forward })
    #expect(ordinary.presentation.viewportLayout.header.clefs[1]?.source.signToken == "G")
    #expect(ordinary.projection.wedgeEndpoints.count == 4)
    #expect(ordinary.projection.directionLinePairing.performedSpans.count == 4)
    #expect(ordinary.projection.endingPairing.performedSpans.count == 2)
    #expect(ordinary.presentation.notationLayout.endings.count == 2)
    #expect(ordinary.presentation.notationLayout.lyrics.labels.count == 2)
    let baseWedge = try #require(ordinary.presentation.notationLayout.wedges.first)
    let baseLyric = try #require(ordinary.presentation.notationLayout.lyrics.labels.first)
    let baseEnding = try #require(ordinary.presentation.notationLayout.endings.first?.label)
    #expect(ordinary.projection.marks.filter { $0.kind == .fermata }.count == 2)
    let referenceIDs = Set(ordinary.projection.sourceNotes.filter { $0.appearance.editorial?.isReference == true && !$0.isRest }.map(\.id))
    let visits = ordinary.projection.performedOccurrences.filter { referenceIDs.contains($0.sourceNoteID) }
    #expect(visits.count == 2 && visits.allSatisfy { $0.performanceEventIDs.isEmpty })
    let referenceNote = try #require(ordinary.presentation.notationLayout.items.first { $0.id == visits.first?.id.description })
    let baseBounds = try #require(referenceNote.noteheadBounds(metrics: .init()))
    for style in [EditorialDisplay.parentheses, .brackets, .both, .cue] {
        let styled = try await EditorialSnapshot(style, timewise: timewise)
        #expect(styled.plan.noteEvents == ordinary.plan.noteEvents)
        #expect(styled.plan.tempoEvents == ordinary.plan.tempoEvents)
        #expect(styled.plan.controllerEvents == ordinary.plan.controllerEvents)
        let item = try #require(styled.presentation.notationLayout.items.first { $0.id == referenceNote.id })
        let bounds = try #require(item.noteheadBounds(metrics: .init()))
        #expect(bounds.width > baseBounds.width)
        #expect(item.noteSize == (style == .cue ? .cue : .full))
        #expect(item.noteheadEnclosures.count == (style == .both ? 2 : 1))
        #expect(styled.presentation.notationLayout.rests.allSatisfy { !$0.enclosures.isEmpty })
        let bars = referenceBars(in: styled)
        #expect(Set(bars.flatMap(\.staffAnchors).compactMap(\.sourceLocation)) == referenceSources)
        #expect(Set(bars.map(\.tick)) == referenceBarlineTicks)
        #expect(bars.flatMap(\.staffAnchors).count == 4)
        #expect(bars.allSatisfy { $0.appearance.layers.map(\.argb) == [0xFF884422] })
        #expect(bars.allSatisfy { $0.appearance.backward && !$0.appearance.enclosure.isEmpty })
        #expect(bars.allSatisfy { style == .cue ? $0.appearance.editorialScale < 1 : $0.appearance.editorialScale == 1 })
        let key = try #require(styled.presentation.notationLayout.attributeChanges.first { $0.id.hasPrefix("reference-") && $0.staffNumber == 1 }?.keyLayout.inline.last)
        #expect(!key.enclosurePath(scale: 0.82).isEmpty)
        let marks = styled.presentation.notationLayout.marks
        let ornament = try #require(marks.compactMap(\.ornamentInk).first)
        #expect(!ornament.enclosure.isEmpty)
        #expect(marks.contains { $0.articulationAppearance?.editorial?.isReference == true
            && $0.pointInkBounds(metrics: .init()) != nil })
        #expect(marks.contains { $0.kind == .fingering && $0.pointInk?.source.editorial?.isReference == true })
        let wedge = try #require(styled.presentation.notationLayout.wedges.first)
        #expect(!wedge.leadingEnclosure.isEmpty && !wedge.trailingEnclosure.isEmpty)
        #expect(style == .cue ? wedge.end.spread < baseWedge.end.spread : wedge.end.spread == baseWedge.end.spread)
        #expect(styled.presentation.notationLayout.directionLines.flatMap(\.decorations).contains {
            if case .editorial(let path) = $0.kind { return !path.isEmpty }
            return false
        })
        let lyric = try #require(styled.presentation.notationLayout.lyrics.labels.first)
        #expect(lyric.runs.count > baseLyric.runs.count)
        let ending = try #require(styled.presentation.notationLayout.endings.first?.label)
        #expect(ending.path != baseEnding.path)
        #expect(styled.raster.hash != ordinary.raster.hash)
        #expect(styled.paper != ordinary.paper)
    }
}


private func editorialCurveFixture(timewise: Bool, reference: Bool?) -> String {
    func note(_ step: String, notation: String) -> String {
        let editorial = reference.map {
            "<notations><level reference=\"\($0 ? "yes" : "no")\">Original</level>\(notation)</notations>"
        } ?? ""
        return "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type>\(editorial)</note>"
    }
    let content = """
        <attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
        \(note("C", notation: "<slur type=\"start\" number=\"1\"/>"))
        \(note("D", notation: "<slur type=\"stop\" number=\"1\"/>"))
        \(note("E", notation: "<tied type=\"start\"/>"))
        \(note("E", notation: "<tied type=\"stop\"/>"))
        """
    let root = timewise ? "score-timewise" : "score-partwise"
    let body = timewise ? "<measure number=\"1\"><part id=\"P1\">\(content)</part></measure>" : "<part id=\"P1\"><measure number=\"1\">\(content)</measure></part>"
    return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(body)</\(root)>"
}

@Test(arguments: [false, true])
private func editorialReferenceCurvesDoNotAlterPerformance(timewise: Bool) throws {
    func parse(_ reference: Bool?) throws -> MusicXMLScore {
        try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(editorialCurveFixture(timewise: timewise, reference: reference).utf8))
    }
    let plain = try parse(nil)
    let reference = try parse(true)
    let active = try parse(false)
    let plainTiming = try ScoreTimingScheduleBuilder().build(notes: plain.notes)
    let referenceTiming = try ScoreTimingScheduleBuilder().build(notes: reference.notes)
    let activeTiming = try ScoreTimingScheduleBuilder().build(notes: active.notes)
    #expect(referenceTiming.entries == plainTiming.entries)
    #expect(activeTiming.entries.first?.releasePolicy == .slurLegato)
    #expect(activeTiming.entries != plainTiming.entries)
    let plainPlan = makeTestScorePerformancePlan(from: plain)
    let referencePlan = makeTestScorePerformancePlan(from: reference)
    let activePlan = makeTestScorePerformancePlan(from: active)
    #expect(referencePlan.noteEvents == plainPlan.noteEvents)
    #expect(referencePlan.noteEvents.count == 4)
    #expect(activePlan.noteEvents.count == 3)
    let projection = try ScoreNotationProjection(sourceScore: reference)
        .associatingPerformance(plan: referencePlan, sourceScore: reference, performedScore: reference)
    #expect(projection.curvePairing.spans.count == 2)
    #expect(projection.curvePairing.spans.allSatisfy { $0.endpoints.allSatisfy(\.isEditorialReference) })
}


private func editorialPairingFixture(timewise: Bool) -> String {
    func notation(_ value: String, reference: Bool) -> String {
        "<notations><level reference=\"\(reference ? "yes" : "no")\">Edition</level>\(value)</notations>"
    }
    func note(_ step: String, octave: Int = 4, chord: Bool = false, contents: String = "") -> String {
        "<note>\(chord ? "<chord/>" : "")<pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type>\(contents)</note>"
    }
    func tuplet(_ role: String, reference: Bool) -> String {
        let number = role == "start" ? "<tuplet-actual><tuplet-number>3</tuplet-number></tuplet-actual>" : ""
        return notation("<tuplet type=\"\(role)\" number=\"1\">\(number)</tuplet>", reference: reference)
    }
    func tremolo(_ role: String, reference: Bool) -> String {
        notation("<ornaments><tremolo type=\"\(role)\">2</tremolo></ornaments>", reference: reference)
    }
    let attributes = "<attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>"
    let first = attributes
        + note("C", contents: notation("<arpeggiate number=\"1\"/><non-arpeggiate type=\"bottom\"/>", reference: false))
        + note("E", chord: true, contents: notation("<arpeggiate number=\"1\"/><non-arpeggiate type=\"top\"/>", reference: true))
        + note("D", contents: notation("<non-arpeggiate type=\"bottom\"/>", reference: true))
        + note("F", chord: true, contents: notation("<non-arpeggiate type=\"top\"/>", reference: true))
        + note("G") + note("A")
    let second = note("C", contents: tuplet("start", reference: false))
        + note("D", contents: tuplet("start", reference: true))
        + note("E", contents: tuplet("stop", reference: false))
        + note("F", contents: tuplet("stop", reference: true))
    let third = note("C", contents: tremolo("start", reference: false))
        + note("D", contents: tremolo("stop", reference: true))
        + note("E", contents: tremolo("start", reference: true))
        + note("F", contents: tremolo("stop", reference: true))
    let measures = [first, second, third].enumerated().map { index, content in
        "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(content)</part>" : content) + "</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    let body = timewise ? measures : "<part id=\"P1\">\(measures)</part>"
    return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(body)</\(root)>"
}

@Test(arguments: [false, true])
private func editorialSpansDoNotPairAcrossReferenceState(timewise: Bool) throws {
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(editorialPairingFixture(timewise: timewise).utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    #expect(projection.nonArpeggiatePairing.spans.count == 1)
    #expect(projection.nonArpeggiatePairing.invalidEndpoints.count == 2)
    #expect(projection.doubleTremoloPairing.spans.count == 1)
    #expect(projection.doubleTremoloPairing.invalidEndpoints.count == 2)
    #expect(projection.doubleTremoloPairing.spans.first?.startEndpoints.allSatisfy(\.isEditorialReference) == true)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection,
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 240, scrollTick: 0)
    let arpeggios = layout.marks.filter { $0.arpeggioInk != nil }
    #expect(arpeggios.count == 2)
    #expect(Set(arpeggios.map(\.id)).count == 2)
    #expect(layout.marks.filter { $0.nonArpeggiateInk != nil }.count == 1)
    #expect(layout.tuplets.count == 2)
    let tupletReferences = Dictionary(uniqueKeysWithValues: projection.sourceNotes.filter { !$0.tuplets.isEmpty }.map {
        ($0.id, $0.appearance.isReferenceNotation($0.tuplets.first?.sourceID?.sourceOrdinal))
    })
    let visits = Dictionary(uniqueKeysWithValues: projection.performedOccurrences.map { ($0.id.description, $0.sourceNoteID) })
    for tuplet in layout.tuplets {
        let start = try #require(tuplet.startOccurrenceID.flatMap { visits[$0] }.flatMap { tupletReferences[$0] })
        let end = try #require(tuplet.endOccurrenceID.flatMap { visits[$0] }.flatMap { tupletReferences[$0] })
        #expect(start == end)
    }
}
