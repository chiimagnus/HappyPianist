import Foundation
import ImageIO
import MusicCore
import MusicXML
import PianoPerformance
import ScorePerformance
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

private enum NoteDynamicsFixture {
    static func document(_ measures: [String], timewise: Bool, defaults: String = "") -> String {
        let root = timewise ? "score-timewise" : "score-partwise"
        let body = measures.enumerated().map { index, value in
            let inner = timewise ? "<part id=\"P1\">\(value)</part>" : value
            return "<measure number=\"\(index + 1)\">\(inner)</measure>"
        }.joined()
        return """
        <\(root) version="4.0">\(defaults)<part-list><score-part id="P1"><part-name>Piano</part-name>
        <score-instrument id="P1-I1"><instrument-name>Piano</instrument-name></score-instrument>
        <midi-instrument id="P1-I1"><midi-channel>1</midi-channel><midi-program>1</midi-program></midi-instrument>
        </score-part></part-list>\(timewise ? body : "<part id=\"P1\">\(body)</part>")</\(root)>
        """
    }

    static func attributes(divisions: Int = 1, beats: Int = 1) -> String {
        """
        <attributes><divisions>\(divisions)</divisions><time><beats>\(beats)</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        """
    }

    static func note(_ step: String = "C", staff: Int = 1, voice: Int? = nil,
                     duration: Int = 1, notations: String = "") -> String {
        """
        <note color="#0000FF"><pitch><step>\(step)</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch>
        <duration>\(duration)</duration><voice>\(voice ?? staff)</voice><type>quarter</type><stem>none</stem><staff>\(staff)</staff>\(notations)</note>
        """
    }

    static func repeated(timewise: Bool, include: Bool) -> String {
        let dynamics = include ? """
        <notations><dynamics id="note-dynamic" placement="below" color="#FF0000"><sf/><mp/></dynamics></notations>
        """ : ""
        let body = attributes() + """
        <barline location="left"><repeat direction="forward"/></barline>
        <direction placement="above"><direction-type><dynamics placement="below" color="#008000"><mf/></dynamics></direction-type><voice>1</voice><staff>1</staff></direction>
        """ + note(notations: dynamics)
            + "<backup><duration>1</duration></backup>" + note(staff: 2)
            + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
        return document([body], timewise: timewise)
    }
}

@MainActor
private struct NoteDynamicsSnapshot {
    let source: MusicXMLScore
    let value: PreparedScorePerformance
    let presentation: GrandStaffNotationPresentation
    let raster: NotationRasterInk
    let paperImage: CGImage
    let paper: Data

    init(_ xml: String, lineSpacing: Double = 16, colorScheme: ColorScheme = .light) async throws {
        let data = Data(xml.utf8)
        source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
        let input = try await ScorePreparationService().preparePerformanceSource(
            songID: UUID(uuidString: "00112233-4455-6677-8899-AABBCCDDEEFF")!,
            parsedScore: source, options: .referencePlayback)
        let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
        let facts = try input.preparePerformance(handAssignments: hands)
        value = try facts.project(performancePlan: facts.performancePlan)
        #expect(value.scoreContext.orderSelection.approximationReason == nil)
        #expect(value.scoreContext.sourceScore.source?.originalData == data)
        #expect(value.scoreContext.preparedScore.source?.originalData == data)
        let timeline = try #require(value.attributeTimeline)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: value.notationProjection, measureSpans: value.measureSpans))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1600, height: 800), lineSpacing: lineSpacing, prepared: prepared,
            overlay: .empty, context: .init(attributeTimeline: timeline, atTick: 0),
            focusedHand: nil, scrollTick: 0)
        raster = try notationRasterInk(presentation, colorScheme: colorScheme)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: value.notationProjection, measureSpans: value.measureSpans,
            attributeTimeline: timeline, title: "Note dynamics", composer: "",
            size: .init(width: 1200, height: 1400), maximumPages: 1)
        paperImage = try #require(pages.first)
        paper = try #require(paperImage.dataProvider?.data) as Data
    }

    var noteMarks: [ScoreNotationProjection.Mark] {
        value.notationProjection.marks.filter {
            guard let point = $0.writtenPoint else { return false }
            if case .note = point.owner { return $0.kind == .dynamic }
            return false
        }
    }

    func comparePerformance(_ other: Self) {
        #expect(value.performancePlan.noteEvents == other.value.performancePlan.noteEvents)
        #expect(value.performancePlan.tempoEvents == other.value.performancePlan.tempoEvents)
        #expect(value.performancePlan.controllerEvents == other.value.performancePlan.controllerEvents)
        #expect(value.scoreContext.handAssignments == other.value.scoreContext.handAssignments)
        #expect(source.notes.map(\.sourceID) == other.source.notes.map(\.sourceID))
        #expect(source.dynamicEvents == other.source.dynamicEvents)
        #expect(source.tempoEvents == other.source.tempoEvents && source.pedalEvents == other.source.pedalEvents)
    }

    func save(_ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_NOTE_DYNAMICS_EVIDENCE"] else { return }
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try source.source?.originalData.write(to: folder.appendingPathComponent(name + ".musicxml"), options: .atomic)
        let destination = try #require(CGImageDestinationCreateWithURL(
            folder.appendingPathComponent(name + ".png") as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, paperImage, nil)
        #expect(CGImageDestinationFinalize(destination))
    }
}

