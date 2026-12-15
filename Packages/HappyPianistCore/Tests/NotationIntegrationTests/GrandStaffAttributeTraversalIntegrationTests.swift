import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

@MainActor
@Test
func repeatedMeasureRestoresInheritedAttributeInkWithoutChangingNoteIdentity() throws {
    try PianoNotationFont.register()
    let first = """
        <attributes><divisions>4</divisions><key><fifths>2</fifths></key>
        <key number="2"><fifths>-2</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef>
        <clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        """
    let changed = """
        <attributes><key><fifths>4</fifths></key><time><beats>2</beats><beat-type>8</beat-type></time>
        <clef number="1"><sign>F</sign><line>4</line></clef>
        <clef number="2"><sign>G</sign><line>2</line></clef></attributes>
        """
    let notes = """
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <backup><duration>4</duration></backup>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        """
    let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1">\(first)\(notes)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(notes)</measure>
        <measure number="3">\(changed)\(notes)<barline><repeat direction="backward"/></barline></measure>
        <measure number="4">\(notes)</measure></part></score-partwise>
        """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let performed = result.score
    let destination = try #require(performed.measures.first { $0.sourceMeasureIndex == 2 && $0.occurrenceIndex > 1 })
    let tick = destination.startTick
    var omitted = performed
    omitted.keySignatureEvents.removeAll { $0.tick == tick }
    omitted.timeSignatureEvents.removeAll { $0.tick == tick }
    omitted.clefEvents.removeAll { $0.tick == tick }
    var expected = omitted
    expected.keySignatureEvents += source.keySignatureEvents.filter { $0.tick == 0 }.map {
        .init(tick: tick, signature: $0.signature, cancellation: $0.cancellation, scope: $0.scope,
            measureOccurrenceID: destination.occurrenceID)
    }
    expected.timeSignatureEvents += source.timeSignatureEvents.filter { $0.tick == 0 }.map {
        .init(tick: tick, meter: $0.meter, scope: $0.scope, measureOccurrenceID: destination.occurrenceID)
    }
    expected.clefEvents += source.clefEvents.filter { $0.tick == 0 }.map {
        .init(tick: tick, clef: $0.clef, scope: $0.scope, measureOccurrenceID: destination.occurrenceID)
    }
    let plan = makeTestScorePerformancePlan(from: performed)
    let service = GrandStaffNotationLayoutService()
    func projection(_ score: MusicXMLScore) throws -> ScoreNotationProjection {
        try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: score)
    }
    func timeline(_ score: MusicXMLScore) throws -> ScoreAttributeTimeline {
        try MusicXMLCoreMapping.attributeTimeline(score)
    }
    let actualProjection = try projection(performed)
    let omittedProjection = try projection(omitted)
    let expectedProjection = try projection(expected)
    #expect(actualProjection.sourceNotes == omittedProjection.sourceNotes)
    #expect(actualProjection.performedOccurrences == omittedProjection.performedOccurrences)
    #expect(actualProjection.attributeChanges == expectedProjection.attributeChanges)
    #expect(omittedProjection.attributeChanges.filter { $0.tick == tick }.isEmpty)
    let changes = actualProjection.attributeChanges.filter { $0.tick == tick }
    #expect(changes.count == 2)
    #expect(changes.map(\.staff) == [1, 2])
    #expect(changes.map { $0.keySignature?.fifths } == [2, -2])
    #expect(changes.map { $0.previousKeySignature?.fifths } == [4, 4])
    #expect(changes.map { $0.clef?.signToken } == ["G", "F"])
    #expect(changes.map(\.meterText) == ["1/4", "1/4"])

    let actualContext = GrandStaffNotationContext(attributeTimeline: try timeline(performed), atTick: tick)
    let omittedContext = GrandStaffNotationContext(attributeTimeline: try timeline(omitted), atTick: tick)
    #expect(actualContext.keySignatures.compactMapValues(\.fifths) == [1: 2, 2: -2])
    #expect(actualContext.meters[1]?.displayText == "1/4")
    #expect(actualContext.trebleClefGlyphToken == .gClef)
    #expect(actualContext.bassClefGlyphToken == .fClef)
    #expect(actualContext != omittedContext)
    let actual = service.prepare(input: .init(projection: actualProjection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
    let control = service.prepare(input: .init(projection: expectedProjection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
    let without = service.prepare(input: .init(projection: omittedProjection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func render(_ prepared: GrandStaffNotationLayoutService.Prepared,
                        _ context: GrandStaffNotationContext) throws -> NotationRasterInk {
                let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
                    size: CGSize(width: width, height: 320), lineSpacing: 14,
                    prepared: prepared, overlay: .empty, context: context,
                    focusedHand: nil, scrollTick: Double(tick))
                return try notationRasterInk(presentation, colorScheme: theme)
            }
            let observed = try render(actual, actualContext)
            let explicit = try render(control, .init(attributeTimeline: try timeline(expected), atTick: tick))
            let missing = try render(without, omittedContext)
            #expect(observed.hash == explicit.hash)
            #expect(observed.hash != missing.hash)
            print("NOTATION_ATTRIBUTE_TRAVERSAL|\(width)|\(theme)|\(observed.hash)|\(missing.hash)")
        }
    }
}

@MainActor
@Test
func fixedHeaderHonorsStaffSpecificKeysAndSharedRestoration() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let notes = """
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <backup><duration>4</duration></backup>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        """
    func score(_ change: String) throws -> MusicXMLScore {
        let xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
            <measure number="1"><attributes><divisions>4</divisions><key><fifths>2</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>\(notes)</measure>
            <measure number="2"><attributes>\(change)</attributes>\(notes)</measure>
            <measure number="3"><attributes><key><fifths>-1</fifths></key></attributes>\(notes)</measure>
            </part></score-partwise>
            """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let variants = try [
        "<key><fifths>2</fifths></key>",
        "<key number=\"1\"><fifths>-5</fifths></key>",
        "<key number=\"2\"><fifths>-5</fifths></key>",
        "<key><fifths>-5</fifths></key>",
        "<key number=\"2\"><fifths>0</fifths></key>"
    ].map(score)
    let timelines = try variants.map { try MusicXMLCoreMapping.attributeTimeline($0) }
    let expected = [[2, 2], [-5, 2], [2, -5], [-5, -5], [2, 0]]
    for (index, timeline) in timelines.enumerated() {
        #expect([1, 2].map { timeline.keySignature(atTick: q, staffNumber: $0)?.fifths } == expected[index].map(Optional.some))
    }
    let before = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: q - 1) }
    let changed = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: q) }
    let restored = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: 2 * q) }
    for contexts in [before, restored] {
        #expect(contexts.allSatisfy { $0.clefs == contexts[0].clefs })
        #expect(contexts.allSatisfy { $0.keySignatures == contexts[0].keySignatures })
        #expect(contexts.allSatisfy { $0.meters == contexts[0].meters })
    }
    #expect(changed.indices.allSatisfy { i in changed.indices.allSatisfy { j in
        i == j || changed[i].keySignatures != changed[j].keySignatures
    } })
    let model = GrandStaffNotationPresentationViewModel()
    let plan = makeTestScorePerformancePlan(from: variants[0])
    let projection = try ScoreNotationProjection(sourceScore: variants[0])
        .associatingPerformance(plan: plan, sourceScore: variants[0], performedScore: variants[0])
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            let hashes = try changed.map { context in
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: variants[0].measures.map(MusicXMLCoreMapping.measure),
                    context: context, focusedHand: nil, scrollTick: Double(q))
                return try notationRasterInk(presentation, colorScheme: theme).hash
            }
            #expect(Set(hashes).count == variants.count)
            print("NOTATION_KEY_SCOPE|\(width)|\(theme)|\(hashes.joined(separator: "|"))")
        }
    }
}

@MainActor
@Test
func hiddenTraditionalKeysRetainAccidentalStateWithoutInkOrEmptyAttributeColumns() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let opening = "<attributes><divisions>4</divisions><key><fifths>0</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    func score(_ key: String, note middle: String? = nil) throws -> MusicXMLScore {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1">\(opening)\(note)</measure>
        <measure number="2"><attributes>\(key)</attributes>\(middle ?? note)</measure>
        <measure number="3">\(note)</measure>
        </part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let omitted = try score("")
    let visible = try score("<key><fifths>1</fifths></key>")
    let hidden = try score("<key print-object=\"no\"><fifths>1</fifths></key>")
    let explicit = try score("<key print-object=\"yes\"><fifths>1</fifths></key>")
    let sharp = note.replacingOccurrences(of: "<step>C</step>", with: "<step>F</step><alter>1</alter>")
    // MusicXML's pitch sequence places alter before octave.
    let hiddenSharp = try score("<key print-object=\"no\"><fifths>1</fifths></key>", note: sharp)
    let visibleSharp = try score("<key><fifths>1</fifths></key>", note: sharp)
    let sharpProjections = try [hiddenSharp, visibleSharp].map { try ScoreNotationProjection(sourceScore: $0)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: $0), sourceScore: $0, performedScore: $0) }
    let layoutService = GrandStaffNotationLayoutService()
    for (projection, source) in zip(sharpProjections, [hiddenSharp, visibleSharp]) {
        let prepared = layoutService.prepare(input: .init(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure)))
        let layout = layoutService.makeLayout(prepared: prepared, context: nil, viewportWidthStaffSpaces: 40, scrollTick: Double(q))
        #expect(layout.items.first { $0.tick == q }?.displayedAccidental == nil)
        #expect(projection.sourceNotes.first { $0.writtenOnTick == q }?.keySignature?.fifths == 1)
    }
    let sources = [omitted, visible, hidden, explicit]
    let plans = sources.map { makeTestScorePerformancePlan(from: $0) }
    #expect(plans.allSatisfy { $0.noteEvents == plans[0].noteEvents })
    let projections = try zip(plans, sources).map { try ScoreNotationProjection(sourceScore: $0.1)
        .associatingPerformance(plan: $0.0, sourceScore: $0.1, performedScore: $0.1) }
    let contexts = try sources.map { source in
        GrandStaffNotationContext(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(source), atTick: q)
    }
    let initial = GrandStaffNotationContext(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(omitted), atTick: 0)
    let model = GrandStaffNotationPresentationViewModel()
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func render(_ projection: ScoreNotationProjection, _ context: GrandStaffNotationContext) throws -> String {
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: omitted.measures.map(MusicXMLCoreMapping.measure),
                    context: context, focusedHand: nil, scrollTick: Double(q))
                return try notationRasterInk(presentation, colorScheme: theme).hash
            }
            for hashes in [try contexts.map { try render(projections[0], $0) },
                           try projections.map { try render($0, initial) }] {
                #expect(hashes[0] == hashes[2])
                #expect(hashes[1] == hashes[3])
                #expect(hashes[0] != hashes[1])
            }
            print("NOTATION_KEY_VISIBILITY|\(width)|\(theme)")
        }
    }
}

