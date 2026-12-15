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

private enum HarmonyFixture {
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
        <attributes><divisions>\(divisions)</divisions><key><fifths>2</fifths><mode>major</mode></key>
        <time><beats>\(beats)</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        """
    }

    static func note(_ step: String = "D", staff: Int = 1, duration: Int = 1) -> String {
        """
        <note color="#0000FF"><pitch><step>\(step)</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch>
        <duration>\(duration)</duration><voice>\(staff)</voice><type>quarter</type><stem>none</stem><staff>\(staff)</staff></note>
        """
    }

    static func repeated(kind: String, timewise: Bool, include: Bool) -> String {
        let harmony = include && kind == "harmony" ? """
        <harmony id="written-harmony" color="#FF0000" placement="above"><root><root-step>D</root-step></root>
        <kind>dominant</kind><bass><bass-step>A</bass-step></bass>
        <degree><degree-value>9</degree-value><degree-alter>-1</degree-alter><degree-type>add</degree-type></degree><staff>1</staff></harmony>
        """ : ""
        let figure = include && kind == "figured-bass" ? """
        <figured-bass id="written-figures" color="#FF0000" placement="below" parentheses="yes">
        <figure><prefix>sharp</prefix><figure-number>6</figure-number></figure>
        <figure><figure-number>4</figure-number></figure><duration>1</duration></figured-bass>
        """ : ""
        return document([attributes() + "<barline location=\"left\"><repeat direction=\"forward\"/></barline>"
            + harmony + note() + "<backup><duration>1</duration></backup>" + figure + note(staff: 2)
            + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"], timewise: timewise)
    }
}

@MainActor
private struct HarmonySnapshot {
    let source: MusicXMLScore
    let value: PreparedScorePerformance
    let presentation: GrandStaffNotationPresentation
    let raster: NotationRasterInk
    let paperImage: CGImage
    let paper: Data

    init(_ xml: String, lineSpacing: Double = 16) async throws {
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
        raster = try notationRasterInk(presentation)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(
            projection: value.notationProjection, measureSpans: value.measureSpans,
            attributeTimeline: timeline, title: "Harmony notation", composer: "",
            size: .init(width: 1200, height: 1400), maximumPages: 1)
        paperImage = try #require(pages.first)
        paper = try #require(paperImage.dataProvider?.data) as Data
    }

    var redMarks: [ScoreNotationProjection.Mark] {
        value.notationProjection.marks.filter { $0.writtenPoint?.style.color == 0xFFFF0000 }
    }

    func comparePerformance(_ other: Self) {
        #expect(value.performancePlan.noteEvents == other.value.performancePlan.noteEvents)
        #expect(value.performancePlan.tempoEvents == other.value.performancePlan.tempoEvents)
        #expect(value.performancePlan.controllerEvents == other.value.performancePlan.controllerEvents)
        #expect(value.scoreContext.handAssignments == other.value.scoreContext.handAssignments)
        #expect(source.notes.map(\.sourceID) == other.source.notes.map(\.sourceID))
        #expect(source.dynamicEvents == other.source.dynamicEvents)
        #expect(source.tempoEvents == other.source.tempoEvents && source.pedalEvents == other.source.pedalEvents)
        #expect(source.measures == other.source.measures)
    }

    func save(_ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_HARMONY_EVIDENCE"] else { return }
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
@Test(arguments: ["harmony", "figured-bass"], [false, true])
private func harmonicAnnotationsReachActualRepeatedProductWithoutChangingMusic(kind: String, timewise: Bool) async throws {
    let visible = try await HarmonySnapshot(HarmonyFixture.repeated(kind: kind, timewise: timewise, include: true))
    let omitted = try await HarmonySnapshot(HarmonyFixture.repeated(kind: kind, timewise: timewise, include: false))
    let name = kind + (timewise ? "-timewise" : "-partwise")
    try visible.save("red-original-" + name)
    try omitted.save("red-omitted-" + name)
    visible.comparePerformance(omitted)
    #expect(visible.value.writtenNotationProjection.marks.filter { $0.writtenPoint?.style.color == 0xFFFF0000 }.count == 1)
    #expect(visible.redMarks.count == 2)
    #expect(Set(visible.redMarks.map(\.id)).count == 2)
    #expect(visible.raster.red > 0 && visible.raster.blue > 0)
    #expect(omitted.raster.red == 0 && omitted.raster.blue > 0)
    #expect(visible.raster.hash != omitted.raster.hash)
    #expect(visible.paper != omitted.paper)
}


@MainActor
@Test(arguments: [false, true])
private func figuredBassExtensionsReachBothNativePresentations(timewise: Bool) async throws {
    func xml(lines: Bool) -> String {
        let start = lines ? "<extend type=\"start\"/>" : ""
        let stop = lines ? "<extend type=\"stop\"/>" : ""
        return HarmonyFixture.document([
            HarmonyFixture.attributes()
                + "<figured-bass color=\"#FF0000\"><figure><figure-number>6</figure-number>\(start)</figure></figured-bass>"
                + HarmonyFixture.note(staff: 2),
            "<figured-bass color=\"#FF0000\"><figure>\(stop)</figure></figured-bass>"
                + HarmonyFixture.note("E", staff: 2)
        ], timewise: timewise)
    }
    let visible = try await HarmonySnapshot(xml(lines: true))
    let omitted = try await HarmonySnapshot(xml(lines: false))
    let suffix = timewise ? "-timewise" : "-partwise"
    try visible.save("extension-original" + suffix)
    try omitted.save("extension-omitted" + suffix)
    visible.comparePerformance(omitted)
    #expect(visible.source.harmonicNotations.count == 2)
    #expect(visible.raster.red > 0 && visible.raster.blue > 0)
    #expect(visible.raster.hash != omitted.raster.hash)
    #expect(visible.paper != omitted.paper)
}


@MainActor
@Test
private func figuredBassExtensionFactsMatchNativeSegments() async throws {
    let xml = HarmonyFixture.document([
        HarmonyFixture.attributes() + "<figured-bass color=\"#FF0000\"><figure><figure-number>6</figure-number><extend type=\"start\"/></figure></figured-bass>" + HarmonyFixture.note(staff: 2),
        "<figured-bass color=\"#FF0000\"><figure><extend type=\"stop\"/></figure></figured-bass>" + HarmonyFixture.note("E", staff: 2)
    ], timewise: false)
    let value = try await HarmonySnapshot(xml)
    let visits = value.value.scoreContext.preparedScore.resolvedHarmonicNotations()
    #expect(visits.map { $0.extensionSpans.count } == [1, 0])
    #expect(visits.map(\.unresolvedExtensionIndices) == [[], []])
    let mapped = value.value.notationProjection.marks.compactMap { mark -> ScoreFiguredBass? in
        guard case let .figuredBass(figures) = mark.writtenPoint?.runs.first else { return nil }
        return figures
    }
    #expect(mapped.map { $0.extensionSpans.count } == [1, 0])
    let marks = value.presentation.notationLayout.marks.filter { $0.kind == .figuredBass }
    #expect(marks.count == 2)
    #expect(marks.allSatisfy { $0.pointInk?.harmonicAnchor != nil })
    #expect(value.presentation.notationLayout.figureExtensions.segments.count == 1)
    if let folder = ProcessInfo.processInfo.environment["HAPPYPIANIST_HARMONY_EVIDENCE"] {
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let dump = "source visits:\n\(value.source.resolvedHarmonicNotations())\nvisits:\n\(visits)\nmarks:\n\(marks)\nsegments:\n\(value.presentation.notationLayout.figureExtensions)"
        try dump.write(to: URL(fileURLWithPath: folder).appendingPathComponent("extension-chain.txt"), atomically: true, encoding: .utf8)
    }
}


private extension HarmonyFixture {
    static let kinds = "major minor augmented diminished dominant major-seventh minor-seventh diminished-seventh augmented-seventh half-diminished major-minor major-sixth minor-sixth dominant-ninth major-ninth minor-ninth dominant-11th major-11th minor-11th dominant-13th major-13th minor-13th suspended-second suspended-fourth Neapolitan Italian French German pedal power Tristan other none".split(separator: " ").map(String.init)

    static func single(_ annotation: String, timewise: Bool = false, divisions: Int = 1, details: String = "") -> String {
        let attrs = attributes(divisions: divisions).replacingOccurrences(of: "</attributes>", with: details + "</attributes>")
        return document([attrs + note(duration: divisions) + "<backup><duration>\(divisions)</duration></backup>"
            + annotation + note(staff: 2, duration: divisions)], timewise: timewise)
    }

    static func chord(_ kind: String, attributes: String = "", childPosition: String = "", tail: String = "") -> String {
        "<harmony color=\"#FF0000\" \(attributes)><root><root-step \(childPosition)>D</root-step></root><kind>\(kind)</kind>\(tail)<staff>2</staff></harmony>"
    }

    static func figures(_ body: String, attributes: String = "", duration: String = "", editorial: String = "") -> String {
        "<figured-bass color=\"#FF0000\" \(attributes)>\(body)\(duration.isEmpty ? "" : "<duration>\(duration)</duration>")\(editorial)</figured-bass>"
    }
}

@MainActor
@Test(arguments: HarmonyFixture.kinds)
private func harmonyEveryKindReachesNativeCanvasAndPaper(kind: String) async throws {
    let suffix = kind == "other" ? "<degree><degree-value>9</degree-value><degree-alter>0</degree-alter><degree-type>add</degree-type></degree>" : ""
    let visible = try await HarmonySnapshot(HarmonyFixture.single(HarmonyFixture.chord(kind, tail: suffix)))
    let absent = try await HarmonySnapshot(HarmonyFixture.single(""))
    visible.comparePerformance(absent)
    let declaration = try #require(visible.redMarks.first)
    guard case let .harmony(value) = declaration.writtenPoint?.runs.first else { Issue.record("neutral harmony missing"); return }
    #expect(value.chords.first?.kind?.rawValue == kind)
    #expect(value.effectiveKeySignature?.fifths == 2 && value.isPositionResolved)
    #expect(declaration.attachedNoteID == nil && declaration.voice == nil)
    guard case let .measure(owner, ordinal) = declaration.writtenPoint?.owner else { Issue.record("source measure owner missing"); return }
    #expect(owner.sourceMeasureID.sourceMeasureIndex == 1 && ordinal == 0)
    let mark = try #require(visible.presentation.notationLayout.marks.first { $0.id == declaration.id })
    #expect(mark.kind == .harmony && mark.pointInk?.path.isEmpty == false)
    #expect(visible.raster.red > 0 && visible.raster.blue > 0 && absent.raster.red == 0)
    #expect(visible.paper != absent.paper)
    try visible.save("kind-" + kind)
}

@MainActor
@Test(arguments: ["horizontal", "vertical", "diagonal"])
private func harmonyCompoundArrangementsKeepGroupsSeparatorsAndNonCAnalysis(arrangement: String) async throws {
    let annotation = """
    <harmony color="#FF0000" arrangement="\(arrangement)" type="alternate">
    <root><root-step>D</root-step><root-alter>0.5</root-alter></root><kind use-symbols="yes">major-seventh</kind>
    <inversion>2</inversion><bass arrangement="diagonal"><bass-separator>over</bass-separator><bass-step>A</bass-step></bass>
    <degree><degree-value symbol="major">9</degree-value><degree-alter plus-minus="yes">-1</degree-alter><degree-type>add</degree-type></degree>
    <numeral><numeral-root>3</numeral-root><numeral-key><numeral-fifths>2</numeral-fifths><numeral-mode>minor</numeral-mode></numeral-key></numeral><kind>minor</kind>
    <function>V/ii</function><kind use-symbols="yes" text="7">diminished</kind><staff>2</staff></harmony>
    """
    let snapshot = try await HarmonySnapshot(HarmonyFixture.single(annotation, timewise: true))
    let absent = try await HarmonySnapshot(HarmonyFixture.single("", timewise: true))
    snapshot.comparePerformance(absent)
    let ink = try #require(snapshot.presentation.notationLayout.marks.first { $0.kind == .harmony }?.pointInk)
    let geometry = try #require(ink.harmonicGeometry)
    #expect(geometry.groups.count == 3)
    if arrangement == "horizontal" {
        #expect(geometry.groups[0].x < geometry.groups[1].x && geometry.groups[1].x < geometry.groups[2].x)
        #expect(geometry.groups.map(\.y) == [0, 0, 0])
    } else {
        #expect(geometry.groups[0].y > geometry.groups[1].y && geometry.groups[1].y > geometry.groups[2].y)
    }
    if arrangement == "vertical" {
        // The schema requires horizontal separators between vertically arranged harmony-chords.
        #expect(ink.coloredRuns.filter { $0.path.boundingRect.height < 0.2 && $0.path.boundingRect.width > 1 }.count == 2)
    }
    guard case let .harmony(fact) = snapshot.redMarks.first?.writtenPoint?.runs.first,
          case let .numeral(numeral) = fact.chords[1].base else { Issue.record("numeral missing"); return }
    #expect(numeral.key?.fifths == 2 && numeral.key?.mode == .minor && numeral.value == 3)
    #expect(snapshot.raster.red > 0 && snapshot.paper != absent.paper)
    try snapshot.save("compound-" + arrangement)
}

@MainActor
@Test(arguments: [false, true])
private func harmonyDegreeVisibilityAndTextOverrideAvoidDuplicateInk(timewise: Bool) async throws {
    let degree = "<degree print-object=\" no \"><degree-value>9</degree-value><degree-alter>-1</degree-alter><degree-type>add</degree-type></degree>"
    let base = "<harmony color=\"#FF0000\"><root><root-step>D</root-step></root><kind text=\"7♭9\">dominant</kind>"
    let end = "<staff>2</staff></harmony>"
    let hidden = try await HarmonySnapshot(HarmonyFixture.single(base + degree + end, timewise: timewise))
    let absent = try await HarmonySnapshot(HarmonyFixture.single(base + end, timewise: timewise))
    hidden.comparePerformance(absent)
    #expect(hidden.raster.hash == absent.raster.hash && hidden.paper == absent.paper)
    guard case let .harmony(value) = hidden.redMarks.first?.writtenPoint?.runs.first else { Issue.record("harmony missing"); return }
    #expect(value.chords[0].kindText == "7♭9" && value.chords[0].degrees[0].isPrintObjectVisible == false)
    try hidden.save("hidden-degree-\(timewise)")
    try absent.save("omitted-degree-\(timewise)")
}

@MainActor
@Test(arguments: ["sharp", "flat", "natural", "double-sharp", "flat-flat", "sharp-sharp", "plus", "literal"])
private func figuredBassPrefixSuffixAndOrderedRowsReachRealInk(symbol: String) async throws {
    let number = HarmonyFixture.figures("""
    <figure><prefix>\(symbol)</prefix><figure-number>7</figure-number><suffix>slash</suffix></figure>
    <figure><figure-number>6</figure-number><suffix>back-slash</suffix></figure>
    <figure><figure-number>4</figure-number><suffix>vertical</suffix></figure>
    """, attributes: "parentheses=\"yes\"")
    let snapshot = try await HarmonySnapshot(HarmonyFixture.single(number))
    let absent = try await HarmonySnapshot(HarmonyFixture.single(""))
    snapshot.comparePerformance(absent)
    let ink = try #require(snapshot.presentation.notationLayout.marks.first { $0.kind == .figuredBass }?.pointInk)
    #expect(ink.harmonicRows.map(\.index) == [0, 1, 2])
    #expect(ink.harmonicRows[0].baseline > ink.harmonicRows[1].baseline && ink.harmonicRows[1].baseline > ink.harmonicRows[2].baseline)
    #expect(snapshot.raster.red > 0 && snapshot.raster.blue > 0 && snapshot.paper != absent.paper)
    guard case let .figuredBass(fact) = snapshot.redMarks.first?.writtenPoint?.runs.first else { Issue.record("figures missing"); return }
    #expect(fact.figures[0].suffix?.kind == .overstrike(.slash))
    #expect(fact.figures[1].suffix?.kind == .overstrike(.backSlash))
    #expect(fact.figures[2].suffix?.kind == .overstrike(.vertical))
    try snapshot.save("figures-" + symbol)
}

@MainActor
@Test(arguments: ["harmony", "figured-bass"], [8.0, 24.0])
private func harmonicRootAndChildCoordinatesUseDistinctGlobalOrigins(kind: String, lineSpacing: Double) async throws {
    func xml(parentX: Int, child: String) -> String {
        let annotation = kind == "harmony"
            ? HarmonyFixture.chord("major", attributes: "default-x=\"\(parentX)\" default-y=\"-60\"", childPosition: child)
            : HarmonyFixture.figures("<figure><figure-number \(child)>6</figure-number></figure>", attributes: "default-x=\"\(parentX)\" default-y=\"-60\"")
        return HarmonyFixture.single(annotation, timewise: true, divisions: 13,
            details: "<staff-details number=\"2\"><staff-size>70</staff-size></staff-details>")
    }
    let a = try await HarmonySnapshot(xml(parentX: 20, child: ""), lineSpacing: lineSpacing)
    let b = try await HarmonySnapshot(xml(parentX: 40, child: ""), lineSpacing: lineSpacing)
    a.comparePerformance(b)
    let left = try #require(a.raster.redBounds), right = try #require(b.raster.redBounds)
    #expect(abs(right.minX - left.minX - a.presentation.viewportLayout.globalUnit * 2) < 2)
    let childA = try await HarmonySnapshot(xml(parentX: 20, child: "default-x=\"0\""), lineSpacing: lineSpacing)
    let childB = try await HarmonySnapshot(xml(parentX: 40, child: "default-x=\"0\""), lineSpacing: lineSpacing)
    childA.comparePerformance(childB)
    #expect(childA.raster.hash == childB.raster.hash && childA.paper == childB.paper)
    let ink = try #require(childA.presentation.notationLayout.marks.first { $0.pointInk?.harmonicGeometry != nil }?.pointInk)
    let anchor = try #require(ink.harmonicAnchor)
    #expect(abs(anchor.originX + ink.bounds.minX - anchor.musicalX) < 0.00001)
    for (label, value) in [("root", a), ("moved", b), ("child", childA)] {
        try value.save("coordinates-\(kind)-\(Int(lineSpacing))-" + label)
    }
}

@MainActor
@Test
private func figuredBassEditorialSizeAndChildStyleReachFinalGeometry() async throws {
    func xml(cue: Bool, styled: Bool) -> String {
        HarmonyFixture.single(HarmonyFixture.figures("""
        <figure><figure-number \(styled ? "font-family=\"Times New Roman\" font-size=\"24\" font-style=\"italic\" font-weight=\"bold\" relative-x=\"10\"" : "")>64</figure-number>
        <footnote>critical</footnote><level size="\(cue ? "cue" : "full")">A</level></figure>
        """))
    }
    let full = try await HarmonySnapshot(xml(cue: false, styled: false))
    let cue = try await HarmonySnapshot(xml(cue: true, styled: false))
    let styled = try await HarmonySnapshot(xml(cue: false, styled: true))
    full.comparePerformance(cue); full.comparePerformance(styled)
    let fullBounds = try #require(full.presentation.notationLayout.marks.first { $0.kind == .figuredBass }?.pointInk?.bounds)
    let cueBounds = try #require(cue.presentation.notationLayout.marks.first { $0.kind == .figuredBass }?.pointInk?.bounds)
    #expect(cueBounds.width < fullBounds.width && cueBounds.height < fullBounds.height)
    #expect(cue.raster.red < full.raster.red && cue.paper != full.paper)
    #expect(styled.raster.hash != full.raster.hash && styled.paper != full.paper)
    try full.save("editorial-full"); try cue.save("editorial-cue"); try styled.save("editorial-styled")
}

@MainActor
@Test(arguments: ["yes", "no", "NO", "\u{00A0}yes\u{00A0}"])
private func harmonicVisibilityIsStrictAndNextDeclarationRecovers(visibility: String) async throws {
    let first = HarmonyFixture.chord("dominant", attributes: "print-object=\"\(visibility)\"")
    let second = HarmonyFixture.figures("<figure><figure-number>6</figure-number></figure>", attributes: "print-object=\"yes\"")
    let xml = HarmonyFixture.document([
        HarmonyFixture.attributes() + first + HarmonyFixture.note(staff: 2),
        second + HarmonyFixture.note(staff: 2)
    ], timewise: true)
    let snapshot = try await HarmonySnapshot(xml)
    let marks = snapshot.presentation.notationLayout.marks
    #expect(marks.contains { $0.kind == .harmony } == (visibility == "yes"))
    #expect(marks.contains { $0.kind == .figuredBass })
    #expect(snapshot.raster.red > 0 && snapshot.raster.blue > 0)
    let firstFact = try #require(snapshot.value.scoreContext.preparedScore.harmonicNotations.first)
    #expect(firstFact.sourceElement?.attributes["print-object"] == visibility)
    #expect(firstFact.hasUnsupportedVisibility == (visibility != "yes" && visibility != "no"))
    try snapshot.save((visibility == "yes" || visibility == "no" ? "" : "invalid-") + "visibility-\(visibility.unicodeScalars.map { String($0.value) }.joined(separator: "-"))")
}

@MainActor
@Test(arguments: [false, true])
private func figuredBassDurationAndFullMeasureRestKeepActualOwners(timewise: Bool) async throws {
    let figures = HarmonyFixture.figures("<figure><figure-number>6</figure-number><extend/></figure>", duration: "1.5")
        + HarmonyFixture.figures("<figure><figure-number>5</figure-number></figure>", duration: "1.5")
    let body = HarmonyFixture.attributes(divisions: 3) + HarmonyFixture.note(duration: 3)
        + "<backup><duration>3</duration></backup>" + figures
        + "<note color=\"#0000FF\"><rest measure=\"yes\"/><duration>3</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>"
    let xml = HarmonyFixture.document([body], timewise: timewise)
    let absent = HarmonyFixture.document([body.replacingOccurrences(of: figures, with: "")], timewise: timewise)
    let snapshot = try await HarmonySnapshot(xml), omitted = try await HarmonySnapshot(absent)
    snapshot.comparePerformance(omitted)
    let visits = snapshot.value.scoreContext.preparedScore.resolvedHarmonicNotations()
    #expect(visits.count == 2 && visits.allSatisfy { $0.issue == nil })
    #expect(visits[1].tick == ScoreTimebase.ticksPerQuarter / 2)
    let rest = try #require(snapshot.value.scoreContext.preparedScore.notes.first { $0.isRest })
    #expect(visits.allSatisfy { $0.anchorNoteID == rest.performedID })
    let marks = snapshot.presentation.notationLayout.marks.filter { $0.kind == .figuredBass }
    #expect(marks.count == 2 && marks.allSatisfy { $0.attachedRestID != nil })
    #expect(marks[0].xPosition != marks[1].xPosition)
    #expect(snapshot.raster.red > 0 && snapshot.paper != omitted.paper)
    try snapshot.save("duration-rest-\(timewise)")
}

@MainActor
@Test
private func figuredBassExtensionKeepsItsMusicalOriginAndClipsAcrossSystems() async throws {
    func xml(parent: Int, lines: Bool) -> String {
        var measures: [String] = []
        for index in 0..<5 {
            let role = index == 0 ? "start" : "stop"
            let number = index == 0 ? "<figure-number>6</figure-number>" : ""
            let extensionLine = lines ? "<extend type=\"\(role)\" default-x=\"0\" default-y=\"-65\" color=\"#008000\"/>" : ""
            let mark = index == 0 || index == 4
                ? HarmonyFixture.figures("<figure>\(number)\(extensionLine)</figure>", attributes: "default-x=\"\(parent)\"") : ""
            measures.append((index == 0 ? HarmonyFixture.attributes() : "") + mark + HarmonyFixture.note(staff: 2))
        }
        return HarmonyFixture.document(measures, timewise: false)
    }
    let a = try await HarmonySnapshot(xml(parent: 10, lines: true))
    let b = try await HarmonySnapshot(xml(parent: 30, lines: true))
    let omitted = try await HarmonySnapshot(xml(parent: 10, lines: false))
    a.comparePerformance(b); a.comparePerformance(omitted)
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
        projection: a.value.notationProjection, measureSpans: a.value.measureSpans))
    let other = GrandStaffNotationLayoutService().prepare(input: .init(
        projection: b.value.notationProjection, measureSpans: b.value.measureSpans))
    let line = try #require(prepared.figureExtensions.segments.first)
    #expect(line.body == other.figureExtensions.segments.first?.body)
    #expect(line.body.start.y == 6.5 && line.body.end.y == 6.5 && line.argb == 0xFF008000)
    #expect(line.ticks == 0...(ScoreTimebase.ticksPerQuarter * 4))
    guard case let .measure(start, _) = line.startOwner, case let .measure(end, _) = line.endOwner else { Issue.record("genuine endpoints missing"); return }
    #expect(start.sourceMeasureID.sourceMeasureIndex == 1 && end.sourceMeasureID.sourceMeasureIndex == 5)
    let range = (ScoreTimebase.ticksPerQuarter * 2)..<(ScoreTimebase.ticksPerQuarter * 3)
    let clipped = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 800, height: 600), lineSpacing: 16, prepared: prepared,
        overlay: .init(activeEventIDs: [], activeTickRange: range),
        context: .init(attributeTimeline: try #require(a.value.attributeTimeline), atTick: range.lowerBound),
        focusedHand: nil, scrollTick: Double(range.lowerBound))
    #expect(clipped.notationLayout.marks.filter { $0.kind == .figuredBass }.isEmpty)
    #expect(clipped.notationLayout.figureExtensions.segments.count == 1)
    #expect(a.paper != omitted.paper)
    try a.save("extensions-five-measures"); try b.save("extensions-parent-moved"); try omitted.save("extensions-five-omitted")
}



@MainActor
@Test(arguments: [3, 4], [8.0, 24.0])
private func figuredBassExtensionsKeepActualAdditionalStaffFrames(staff: Int, lineSpacing: Double) async throws {
    func xml(lines: Bool) -> String {
        let clefs = (1...4).map {
            "<clef number=\"\($0)\"><sign>\($0 == 1 ? "G" : "F")</sign><line>\($0 == 1 ? 2 : 4)</line></clef>"
        }.joined()
        let attributes = "<attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time>"
            + "<staves>4</staves>" + clefs
            + "<staff-details number=\"\(staff)\"><staff-size scaling=\"100\">80</staff-size></staff-details></attributes>"
        let change = "<attributes><staff-details number=\"2\"><staff-size scaling=\"100\">120</staff-size></staff-details>"
            + "<staff-details number=\"\(staff)\"><staff-size scaling=\"70\">130</staff-size></staff-details></attributes>"
        return HarmonyFixture.document((0..<3).map { measure in
            let notes = (1...4).map { current in
                let figure: String
                if current == staff, measure != 1 {
                    let role = measure == 0 ? "start" : "stop"
                    let number = measure == 0 ? "<figure-number>6</figure-number>" : ""
                    let line = lines ? "<extend type=\"\(role)\" default-y=\"-95\"/>" : ""
                    figure = HarmonyFixture.figures("<figure>\(number)\(line)</figure>", attributes: "placement=\"below\"")
                } else { figure = "" }
                return (current == 1 ? "" : "<backup><duration>1</duration></backup>") + figure + HarmonyFixture.note(staff: current)
            }.joined()
            return (measure == 0 ? attributes : (measure == 1 ? change : "")) + notes
        }, timewise: staff == 4)
    }
    let value = try await HarmonySnapshot(xml(lines: true), lineSpacing: lineSpacing)
    let omitted = try await HarmonySnapshot(xml(lines: false), lineSpacing: lineSpacing)
    value.comparePerformance(omitted)
    let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
        projection: value.value.notationProjection, measureSpans: value.value.measureSpans))
    let line = try #require(prepared.figureExtensions.segments.first)
    let endTick = ScoreTimebase.ticksPerQuarter * 2
    #expect(line.staff == staff && line.ticks == 0...endTick)
    let firstMeasure = try #require(value.value.measureSpans.first)
    let lastMeasure = try #require(value.value.measureSpans.last)
    let startSource = ScoreSourceLocation(measure: firstMeasure.occurrenceID, elementPath: [1, 0, 2 * staff - 1])
    let endSource = ScoreSourceLocation(measure: lastMeasure.occurrenceID, elementPath: [1, 2, 2 * staff - 2])
    #expect(line.body.start.staffAnchor == .init(staff, atTick: 0, atSource: startSource))
    #expect(line.body.end.staffAnchor == .init(staff, atTick: endTick, atSource: endSource))
    #expect(line.body.start.y == 9.5 && line.body.end.y == 9.5)
    let marks = value.presentation.notationLayout.marks.filter { $0.kind == .figuredBass }
    #expect(marks.count == 2 && marks.allSatisfy { $0.staffNumber == staff })
    #expect(Set(marks.compactMap { $0.pointInk?.source.owner }) == Set([line.startOwner, line.endOwner].compactMap { $0 }))
    let viewport = value.presentation.viewportLayout
    let lowestStart = viewport.staffGeometry.frame(atTick: 0, atSource: startSource).staff(staff).bottom
    let lowestEnd = viewport.staffGeometry.frame(atTick: endTick, atSource: endSource).staff(staff).bottom
    let actual = try #require(value.raster.redBounds)
    #expect(actual.minY >= min(lowestStart, lowestEnd) + viewport.canvasYOffset)
    #expect(value.raster.red > omitted.raster.red && value.paper != omitted.paper)

    let range = ScoreTimebase.ticksPerQuarter..<endTick
    let narrow = GrandStaffNotationPresentationViewModel().makePresentation(
        size: .init(width: 420, height: 600), lineSpacing: lineSpacing, prepared: prepared,
        overlay: .init(activeEventIDs: [], activeTickRange: range),
        context: .init(attributeTimeline: try #require(value.value.attributeTimeline), atTick: range.lowerBound),
        focusedHand: nil, scrollTick: Double(range.lowerBound))
    #expect(narrow.notationLayout.marks.allSatisfy { $0.kind != .figuredBass })
    let clipped = try #require(narrow.notationLayout.figureExtensions.segments.first)
    #expect(clipped.startOwner == line.startOwner && clipped.endOwner == line.endOwner)
    #expect(clipped.body.start.staffAnchor.staffNumbers == [staff] && clipped.body.end.staffAnchor.staffNumbers == [staff])
    #expect(clipped.body.start.y == 9.5 && clipped.body.end.y == 9.5)
    let narrowRaster = try notationRasterInk(narrow)
    let narrowInk = try #require(narrowRaster.redBounds)
    let startTop = narrow.viewportLayout.staffGeometry.frame(atTick: 0, atSource: startSource).staff(staff).top
    let endTop = narrow.viewportLayout.staffGeometry.frame(atTick: endTick, atSource: endSource).staff(staff).top
    let offset = narrow.viewportLayout.canvasYOffset + 9.5 * narrow.viewportLayout.globalUnit
    #expect(narrowInk.minY >= min(startTop, endTop) + offset - 2)
    #expect(narrowInk.maxY <= max(startTop, endTop) + offset + 2)
    #expect(narrowRaster.red > 0 && narrowRaster.blue > 0)
    try value.save("extensions-staff-\(staff)-\(Int(lineSpacing))")
    try omitted.save("extensions-staff-\(staff)-\(Int(lineSpacing))-omitted")
}

@MainActor
@Test(arguments: ["grace", "chord", "cue", "cross-measure", "missing"])
private func figuredBassBindsRealProductSourceOrderAcrossApplicableOwners(owner: String) async throws {
    let annotation = HarmonyFixture.figures("<figure><figure-number>6</figure-number></figure>")
    let grace = "<note color=\"#0000FF\"><grace/><pitch><step>E</step><octave>3</octave></pitch><voice>2</voice><type>eighth</type><staff>2</staff></note>"
    let chord = HarmonyFixture.note("F", staff: 2).replacingOccurrences(of: "<pitch>", with: "<chord/><pitch>")
    let cue = HarmonyFixture.note(staff: 2).replacingOccurrences(of: "<pitch>", with: "<cue/><pitch>")
    var measures = [String]()
    switch owner {
    case "grace":
        measures = [HarmonyFixture.attributes() + HarmonyFixture.note() + "<backup><duration>1</duration></backup>"
            + annotation + grace + HarmonyFixture.note(staff: 2)]
    case "chord":
        measures = [HarmonyFixture.attributes(beats: 2) + HarmonyFixture.note(duration: 2) + "<backup><duration>2</duration></backup>"
            + HarmonyFixture.note(staff: 2) + annotation + chord + HarmonyFixture.note("E", staff: 2)]
    case "cue":
        measures = [HarmonyFixture.attributes() + HarmonyFixture.note() + "<backup><duration>1</duration></backup>" + annotation + cue]
    case "cross-measure":
        measures = [HarmonyFixture.attributes() + HarmonyFixture.note(staff: 2) + annotation, HarmonyFixture.note("E", staff: 2)]
    default:
        measures = [HarmonyFixture.attributes() + HarmonyFixture.note(staff: 2) + annotation]
    }
    let visible = try await HarmonySnapshot(HarmonyFixture.document(measures, timewise: owner == "cross-measure"))
    let omitted = try await HarmonySnapshot(HarmonyFixture.document(measures.map { $0.replacingOccurrences(of: annotation, with: "") }, timewise: owner == "cross-measure"))
    visible.comparePerformance(omitted)
    let score = visible.value.scoreContext.preparedScore
    let declaration = try #require(score.harmonicNotations.first)
    let visit = try #require(score.resolvedHarmonicNotations().first)
    let fact = try #require(visible.redMarks.first)
    #expect(fact.writtenPoint?.sourceElementOrdinal == declaration.sourceOrdinal)
    if owner == "missing" {
        #expect(visit.issue == .missingFollowingNote && visit.anchorNoteID == nil && fact.attachedNoteID == nil)
        #expect(visible.raster.hash == omitted.raster.hash && visible.paper == omitted.paper)
    } else {
        let target = try #require(score.notes.last)
        #expect(visit.issue == nil && visit.anchorNoteID == target.performedID)
        #expect(fact.attachedNoteID?.description == target.performedID?.description)
        #expect(visit.scope.staff == 2 && visit.scope.voice == 2)
        #expect(visible.presentation.notationLayout.marks.contains { $0.kind == .figuredBass })
        #expect(visible.raster.red > 0 && omitted.raster.red == 0 && visible.paper != omitted.paper)
    }
    try visible.save("source-owner-" + owner)
    try omitted.save("source-owner-" + owner + "-omitted")
}

@MainActor
@Test
private func figuredBassHiddenSpacingUsesTheDeclaredPrintContract() async throws {
    func xml(spacing: String?) -> String {
        HarmonyFixture.single(HarmonyFixture.figures("<figure><figure-number>12345678901234567890</figure-number></figure>",
            attributes: "print-object=\"no\"" + (spacing.map { " print-spacing=\"\($0)\"" } ?? "")))
    }
    let automatic = try await HarmonySnapshot(xml(spacing: nil))
    let retained = try await HarmonySnapshot(xml(spacing: " yes "))
    let removed = try await HarmonySnapshot(xml(spacing: " no "))
    automatic.comparePerformance(retained); automatic.comparePerformance(removed)
    #expect(automatic.raster.red == 0 && retained.raster.red == 0 && removed.raster.red == 0)
    #expect(automatic.presentation.notationLayout.marks.contains { $0.kind == .figuredBass })
    #expect(retained.presentation.notationLayout.marks.contains { $0.kind == .figuredBass })
    #expect(!removed.presentation.notationLayout.marks.contains { $0.kind == .figuredBass })
    #expect(automatic.raster.hash == retained.raster.hash && automatic.paper == retained.paper)
    #expect(retained.paper != removed.paper)
    try automatic.save("hidden-spacing-default"); try retained.save("hidden-spacing-yes"); try removed.save("hidden-spacing-no")
}

@MainActor
@Test(arguments: ["harmony", "figured-bass"])
private func harmonicStacksReserveTheirActualInterstaffInk(kind: String) async throws {
    let annotation: String
    let body: String
    if kind == "harmony" {
        annotation = """
        <harmony color="#FF0000" arrangement="vertical" type="alternate">
        <root><root-step>D</root-step><root-alter>0.5</root-alter></root><kind use-symbols="yes">major-seventh</kind>
        <inversion>2</inversion><bass arrangement="diagonal"><bass-separator>over</bass-separator><bass-step>A</bass-step></bass>
        <degree><degree-value symbol="major">9</degree-value><degree-alter plus-minus="yes">-1</degree-alter><degree-type>add</degree-type></degree>
        <numeral><numeral-root>3</numeral-root><numeral-key><numeral-fifths>2</numeral-fifths><numeral-mode>minor</numeral-mode></numeral-key></numeral><kind>minor</kind>
        <function>V/ii</function><kind use-symbols="yes" text="7">diminished</kind><staff>2</staff></harmony>
        """
        body = HarmonyFixture.attributes() + HarmonyFixture.note()
            + "<backup><duration>1</duration></backup>" + annotation + HarmonyFixture.note(staff: 2)
    } else {
        annotation = HarmonyFixture.figures([9, 7, 6, 4, 2].map {
            "<figure><figure-number>\($0)</figure-number></figure>"
        }.joined())
        body = HarmonyFixture.attributes() + annotation + HarmonyFixture.note()
            + "<backup><duration>1</duration></backup>" + HarmonyFixture.note(staff: 2)
    }
    let value = try await HarmonySnapshot(HarmonyFixture.document([body], timewise: true))
    let absent = try await HarmonySnapshot(HarmonyFixture.document([
        body.replacingOccurrences(of: annotation, with: "")], timewise: true))
    value.comparePerformance(absent)
    let viewport = value.presentation.viewportLayout
    let actual = try #require(value.raster.redBounds)
    let upperBottom = viewport.scoped(atTick: 0, staffNumber: 1).staffBottomLineY(1) + viewport.canvasYOffset
    let lowerTop = viewport.scoped(atTick: 0, staffNumber: 2).staffTopLineY(2) + viewport.canvasYOffset
    #expect(actual.minY >= upperBottom + viewport.globalUnit * 0.2)
    #expect(actual.maxY <= lowerTop - viewport.globalUnit * 0.2)
    #expect(value.raster.red > 0 && value.raster.blue > 0 && value.paper != absent.paper)
    try value.save("interstaff-" + kind); try absent.save("interstaff-" + kind + "-omitted")
}

@MainActor
@Test
private func harmonyInvalidStaffRemainsTraceableAndRecoversWithoutDefaultStaffInk() async throws {
    let invalid = HarmonyFixture.chord("dominant").replacingOccurrences(of: "<staff>2</staff>", with: "<staff>0</staff>")
    let valid = HarmonyFixture.chord("minor")
    let body = HarmonyFixture.attributes(beats: 2) + invalid + HarmonyFixture.note(staff: 2)
        + valid + HarmonyFixture.note("E", staff: 2)
    let value = try await HarmonySnapshot(HarmonyFixture.document([body], timewise: false))
    let omitted = try await HarmonySnapshot(HarmonyFixture.document([
        body.replacingOccurrences(of: invalid, with: "")], timewise: false))
    value.comparePerformance(omitted)
    let declarations = value.source.harmonicNotations
    #expect(declarations.count == 2 && declarations[0].sourceOrdinal == 0 && declarations[1].sourceOrdinal == 1)
    #expect(declarations[0].sourceElement?.children.last?.text == "0" && declarations[0].attachmentIssue != nil)
    let facts = value.redMarks.compactMap { mark -> ScoreHarmony? in
        guard case let .harmony(harmony) = mark.writtenPoint?.runs.first else { return nil }
        return harmony
    }
    #expect(facts.map(\.isPositionResolved) == [false, true])
    #expect(value.presentation.notationLayout.marks.filter { $0.kind == .harmony }.count == 1)
    #expect(value.raster.red > 0 && value.raster.hash == omitted.raster.hash && value.paper == omitted.paper)
    try value.save("invalid-staff-recovery"); try omitted.save("staff-recovery-omitted")
}

@MainActor
@Test(arguments: ["15-major", "-15-major", "15-minor", "-15-minor", "max-major", "min-major"])
private func harmonyNumeralKeyRetainsRepresentableExtremeFifths(input: String) async throws {
    let fifths: Int
    let mode: String
    let label: String
    switch input {
    case "15-major": (fifths, mode, label) = (15, "major", "G♯♯")
    case "-15-major": (fifths, mode, label) = (-15, "major", "F♭♭")
    case "15-minor": (fifths, mode, label) = (15, "minor", "e♯♯")
    case "-15-minor": (fifths, mode, label) = (-15, "minor", "d♭♭")
    case "max-major": (fifths, mode, label) = (.max, "major", "C(♯×1317624576693539401)")
    default: (fifths, mode, label) = (.min, "major", "F(♭×1317624576693539401)")
    }
    func xml(visible: Bool) -> String {
        HarmonyFixture.single("""
        <harmony color="#FF0000"><numeral><numeral-root>3</numeral-root>
        <numeral-key print-object="\(visible ? "yes" : "no")"><numeral-fifths>\(fifths)</numeral-fifths><numeral-mode>\(mode)</numeral-mode></numeral-key>
        </numeral><kind>major</kind><staff>2</staff></harmony>
        """)
    }
    let value = try await HarmonySnapshot(xml(visible: true))
    let hidden = try await HarmonySnapshot(xml(visible: false))
    value.comparePerformance(hidden)
    let ink = try #require(value.presentation.notationLayout.marks.first { $0.kind == .harmony }?.pointInk)
    let geometry = try #require(ink.harmonicGeometry)
    let expectedLabel = GrandStaffWrittenTextInk.measure(label + ": ", attributes: .init(), referenceEmStaffSpaces: 1.1)
    #expect(geometry.components.first?.path == Path(expectedLabel.path))
    #expect(value.raster.hash != hidden.raster.hash && value.paper != hidden.paper)
    guard case let .harmony(fact) = value.redMarks.first?.writtenPoint?.runs.first,
          case let .numeral(numeral) = fact.chords.first?.base else { Issue.record("numeral missing"); return }
    #expect(numeral.key?.fifths == fifths && numeral.key?.hasUnsupportedDeclaration == false)
    try value.save("numeral-key-" + input); try hidden.save("numeral-key-" + input + "-hidden")
}

@MainActor
@Test(arguments: ["root", "numeral", "function"])
private func harmonyInversionUsesTheDeclaredAnalysisWithoutChangingChordQuality(base: String) async throws {
    let head: String = switch base {
    case "root": "<root><root-step>C</root-step></root>"
    case "numeral": "<numeral><numeral-root>4</numeral-root></numeral>"
    default: "<function>IV</function>"
    }
    let bass = base == "root" ? "<bass><bass-step>E</bass-step></bass>" : ""
    func xml(_ inversion: String) -> String {
        HarmonyFixture.single("<harmony color=\"#FF0000\">" + head + "<kind>major</kind>"
            + inversion + bass + "<staff>2</staff></harmony>")
    }
    let value = try await HarmonySnapshot(xml("<inversion>1</inversion>"))
    let normal = try await HarmonySnapshot(xml(base == "root" ? "" : "<inversion text=\"6\">1</inversion>"))
    let override = try await HarmonySnapshot(xml("<inversion text=\"1st\">1</inversion>"))
    let suppressed = try await HarmonySnapshot(xml("<inversion text=\"\">1</inversion>"))
    let absent = try await HarmonySnapshot(xml(""))
    value.comparePerformance(normal); value.comparePerformance(override)
    #expect(value.raster.hash == normal.raster.hash && value.paper == normal.paper)
    #expect(override.raster.hash != value.raster.hash && override.paper != value.paper)
    #expect(suppressed.raster.hash == absent.raster.hash && suppressed.paper == absent.paper)
    guard case let .harmony(fact) = value.redMarks.first?.writtenPoint?.runs.first else { Issue.record("harmony missing"); return }
    #expect(fact.chords[0].inversion?.value == 1 && fact.chords[0].inversion?.text == nil)
    try value.save("inversion-" + base); try normal.save("inversion-" + base + "-normal")
    try override.save("inversion-" + base + "-text"); try suppressed.save("inversion-" + base + "-empty")
}