@MainActor
@Test(arguments: [false, true])
private func noteAttachedDynamicsPreserveProductPerformanceAndRepeatedOwners(timewise: Bool) async throws {
    let visible = try await NoteDynamicsSnapshot(NoteDynamicsFixture.repeated(timewise: timewise, include: true))
    let omitted = try await NoteDynamicsSnapshot(NoteDynamicsFixture.repeated(timewise: timewise, include: false))
    let name = timewise ? "timewise" : "partwise"
    try visible.save("red-original-" + name)
    try omitted.save("red-omitted-" + name)
    visible.comparePerformance(omitted)
    #expect(visible.source.notes.flatMap(\.performanceNotations).filter { $0.rawElementToken == "dynamics" }.count == 1)
    #expect(visible.value.writtenNotationProjection.marks.filter { $0.attachedNoteID != nil && $0.kind == .dynamic }.count == 1)
    #expect(visible.noteMarks.count == 2)
    #expect(visible.noteMarks.map(\.text) == ["sfmp", "sfmp"])
    #expect(visible.noteMarks.allSatisfy { $0.placement == .below && $0.staff == 1 && $0.voice == 1 })
    #expect(Set(visible.noteMarks.compactMap(\.attachedNoteID).map(\.occurrenceIndex)) == [0, 1])
    let directions = visible.value.notationProjection.marks.filter {
        guard let point = $0.writtenPoint else { return false }
        if case .direction = point.owner { return $0.kind == .dynamic }
        return false
    }
    #expect(directions.count == 2 && directions.allSatisfy { $0.placement == .above && $0.text == "mf" })
    #expect(visible.raster.red > 0 && visible.raster.blue > 0)
    #expect(omitted.raster.red == 0)
    #expect(visible.raster.hash != omitted.raster.hash)
    #expect(visible.paper != omitted.paper)
}

private extension NoteDynamicsFixture {
    static func chordAttachment(target: Int, timewise: Bool) -> String {
        func head(_ step: String, chord: Bool, marker: Bool) -> String {
            let notation = marker ? """
            <notations><dynamics color="#FF0000" default-x="0" default-y="-65" halign="left" placement="below"><sf/></dynamics></notations>
            """ : ""
            return """
            <note color="#0000FF">\(chord ? "<chord/>" : "")<pitch><step>\(step)</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><stem>up</stem><staff>1</staff>\(notation)</note>
            """
        }
        return document([attributes() + head("C", chord: false, marker: target == 0)
            + head("D", chord: true, marker: target == 1)
            + "<backup><duration>1</duration></backup>" + note(staff: 2)], timewise: timewise)
    }
}

@MainActor
@Test(arguments: [false, true])
private func noteAttachedDynamicsUseTheirActualChordHeadOrigin(timewise: Bool) async throws {
    let root = try await NoteDynamicsSnapshot(NoteDynamicsFixture.chordAttachment(target: 0, timewise: timewise))
    let member = try await NoteDynamicsSnapshot(NoteDynamicsFixture.chordAttachment(target: 1, timewise: timewise))
    root.comparePerformance(member)
    for snapshot in [root, member] {
        let mark = try #require(snapshot.noteMarks.first)
        let owner = try #require(mark.attachedNoteID)
        let item = try #require(snapshot.presentation.notationLayout.items.first { $0.occurrenceID == owner.description })
        let native = try #require(snapshot.presentation.notationLayout.marks.first { $0.id == mark.id })
        #expect(native.attachedItemID == item.id)
    }
    let sourceHeads = root.presentation.notationLayout.items.filter { $0.staffNumber == 1 }
    #expect(Set(sourceHeads.map(\.noteheadXOffset)).count == 2)
    #expect(root.raster.redBounds?.minX != member.raster.redBounds?.minX)
    #expect(root.paper != member.paper)
    let name = timewise ? "timewise" : "partwise"
    try root.save("chord-root-" + name)
    try member.save("chord-member-" + name)
}