@MainActor
@Test
func explicitTraditionalKeyCancellationControlsNativeOrderWithoutChangingNotes() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let note = "<note><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    func score(_ cancellation: String) throws -> MusicXMLScore {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><key><fifths>2</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>\(note)</measure>
        <measure number="2"><attributes><key>\(cancellation)<fifths>1</fifths></key></attributes>\(note)</measure>
        <measure number="3">\(note)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let variants = try ["<cancel>2</cancel>", "<cancel location=\"left\">2</cancel>",
        "<cancel location=\"right\">2</cancel>", "<cancel location=\"before-barline\">2</cancel>",
        "<cancel>0</cancel>", "<cancel>-2</cancel>", ""].map(score)
    let plans = variants.map { makeTestScorePerformancePlan(from: $0) }
    #expect(plans.allSatisfy { $0.noteEvents == plans[0].noteEvents })
    let projections = try zip(plans, variants).map { try ScoreNotationProjection(sourceScore: $0.1)
        .associatingPerformance(plan: $0.0, sourceScore: $0.1, performedScore: $0.1) }
    let context = GrandStaffNotationContext(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(variants[0]), atTick: 0)
    let model = GrandStaffNotationPresentationViewModel()
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            let hashes = try projections.map { projection in
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320), lineSpacing: 14,
                    projection: projection, overlay: .empty, measureSpans: variants[0].measures.map(MusicXMLCoreMapping.measure),
                    context: context, focusedHand: nil, scrollTick: Double(q))
                return try notationRasterInk(presentation, colorScheme: theme).hash
            }
            #expect(hashes[0] == hashes[1])
            #expect(hashes[4] == hashes[6])
            #expect(Set([0, 2, 3, 4, 5].map { hashes[$0] }).count == 5)
            print("NOTATION_KEY_CANCEL|\(width)|\(theme)")
        }
    }
}

@MainActor
@Test
func traditionalKeysUseTheActiveClefAndCancellationUsesItsActualSideOfBarline() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let notes = """
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <backup><duration>4</duration></backup>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        """
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
    <measure number="1"><attributes><divisions>4</divisions><key><fifths>7</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
    <clef number="1"><sign>F</sign><line>4</line></clef><clef number="2"><sign>G</sign><line>2</line></clef></attributes>\(notes)</measure>
    <measure number="2"><attributes><key><fifths>-7</fifths></key></attributes>\(notes)</measure>
    <measure number="3"><attributes><key><cancel location="before-barline">-7</cancel><fifths>7</fifths></key>
    <clef number="1"><sign>C</sign><line>3</line></clef><clef number="2"><sign>C</sign><line>4</line></clef></attributes>\(notes)</measure>
    <measure number="4">\(notes)</measure>
    </part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: source), sourceScore: source, performedScore: source)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure)))
    let timeline = try MusicXMLCoreMapping.attributeTimeline(source)
    let initial = GrandStaffNotationContext(attributeTimeline: timeline, atTick: 0)
    let expectedFlats = [[2, 5, 1, 4, 0, 3, -1], [4, 7, 3, 6, 2, 5, 1]]
    let expectedSharps = [[7, 4, 8, 5, 2, 6, 3], [2, 6, 3, 7, 4, 8, 5]]
    for tick in [q, 2 * q] {
        let layout = service.makeLayout(prepared: prepared, context: initial,
            viewportWidthStaffSpaces: 120, scrollTick: Double(tick))
        let changes = layout.attributeChanges.filter { $0.tick == tick }.sorted { $0.staffNumber < $1.staffNumber }
        #expect(changes.count == 2)
        for change in changes {
            let index = change.staffNumber - 1
            let run = try #require(change.keyLayout.inline.first { !$0.cancellation })
            #expect(run.staffSteps == (tick == q ? expectedFlats[index] : expectedSharps[index]))
            if tick == 2 * q {
                let prior = try #require(change.keyLayout.beforeBarline)
                #expect(prior.staffSteps == expectedFlats[index])
            }
        }
    }
    #expect(initial.keyRun(staffNumber: 1)?.staffSteps == [6, 3, 7, 4, 1, 5, 2])
    #expect(initial.keyRun(staffNumber: 2)?.staffSteps == [8, 5, 9, 6, 3, 7, 4])
    let changed = GrandStaffNotationContext(attributeTimeline: timeline, atTick: 2 * q)
    #expect(changed.keyRun(staffNumber: 1)?.staffSteps == expectedSharps[0])
    #expect(changed.keyRun(staffNumber: 2)?.staffSteps == expectedSharps[1])
}

@MainActor
@Test
func writtenTraditionalKeyOctavesReachHeaderAndInlineInkWithoutChangingPerformance() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let notes = """
        <note><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <backup><duration>4</duration></backup>
        <note><pitch><step>F</step><alter>1</alter><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        """
    func score(header: String, change: String) throws -> MusicXMLScore {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><key><fifths>3</fifths>\(header)</key><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>\(notes)</measure>
        <measure number="2"><attributes><key><cancel location="before-barline">3</cancel><fifths>1</fifths>\(change)</key></attributes>\(notes)</measure>
        <measure number="3">\(notes)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let plain = try score(header: "", change: "")
    let written = try score(header: "<key-octave number=\"1\">4</key-octave><key-octave number=\"3\">6</key-octave>",
        change: "<key-octave number=\"1\">3</key-octave><key-octave number=\"2\" cancel=\"yes\">5</key-octave><key-octave number=\"3\" cancel=\"yes\">4</key-octave>")
    let plainPlan = makeTestScorePerformancePlan(from: plain)
    let writtenPlan = makeTestScorePerformancePlan(from: written)
    #expect(plainPlan.noteEvents == writtenPlan.noteEvents)
    let service = GrandStaffNotationLayoutService()
    let projection = try ScoreNotationProjection(sourceScore: written)
        .associatingPerformance(plan: writtenPlan, sourceScore: written, performedScore: written)
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: written.measures.map(MusicXMLCoreMapping.measure)))
    let timeline = try MusicXMLCoreMapping.attributeTimeline(written)
    let initial = GrandStaffNotationContext(attributeTimeline: timeline, atTick: 0)
    #expect(initial.keyRun(staffNumber: 1)?.staffSteps == [1, 5, 16])
    #expect(initial.keyRun(staffNumber: 2)?.staffSteps == [13, 3, 28])
    let layout = service.makeLayout(prepared: prepared, context: initial,
        viewportWidthStaffSpaces: 120, scrollTick: Double(q))
    let changes = layout.attributeChanges.filter { $0.tick == q }.sorted { $0.staffNumber < $1.staffNumber }
    #expect(changes.count == 2)
    for change in changes {
        let upper = change.staffNumber == 1
        #expect(change.keyLayout.inline.first?.staffSteps == [upper ? -6 : 6])
        #expect(change.keyLayout.beforeBarline?.staffSteps == (upper ? [5, 2] : [17, 14]))
    }
    let plainProjection = try ScoreNotationProjection(sourceScore: plain)
        .associatingPerformance(plan: plainPlan, sourceScore: plain, performedScore: plain)
    let plainTimeline = try MusicXMLCoreMapping.attributeTimeline(plain)
    let model = GrandStaffNotationPresentationViewModel()
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            for tick in [0, q] {
                func presentation(_ projection: ScoreNotationProjection, _ timeline: ScoreAttributeTimeline) -> GrandStaffNotationPresentation {
                    model.makePresentation(size: CGSize(width: width, height: 320), lineSpacing: 14,
                        projection: projection, overlay: .empty, measureSpans: written.measures.map(MusicXMLCoreMapping.measure),
                        context: .init(attributeTimeline: timeline, atTick: tick), focusedHand: nil,
                        scrollTick: Double(tick))
                }
                let control = presentation(plainProjection, plainTimeline)
                let actual = presentation(projection, timeline)
                let viewport = actual.viewportLayout
                func verifyExtent(_ run: GrandStaffKeyLayout.Run, staff: Int, scale: Double) {
                    for step in run.additionalInkStaffSteps(scale: scale) {
                        let y = viewport.yPosition(staffStep: step, staffNumber: staff) + viewport.canvasYOffset
                        #expect(y >= 0 && y <= viewport.requiredHeight)
                    }
                }
                for staff in [1, 2] {
                    if let run = viewport.context?.keyRun(staffNumber: staff) {
                        verifyExtent(run, staff: staff, scale: 1)
                    }
                }
                for change in actual.notationLayout.attributeChanges {
                    for run in change.keyLayout.inline + [change.keyLayout.beforeBarline].compactMap({ $0 }) {
                        verifyExtent(run, staff: change.staffNumber, scale: 0.82)
                    }
                }
                let actualInk = try notationRasterInk(actual, colorScheme: theme)
                let controlInk = try notationRasterInk(control, colorScheme: theme)
                #expect(actualInk.hash != controlInk.hash)
                print("NOTATION_KEY_OCTAVE|\(width)|\(theme)|\(tick)|\(actualInk.hash)|\(controlInk.hash)")
            }
        }
    }
}

