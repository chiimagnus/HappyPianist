import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import ScorePreparation
@testable import PianoNotation
import SwiftUI
import Testing

@Test(arguments: [false, true])
func measureStyleSpansUseWrittenIntervalsAcrossRepeatedVisits(timewise: Bool) throws {
    let q = ScoreTimebase.ticksPerQuarter
    let quarter = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>"
    let secondStaff = "<backup><duration>16</duration></backup><note><rest measure=\"yes\"/><duration>16</duration><voice>2</voice><staff>2</staff></note>"
    func measure(_ body: String) -> String { body + secondStaff }
    let rest = "<note><rest measure=\"yes\"/><duration>16</duration><voice>1</voice><staff>1</staff></note>"
    let parts = [
        "<attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><measure-style number=\"1\"><multiple-rest use-symbols=\"yes\">2</multiple-rest></measure-style></attributes>" + measure(rest),
        measure(rest),
        measure("<barline location=\"left\"><repeat direction=\"forward\"/></barline><attributes><measure-style number=\"1\"><measure-repeat type=\"start\" slashes=\"2\">1</measure-repeat></measure-style></attributes>" + String(repeating: quarter, count: 4)) + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>",
        measure("<attributes><measure-style number=\"1\"><measure-repeat type=\"stop\"/></measure-style></attributes>" + quarter + "<attributes><measure-style number=\"1\"><beat-repeat type=\"start\" use-dots=\"yes\"><slash-type>quarter</slash-type><except-voice>2</except-voice></beat-repeat></measure-style></attributes>" + quarter + "<attributes><measure-style number=\"1\"><beat-repeat type=\"stop\"/></measure-style><measure-style number=\"1\"><slash type=\"start\" use-stems=\"yes\"/></measure-style></attributes>" + quarter + "<attributes><measure-style number=\"1\"><slash type=\"stop\"/></measure-style></attributes>" + quarter)
    ]
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = parts.enumerated().map { i, content in
        "<measure number=\"\(i + 1)\">" + (timewise ? "<part id=\"P1\">\(content)</part>" : content) + "</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(("<\(root) version=\"4.0\">" + header + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>").utf8))
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expanded.approximationReason == nil)
    let performed = expanded.score
    let plan = makeTestScorePerformancePlan(from: performed)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
    let spans = projection.measureStyleSpans
    #expect(spans.count == 6)
    #expect(spans.map(\.staff) == Array(repeating: 1, count: 6))
    #expect(spans.map(\.groupOffset) == [0, 1, 0, 0, 0, 0])
    #expect(spans.map(\.startTick) == [0, 4*q, 8*q, 12*q, 17*q, 18*q])
    #expect(spans.map(\.endTick) == [4*q, 8*q, 12*q, 16*q, 18*q, 19*q])
    #expect(spans.map(\.kind) == [
        .multipleRest(count: 2, useSymbols: true), .multipleRest(count: 2, useSymbols: true),
        .measureRepeat(count: 1, slashes: 2), .measureRepeat(count: 1, slashes: 2),
        .beatRepeat(slashes: 1, useDots: true, rhythm: .init(noteType: .quarter)),
        .slash(useStems: true, useDots: false, rhythm: nil)
    ])
    #expect(spans.dropFirst(4).first?.excludedVoices == ["2"])
    #expect(projection.performedOccurrences.count == performed.notes.count)
}