private extension NoteDynamicsFixture {
    static let symbols = "p pp ppp pppp ppppp pppppp f ff fff ffff fffff ffffff mp mf sf sfp sfpp fp rf rfz sfz sffz fz n pf sfzp".split(separator: " ").map(String.init) + ["mixed", "text", "smufl"]

    static func symbol(_ name: String) -> (String, [ScoreWrittenPointMark.Run], String) {
        switch name {
        case "mixed": ("<sf/><mp/>", [.dynamic("sf"), .dynamic("mp")], "sfmp")
        case "text": ("<other-dynamics>  sempre dolce  </other-dynamics>", [.text("  sempre dolce  ")], "  sempre dolce  ")
        case "smufl": ("<other-dynamics smufl=\"dynamicSforzatoPiano\"/>", [.symbol("dynamicSforzatoPiano")], "")
        default: ("<\(name)/>", [.dynamic(name)], name)
        }
    }

    static func single(_ name: String, include: Bool, staff: Int, voice: Int,
                       divisions: Int, timewise: Bool, style: String = "", defaults: String = "") -> String {
        let marker = include ? """
        <notations><dynamics id="target" placement="above" color="#FF0000" \(style)>\(symbol(name).0)</dynamics></notations>
        """ : ""
        return document([attributes(divisions: divisions)
            + note(staff: staff, voice: voice, duration: divisions, notations: marker)
            + "<backup><duration>\(divisions)</duration></backup>"
            + note(staff: staff == 1 ? 2 : 1, duration: divisions)], timewise: timewise, defaults: defaults)
    }

    static func owner(_ kind: String, include: Bool) -> String {
        let staff = ["cue", "rest", "notations-hidden"].contains(kind) ? 2 : 1
        let voice = staff == 1 ? 3 : 7
        let marker = include ? """
        <notations print-object="\(kind == "notations-hidden" ? "no" : "yes")"><dynamics color="#FF0000" default-x="0" default-y="-60" halign="left" placement="below"><f/></dynamics></notations>
        """ : ""
        let prefix = kind == "grace" ? "<grace slash=\"yes\"/>" : kind == "cue" ? "<cue/>" : ""
        let pitch = kind == "rest" ? "<rest/>" : "<pitch><step>D</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch>"
        let target = """
        <note color="#0000FF" print-object="\(kind == "note-hidden" ? "no" : "yes")">\(prefix)\(pitch)\(kind == "grace" ? "" : "<duration>3</duration>")
        <voice>\(voice)</voice><type>\(kind == "grace" ? "eighth" : "quarter")</type><stem>up</stem><staff>\(staff)</staff>\(marker)</note>
        """
        let main = kind == "grace" ? note("E", staff: staff, voice: voice, duration: 3) : ""
        return document([attributes(divisions: 3) + target + main + "<backup><duration>3</duration></backup>"
            + note(staff: staff == 1 ? 2 : 1, duration: 3)], timewise: staff == 2)
    }

    static func layered(timewise: Bool, include: Bool, editorial: Bool = true) -> String {
        func dynamic(_ content: String, x: Int = 0) -> String {
            include ? "<dynamics color=\"#FF0000\" placement=\"above\" default-x=\"\(x)\" default-y=\"20\">\(content)</dynamics>" : ""
        }
        let first = """
        <notations>\(editorial ? "<footnote>critical</footnote><level parentheses=\"yes\">A</level>" : "")
        \(dynamic("<p/>"))<ornaments><mordent/></ornaments>\(dynamic("<mp/>", x: 30))</notations>
        <notations print-object="no"><level>Hidden</level>\(dynamic("<pp/>"))</notations>
        <notations>\(editorial ? "<level reference=\"yes\" bracket=\"yes\">Reference</level>" : "")\(dynamic("<sf/>", x: 60))</notations>
        <notations>\(include ? "<dynamics/>" : "")</notations>
        """
        let hidden = "<notations print-object=\"no\"><level>Quiet</level>\(dynamic("<fff/>"))</notations>"
        let restored = "<notations>\(dynamic("<f/>"))</notations>"
        let divisions = [5, 19, 2]
        let annotations = [first, hidden, restored]
        let measures = divisions.indices.map { i in
            let attributes = i == 0 ? Self.attributes(divisions: divisions[i])
                : "<attributes><divisions>\(divisions[i])</divisions></attributes>"
            return attributes + (i == 0 ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : "")
                + note(["C", "D", "E"][i], duration: divisions[i], notations: annotations[i])
                + "<backup><duration>\(divisions[i])</duration></backup>" + note(staff: 2, duration: divisions[i])
                + (i == 2 ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : "")
        }
        return document(measures, timewise: timewise)
    }
}