@MainActor
@Test
func nonTraditionalKeyStateControlsAccidentalsByStaffAndRestoresAcrossRepeat() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let notes = """
        <note><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <note><pitch><step>B</step><alter>-1</alter><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <backup><duration>8</duration></backup>
        <note><pitch><step>F</step><alter>1</alter><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        <note><pitch><step>B</step><alter>-1</alter><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        """
    let custom = """
        <key number="1"><key-step>F</key-step><key-alter>1</key-alter><key-accidental>sharp</key-accidental>
        <key-step>B</key-step><key-alter>-1</key-alter><key-accidental>flat</key-accidental>
        <key-step>C</key-step><key-alter>0.5</key-alter><key-accidental>quarter-sharp</key-accidental></key>
        """
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
    <measure number="1"><attributes><divisions>4</divisions><key><fifths>3</fifths></key><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves>
    <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>\(notes)</measure>
    <measure number="2"><attributes>\(custom)</attributes>\(notes)</measure>
    <measure number="3"><barline location="left"><repeat direction="forward"/></barline>\(notes)</measure>
    <measure number="4"><attributes><key/></attributes>\(notes)<barline><repeat direction="backward"/></barline></measure>
    <measure number="5">\(notes)</measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    #expect(source.keySignatureEvents.count == 3)
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let performed = result.score
    var control = performed
    control.keySignatureEvents = []
    let plan = makeTestScorePerformancePlan(from: performed)
    #expect(plan.noteEvents == makeTestScorePerformancePlan(from: control).noteEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
    let timeline = try MusicXMLCoreMapping.attributeTimeline(performed)
    for visit in performed.measures {
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: visit.startTick)
        let layout = service.makeLayout(prepared: prepared, context: context,
            viewportWidthStaffSpaces: 120, scrollTick: Double(visit.startTick + q))
        for staff in [1, 2] {
            let items = layout.items.filter { $0.staffNumber == staff && $0.tick >= visit.startTick && $0.tick < visit.endTick }
                .sorted { $0.tick < $1.tick }
            let expected: [Bool]
            switch visit.sourceMeasureIndex {
            case 1: expected = [false, true]
            case 2, 3: expected = staff == 1 ? [false, false] : [false, true]
            default: expected = [true, true]
            }
            #expect(items.map { $0.displayedAccidental != nil } == expected,
                "measure=\(visit.sourceMeasureIndex) occurrence=\(visit.occurrenceIndex) staff=\(staff)")
        }
    }
}


@MainActor
@Test
func mixedKeyGlyphsUseTheirSourceOrderInHeaderAndInlineWithoutChangingPerformance() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let note = """
        <note><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <backup><duration>4</duration></backup>
        <note><pitch><step>B</step><alter>-1</alter><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        """
    func score(glyph: String, hidden: Bool = false) throws -> MusicXMLScore {
        let visibility = hidden ? " print-object=\"no\"" : ""
        let mixed = """
        <key\(visibility)><key-step>F</key-step><key-alter>1</key-alter><key-accidental>sharp</key-accidental>
        <key-step>C</key-step><key-alter>0.5</key-alter><key-accidental smufl="\(glyph)">other</key-accidental>
        <key-step>B</key-step><key-alter>-1</key-alter><key-accidental>flat</key-accidental>
        <key-octave number="3">5</key-octave></key>
        """
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions>\(mixed)<time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>\(note)</measure>
        <measure number="2"><attributes>\(mixed)</attributes>\(note)</measure>
        <measure number="3">\(note)</measure>
        </part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let visible = try score(glyph: "accidentalQuarterToneSharpStein")
    let different = try score(glyph: "accidentalQuarterToneSharpArrowDown")
    let hidden = try score(glyph: "accidentalQuarterToneSharpStein", hidden: true)
    let model = GrandStaffNotationPresentationViewModel()
    let service = GrandStaffNotationLayoutService()
    let plan = makeTestScorePerformancePlan(from: visible)
    let names = ["accidentalSharp", "accidentalQuarterToneSharpStein", "accidentalFlat"]
    for other in [different, hidden] {
        #expect(makeTestScorePerformancePlan(from: other).noteEvents == plan.noteEvents)
    }
    func projection(_ score: MusicXMLScore) throws -> ScoreNotationProjection {
        try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    }
    func context(_ score: MusicXMLScore, at tick: Int) throws -> GrandStaffNotationContext {
        .init(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(score), atTick: tick)
    }
    let prepared = service.prepare(input: .init(projection: try projection(visible), measureSpans: visible.measures.map(MusicXMLCoreMapping.measure)))
    for staff in [1, 2] {
        let run = try #require(context(visible, at: 0).keyRun(staffNumber: staff))
        #expect(run.glyphs.map(\.ink.glyphName) == names)
        #expect(run.glyphs.map(\.sourceIndex) == [0, 1, 2])
        #expect(run.staffSteps == (staff == 1 ? [8, 5, 11] : [6, 3, 23]))
        #expect(try context(hidden, at: 0).keyRun(staffNumber: staff) == nil)
    }
    let inline = service.makeLayout(prepared: prepared, context: try context(visible, at: 0),
        viewportWidthStaffSpaces: 120, scrollTick: Double(q))
    let changes = inline.attributeChanges.filter { $0.tick == q }
    #expect(changes.count == 2)
    for change in changes {
        #expect(change.keyLayout.inline.first?.glyphs.map(\.ink.glyphName) == names)
        #expect(try change.keyLayout.inline.first?.staffSteps == context(visible, at: q).keyRun(staffNumber: change.staffNumber)?.staffSteps)
    }
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            for tick in [0, q] {
                func presentation(_ score: MusicXMLScore) throws -> GrandStaffNotationPresentation {
                    model.makePresentation(size: CGSize(width: width, height: 320), lineSpacing: 14,
                        projection: try projection(score), overlay: .empty, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
                        context: try context(score, at: tick), focusedHand: nil, scrollTick: Double(tick))
                }
                let a = try presentation(visible)
                let b = try presentation(different)
                let c = try presentation(hidden)
                #expect(a.notationLayout.items.map(\.displayedAccidental) == b.notationLayout.items.map(\.displayedAccidental))
                #expect(a.notationLayout.items.map(\.displayedAccidental) == c.notationLayout.items.map(\.displayedAccidental))
                let ink = try notationRasterInk(a, colorScheme: theme)
                let variant = try notationRasterInk(b, colorScheme: theme)
                let suppressed = try notationRasterInk(c, colorScheme: theme)
                #expect(ink.hash != variant.hash && ink.hash != suppressed.hash)
                print("KEY_NONTRADITIONAL_NATIVE width=\(width) theme=\(theme) tick=\(tick) visible=\(ink.hash) alternate=\(variant.hash) hidden=\(suppressed.hash)")
            }
        }
    }
}

@Test
func midMeasureKeyChangeResetsOnlyTheAffectedStaffAccidentalState() throws {
    let note = "<note><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let lowerNote = note.replacingOccurrences(of: "<octave>4</octave>", with: "<octave>3</octave>")
        .replacingOccurrences(of: "<staff>1</staff>", with: "<staff>2</staff>")
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
    <measure number="1"><attributes><divisions>4</divisions><key><fifths>0</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
    \(note)\(note)<attributes><key number="1"><key-step>F</key-step><key-alter>-1</key-alter></key></attributes>\(note)\(note)
    <backup><duration>16</duration></backup>\(lowerNote)\(lowerNote)\(lowerNote)\(lowerNote)
    </measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: source), sourceScore: source, performedScore: source)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure)))
    let context = GrandStaffNotationContext(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(source), atTick: 0)
    let layout = service.makeLayout(prepared: prepared, context: context,
        viewportWidthStaffSpaces: 120, scrollTick: 0)
    for staff in [1, 2] {
        let items = layout.items.filter { $0.staffNumber == staff }.sorted { $0.tick < $1.tick }
        #expect(items.map { $0.displayedAccidental != nil } == (staff == 1 ? [true, false, true, false] : [true, false, false, false]))
    }
}