@MainActor
@Test(arguments: ["multiple-rest", "measure-repeat", "beat-repeat", "slash", "stemmed-slash"], [1, 2])
func measureStyleChangesNativeInkButNotSound(family: String, staff: Int) throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let other = 3 - staff
    let note = "<note><pitch><step>C</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff></note>"
    let lower = "<note><pitch><step>G</step><octave>3</octave></pitch><duration>4</duration><voice>2</voice><type>quarter</type><staff>\(other)</staff></note>"
    let staffBody = family == "multiple-rest"
        ? "<note><rest measure=\"yes\"/><duration>16</duration><voice>1</voice><staff>\(staff)</staff></note>"
        : String(repeating: note, count: 4)
    let style: String = switch family {
    case "multiple-rest": "<multiple-rest>2</multiple-rest>"
    case "measure-repeat": "<measure-repeat type=\"start\">1</measure-repeat>"
    case "beat-repeat": "<beat-repeat type=\"start\" slashes=\"2\" use-dots=\"yes\"><slash-type>quarter</slash-type></beat-repeat>"
    case "slash": "<slash type=\"start\" use-stems=\"no\"><slash-type>quarter</slash-type></slash>"
    default: "<slash type=\"start\" use-stems=\"yes\"/>"
    }
    let stop = family == "multiple-rest" ? "" : "<attributes><measure-style number=\"\(staff)\"><\(family == "stemmed-slash" ? "slash" : family) type=\"stop\"/></measure-style></attributes>"
    let declaration = "<attributes><measure-style number=\"\(staff)\" color=\"#FF0000\">\(style)</measure-style></attributes>"
    let both = staffBody + "<backup><duration>16</duration></backup>" + String(repeating: lower, count: 4)
    func parse(styled: Bool) throws -> MusicXMLScore {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>\(both)</measure>
        <measure number="2">\(styled ? declaration : "")\(both)</measure><measure number="3">\(both)</measure>
        <measure number="4">\(styled ? stop : "")\(both)</measure></part></score-partwise>
        """
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    }
    let source = try parse(styled: true)
    let control = try parse(styled: false)
    let plan = makeTestScorePerformancePlan(from: source)
    #expect(plan.noteEvents == makeTestScorePerformancePlan(from: control).noteEvents)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: source)
    let ordinary = try ScoreNotationProjection(sourceScore: control)
        .associatingPerformance(plan: plan, sourceScore: control, performedScore: control)
    let bodyNoteIndices = family == "multiple-rest" ? [0, 2, 3, 4, 5] : [0, 1, 2, 3, 5, 6, 7, 8]
    let ordinaryPaths = (0..<4).flatMap { measure in
        bodyNoteIndices.map { [1, measure, $0 + (measure == 0 ? 1 : 0)] }
    }
    let styledPaths = (0..<4).flatMap { measure in
        let inserted = measure == 0 || measure == 1 || (measure == 3 && family != "multiple-rest")
        return bodyNoteIndices.map { [1, measure, $0 + (inserted ? 1 : 0)] }
    }
    try #require(control.notes.count == ordinaryPaths.count && source.notes.count == styledPaths.count)
    #expect(control.notes.map { $0.sourceReference?.partwiseElementPath } == ordinaryPaths.map { Optional($0) })
    #expect(source.notes.map { $0.sourceReference?.partwiseElementPath } == styledPaths.map { Optional($0) })
    let ordinaryIDs = try control.notes.map { MusicXMLCoreMapping.noteID(try #require($0.sourceID)) }
    let styledIDs = try source.notes.map { MusicXMLCoreMapping.noteID(try #require($0.sourceID)) }
    try #require(ordinaryIDs == styledIDs && Set(ordinaryIDs).count == ordinaryIDs.count)
    let ordinaryByID = Dictionary(uniqueKeysWithValues: zip(ordinaryIDs, ordinaryPaths))
    let styledByID = Dictionary(uniqueKeysWithValues: zip(styledIDs, styledPaths))
    let ordinaryOccurrencePaths = try ordinary.performedOccurrences.map { try #require(ordinaryByID[$0.sourceNoteID]) }
    let styledOccurrencePaths = try projection.performedOccurrences.map { try #require(styledByID[$0.sourceNoteID]) }
    #expect(ordinary.performedOccurrences.map { $0.sourceLocation?.elementPath } == ordinaryOccurrencePaths.map { Optional($0) })
    #expect(projection.performedOccurrences.map { $0.sourceLocation?.elementPath } == styledOccurrencePaths.map { Optional($0) })
    let expectedOccurrences = try ordinary.performedOccurrences.map { occurrence in
        let owner = try #require(occurrence.sourceLocation)
        let path = try #require(styledByID[occurrence.sourceNoteID])
        return ScoreNotationProjection.PerformedOccurrence(id: occurrence.id,
            sourceNoteID: occurrence.sourceNoteID, performanceEventIDs: occurrence.performanceEventIDs,
            writtenOnTick: occurrence.writtenOnTick, handAssignment: occurrence.handAssignment,
            sourceLocation: .init(measure: owner.measure, elementPath: path))
    }
    #expect(projection.performedOccurrences == expectedOccurrences)
    let tick = 6*q
    let model = GrandStaffNotationPresentationViewModel()
    for width in [800, 1600] {
        let size = CGSize(width: width, height: 320)
        let context = GrandStaffNotationContext(attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(source), atTick: 0)
        let presentation = model.makePresentation(size: size, lineSpacing: 14, projection: projection, overlay: .empty,
            measureSpans: source.measures.map(MusicXMLCoreMapping.measure), context: context, focusedHand: nil, scrollTick: Double(tick))
        let baseline = model.makePresentation(size: size, lineSpacing: 14, projection: ordinary, overlay: .empty,
            measureSpans: control.measures.map(MusicXMLCoreMapping.measure), context: context, focusedHand: nil, scrollTick: Double(tick))
        let active = 4*q..<12*q
        let displayed = presentation.notationLayout.items.filter { active.contains($0.tick) && $0.staffNumber == staff }
        if family == "stemmed-slash" {
            #expect(!displayed.isEmpty && displayed.allSatisfy { $0.staffStep == 4 })
        } else {
            #expect(displayed.isEmpty)
            #expect(presentation.notationLayout.rests.filter { active.contains($0.tick) && $0.staffNumber == staff }.isEmpty)
        }
        #expect(presentation.notationLayout.items.contains { active.contains($0.tick) && $0.staffNumber == other })
        for theme in [ColorScheme.light, .dark] {
            let ink = try notationRasterInk(presentation, colorScheme: theme)
            let ordinaryInk = try notationRasterInk(baseline, colorScheme: theme)
            #expect(ink.red > 0 && ordinaryInk.red == 0)
            #expect(ink.hash != ordinaryInk.hash)
            print("MEASURE_STYLE|\(family)|\(staff)|\(width)|\(theme)|\(ink.redCoverage)|\(ink.hash)")
        }
    }
}

private func measureStyleScore(_ measures: [String], timewise: Bool = false) throws -> MusicXMLScore {
    let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = measures.enumerated().map { i, content in
        "<measure number=\"\(i + 1)\">" + (timewise ? "<part id=\"P1\">\(content)</part>" : content) + "</measure>"
    }.joined()
    let root = timewise ? "score-timewise" : "score-partwise"
    return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(("<\(root) version=\"4.0\">" + header
        + (timewise ? body : "<part id=\"P1\">\(body)</part>") + "</\(root)>").utf8))
}

private func styleNote(_ step: String = "C", duration: Int = 4, type: String = "quarter",
                       staff: Int = 1, voice: String = "1", chord: Bool = false, beam: String = "") -> String {
    "<note>\(chord ? "<chord/>" : "")<pitch><step>\(step)</step><octave>4</octave></pitch><duration>\(duration)</duration><voice>\(voice)</voice><type>\(type)</type><staff>\(staff)</staff>\(beam)</note>"
}

private func styleAttributes(_ meter: String = "<beats>4</beats><beat-type>4</beat-type>", staves: Int = 2,
                             style: String = "") -> String {
    "<attributes><divisions>4</divisions><time>\(meter)</time><staves>\(staves)</staves>\(style)</attributes>"
}

@MainActor
@Test(arguments: [false, true], [1, 2, 3, 4])
func measureRepeatGroupsKeepTheirVisitsAndHighlightAliases(timewise: Bool, slashes: Int) throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let body = String(repeating: styleNote(), count: 4)
        + "<backup><duration>16</duration></backup>"
        + String(repeating: styleNote("G", staff: 2, voice: "2"), count: 4)
    let source = try measureStyleScore([
        styleAttributes() + body, body,
        "<barline location=\"left\"><repeat direction=\"forward\"/></barline>"
        + "<attributes><measure-style number=\"1\" color=\"#FF0000\"><measure-repeat type=\"start\" slashes=\"\(slashes)\">2</measure-repeat></measure-style></attributes>" + body,
        body + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>",
        "<attributes><measure-style number=\"1\"><measure-repeat type=\"stop\"/></measure-style></attributes>" + body
    ], timewise: timewise)
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expanded.approximationReason == nil)
    let performed = expanded.score
    let plan = makeTestScorePerformancePlan(from: performed)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
    let preparedStyle = GrandStaffMeasureStyleLayout.prepare(projection)
    #expect(preparedStyle.symbols.count == 2)
    #expect(preparedStyle.symbols.map(\.startTick) == [8*q, 16*q])
    #expect(preparedStyle.symbols.map(\.endTick) == [16*q, 24*q])
    #expect(preparedStyle.symbols.allSatisfy { $0.eventIDs.count == 8 && !$0.path.isEmpty })
    #expect(preparedStyle.symbols[0].eventIDs.isDisjoint(with: preparedStyle.symbols[1].eventIDs))
    #expect(preparedStyle.hiddenIDs.count == 16)
    let selected = try #require(preparedStyle.symbols[1].eventIDs.first)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
    let wide = service.makeLayout(prepared: prepared, overlay: .init(activeEventIDs: [selected], activeTickRange: nil),
        viewportWidthStaffSpaces: 2_000, scrollTick: Double(20*q))
    #expect(wide.measureStyles.map(\.isHighlighted) == [false, true])
    #expect(wide.items.filter { $0.staffNumber == 2 }.count == 28)
    #expect(wide.items.filter { $0.staffNumber == 1 }.count == 12)
    let scoped = service.makeLayout(prepared: prepared, overlay: .init(activeEventIDs: [selected], activeTickRange: 16*q..<24*q),
        viewportWidthStaffSpaces: 2_000, scrollTick: Double(20*q))
    #expect(scoped.measureStyles.count == 1)
    #expect(scoped.measureStyles.first?.symbol == preparedStyle.symbols[1])
    print("MEASURE_REPEAT_GROUP|\(timewise)|\(slashes)|\(preparedStyle.symbols[0].bounds.width)|\(preparedStyle.symbols[0].bounds.height)")
}

@MainActor
@Test(arguments: [false, true], [false, true])
func multipleRestOwnsOnlyItsStaffBoundariesAndSurvivesPaperBreaks(useSymbols: Bool, allStaves: Bool) async throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let rest = "<note><rest measure=\"yes\"/><duration>16</duration><voice>1</voice><staff>1</staff></note>"
    let lower = "<backup><duration>16</duration></backup>" + String(repeating: styleNote("G", staff: 2, voice: "2"), count: 4)
    let body = rest + (allStaves ? "" : lower)
    let style = "<measure-style\(allStaves ? "" : " number=\"1\"") color=\"#FF0000\"><multiple-rest use-symbols=\"\(useSymbols ? "yes" : "no")\">5</multiple-rest></measure-style>"
    let source = try measureStyleScore([styleAttributes(style: style) + body]
        + Array(repeating: body, count: 4) + [String(repeating: styleNote(), count: 4) + lower])
    let plan = makeTestScorePerformancePlan(from: source)
    let projection = try ScoreNotationProjection(sourceScore: source)
        .associatingPerformance(plan: plan, sourceScore: source, performedScore: source)
    let ink = GrandStaffMeasureStyleLayout.prepare(projection)
    #expect(ink.symbols.count == (allStaves ? 2 : 1))
    #expect(ink.symbols.allSatisfy { $0.startTick == 0 && $0.endTick == 20*q && !$0.path.isEmpty })
    #expect(ink.hiddenBarlineStaffs.count == 4)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 2_000, scrollTick: Double(10*q))
    #expect(layout.rests.isEmpty)
    let internalBars = layout.barlines.filter { 0 < $0.tick && $0.tick < 20*q }
    #expect(internalBars.count == (allStaves ? 0 : 4))
    #expect(internalBars.allSatisfy { $0.staffNumbers == [2] })
    let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure),
        attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(source),
        title: "Multiple rest", composer: "", size: CGSize(width: 520, height: 780), maximumPages: 2)
    #expect(!pages.isEmpty && pages.allSatisfy { $0.width == 1040 && $0.height == 1560 })
    let bytes = try #require(pages[0].dataProvider?.data) as Data
    #expect(bytes.contains { $0 < 64 })
    print("MULTIPLE_REST_PAPER|\(useSymbols)|\(allStaves)|\(pages.count)|\(ink.symbols[0].bounds.width)")
}

@MainActor
@Test(arguments: [false, true], [false, true])
func compoundBeatAbbreviationsPreserveExcludedVoiceAndExactRhythm(slash: Bool, useDots: Bool) throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let name = slash ? "slash" : "beat-repeat"
    let options = slash ? "use-stems=\"no\"" : "slashes=\"3\""
    let style = "<measure-style number=\"1\" color=\"#FF0000\"><\(name) type=\"start\" \(options) use-dots=\"\(useDots ? "yes" : "no")\"><slash-type>quarter</slash-type><slash-dot/><except-voice>melody</except-voice></\(name)></measure-style>"
    let accompaniment = String(repeating: styleNote(duration: 2, type: "eighth", voice: "1"), count: 6)
    let melody = String(repeating: styleNote("G", duration: 2, type: "eighth", voice: "melody"), count: 6)
    let score = try measureStyleScore([
        styleAttributes("<beats>6</beats><beat-type>8</beat-type>", style: style)
            + accompaniment + "<backup><duration>12</duration></backup>" + melody
    ])
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    #expect(projection.sourceNotes.filter { $0.voiceToken == "melody" }.count == 6)
    #expect(projection.measureStyleSpans.first?.excludedVoices == ["melody"])
    let prepared = GrandStaffMeasureStyleLayout.prepare(projection)
    #expect(prepared.symbols.map(\.startTick) == [0, 3*q/2])
    #expect(prepared.symbols.map(\.endTick) == [3*q/2, 3*q])
    #expect(prepared.symbols.allSatisfy { $0.eventIDs.count == 3 && !$0.path.isEmpty })
    #expect(prepared.hiddenIDs.count == 6)
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure),
        viewportWidthStaffSpaces: 500, scrollTick: 0)
    #expect(layout.items.count == 6)
    #expect(layout.measureStyles.count == 2)
    let changed = style.replacingOccurrences(of: "use-dots=\"\(useDots ? "yes" : "no")\"",
        with: "use-dots=\"\(useDots ? "no" : "yes")\"")
    let alternate = try measureStyleScore([
        styleAttributes("<beats>6</beats><beat-type>8</beat-type>", style: changed)
            + accompaniment + "<backup><duration>12</duration></backup>" + melody
    ])
    let alternateProjection = try ScoreNotationProjection(sourceScore: alternate)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: alternate), sourceScore: alternate, performedScore: alternate)
    let alternateInk = GrandStaffMeasureStyleLayout.prepare(alternateProjection)
    #expect(prepared.symbols.map(\.eventIDs) == alternateInk.symbols.map(\.eventIDs))
    #expect(prepared.symbols.map(\.path) != alternateInk.symbols.map(\.path))
    print("MEASURE_STYLE_BEAT|\(slash)|\(useDots)|\(prepared.symbols[0].bounds.width)|\(prepared.symbols[0].bounds.height)")
}

@MainActor
@Test
func stemmedSlashRetainsBeamAndEveryChordEvent() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let style = "<measure-style number=\"1\" font-size=\"14\" color=\"#FF0000\"><slash type=\"start\" use-stems=\"yes\"><except-voice>melody</except-voice></slash></measure-style>"
    let chord = styleNote(duration: 2, type: "eighth", beam: "<beam number=\"1\">begin</beam>")
        + styleNote("E", duration: 2, type: "eighth", chord: true)
    let following = styleNote("D", duration: 2, type: "eighth", beam: "<beam number=\"1\">end</beam>")
    let notes = chord + following + "<note><rest/><duration>12</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>"
    let score = try measureStyleScore([styleAttributes(style: style) + notes])
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let styleLayout = GrandStaffMeasureStyleLayout.prepare(projection)
    #expect(styleLayout.rhythmicSlashes.count == 2)
    #expect(styleLayout.hiddenIDs.count == 1)
    #expect(styleLayout.extraEvents.values.map(\.count).sorted() == [1, 2])
    let chordEvents = try #require(styleLayout.extraEvents.values.first { $0.count == 2 })
    let hiddenOccurrence = try #require(projection.performedOccurrences.first { styleLayout.hiddenIDs.contains($0.id.description) })
    let hiddenEvent = try #require(hiddenOccurrence.performanceEventIDs.first)
    #expect(chordEvents.contains(hiddenEvent))
    let layout = GrandStaffNotationLayoutService().makeLayout(projection: projection, overlay: .init(activeEventIDs: [hiddenEvent], activeTickRange: nil),
        measureSpans: score.measures.map(MusicXMLCoreMapping.measure), viewportWidthStaffSpaces: 500, scrollTick: 0)
    #expect(layout.items.count == 2 && layout.items.allSatisfy { $0.staffStep == 4 })
    #expect(layout.items.filter(\.isHighlighted).count == 1)
    #expect(layout.items.filter(\.isHighlighted).first?.tick == 0)
    #expect(layout.chords.count == 2 && layout.chords.allSatisfy { $0.stem.isVisible })
    #expect(layout.beams.count == 1)
    #expect(layout.rests.count == 1 && layout.rests.first?.tick == q)
}

@MainActor
@Test(arguments: ScoreNoteType.allCases, [false, true])
func measureStyleExplicitRhythmCoversAllWrittenTypes(type: ScoreNoteType, slash: Bool) throws {
    try PianoNotationFont.register()
    let index = try #require(ScoreNoteType.allCases.firstIndex(of: type))
    let duration = 1 << index
    let beats = max(1, duration / 256)
    let denominator = max(4, 1024 / duration)
    let tag = slash ? "slash" : "beat-repeat"
    let style = "<measure-style number=\"1\" font-size=\"18\" color=\"#80FF0000\" id=\"abbreviation\"><\(tag) type=\"start\"><slash-type>\(type.rawValue)</slash-type></\(tag)></measure-style>"
    let attributes = styleAttributes("<beats>\(beats)</beats><beat-type>\(denominator)</beat-type>", style: style)
        .replacingOccurrences(of: "<divisions>4</divisions>", with: "<divisions>256</divisions>")
    let score = try measureStyleScore([attributes + styleNote(duration: duration, type: type.rawValue)])
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let prepared = GrandStaffMeasureStyleLayout.prepare(projection)
    let span = try #require(projection.measureStyleSpans.first)
    let symbol = try #require(prepared.symbols.first)
    #expect(prepared.symbols.count == 1)
    #expect(prepared.hiddenIDs.count == 1)
    #expect(symbol.startTick == 0 && symbol.endTick == score.measures.first?.endTick)
    let nativeStyle = try #require(score.measureStyleDeclarations.first?.content.style)
    #expect(nativeStyle.sourceAttributes.sourceValue(for: "id") == "abbreviation")
    #expect(symbol.style == span)
    #expect(symbol.style.style == MusicXMLCoreMapping.style(nativeStyle))
    #expect(symbol.argb == 0x80FF0000)
    #expect(symbol.bounds.width > 0 && symbol.bounds.height > 0)
    switch span.kind {
    case let .slash(_, _, rhythm), let .beatRepeat(_, _, rhythm):
        #expect(rhythm?.resolvedNoteType == type)
    default:
        Issue.record("Expected beat-local abbreviation")
    }
    let small = try measureStyleScore([attributes.replacingOccurrences(of: "font-size=\"18\"", with: "font-size=\"9\"")
        + styleNote(duration: duration, type: type.rawValue)])
    let smallProjection = try ScoreNotationProjection(sourceScore: small)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: small), sourceScore: small, performedScore: small)
    let smallSymbol = try #require(GrandStaffMeasureStyleLayout.prepare(smallProjection).symbols.first)
    #expect(abs(symbol.bounds.width - 2 * smallSymbol.bounds.width) < 0.001)
    #expect(abs(symbol.bounds.height - 2 * smallSymbol.bounds.height) < 0.001)
}

@MainActor
@Test(arguments: [false, true])
func measureStyleImplicitAdditivePhaseAndInvalidRestRemainSourceFaithful(slash: Bool) throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let tag = slash ? "slash" : "beat-repeat"
    let notes = String(repeating: styleNote(duration: 2, type: "eighth"), count: 3)
    let style = "<attributes><measure-style number=\"1\"><\(tag) type=\"start\"/></measure-style></attributes>"
    let body = styleAttributes("<beats>3+2+3</beats><beat-type>8</beat-type>") + notes + style
        + String(repeating: styleNote(duration: 2, type: "eighth"), count: 5)
    let score = try measureStyleScore([body])
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: score), sourceScore: score, performedScore: score)
    let prepared = GrandStaffMeasureStyleLayout.prepare(projection)
    #expect(prepared.symbols.map(\.startTick) == [3*q/2, 5*q/2])
    #expect(prepared.symbols.map(\.endTick) == [5*q/2, 4*q])
    #expect(prepared.hiddenIDs.count == 5)
    let invalid = try measureStyleScore([
        styleAttributes(style: "<measure-style number=\"1\"><multiple-rest>2</multiple-rest></measure-style>")
            + String(repeating: styleNote(), count: 4),
        String(repeating: styleNote(), count: 4)
    ])
    let invalidProjection = try ScoreNotationProjection(sourceScore: invalid)
        .associatingPerformance(plan: makeTestScorePerformancePlan(from: invalid), sourceScore: invalid, performedScore: invalid)
    let invalidInk = GrandStaffMeasureStyleLayout.prepare(invalidProjection)
    #expect(invalid.writtenAttributes.filter { $0.sourceElement?.name == "measure-style" }.count == 1)
    #expect(invalid.measureStyleDeclarations.count == 1)
    #expect(invalidProjection.measureStyleSpans.count == 2)
    #expect(invalidInk.symbols.isEmpty && invalidInk.hiddenIDs.isEmpty)
}