@MainActor
@Test(arguments: NoteDynamicsFixture.symbols)
private func noteAttachedDynamicsAllLettersAndOtherRunsReachNativeInk(symbol: String) async throws {
    let index = try #require(NoteDynamicsFixture.symbols.firstIndex(of: symbol))
    let staff = index.isMultiple(of: 2) ? 1 : 2
    let divisions = [1, 7, 960][index % 3]
    func xml(_ include: Bool) -> String {
        NoteDynamicsFixture.single(symbol, include: include, staff: staff, voice: index % 3 + 1,
            divisions: divisions, timewise: index.isMultiple(of: 2), style: "default-x=\"0\" default-y=\"20\"")
    }
    let visible = try await NoteDynamicsSnapshot(xml(true))
    let absent = try await NoteDynamicsSnapshot(xml(false))
    visible.comparePerformance(absent)
    let mark = try #require(visible.noteMarks.first)
    #expect(visible.noteMarks.count == 1 && mark.staff == staff && mark.voice == index % 3 + 1)
    #expect(mark.writtenPoint?.runs == NoteDynamicsFixture.symbol(symbol).1)
    #expect(mark.text == NoteDynamicsFixture.symbol(symbol).2)
    let owner = try #require(mark.attachedNoteID)
    #expect(mark.writtenPoint?.owner == .note(owner))
    let source = try #require(visible.value.notationProjection.sourceNotes.first { $0.id == owner.sourceID })
    #expect(source.performanceNotations.first?.writtenPointRuns == NoteDynamicsFixture.symbol(symbol).1)
    #expect(visible.value.notationProjection.fallbacks.isEmpty)
    let native = try #require(visible.presentation.notationLayout.marks.first { $0.id == mark.id })
    #expect(native.pointInk?.path.isEmpty == false)
    #expect(native.pointInk?.source.owner == .note(owner))
    #expect(visible.raster.red > 0 && visible.raster.blue > 0 && absent.raster.red == 0)
    #expect(visible.raster.hash != absent.raster.hash && visible.paper != absent.paper)
    try visible.save("symbol-" + symbol)
}

@MainActor
@Test(arguments: ["ordinary", "grace", "cue", "rest", "note-hidden", "notations-hidden"])
private func noteAttachedDynamicsBindAllApplicableNoteOwners(kind: String) async throws {
    let visible = try await NoteDynamicsSnapshot(NoteDynamicsFixture.owner(kind, include: true))
    let absent = try await NoteDynamicsSnapshot(NoteDynamicsFixture.owner(kind, include: false))
    visible.comparePerformance(absent)
    let declaration = try #require(visible.source.notes.first { $0.sourceID?.sourceOrdinal == 0 }?.performanceNotations.first)
    #expect(declaration.kind == .dynamics && declaration.pointContent?.runs == [.dynamic("f")])
    let hidden = kind == "note-hidden" || kind == "notations-hidden"
    #expect(declaration.isPrintObjectVisible == !hidden)
    #expect(visible.noteMarks.count == (hidden ? 0 : 1))
    if hidden {
        #expect(visible.raster.hash == absent.raster.hash && visible.paper == absent.paper)
    } else {
        let mark = try #require(visible.noteMarks.first)
        let owner = try #require(mark.attachedNoteID)
        #expect(owner.sourceID.sourceOrdinal == 0 && owner.occurrenceIndex == 0)
        let native = try #require(visible.presentation.notationLayout.marks.first { $0.id == mark.id })
        if kind == "rest" {
            #expect(native.attachedRestID == owner.description)
            #expect(!visible.value.performancePlan.noteEvents.contains { $0.sourceNoteID == owner.sourceID })
        } else {
            let item = try #require(visible.presentation.notationLayout.items.first { $0.occurrenceID == owner.description })
            #expect(native.attachedItemID == item.id)
            #expect(item.isGrace == (kind == "grace"))
        }
        if kind == "cue" {
            #expect(!visible.value.performancePlan.noteEvents.contains { $0.sourceNoteID == owner.sourceID })
        }
        #expect(visible.raster.red > 0 && visible.raster.hash != absent.raster.hash && visible.paper != absent.paper)
    }
    try visible.save("owner-" + kind)
    try absent.save("owner-" + kind + "-omitted")
}