@MainActor
@Test(arguments: [false, true])
func writtenKeyStylesReachHeaderAndInlineCanvasWithoutChangingPerformance(mixed: Bool) throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let body = mixed
        ? "<key-step>F</key-step><key-alter>1</key-alter><key-step>B</key-step><key-alter>-1</key-alter><key-step>C</key-step><key-alter>0.5</key-alter>"
        : "<fifths>3</fifths>"
    let styles = [
        "",
        "color=\"#FF0000\"",
        "color=\"#800000FF\"",
        "color=\"#00FF0000\"",
        "font-size=\"18\"",
        "font-size=\"x-small\"",
        "relative-x=\"20\" relative-y=\"10\"",
        "default-x=\"20\" relative-x=\"10\" default-y=\"20\" relative-y=\"10\"",
        "default-x=\"30\" default-y=\"30\"",
        "default-y=\"-30\"",
        "print-object=\"no\" color=\"#FF0000\" font-size=\"18\" relative-y=\"30\""
    ]
    func score(_ style: String) throws -> MusicXMLScore {
        let notes = """
        <note><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <backup><duration>4</duration></backup>
        <note><pitch><step>F</step><alter>1</alter><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        """
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><key><fifths>0</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>\(notes)</measure>
        <measure number="2"><attributes><key \(style)>\(body)</key></attributes>\(notes)</measure>
        <measure number="3">\(notes)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let scores = try styles.map(score)
    let plans = scores.map { makeTestScorePerformancePlan(from: $0) }
    #expect(plans.allSatisfy { $0.noteEvents == plans[0].noteEvents })
    let projections = try zip(plans, scores).map { try ScoreNotationProjection(sourceScore: $0.1)
        .associatingPerformance(plan: $0.0, sourceScore: $0.1, performedScore: $0.1) }
    let service = GrandStaffNotationLayoutService()
    let prepared = zip(projections, scores).map { service.prepare(input: .init(projection: $0.0, measureSpans: $0.1.measures.map(MusicXMLCoreMapping.measure))) }
    let timelines = try scores.map { try MusicXMLCoreMapping.attributeTimeline($0) }
    let contexts = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: q) }
    let initial = GrandStaffNotationContext(attributeTimeline: timelines[0], atTick: 0)
    let model = GrandStaffNotationPresentationViewModel()
    for width in [480, 800, 1600] {
        for theme in [ColorScheme.light, .dark] {
            func render(_ source: GrandStaffNotationLayoutService.Prepared, _ context: GrandStaffNotationContext) throws -> NotationRasterInk {
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320), lineSpacing: 14,
                    prepared: source, overlay: .empty, context: context, focusedHand: nil, scrollTick: Double(q))
                return try notationRasterInk(presentation, colorScheme: theme)
            }
            let headers = try contexts.map { try render(prepared[0], $0) }
            let inline = try prepared.map { try render($0, initial) }
            for samples in [headers, inline] {
                #expect(samples[1].red > 0 && samples[1].blue == 0)
                #expect(samples[2].blue > 0 && samples[2].red == 0)
                #expect(samples[3].red == 0 && samples[3].blue == 0 && samples[3].hash != samples[0].hash)
                #expect(Set([0, 4, 5].map { samples[$0].hash }).count == 3)
                #expect(samples[7].hash == samples[8].hash)
                #expect(Set([0, 6, 7, 9].map { samples[$0].hash }).count == 4)
                #expect(samples[10].red == 0 && samples[10].hash != samples[0].hash)
            }
            print("NOTATION_KEY_STYLE|\(mixed)|\(width)|\(theme)|\(headers.map(\.hash).joined(separator: "|"))|\(inline.map(\.hash).joined(separator: "|"))")
        }
    }
}

@MainActor
@Test(arguments: [false, true], [false, true])
func splitPianoHeaderUsesEachWrittenPartAndRestoresItsOwnAttributes(lowerFirst: Bool, explicitStaff: Bool) throws {
    try PianoNotationFont.register()
    let order = lowerFirst ? ["lower", "upper"] : ["upper", "lower"]
    let q = ScoreTimebase.ticksPerQuarter
    let partList = order.map { id in
        "<score-part id=\"\(id)\"><part-name>Piano \(id == "upper" ? "RH" : "LH")</part-name></score-part>"
    }.joined()
    let parts = order.map { id in
        let upper = id == "upper"
        let attributes = """
        <divisions>4</divisions><key><fifths>\(upper ? 2 : -2)</fifths></key><time><beats>\(upper ? 3 : 6)</beats><beat-type>\(upper ? 4 : 8)</beat-type></time><clef><sign>\(upper ? "G" : "F")</sign><line>\(upper ? 2 : 4)</line></clef>
        """
        let changed = upper
            ? "<key><fifths>4</fifths></key><clef><sign>C</sign><line>3</line></clef>"
            : "<key><key-step>B</key-step><key-alter>-1</key-alter><key-step>C</key-step><key-alter>0.5</key-alter></key><clef><sign>G</sign><line>1</line></clef>"
        let note = """
        <note><pitch><step>\(upper ? "F" : "B")</step><alter>\(upper ? 1 : -1)</alter><octave>\(upper ? 4 : 3)</octave></pitch><duration>12</duration><type>half</type><dot/>\(explicitStaff ? "<staff>1</staff>" : "")</note>
        """
        return """
        <part id="\(id)"><measure number="1"><attributes>\(attributes)</attributes>\(note)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(note)</measure>
        <measure number="3"><attributes>\(changed)</attributes>\(note)<barline><repeat direction="backward"/></barline></measure>
        <measure number="4">\(note)</measure></part>
        """
    }.joined()
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data("<score-partwise version=\"4.0\"><part-list>\(partList)</part-list>\(parts)</score-partwise>".utf8))
    let instruments = MusicXMLPianoInstrumentClassifier().classify(in: source)
    let instrument = try #require(instruments.first)
    #expect(instruments.count == 1)
    #expect(instrument.grandStaffPartAssignments.count == 2)
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source,
        primaryPartID: "upper", includedPartIDs: Set(order))
    #expect(result.approximationReason == nil)
    let performed = result.score
    let spans = performed.measures.filter { $0.partID == "upper" }
    #expect(spans.map(\.sourceMeasureIndex) == [1, 2, 3, 2, 3, 4])
    let plan = makeTestScorePerformancePlan(from: performed)
    let projection = try ScoreNotationProjection(sourceScore: source, instruments: instruments)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed, instruments: instruments)
    let timeline = try instrument.attributeTimeline(for: performed)
    let writtenTimeline = try instrument.attributeTimeline(for: source)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: spans.map(MusicXMLCoreMapping.measure)))
    let model = GrandStaffNotationPresentationViewModel()
    for visit in spans {
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: visit.startTick)
        let changed = visit.sourceMeasureIndex >= 3
        #expect(context.keySignatures[1]?.fifths == (changed ? 4 : 2))
        #expect(context.keySignatures[2]?.fifths == (changed ? nil : -2))
        if changed {
            #expect(context.keySignatures[2]?.alterations.map(\.step) == ["B", "C"])
        }
        #expect(context.meters[1]?.displayText == "3/4")
        #expect(context.meters[2]?.displayText == "6/8")
        #expect(context.trebleClef?.signToken == (changed ? "C" : "G"))
        #expect(context.trebleClef?.line == (changed ? 3 : 2))
        #expect(context.bassClef?.signToken == (changed ? "G" : "F"))
        #expect(context.bassClef?.line == (changed ? 1 : 4))
        let layout = service.makeLayout(prepared: prepared, context: context, viewportWidthStaffSpaces: 100,
            scrollTick: Double(visit.startTick + q))
        #expect(Set(layout.items.filter { $0.tick == visit.startTick }.map(\.staffNumber)) == Set([1, 2]))
        let written = try #require(source.measures.first {
            $0.partID == "upper" && $0.sourceMeasureIndex == visit.sourceMeasureIndex
        })
        let writtenContext = GrandStaffNotationContext(attributeTimeline: writtenTimeline, atTick: written.startTick)
        #expect(context.clefs == writtenContext.clefs)
        #expect(context.keySignatures == writtenContext.keySignatures)
        #expect(context.meters == writtenContext.meters)

        let expected = GrandStaffNotationContext(
            trebleClef: .init(signToken: changed ? "C" : "G", line: changed ? 3 : 2, octaveChange: nil, numberToken: nil),
            bassClef: .init(signToken: changed ? "G" : "F", line: changed ? 1 : 4, octaveChange: nil, numberToken: nil),
            keySignatures: [
                1: try #require(timeline.keySignature(atTick: visit.startTick, partID: "upper", staffNumber: 1)).signature,
                2: try #require(timeline.keySignature(atTick: visit.startTick, partID: "lower", staffNumber: 1)).signature
            ],
            meters: [1: .init(beats: 3, beatType: 4), 2: .init(beats: 6, beatType: 8)])
        for width in [480, 800, 1600] {
            for theme in [ColorScheme.light, .dark] {
                func render(_ header: GrandStaffNotationContext) throws -> NotationRasterInk {
                    let presentation = model.makePresentation(size: CGSize(width: width, height: 320), lineSpacing: 14,
                        prepared: prepared, overlay: .empty, context: header, focusedHand: nil,
                        scrollTick: Double(visit.startTick))
                    return try notationRasterInk(presentation, colorScheme: theme)
                }
                let actual = try render(context)
                let reference = try render(expected)
                let missing = try render(.init())
                #expect(actual.hash == reference.hash)
                #expect(actual.hash != missing.hash)
                print("NOTATION_PART_ROLE|\(lowerFirst)|\(explicitStaff)|\(visit.startTick)|\(width)|\(theme)|\(actual.hash)|\(reference.hash)|\(missing.hash)")
            }
        }
    }
}

@MainActor
@Test(arguments: ["G", "F", "C"], [-2, -1, 0, 1, 2])
func transposingClefsKeepWrittenPitchPlacementAndRepeatIdentity(sign: String, octave: Int) throws {
    try PianoNotationFont.register()
    let line = sign == "G" ? 2 : sign == "F" ? 4 : 3
    let base = sign == "G" ? -2 : sign == "F" ? 10 : 4
    let q = ScoreTimebase.ticksPerQuarter
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>"
    func clef(_ change: Int) -> String {
        "<clef><sign>\(sign)</sign><line>\(line)</line><clef-octave-change>\(change)</clef-octave-change></clef>"
    }
    func score(_ change: Int) throws -> MusicXMLScore {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><key><fifths>1</fifths><key-octave number="1">4</key-octave></key><time><beats>1</beats><beat-type>4</beat-type></time>\(clef(0))</attributes>\(note)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(note)</measure>
        <measure number="3"><attributes>\(clef(change))</attributes>\(note)<barline><repeat direction="backward"/></barline></measure>
        <measure number="4">\(note)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let source = try score(octave)
    let control = try score(0)
    let expander = MusicXMLStructureExpander()
    let performed = expander.expandRepeatAndEndingIfPossible(score: source)
    let performedControl = expander.expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: performed)
    let controlPlan = makeTestScorePerformancePlan(from: performedControl)
    #expect(plan.noteEvents == controlPlan.noteEvents)
    #expect(performed.measures.map(\.sourceMeasureIndex) == [1, 2, 3, 2, 3, 4])
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
    let timeline = try MusicXMLCoreMapping.attributeTimeline(performed)
    let model = GrandStaffNotationPresentationViewModel()
    for visit in performed.measures {
        let changed = visit.sourceMeasureIndex >= 3
        let expectedOctave = changed ? octave : 0
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: visit.startTick)
        let layout = service.makeLayout(prepared: prepared, context: context, viewportWidthStaffSpaces: 100,
            scrollTick: Double(visit.startTick))
        let item = try #require(layout.items.first { $0.tick == visit.startTick })
        #expect(item.staffStep == base - 7 * expectedOctave)
        #expect(context.keyRun(staffNumber: 1)?.staffSteps == [base + 3 - 7 * expectedOctave])
        #expect(timeline.clef(atTick: visit.startTick, partID: "P1", staffNumber: 1)?.octaveChange == expectedOctave)
        if sign != "C" {
            let expectedCodePoint = sign == "G"
                ? [-2: 0xE051, -1: 0xE052, 0: 0xE050, 1: 0xE053, 2: 0xE054][expectedOctave]
                : [-2: 0xE063, -1: 0xE064, 0: 0xE062, 1: 0xE065, 2: 0xE066][expectedOctave]
            #expect(context.trebleClefSymbol.unicodeScalars.first?.value == UInt32(expectedCodePoint!))
        }
        if visit.sourceMeasureIndex == 3 {
            // Change only fixed-header clef ink; the key and all prepared body geometry are identical.
            let initial = GrandStaffNotationContext(trebleClef: .init(signToken: sign, line: line,
                octaveChange: 0, numberToken: nil))
            let shifted = GrandStaffNotationContext(trebleClef: .init(signToken: sign, line: line,
                octaveChange: octave, numberToken: nil))
            let full = model.makePresentation(size: CGSize(width: 800, height: 320), lineSpacing: 14,
                prepared: prepared, overlay: .empty, context: shifted, focusedHand: nil,
                scrollTick: Double(visit.startTick + q))
            let unchanged = model.makePresentation(size: CGSize(width: 800, height: 320), lineSpacing: 14,
                prepared: prepared, overlay: .empty, context: initial, focusedHand: nil,
                scrollTick: Double(visit.startTick + q))
            let a = try notationRasterInk(full), b = try notationRasterInk(unchanged)
            #expect((a.hash == b.hash) == (octave == 0))
            print("CLEF_OCTAVE_INK|\(sign)|\(octave)|\(visit.occurrenceIndex)|\(a.hash)|\(b.hash)")
            if octave != 0 {
                let change = try #require(layout.attributeChanges.first {
                    $0.tick == visit.startTick && $0.staffNumber == 1
                })
                #expect(change.clefPlacements.first?.source.octaveChange == octave)
                #expect(change.clefPlacements.first?.glyph == context.trebleClefGlyphToken)
            }
        }
    }
}

@Test(arguments: ["G", "F", "C"], [-2, -1, 0, 1, 2])
func inlineClefColumnReservesMeasuredWidthForFollowingAttributes(sign: String, octave: Int) throws {
    try PianoNotationFont.register()
    let line = sign == "G" ? 2 : sign == "F" ? 4 : 3
    let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><key><fifths>0</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note></measure>
        <measure number="2"><attributes><key><fifths>3</fifths></key><time><beats>2</beats><beat-type>4</beat-type></time><clef after-barline="yes"><sign>\(sign)</sign><line>\(line)</line><clef-octave-change>\(octave)</clef-octave-change></clef></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><type>half</type></note></measure>
        </part></score-partwise>
        """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: source), sourceScore: source, performedScore: source)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure)))
    let tick = ScoreTimebase.ticksPerQuarter
    let layout = service.makeLayout(prepared: prepared, context: nil, viewportWidthStaffSpaces: 100,
        scrollTick: Double(tick))
    let change = try #require(layout.attributeChanges.first { $0.tick == tick && $0.staffNumber == 1 })
    let clefRight = try #require(change.clefPlacements.first).maxX
    let key = try #require(change.keyLayout.inline.first)
    let meter = try #require(change.meterInk)
    #expect(key.x >= clefRight + 0.2 - 1e-8)
    #expect(meter.bounds.minX >= key.x + key.width + 0.4 - 1e-8)
    print("CLEF_COLUMN|\(sign)|\(octave)|\(GrandStaffMeterInk.inlineStart(clef: sign))|\(clefRight)|\(key.x)|\(meter.bounds.minX)")
}

@MainActor
@Test(arguments: ["visible", "hidden", "none"])
func clefVisibilityPreservesPrimaryWrittenStateAcrossRepeats(kind: String) throws {
    try PianoNotationFont.register()
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let variant: String = switch kind {
    case "visible": "<clef><sign>F</sign><line>4</line></clef>"
    case "hidden": "<clef print-object=\"no\"><sign>F</sign><line>4</line></clef>"
    default: "<clef><sign>none</sign></clef>"
    }
    func score(_ declaration: String) throws -> MusicXMLScore {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>\(note)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(note)</measure>
        <measure number="3"><attributes>\(declaration)</attributes>\(note)<barline><repeat direction="backward"/></barline></measure>
        <measure number="4">\(note)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let source = try score(variant), control = try score("")
    let expander = MusicXMLStructureExpander()
    let performed = expander.expandRepeatAndEndingIfPossible(score: source)
    let performedControl = expander.expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: performed)
    #expect(plan.noteEvents == makeTestScorePerformancePlan(from: performedControl).noteEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
    let timeline = try MusicXMLCoreMapping.attributeTimeline(performed)
    #expect(performed.measures.map(\.sourceMeasureIndex) == [1, 2, 3, 2, 3, 4])
    for visit in performed.measures {
        let changed = visit.sourceMeasureIndex >= 3
        let bassPrimary = changed && (kind == "visible" || kind == "hidden")
        let hiddenPrimary = changed && (kind == "hidden" || kind == "none")
        let expectedSign = bassPrimary ? "F" : changed && kind == "none" ? "none" : "G"
        let event = try #require(timeline.clef(atTick: visit.startTick, partID: "P1", staffNumber: 1))
        #expect(event.signToken == expectedSign)
        #expect(event.clef.isPrintObjectVisible == !hiddenPrimary)
        let native = try #require(performed.clef(atTick: visit.startTick, partID: "P1", staffNumber: 1))
        #expect(native.clef.style.sourceAttributes.sourceValue(for: "print-object") == (changed && kind == "hidden" ? "no" : nil))
        #expect(event.clef == MusicXMLCoreMapping.clef(native.clef))
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: visit.startTick)
        #expect(context.trebleClefSymbol == (hiddenPrimary ? "" : bassPrimary ? GrandStaffGlyphToken.fClef.glyph : GrandStaffGlyphToken.gClef.glyph))
        let layout = service.makeLayout(prepared: prepared, context: context, viewportWidthStaffSpaces: 100, scrollTick: Double(visit.startTick))
        let item = try #require(layout.items.first { $0.tick == visit.startTick })
        #expect(item.staffStep == (bassPrimary ? 10 : -2))
        if visit.sourceMeasureIndex == 3 || visit.sourceMeasureIndex == 4 {
            let visible = GrandStaffNotationContext(trebleClef: .init(signToken: bassPrimary ? "F" : "G",
                line: event.line ?? 3, octaveChange: event.octaveChange, numberToken: event.numberToken),
                bassClef: context.bassClef,
                keySignatures: context.keySignatures, meters: context.meters)
            let model = GrandStaffNotationPresentationViewModel()
            let actual = model.makePresentation(size: CGSize(width: 800, height: 320), lineSpacing: 14,
                prepared: prepared, overlay: .empty, context: context, focusedHand: nil,
                scrollTick: Double(visit.startTick))
            let forcedVisible = model.makePresentation(size: CGSize(width: 800, height: 320), lineSpacing: 14,
                prepared: prepared, overlay: .empty, context: visible, focusedHand: nil,
                scrollTick: Double(visit.startTick))
            let actualInk = try notationRasterInk(actual), controlInk = try notationRasterInk(forcedVisible)
            #expect((actualInk.hash != controlInk.hash) == hiddenPrimary)
            print("CLEF_VISIBILITY|\(kind)|\(visit.occurrenceIndex)|\(actualInk.hash)|\(controlInk.hash)")
        }
        if visit.sourceMeasureIndex == 3 {
            let changes = layout.attributeChanges.filter { $0.tick == visit.startTick && $0.staffNumber == 1 }
            #expect(changes.isEmpty == (kind == "hidden" || kind == "none"))
            #expect(!layout.attributeChanges.contains { $0.tick == visit.startTick && $0.staffNumber == 2 })
        }
    }
}

@Test(arguments: [1, 2], [("F", 0), ("F", 3), ("none", 0), ("none", 3)])
func hiddenClefWithSharedKeyAndMeterUsesWrittenPitchWithoutInk(staff: Int, declaration: (String, Int)) throws {
    try PianoNotationFont.register()
    let (sign, octave) = declaration
    let line = sign == "F" ? "<line>4</line>" : ""
    let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note></measure>
        <measure number="2"><attributes><key number="\(staff)"><fifths>1</fifths><key-octave number="1">4</key-octave></key><time number="\(staff)"><beats>2</beats><beat-type>4</beat-type></time><clef number="\(staff)" print-object="no" id="hidden-clef" relative-y="7"><sign>\(sign)</sign>\(line)<clef-octave-change>\(octave)</clef-octave-change></clef></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><type>half</type><staff>\(staff)</staff></note></measure>
        </part></score-partwise>
        """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let timeline = try MusicXMLCoreMapping.attributeTimeline(source)
    let tick = ScoreTimebase.ticksPerQuarter
    let event = try #require(timeline.clef(atTick: tick, partID: "P1", staffNumber: staff))
    let native = try #require(source.clef(atTick: tick, partID: "P1", staffNumber: staff))
    #expect(native.clef.style.sourceAttributes.sourceValue(for: "id") == "hidden-clef")
    #expect(native.clef.style.sourceAttributes.sourceValue(for: "relative-y") == "7")
    #expect(event.clef == MusicXMLCoreMapping.clef(native.clef))
    let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
    let glyph = staff == 1 ? context.trebleClefSymbol : context.bassClefSymbol
    let hiddenInk = GrandStaffClefInk.make(glyph: glyph, signToken: sign, octaveChange: octave)
    #expect(glyph.isEmpty && hiddenInk.path.isEmpty && hiddenInk.advance == 0)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: source), sourceScore: source, performedScore: source)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure)))
    let layout = service.makeLayout(prepared: prepared, context: context, viewportWidthStaffSpaces: 100,
        scrollTick: Double(tick))
    let item = try #require(layout.items.first { $0.tick == tick })
    let expectedStep = sign == "none" ? -2 : 10 - 7 * octave
    #expect(item.staffNumber == staff && item.staffStep == expectedStep)
    let change = try #require(layout.attributeChanges.first { $0.tick == tick && $0.staffNumber == staff })
    #expect(change.clefPlacements.isEmpty)
    #expect(change.keyLayout.inline.first?.glyphs.first?.staffStep == expectedStep + 3)
    #expect(change.meterInk != nil)
    #expect(change.keyLayout.inline.first?.x == GrandStaffMeterInk.inlineStart(clef: nil))
}