@MainActor
@Test(arguments: [false, true])
private func noteAttachedDynamicsPreserveMultipleEditorialLayersAndRestoreVisibility(timewise: Bool) async throws {
    let visible = try await NoteDynamicsSnapshot(NoteDynamicsFixture.layered(timewise: timewise, include: true))
    let absent = try await NoteDynamicsSnapshot(NoteDynamicsFixture.layered(timewise: timewise, include: false))
    let undecorated = try await NoteDynamicsSnapshot(NoteDynamicsFixture.layered(timewise: timewise, include: true, editorial: false))
    visible.comparePerformance(absent)
    visible.comparePerformance(undecorated)
    #expect(visible.value.writtenNotationProjection.marks.filter { $0.kind == .dynamic }.count == 4)
    #expect(visible.noteMarks.count == 8)
    #expect(visible.value.notationProjection.fallbacks.isEmpty)
    let visits = visible.value.notationProjection.performedOccurrences.filter {
        $0.sourceNoteID.sourceMeasureIndex == 1 && $0.sourceNoteID.sourceOrdinal == 0
    }
    #expect(visits.count == 2)
    #expect(visits.map(\.writtenOnTick).sorted() == [0, 3 * ScoreTimebase.ticksPerQuarter])
    for visit in visits {
        let marks = visible.noteMarks.filter { $0.attachedNoteID == visit.id }
        try #require(marks.count == 3)
        #expect(marks.map(\.text) == ["p", "mp", "sf"])
        #expect(marks.map { $0.writtenPoint?.editorial?.level?.text } == ["A", "A", "Reference"])
        #expect(marks[0].writtenPoint?.editorial?.display.parenthesized == true)
        #expect(marks[2].writtenPoint?.editorial?.isReference == true)
        #expect(marks[2].writtenPoint?.editorial?.display.bracketed == true)
        #expect(marks[0].writtenPoint?.sourceElementOrdinal == 1)
        #expect(marks[1].writtenPoint?.sourceElementOrdinal == 2)
        #expect(marks[2].writtenPoint?.sourceElementOrdinal == 4)
    }
    let restored = visible.noteMarks.filter { $0.attachedNoteID?.sourceID.sourceMeasureIndex == 3 }
    #expect(restored.count == 2 && restored.allSatisfy { $0.text == "f" && $0.writtenPoint?.editorial == nil })
    #expect(restored.map(\.tick).sorted() == [2 * ScoreTimebase.ticksPerQuarter, 5 * ScoreTimebase.ticksPerQuarter])
    let declarations = visible.source.notes.filter { $0.staff == 1 }.flatMap(\.performanceNotations).filter { $0.kind == .dynamics }
    #expect(declarations.map(\.isPrintObjectVisible) == [true, true, false, true, true, false, true])
    #expect(declarations[4].pointContent?.runs == [])
    let ordinary = visible.source.notes.flatMap(\.performanceNotations).filter { $0.kind != .dynamics }
    #expect(ordinary == absent.source.notes.flatMap(\.performanceNotations))
    #expect(visible.raster.red > 0 && absent.raster.red == 0)
    #expect(visible.raster.hash != undecorated.raster.hash && visible.paper != undecorated.paper)
    let suffix = timewise ? "timewise" : "partwise"
    try visible.save("layers-" + suffix)
    try absent.save("layers-" + suffix + "-omitted")
    try undecorated.save("layers-" + suffix + "-plain")
}

@MainActor
@Test(arguments: [8.0, 16.0, 24.0])
private func noteAttachedDynamicsReuseGlobalCoordinatesAndWrittenStyles(lineSpacing: Double) async throws {
    let defaults = """
    <defaults><music-font font-size="18"/><word-font font-family="Times New Roman" font-size="12"/></defaults>
    """
    func xml(x: Int, decorated: Bool) -> String {
        let style = "default-x=\"\(x)\" default-y=\"-60\" halign=\"left\" valign=\"baseline\""
            + (decorated ? " font-family=\"Times New Roman\" font-size=\"24\" font-style=\"normal\" font-weight=\"normal\" underline=\"2\" overline=\"1\" line-through=\"1\" enclosure=\"rectangle\"" : "")
        let base = NoteDynamicsFixture.single("text", include: true, staff: 2, voice: 4, divisions: 13,
            timewise: true, style: style, defaults: defaults)
        return base.replacingOccurrences(of: "</attributes>", with:
            "<staff-details number=\"2\"><staff-size>70</staff-size></staff-details></attributes>")
    }
    let plain = try await NoteDynamicsSnapshot(xml(x: 0, decorated: false), lineSpacing: lineSpacing, colorScheme: .dark)
    let moved = try await NoteDynamicsSnapshot(xml(x: 20, decorated: false), lineSpacing: lineSpacing, colorScheme: .dark)
    let decorated = try await NoteDynamicsSnapshot(xml(x: 20, decorated: true), lineSpacing: lineSpacing, colorScheme: .dark)
    plain.comparePerformance(moved)
    plain.comparePerformance(decorated)
    let before = try #require(plain.raster.redBounds)
    let after = try #require(moved.raster.redBounds)
    let actualUnit = plain.presentation.viewportLayout.globalUnit
    #expect(abs((after.minX - before.minX) - actualUnit * 2) < 2)
    let mark = try #require(decorated.noteMarks.first?.writtenPoint)
    #expect(mark.style.fontSize == .points(24) && mark.style.fontStyle == .normal && mark.style.fontWeight == .normal)
    #expect(mark.style.underline == 2 && mark.style.overline == 1 && mark.style.lineThrough == 1)
    #expect(mark.style.enclosure == .rectangle)
    #expect(decorated.raster.red > moved.raster.red)
    #expect(decorated.raster.hash != moved.raster.hash && decorated.paper != moved.paper)
    let suffix = String(Int(lineSpacing))
    try plain.save("coordinate-" + suffix + "-plain")
    try moved.save("coordinate-" + suffix + "-moved")
    try decorated.save("coordinate-" + suffix + "-styled")
}