@Test(arguments: ["cue", "full", "grace-cue", "large"], [true, false])
func additionalClefsAreLocalWrittenDeclarationsNotPersistentPitchState(size: String, hidden: Bool) throws {
    try PianoNotationFont.register()
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let primary = "<clef><sign>G</sign><line>2</line></clef>"
    let auxiliary = "<clef additional=\"yes\" size=\"\(size)\" print-object=\"\(hidden ? "no" : "yes")\" id=\"cue-clef\"><sign>F</sign><line>1</line></clef>"
    func parse(_ extra: String) throws -> MusicXMLScore {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time>\(primary)</attributes>\(note)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(note)</measure>
        <measure number="3"><attributes>\(extra)</attributes>\(note)<barline><repeat direction="backward"/></barline></measure>
        <measure number="4">\(note)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let source = try parse(auxiliary)
    let control = try parse("")
    let expander = MusicXMLStructureExpander()
    let performed = expander.expandRepeatAndEndingIfPossible(score: source)
    let performedControl = expander.expandRepeatAndEndingIfPossible(score: control)
    let plan = makeTestScorePerformancePlan(from: performed)
    #expect(plan.noteEvents == makeTestScorePerformancePlan(from: performedControl).noteEvents)
    #expect(performed.measures.map(\.sourceMeasureIndex) == [1, 2, 3, 2, 3, 4])
    #expect(source.clefEvents.filter { $0.clef.style.sourceAttributes.sourceValue(for: "additional") == "yes" }.count == 1)
    let writtenVisits = performed.measures.filter { $0.sourceMeasureIndex == 3 }
    let copied = performed.clefEvents.filter { $0.clef.style.sourceAttributes.sourceValue(for: "id") == "cue-clef" }
    #expect(copied.map(\.tick) == writtenVisits.map(\.startTick))
    #expect(copied.allSatisfy { $0.clef.style.sourceAttributes.sourceValue(for: "size") == size && $0.line == 1 })
    let timeline = try MusicXMLCoreMapping.attributeTimeline(performed)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
    for visit in performed.measures {
        let current = try #require(timeline.clef(atTick: visit.startTick, partID: "P1", staffNumber: 1))
        #expect(current.signToken == "G")
        let header = GrandStaffNotationContext(attributeTimeline: timeline, atTick: visit.startTick)
        #expect(header.trebleClefGlyphToken == .gClef)
        let layout = service.makeLayout(prepared: prepared, context: header, viewportWidthStaffSpaces: 100,
            scrollTick: Double(visit.startTick))
        let item = try #require(layout.items.first { $0.tick == visit.startTick })
        #expect(item.staffStep == -2)
        let local = layout.attributeChanges.filter { $0.tick == visit.startTick && $0.staffNumber == 1 }
        #expect(local.isEmpty == (hidden || visit.sourceMeasureIndex != 3))
    }
}

@Test(arguments: [1, 2], [true, false])
func additionalClefNeverReplacesSimultaneousPrimaryOrInitialHeader(staff: Int, additionalFirst: Bool) throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let primary = "<clef number=\"\(staff)\"><sign>C</sign><line>3</line></clef>"
    let additional = "<clef number=\"\(staff)\" additional=\"yes\" size=\"cue\" id=\"first-cue\"><sign>G</sign><line>5</line></clef>"
    let later = "<clef number=\"\(staff)\" additional=\"yes\" size=\"full\" id=\"later-cue\"><sign>F</sign><line>1</line></clef>"
    let initial = additionalFirst ? additional + primary : primary + additional
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>"
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
    <measure number="1"><attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>\(initial)</attributes>\(note)</measure>
    <measure number="2"><attributes>\(later)</attributes>\(note)</measure>
    <measure number="3">\(note)</measure></part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    #expect(source.clefEvents.count == 3)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: source), sourceScore: source, performedScore: source)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure)))
    let timeline = try MusicXMLCoreMapping.attributeTimeline(source)
    for tick in [0, q, 2 * q] {
        let current = try #require(timeline.clef(atTick: tick, partID: "P1", staffNumber: staff))
        #expect(current.signToken == "C" && current.line == 3)
        let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick)
        #expect((staff == 1 ? context.trebleClefGlyphToken : context.bassClefGlyphToken) == .cClef)
        let layout = service.makeLayout(prepared: prepared, context: context, viewportWidthStaffSpaces: 100,
            scrollTick: Double(tick))
        let item = try #require(layout.items.first { $0.tick == tick })
        #expect(item.staffStep == 4)
        #expect(layout.attributeChanges.contains { $0.staffNumber == staff && $0.tick == tick } == (tick != 2*q))
    }
}

@MainActor
@Test(arguments: [1, 2])
func additionalClefsShareMeasuredColumnAndNativeInkWithoutReplacingPrimary(staff: Int) throws {
    try PianoNotationFont.register()
    let tick = ScoreTimebase.ticksPerQuarter
    func make(_ declarations: String) throws -> (GrandStaffNotationLayoutService.Prepared, GrandStaffNotationContext, MusicXMLScore) {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><key number="\(staff)"><fifths>0</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="\(staff)"><sign>G</sign><line>2</line></clef></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note></measure>
        <measure number="2"><attributes><key number="\(staff)"><fifths>3</fifths></key><time><beats>2</beats><beat-type>4</beat-type></time><clef number="\(staff)" additional="no" after-barline="yes"><sign>F</sign><line>4</line></clef>\(declarations)</attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><type>half</type><staff>\(staff)</staff></note></measure>
        </part></score-partwise>
        """
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        let plan = makeTestScorePerformancePlan(from: source)
        let projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: source)
        let service = GrandStaffNotationLayoutService()
        let timeline = try MusicXMLCoreMapping.attributeTimeline(source)
        return (service.prepare(input: .init(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure))),
            GrandStaffNotationContext(attributeTimeline: timeline, atTick: tick), source)
    }
    func declarations(_ size: ScoreNoteSize, line: Int, hidden: Bool) -> String {
        """
        <clef number="\(staff)" additional="yes" after-barline="yes" size="\(size.rawValue)" print-object="\(hidden ? "no" : "yes")" id="cue-g"><sign>G</sign><line>\(line)</line></clef>
        <clef number="\(staff)" additional="yes" after-barline="yes" size="cue" print-object="\(hidden ? "no" : "yes")" id="cue-c"><sign>C</sign><line>\(line)</line></clef>
        """
    }
    let control = try make("")
    let service = GrandStaffNotationLayoutService()
    let model = GrandStaffNotationPresentationViewModel()
    for size in [ScoreNoteSize.full, .cue, .graceCue, .large] {
        let actual = try make(declarations(size, line: 1, hidden: false))
        let differentLine = try make(declarations(size, line: 5, hidden: false))
        let hidden = try make(declarations(size, line: 1, hidden: true))
        for header in [actual.1, hidden.1] {
            #expect(header.clefs == control.1.clefs)
            #expect(header.keySignatures == control.1.keySignatures)
            #expect(header.meters == control.1.meters)
        }
        let layout = service.makeLayout(prepared: actual.0, context: actual.1,
            viewportWidthStaffSpaces: 100, scrollTick: Double(tick))
        let item = try #require(layout.items.first { $0.tick == tick && $0.staffNumber == staff })
        #expect(item.staffStep == 10)
        let change = try #require(layout.attributeChanges.first { $0.tick == tick && $0.staffNumber == staff })
        let runs = change.clefPlacements
        #expect(runs.map(\.glyph) == [.fClef, .gClef, .cClef])
        let nativeClefs = actual.2.clefEvents.filter { $0.tick == tick }.map(\.clef)
        #expect(nativeClefs.map { $0.style.sourceAttributes.sourceValue(for: "id") } == [nil, "cue-g", "cue-c"])
        #expect(runs.map(\.source) == nativeClefs.map(MusicXMLCoreMapping.clef))
        let primary = try #require(runs.first)
        let auxiliary = try #require(runs.dropFirst().first)
        let last = try #require(runs.last)
        #expect(primary.scale == 0.78)
        #expect(auxiliary.scale == GrandStaffEngravingMetrics().glyphScale(size: size))
        #expect(auxiliary.staffStep == 2 && last.staffStep == 4)
        #expect(auxiliary.minX >= primary.maxX + 0.2 - 1e-8)
        #expect(last.minX >= auxiliary.maxX + 0.2 - 1e-8)
        let key = try #require(change.keyLayout.inline.first)
        #expect(key.x >= last.maxX + 0.2 - 1e-8)
        let meter = try #require(change.meterInk)
        #expect(meter.bounds.minX >= key.x + key.width + 0.4 - 1e-8)
        for width in [480.0, 800, 1200] {
            for scheme in [ColorScheme.light, .dark] {
                func ink(_ value: (GrandStaffNotationLayoutService.Prepared, GrandStaffNotationContext, MusicXMLScore)) throws -> String {
                    let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                        lineSpacing: 14, prepared: value.0, overlay: .empty, context: value.1,
                        focusedHand: nil, scrollTick: Double(tick))
                    return try notationRasterInk(presentation, colorScheme: scheme).hash
                }
                let shown = try ink(actual), omitted = try ink(control)
                let suppressed = try ink(hidden), movedLine = try ink(differentLine)
                #expect(shown != omitted)
                #expect(suppressed == omitted)
                #expect(movedLine == shown)
                print("CLEF_ADDITIONAL|\(staff)|\(size.rawValue)|\(width)|\(scheme)|\(shown)|\(omitted)")
            }
        }
    }
}

@MainActor
@Test(arguments: [1, 2], [true, false])
func writtenClefStyleReachesMeasuredHeaderAndInlineInk(staff: Int, auxiliary: Bool) throws {
    try PianoNotationFont.register()
    let tick = ScoreTimebase.ticksPerQuarter
    let variants = ["", "color=\"#FF0000\"", "color=\"#800000FF\"", "color=\"#00FF0000\"",
        "font-size=\"18\"", "font-size=\"x-small\""]
    func make(_ attributes: String) throws -> MusicXMLScore {
        let primary = "<clef number=\"\(staff)\" \(auxiliary ? "" : attributes)><sign>F</sign><line>4</line></clef>"
        let extra = auxiliary ? "<clef number=\"\(staff)\" additional=\"yes\" size=\"cue\" \(attributes)><sign>G</sign><line>1</line></clef>" : ""
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="\(staff)"><sign>G</sign><line>2</line></clef></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note></measure>
        <measure number="2"><attributes><key number="\(staff)"><fifths>3</fifths></key><time><beats>2</beats><beat-type>4</beat-type></time>\(primary)\(extra)</attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>8</duration><type>half</type><staff>\(staff)</staff></note></measure>
        </part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let scores = try variants.map(make)
    let plan = makeTestScorePerformancePlan(from: scores[0])
    let projections = try scores.map { try ScoreNotationProjection(sourceScore: $0)
        .associatingPerformance(plan: plan, sourceScore: $0, performedScore: $0) }
    #expect(projections.allSatisfy { $0.performedOccurrences == projections[0].performedOccurrences })
    let timelines = try scores.map { try MusicXMLCoreMapping.attributeTimeline($0) }
    let contexts = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: tick) }
    let initial = GrandStaffNotationContext(attributeTimeline: timelines[0], atTick: 0)
    let model = GrandStaffNotationPresentationViewModel()
    for width in [480, 800, 1200] {
        for theme in [ColorScheme.light, .dark] {
            func render(_ projection: ScoreNotationProjection, _ context: GrandStaffNotationContext) throws -> NotationRasterInk {
                let presentation = model.makePresentation(size: CGSize(width: width, height: 320),
                    lineSpacing: 14, projection: projection, overlay: .empty, measureSpans: scores[0].measures.map(MusicXMLCoreMapping.measure),
                    context: context, focusedHand: nil, scrollTick: Double(tick))
                return try notationRasterInk(presentation, colorScheme: theme)
            }
            let inline = try projections.map { try render($0, initial) }
            let header = try contexts.map { try render(projections[0], $0) }
            if auxiliary {
                #expect(Set(header.map(\.hash)).count == 1)
            }
            for samples in auxiliary ? [inline] : [inline, header] {
                #expect(samples[1].red > 0 && samples[1].blue == 0)
                #expect(samples[2].blue > 0 && samples[2].red == 0)
                #expect(samples[3].red == 0 && samples[3].blue == 0 && samples[3].hash != samples[0].hash)
                #expect(Set([0, 4, 5].map { samples[$0].hash }).count == 3)
            }
            print("CLEF_STYLE|\(staff)|\(auxiliary)|\(width)|\(theme)")
        }
    }
}

@MainActor
@Test(arguments: [1, 2], ["", "no", "yes"])
func clefBarlinePlacementFollowsWrittenBoundaryAndKeepsSound(staff: Int, after: String) throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let placement = after.isEmpty ? "" : "after-barline=\"\(after)\""
    let note = """
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>\(staff)</staff></note>
    """
    let change = """
    <attributes><clef number="\(staff)" \(placement)><sign>F</sign><line>3</line></clef></attributes>
    """
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
    <measure number="1"><attributes><divisions>4</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="\(staff)"><sign>G</sign><line>2</line></clef></attributes>\(note)\(note)</measure>
    <measure number="2">\(change)\(note)<attributes><clef number="\(staff)" \(placement)><sign>C</sign><line>4</line></clef></attributes>\(note)</measure>
    </part></score-partwise>
    """
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let control = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.replacingOccurrences(of: placement, with: after.isEmpty ? "" : "after-barline=\"yes\"").utf8))
    let plan = makeTestScorePerformancePlan(from: source)
    #expect(plan.noteEvents == makeTestScorePerformancePlan(from: control).noteEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: source)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure)))
    let capacity = 100.0
    let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: capacity, scrollTick: Double(2*q))
    let boundary = try #require(layout.attributeChanges.first { $0.tick == 2*q && $0.staffNumber == staff })
    let barline = try #require(boundary.barlineXPosition)
    let run = try #require(boundary.clefPlacements.first)
    let left = boundary.xPosition + run.minX / capacity
    let right = boundary.xPosition + run.maxX / capacity
    #expect(after == "yes" ? left > barline : right < barline)
    let mid = try #require(layout.attributeChanges.first { $0.tick == 3*q && $0.staffNumber == staff })
    #expect(mid.barlineXPosition == nil)
    let midRun = try #require(mid.clefPlacements.first)
    #expect(abs(midRun.x + 1) < 1e-9)
    #expect(layout.items.first { $0.tick == 2*q && $0.staffNumber == staff }?.staffStep == 8)
    #expect(layout.items.first { $0.tick == 3*q && $0.staffNumber == staff }?.staffStep == 6)
}