@MainActor
@Test(arguments: ["mixed", "text", "smufl"])
private func noteAttachedDynamicsShareRunsWithoutCrossingDirectionPlacement(symbol: String) async throws {
    let content = NoteDynamicsFixture.symbol(symbol).0
    func xml(_ include: Bool) -> String {
        let direction = """
        <direction placement="below"><direction-type><dynamics placement="above" color="#008000">\(content)</dynamics></direction-type><voice>1</voice><staff>1</staff></direction>
        """
        let notation = include ? "<notations><dynamics placement=\"above\" color=\"#FF0000\">\(content)</dynamics></notations>" : ""
        return NoteDynamicsFixture.document([NoteDynamicsFixture.attributes()
            + direction + NoteDynamicsFixture.note(notations: notation)
            + "<backup><duration>1</duration></backup>" + NoteDynamicsFixture.note(staff: 2)], timewise: true)
    }
    let visible = try await NoteDynamicsSnapshot(xml(true))
    let absent = try await NoteDynamicsSnapshot(xml(false))
    visible.comparePerformance(absent)
    let note = try #require(visible.noteMarks.first)
    let direction = try #require(visible.value.notationProjection.marks.first {
        guard let point = $0.writtenPoint else { return false }
        if case .direction = point.owner { return $0.kind == .dynamic }
        return false
    })
    #expect(note.writtenPoint?.runs == NoteDynamicsFixture.symbol(symbol).1)
    #expect(direction.writtenPoint?.runs == note.writtenPoint?.runs)
    #expect(note.placement == .above && direction.placement == .below)
    let nativeNote = try #require(visible.presentation.notationLayout.marks.first { $0.id == note.id }?.pointInk)
    let nativeDirection = try #require(visible.presentation.notationLayout.marks.first { $0.id == direction.id }?.pointInk)
    #expect(nativeNote.path == nativeDirection.path)
    #expect(visible.raster.red > 0 && absent.raster.red == 0 && visible.paper != absent.paper)
    #expect(visible.source.dynamicEvents.count == (symbol == "mixed" ? 1 : 0))
    try visible.save("shared-" + symbol)
}