@MainActor
@Test(arguments: [1, 2], ["before", "after", "hidden"])
func writtenAttributeFamilyHasIdenticalPartwiseAndTimewiseInk(staff: Int, variant: String) throws {
    try PianoNotationFont.register()
    let otherStaff = 3 - staff
    let hidden = variant == "hidden"
    let after = variant == "after"
    let visibility = hidden ? "no" : "yes"
    let q = ScoreTimebase.ticksPerQuarter
    let partList = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let notes = """
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <backup><duration>4</duration></backup>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        """
    let initial = """
        <attributes><divisions>4</divisions><key><fifths>2</fifths><mode>major</mode></key>
        <time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef>
        <clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        """
    let changed = """
        <attributes>
        <key number="\(staff)" id="written-key" print-object="\(visibility)" color="#0000FF" font-family="serif" font-style="italic" font-weight="bold" font-size="12" default-x="8" default-y="-10" relative-x="2" relative-y="5">
        <cancel location="before-barline">2</cancel><fifths>-3</fifths><mode>minor</mode><key-octave number="1">4</key-octave></key>
        <time number="\(staff)" id="written-time" print-object="\(visibility)" symbol="normal" separator="horizontal" font-size="12" relative-x="4" relative-y="5" color="#008000">
        <beats>3+2</beats><beat-type>8</beat-type><interchangeable separator="vertical" symbol="normal"><time-relation>equals</time-relation><beats>5</beats><beat-type>8</beat-type></interchangeable></time>
        <clef number="\(staff)" id="written-clef" after-barline="\(after ? "yes" : "no")" print-object="\(visibility)" color="#FF0000" font-family="sans-serif" font-style="italic" font-weight="bold" font-size="12" relative-x="-2" default-y="-10" relative-y="5">
        <sign>C</sign><line>1</line><clef-octave-change>3</clef-octave-change></clef>
        <clef number="\(staff)" id="auxiliary-clef" additional="yes" size="cue" after-barline="yes" print-object="\(visibility)"><sign>F</sign><line>1</line></clef></attributes>
        """
    let measures = [
        initial + notes,
        "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + changed + notes,
        notes + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>",
        notes
    ]
    func document(timewise: Bool) -> String {
        let body = measures.enumerated().map { index, content in
            "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(content)</part>" : content) + "</measure>"
        }.joined()
        let form = timewise ? "score-timewise" : "score-partwise"
        return "<\(form) version=\"4.0\">\(partList)" + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(form)>"
    }
    let source = try [false, true].map { try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(document(timewise: $0).utf8)) }
    let clefPaths = [[1, 0, 0, 4], [1, 0, 0, 5], [1, 1, 1, 2], [1, 1, 1, 3]]
    let keyPaths = [[1, 0, 0, 1], [1, 1, 1, 0]]
    let timePaths = [[1, 0, 0, 2], [1, 1, 1, 1]]
    let timewiseClefPaths = [[1, 0, 0, 4], [1, 0, 0, 5], [2, 0, 1, 2], [2, 0, 1, 3]]
    let timewiseKeyPaths = [[1, 0, 0, 1], [2, 0, 1, 0]]
    let timewiseTimePaths = [[1, 0, 0, 2], [2, 0, 1, 1]]
    for score in source {
        #expect(score.clefEvents.count == clefPaths.count)
        #expect(score.keySignatureEvents.count == keyPaths.count)
        #expect(score.timeSignatureEvents.count == timePaths.count)
    }
    for (references, paths) in [(source[0].clefEvents.map(\.sourceReference), clefPaths),
                                (source[0].keySignatureEvents.map(\.sourceReference), keyPaths),
                                (source[0].timeSignatureEvents.map(\.sourceReference), timePaths)] {
        let events = try references.map { try #require($0) }
        #expect(events.map(\.originalElementPath) == paths.map(Optional.some))
        #expect(events.map(\.partwiseElementPath) == paths)
    }
    let expectedClefs = zip(source[0].clefEvents, zip(timewiseClefPaths, clefPaths)).map { event, paths in
        MusicXMLClefEvent(tick: event.tick, clef: event.clef, scope: event.scope,
            measureOccurrenceID: event.measureOccurrenceID,
            sourceReference: .init(originalElementPath: paths.0, partwiseElementPath: paths.1))
    }
    let expectedKeys = zip(source[0].keySignatureEvents, zip(timewiseKeyPaths, keyPaths)).map { event, paths in
        MusicXMLKeySignatureEvent(tick: event.tick, signature: event.signature, cancellation: event.cancellation,
            scope: event.scope, measureOccurrenceID: event.measureOccurrenceID,
            sourceReference: .init(originalElementPath: paths.0, partwiseElementPath: paths.1))
    }
    let expectedTimes = zip(source[0].timeSignatureEvents, zip(timewiseTimePaths, timePaths)).map { event, paths in
        MusicXMLTimeSignatureEvent(tick: event.tick, meter: event.meter, scope: event.scope,
            measureOccurrenceID: event.measureOccurrenceID,
            sourceReference: .init(originalElementPath: paths.0, partwiseElementPath: paths.1))
    }
    #expect(expectedClefs == source[1].clefEvents)
    #expect(expectedKeys == source[1].keySignatureEvents)
    #expect(expectedTimes == source[1].timeSignatureEvents)
    let expanded = source.map { MusicXMLStructureExpander().expandStructureIfPossible(score: $0) }
    #expect(expanded.allSatisfy { $0.approximationReason == nil })
    let performed = expanded.map(\.score)
    let plans = performed.map { makeTestScorePerformancePlan(from: $0) }
    #expect(plans[0].noteEvents == plans[1].noteEvents)
    let projections = try zip(source, zip(performed, plans)).map {
        try ScoreNotationProjection(sourceScore: $0.0)
            .associatingPerformance(plan: $0.1.1, sourceScore: $0.0, performedScore: $0.1.0)
    }
    #expect(projections[0].attributeChanges == projections[1].attributeChanges)
    #expect(projections[0].sourceNotes == projections[1].sourceNotes)
    #expect(projections[0].performedOccurrences == projections[1].performedOccurrences)
    let repeatedSource = try #require(source[0].measures.first { $0.sourceMeasureNumberToken == "2" })
    let visits = performed[0].measures.filter { $0.sourceMeasureIndex == repeatedSource.sourceMeasureIndex }
    #expect(visits.count == 2)
    let service = GrandStaffNotationLayoutService()
    let model = GrandStaffNotationPresentationViewModel()
    let prepared = zip(projections, performed).map { service.prepare(input: .init(projection: $0.0, measureSpans: $0.1.measures.map(MusicXMLCoreMapping.measure))) }
    let timelines = try performed.map { try MusicXMLCoreMapping.attributeTimeline($0) }
    for visit in visits {
        let tick = visit.startTick
        let contexts = timelines.map { GrandStaffNotationContext(attributeTimeline: $0, atTick: tick) }
        #expect(contexts[0] == contexts[1])
        let written = try #require(contexts[0].keySignatures[staff])
        #expect(written.modeToken == "minor")
        let nativeKey = try #require(performed[0].keySignature(atTick: tick, partID: "P1", staffNumber: staff)?.signature)
        #expect(nativeKey.style.sourceAttributes.sourceValue(for: "id") == "written-key")
        #expect(nativeKey.style.sourceAttributes.sourceValue(for: "font-family") == "serif")
        #expect(nativeKey.style.sourceAttributes.sourceValue(for: "font-style") == "italic")
        #expect(nativeKey.style.sourceAttributes.sourceValue(for: "font-weight") == "bold")
        #expect(written == MusicXMLCoreMapping.keySignature(nativeKey))
        #expect(contexts[0].keySignatures[otherStaff]?.fifths == 2)
        #expect(contexts[0].meters[staff]?.components == [.init(beatGroups: [3, 2], beatType: 8)])
        let nativeMeter = try #require(performed[0].timeSignature(atTick: tick, partID: "P1", staffNumber: staff)?.meter)
        #expect(nativeMeter.interchangeable?.relationToken == "equals")
        #expect(contexts[0].meters[staff] == MusicXMLCoreMapping.meter(nativeMeter))
        #expect(contexts[0].meters[otherStaff]?.totalBeats == 1)
        let current = staff == 1 ? contexts[0].trebleClef : contexts[0].bassClef
        let nativeClef = try #require(performed[0].clef(atTick: tick, partID: "P1", staffNumber: staff)?.clef)
        #expect(nativeClef.style.sourceAttributes.sourceValue(for: "id") == "written-clef" && current?.octaveChange == 3 && current?.line == 1)
        #expect(nativeClef.style.sourceAttributes.sourceValue(for: "font-family") == "sans-serif")
        #expect(nativeClef.style.sourceAttributes.sourceValue(for: "font-style") == "italic" && nativeClef.style.sourceAttributes.sourceValue(for: "font-weight") == "bold")
        #expect(current == MusicXMLCoreMapping.clef(nativeClef))
        let size = CGSize(width: 1600, height: 320)
        for theme in [ColorScheme.light, .dark] {
            let inline = try prepared.indices.map { index in
                let initialContext = GrandStaffNotationContext(attributeTimeline: timelines[index], atTick: 0)
                let presentation = model.makePresentation(size: size, lineSpacing: 14, prepared: prepared[index],
                    overlay: .empty, context: initialContext, focusedHand: nil, scrollTick: Double(tick))
                return try notationRasterInk(presentation, colorScheme: theme)
            }
            let header = try contexts.map { context in
                let presentation = model.makePresentation(size: size, lineSpacing: 14,
                    projection: ScoreNotationProjection(sourceNotes: []), overlay: .empty,
                    measureSpans: [], context: context, focusedHand: nil, scrollTick: Double(tick))
                return try notationRasterInk(presentation, colorScheme: theme)
            }
            #expect(inline[0].hash == inline[1].hash && header[0].hash == header[1].hash)
            if hidden {
                #expect(inline[0].red == 0 && inline[0].blue == 0 && header[0].red == 0 && header[0].blue == 0)
            } else {
                #expect(inline[0].red > 0 && inline[0].blue > 0 && header[0].red > 0 && header[0].blue > 0)
            }
            print("ATTRIBUTE_FAMILY|\(staff)|\(variant)|\(tick / q)|\(theme)|\(header[0].hash)|\(inline[0].hash)")
        }
    }
}