@MainActor
@Test(arguments: [false, true])
private func noteDynamicsDirectionUsesMusicalOriginForAbsoluteAndRelativeX(withOffset: Bool) async throws {
    func xml(position: String, offset: Bool) -> String {
        let direction = """
        <direction placement="below"><direction-type><dynamics placement="above" color="#FF0000" default-y="-65" halign="left" \(position)><p/></dynamics></direction-type>
        \(offset ? "<offset sound=\"no\">7</offset>" : "")<voice>1</voice><staff>1</staff></direction>
        """
        return NoteDynamicsFixture.document([NoteDynamicsFixture.attributes(divisions: 7, beats: 3)
            + NoteDynamicsFixture.note("C", duration: 7) + direction
            + NoteDynamicsFixture.note("D", duration: 7) + NoteDynamicsFixture.note("E", duration: 7)
            + "<backup><duration>21</duration></backup>"
            + ["C", "D", "E"].map { NoteDynamicsFixture.note($0, staff: 2, duration: 7) }.joined()],
            timewise: withOffset)
    }
    let absolute = try await NoteDynamicsSnapshot(xml(position: "default-x=\"0\"", offset: withOffset))
    let relative = try await NoteDynamicsSnapshot(xml(position: "relative-x=\"0\"", offset: withOffset))
    let reference = withOffset
        ? try await NoteDynamicsSnapshot(xml(position: "relative-x=\"0\"", offset: false)) : relative
    let shifted = try await NoteDynamicsSnapshot(xml(position: "default-x=\"20\" relative-x=\"10\"", offset: withOffset))
    absolute.comparePerformance(relative)
    absolute.comparePerformance(shifted)
    let mark = try #require(absolute.value.notationProjection.marks.first { $0.kind == .dynamic })
    let other = try #require(relative.value.notationProjection.marks.first { $0.kind == .dynamic })
    #expect(mark.attachedNoteID == nil && mark.placement == .below)
    #expect(mark.tick == ScoreTimebase.ticksPerQuarter)
    #expect(other.tick == ScoreTimebase.ticksPerQuarter * (withOffset ? 2 : 1))
    #expect(mark.writtenPoint?.horizontalOriginTick == mark.tick)
    #expect(absolute.raster.redBounds == reference.raster.redBounds)
    #expect(absolute.paper == reference.paper)
    let origin = try #require(absolute.raster.redBounds)
    let moved = try #require(shifted.raster.redBounds)
    #expect(abs((moved.minX - origin.minX) - 3 * absolute.presentation.viewportLayout.globalUnit) < 2)
    if withOffset {
        #expect((relative.raster.redBounds?.minX ?? 0) > origin.minX)
    }
    let suffix = withOffset ? "offset-timewise" : "partwise"
    try absolute.save("direction-origin-" + suffix)
    try relative.save("direction-relative-" + suffix)
    try reference.save("direction-reference-" + suffix)
    try shifted.save("direction-shifted-" + suffix)
}


@MainActor
@Test(arguments: [false, true])
private func noteDynamicsAndSymbolsKeepPerElementMusicalOrigins(soundAffects: Bool) async throws {
    func xml(absolute: Bool, mixed: Bool) -> String {
        let position = absolute ? "default-x=\"0\"" : "relative-x=\"0\""
        let fixed = "halign=\"left\""
        let symbols = mixed ? """
        <direction-type><dynamics \(fixed) \(position) color="#FF0000" default-y="-65"><p/></dynamics></direction-type>
        <direction-type><symbol \(fixed) \(position) color="#FF0000" default-y="-95">dynamicPiano</symbol></direction-type>
        <direction-type><dynamics \(fixed) relative-x="0" color="#008000" default-y="-65"><f/></dynamics></direction-type>
        <direction-type><symbol \(fixed) relative-x="0" color="#008000" default-y="-95">dynamicForte</symbol></direction-type>
        <direction-type><words \(fixed) \(position) default-y="100">Words</words></direction-type>
        <direction-type><rehearsal \(fixed) \(position) default-y="80">A</rehearsal></direction-type>
        <direction-type><metronome \(fixed) \(position) default-y="60"><beat-unit>quarter</beat-unit><per-minute>88</per-minute></metronome></direction-type>
        """ : """
        <direction-type><symbol \(fixed) \(position) color="#FF0000" default-y="-65">dynamicPiano</symbol></direction-type>
        """
        let direction = """
        <direction placement="below">\(symbols)
        \(mixed ? "<offset sound=\"\(soundAffects ? "yes" : "no")\">7</offset>" : "")
        <voice>1</voice><staff>1</staff>\(mixed ? "<sound tempo=\"88\" damper-pedal=\"100\"/>" : "")</direction>
        """
        return NoteDynamicsFixture.document([NoteDynamicsFixture.attributes(divisions: 7, beats: 3)
            + NoteDynamicsFixture.note("C", duration: 7) + direction
            + NoteDynamicsFixture.note("D", duration: 7) + NoteDynamicsFixture.note("E", duration: 7)
            + "<backup><duration>21</duration></backup>"
            + ["C", "D", "E"].map { NoteDynamicsFixture.note($0, staff: 2, duration: 7) }.joined()],
            timewise: soundAffects)
    }
    let absolute = try await NoteDynamicsSnapshot(xml(absolute: true, mixed: false))
    let relative = try await NoteDynamicsSnapshot(xml(absolute: false, mixed: false))
    absolute.comparePerformance(relative)
    #expect(absolute.raster.redBounds == relative.raster.redBounds)
    #expect(absolute.paper == relative.paper)
    let mixed = try await NoteDynamicsSnapshot(xml(absolute: true, mixed: true))
    let visualControl = try await NoteDynamicsSnapshot(xml(absolute: false, mixed: true))
    mixed.comparePerformance(visualControl)
    let marks = mixed.value.notationProjection.marks.filter { $0.writtenPoint != nil }
    let byOrdinal = Dictionary(uniqueKeysWithValues: marks.map { ($0.writtenPoint!.sourceElementOrdinal, $0) })
    #expect(byOrdinal.count == 7)
    let declarations = mixed.source.writtenDirections.sorted { $0.sourceElementOrdinal < $1.sourceElementOrdinal }
    #expect(declarations.map(\.sourceElementOrdinal) == Array(0..<7))
    #expect(Set(declarations.map(\.sourceID)).count == 1)
    #expect(declarations.map(\.tick) == [1, 1, 2, 2, 1, 1, 1].map { $0 * ScoreTimebase.ticksPerQuarter })
    #expect(declarations.allSatisfy { $0.offsetToken == "7" && $0.sourceElement != nil })
    let native = Dictionary(uniqueKeysWithValues: mixed.presentation.notationLayout.marks.map { ($0.id, $0) })
    func x(_ ordinal: Int) throws -> Double {
        let mark = try #require(byOrdinal[ordinal])
        return try #require(native[mark.id]).xPosition
    }
    #expect(try x(0) == x(1))
    // Relative-only children retain the direction's existing left-to-right automatic flow.
    #expect(try x(3) > x(2))
    #expect(try x(2) > x(0))
    #expect(try x(4) == x(5) && x(5) == x(6))
    #expect(try x(0) > x(4))
    #expect(byOrdinal[0]?.writtenPoint?.horizontalOriginTick == ScoreTimebase.ticksPerQuarter)
    #expect(byOrdinal[1]?.writtenPoint?.horizontalOriginTick == ScoreTimebase.ticksPerQuarter)
    #expect(byOrdinal[4]?.writtenPoint?.horizontalOriginTick == 0)
    let soundTick = (soundAffects ? 2 : 1) * ScoreTimebase.ticksPerQuarter
    #expect(mixed.source.dynamicEvents.map(\.tick) == [soundTick, soundTick])
    #expect(mixed.source.tempoEvents.map(\.tick) == [soundTick])
    #expect(mixed.source.pedalEvents.map(\.tick) == [soundTick])
    #expect(mixed.raster.red > 0 && mixed.raster.hash != visualControl.raster.hash && mixed.paper != visualControl.paper)
    let suffix = soundAffects ? "sound-yes-timewise" : "sound-no-partwise"
    try absolute.save("symbol-origin-" + suffix)
    try relative.save("symbol-reference-" + suffix)
    try mixed.save("mixed-origins-" + suffix)
    try visualControl.save("mixed-origins-" + suffix + "-relative")
}


@MainActor
@Test(arguments: ["segno", "coda"])
private func noteDynamicsRelatedDirectionSymbolsUseMusicalOrigin(element: String) async throws {
    func xml(absolute: Bool) -> String {
        let position = absolute ? "default-x=\"0\"" : "relative-x=\"0\""
        let direction = """
        <direction placement="above"><direction-type><\(element) color="#FF0000" default-y="35" halign="left" \(position)/></direction-type><staff>1</staff></direction>
        """
        return NoteDynamicsFixture.document([NoteDynamicsFixture.attributes(divisions: 11, beats: 3)
            + NoteDynamicsFixture.note("C", duration: 11) + direction
            + NoteDynamicsFixture.note("D", duration: 11) + NoteDynamicsFixture.note("E", duration: 11)
            + "<backup><duration>33</duration></backup>"
            + ["C", "D", "E"].map { NoteDynamicsFixture.note($0, staff: 2, duration: 11) }.joined()],
            timewise: element == "coda")
    }
    let absolute = try await NoteDynamicsSnapshot(xml(absolute: true))
    let relative = try await NoteDynamicsSnapshot(xml(absolute: false))
    absolute.comparePerformance(relative)
    let declaration = try #require(absolute.source.writtenDirections.first)
    let mark = try #require(absolute.value.notationProjection.marks.first { $0.kind == .symbol })
    #expect(declaration.sourceElement?.name == element)
    #expect(declaration.tick == ScoreTimebase.ticksPerQuarter)
    #expect(mark.writtenPoint?.horizontalOrigin == .musicalPosition)
    #expect(mark.writtenPoint?.horizontalOriginTick == ScoreTimebase.ticksPerQuarter)
    #expect(mark.attachedNoteID == nil)
    #expect(absolute.raster.red > 0)
    #expect(absolute.raster.redBounds == relative.raster.redBounds)
    #expect(absolute.paper == relative.paper)
    try absolute.save("related-origin-" + element)
    try relative.save("related-reference-" + element)
}
