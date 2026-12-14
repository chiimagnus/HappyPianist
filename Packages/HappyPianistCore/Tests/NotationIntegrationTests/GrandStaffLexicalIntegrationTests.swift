import Foundation
import ImageIO
import MusicCore
import MusicXML
import ScorePerformance
import PianoPerformance
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

private enum LexicalNotationFixture {
    static let whitespace = [" ", "\t", "\r", "\n", " \t\r\n "]

    static func attribute(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "\t", with: "&#x9;")
            .replacingOccurrences(of: "\r", with: "&#xD;")
            .replacingOccurrences(of: "\n", with: "&#xA;")
    }

    static func document(_ measures: [String], timewise: Bool, padding: String = "", defaults: String = "") -> String {
        let root = timewise ? "score-timewise" : "score-partwise"
        let id = attribute(padding + "P1" + padding)
        let instrumentID = attribute(padding + "P1-I1" + padding)
        let body = measures.enumerated().map { index, content in
            let partID = padding.isEmpty ? "P1" : index.isMultiple(of: 2) ? "&#xD;P1&#x9;" : " P1 "
            let inner = timewise ? "<part id=\"\(partID)\">\(content)</part>" : content
            return "<measure number=\"\(index + 1)\">\(inner)</measure>"
        }.joined()
        let instrument = "<score-instrument id=\"\(instrumentID)\"><instrument-name>Piano  Two</instrument-name></score-instrument>"
            + "<midi-instrument id=\"\(instrumentID)\"><midi-channel>1</midi-channel><midi-program>1</midi-program></midi-instrument>"
        return "<\(root) version=\"4.0\">\(defaults)<part-list><score-part id=\"\(id)\"><part-name>Piano  Duo</part-name>\(instrument)</score-part></part-list>"
            + (timewise ? body : "<part id=\"\(id)\">\(body)</part>") + "</\(root)>"
    }

    static func attributes(beats: Int) -> String {
        "<attributes><divisions>4</divisions><time><beats>\(beats)</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
    }

    static func note(_ step: String, staff: Int, duration: Int = 4, notation: String = "", lyric: String = "") -> String {
        let type = duration == 16 ? "whole" : "quarter"
        return "<note color=\"#0000FF\"><pitch><step>\(step)</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch><duration>\(duration)</duration><voice>\(staff)</voice><type>\(type)</type><stem>none</stem><staff>\(staff)</staff>\(notation)\(lyric)</note>"
    }

    static func compound(timewise: Bool, staff: Int, padding: String = "", hidden: Bool = false,
                         omitted: Bool = false, long: String = "yes", slash: String = "yes", accent: String = "down") -> String {
        func token(_ value: String) -> String { attribute(padding + value + padding) }
        let style = "color=\"\(token("#FF0000"))\" placement=\"\(token("above"))\""
        let signs = [
            "<ornaments><mordent long=\"\(token(long))\" approach=\"\(token("above"))\" departure=\"\(token("below"))\" \(style)/></ornaments>",
            "<ornaments><turn slash=\"\(token(slash))\" \(style)/></ornaments>",
            "<articulations><strong-accent type=\"\(token(accent))\" \(style)/></articulations>",
            "<articulations><accent \(style)/></articulations>"
        ]
        let notes = signs.enumerated().map { index, sign in
            let notation = omitted ? "" : "<notations print-object=\"\(token(hidden || index == 3 ? "no" : "yes"))\">\(sign)</notations>"
            return note(["C", "D", "E", "F"][index], staff: staff, notation: notation)
        }.joined()
        let body = attributes(beats: 4) + "<barline location=\"left\"><repeat direction=\"forward\"/></barline>"
            + notes + "<backup><duration>16</duration></backup>"
            + note("C", staff: staff == 1 ? 2 : 1, duration: 16)
            + "<barline location=\"\(token("right"))\"><repeat direction=\"\(token("backward"))\"/></barline>"
        return document([body], timewise: timewise, padding: padding)
    }

    static func associated(timewise: Bool, staff: Int, padding: String = "") -> String {
        func token(_ value: String) -> String { attribute(padding + value + padding) }
        let other = staff == 1 ? 2 : 1
        let color = "color=\"\(token("#FF0000"))\""
        let style = "\(color) line-type=\"\(token("dashed"))\" dash-length=\"\(token("6"))\" space-length=\"\(token("3"))\""
        let textStyle = "font-family=\"\(token("Times  New\tRoman"))\" font-style=\"\(token("italic"))\" font-weight=\"\(token("bold"))\" color=\"\(token("#FF0000"))\""
        func lyric(_ syllabic: String, _ text: String, _ role: String) -> String {
            "<lyric number=\"\(token("1"))\" name=\"\(token("Verse  A"))\" placement=\"\(token("below"))\"><syllabic>\(syllabic)</syllabic><text \(textStyle)>\(text)</text><extend type=\"\(token(role))\"/></lyric>"
        }
        let first = attributes(beats: 1)
            + "<direction placement=\"\(token("below"))\"><direction-type><pedal type=\"\(token("start"))\" line=\"\(token("yes"))\" sign=\"\(token("yes"))\" abbreviated=\"\(token("yes"))\" number=\"\(token("2"))\" \(color)/></direction-type><staff>\(staff)</staff></direction>"
            + "<direction placement=\"\(token("above"))\"><direction-type><words \(textStyle) justify=\"\(token("center"))\" xml:space=\"preserve\">  lento  </words></direction-type><staff>\(staff)</staff></direction>"
            + note("C", staff: staff, notation: "<notations><slur type=\"\(token("start"))\" number=\"\(token("2"))\" placement=\"\(token("above"))\" orientation=\"\(token("over"))\" \(style)/></notations>", lyric: lyric("begin", "la  ", "start"))
            + "<backup><duration>4</duration></backup>" + note("C", staff: other)
        let second = note("D", staff: staff, notation: "<notations><slur type=\"\(token("stop"))\" number=\"2\"/></notations>", lyric: lyric("end", "di", "stop"))
            + "<backup><duration>4</duration></backup>" + note("D", staff: other)
            + "<direction placement=\"\(token("below"))\"><direction-type><pedal type=\"\(token("stop"))\" line=\"\(token("yes"))\" sign=\"\(token("yes"))\" number=\"\(token("2"))\" \(color)/></direction-type><staff>\(staff)</staff></direction>"
            + "<barline location=\"\(token("right"))\"><repeat direction=\"\(token("backward"))\" winged=\"\(token("curved"))\"/></barline>"
        return document([first, second], timewise: timewise, padding: padding)
    }
}

@MainActor
private struct LexicalNotationSnapshot {
    let source: MusicXMLScore
    let performed: MusicXMLScore
    let plan: ScorePerformancePlan
    let projection: ScoreNotationProjection
    let presentation: GrandStaffNotationPresentation
    let raster: NotationRasterInk
    let paper: Data
    let paperImage: CGImage

    init(_ xml: String, colorScheme: ColorScheme = .light) async throws {
        let data = Data(xml.utf8)
        source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
        let expansion = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
        #expect(expansion.approximationReason == nil)
        performed = expansion.score
        plan = makeTestScorePerformancePlan(from: performed)
        projection = try ScoreNotationProjection(sourceScore: source)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: performed)
        let timeline = try MusicXMLCoreMapping.attributeTimeline(performed)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: projection, measureSpans: performed.measures.map(MusicXMLCoreMapping.measure)))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 2000, height: 800), lineSpacing: 16, prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: timeline, atTick: 0), focusedHand: nil, scrollTick: 0)
        raster = try notationRasterInk(presentation, colorScheme: colorScheme)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: projection,
            measureSpans: performed.measures.map(MusicXMLCoreMapping.measure), attributeTimeline: timeline,
            title: "XML lexical notation", composer: "", size: .init(width: 1200, height: 1400), maximumPages: 1)
        paperImage = try #require(pages.first)
        paper = try #require(paperImage.dataProvider?.data) as Data
        #expect(source.source?.originalData == data && performed.source?.originalData == data)
    }

    var pointMarks: [GrandStaffNotationMark] {
        presentation.notationLayout.marks.filter {
            switch $0.kind { case .ornament, .articulation: true; default: false }
        }
    }

    func checkPerformance(_ other: Self) {
        #expect(plan.noteEvents == other.plan.noteEvents)
        #expect(plan.tempoEvents == other.plan.tempoEvents)
        #expect(plan.controllerEvents == other.plan.controllerEvents)
    }

    func save(_ name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_LEXICAL_EVIDENCE"] else { return }
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(name + ".png")
        let destination = try #require(CGImageDestinationCreateWithURL(target as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, paperImage, nil)
        #expect(CGImageDestinationFinalize(destination))
        try source.source?.originalData.write(to: folder.appendingPathComponent(name + ".musicxml"), options: .atomic)
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func lexicalCompoundTokensPreserveActualShapesVisibilityAndRepeatInk(timewise: Bool, staff: Int) async throws {
    let canonical = try await LexicalNotationSnapshot(LexicalNotationFixture.compound(timewise: timewise, staff: staff))
    #expect(canonical.source.notes.count == 5 && canonical.performed.notes.count == 10)
    #expect(canonical.pointMarks.count == 6 && canonical.raster.red > 0 && canonical.raster.blue > 0)
    #expect(canonical.pointMarks.allSatisfy { $0.staffNumber == staff })
    #expect(Set(canonical.pointMarks.map(\.id)).count == 6)
    for padding in LexicalNotationFixture.whitespace {
        let padded = try await LexicalNotationSnapshot(LexicalNotationFixture.compound(timewise: timewise, staff: staff, padding: padding))
        let first = try #require(padded.source.notes[0].performanceNotations.first)
        #expect(first.ornament == .mordent(isInverted: false, isLong: true, approach: .above, departure: .below))
        #expect(first.sourceAttributes.sourceValue(for: "long") == padding + "yes" + padding)
        #expect(first.sourceAttributes.sourceValue(for: "color") == padding + "#FF0000" + padding)
        #expect(padded.source.notes[1].performanceNotations.first?.ornament == .turn(isInverted: false, isSlashed: true, isDelayed: false))
        #expect(padded.source.notes[2].appearance.articulationAppearances.first?.writtenArticulation == .strongAccentDown)
        #expect(padded.source.notes[3].appearance.articulationAppearances.first?.isPrintObjectVisible == false)
        #expect(padded.source.notes.map(\.sourceID) == canonical.source.notes.map(\.sourceID))
        // Performance orders simultaneous staves by time, while source ordinals stay in XML order.
        #expect(padded.performed.notes.compactMap(\.sourceID?.sourceOrdinal) == [0, 4, 1, 2, 3, 0, 4, 1, 2, 3])
        #expect(padded.performed.notes.map(\.sourceID) == canonical.performed.notes.map(\.sourceID))
        #expect(padded.projection.sourceNotes.flatMap(\.performanceNotations).filter { $0.writtenOrnament != nil }.count == 2)
        #expect(padded.pointMarks.map(\.id) == canonical.pointMarks.map(\.id))
        #expect(padded.raster.hash == canonical.raster.hash && padded.paper == canonical.paper)
        padded.checkPerformance(canonical)
        if padding == LexicalNotationFixture.whitespace.last {
            try padded.save("compound-xml-whitespace-\(timewise ? "timewise" : "partwise")-staff-\(staff)")
        }
    }
    let omitted = try await LexicalNotationSnapshot(LexicalNotationFixture.compound(timewise: timewise, staff: staff, omitted: true))
    let hidden = try await LexicalNotationSnapshot(LexicalNotationFixture.compound(timewise: timewise, staff: staff, padding: " \t\r\n ", hidden: true))
    #expect(hidden.pointMarks.isEmpty && hidden.raster.red == 0 && hidden.raster.blue > 0)
    #expect(hidden.raster.hash == omitted.raster.hash && hidden.paper == omitted.paper)
    #expect(hidden.paper != canonical.paper)
    hidden.checkPerformance(canonical)
    for (name, long, slash, accent) in [
        ("short-mordent", "no", "yes", "down"),
        ("plain-turn", "yes", "no", "down"),
        ("up-accent", "yes", "yes", "up")
    ] {
        let other = try await LexicalNotationSnapshot(LexicalNotationFixture.compound(timewise: timewise, staff: staff, long: long, slash: slash, accent: accent))
        #expect(other.pointMarks.count == 6 && other.raster.red > 0)
        #expect(other.raster.hash != canonical.raster.hash && other.paper != canonical.paper)
        other.checkPerformance(canonical)
        if !timewise, staff == 1 { try other.save(name) }
    }
    try canonical.save("compound-canonical-\(timewise ? "timewise" : "partwise")-staff-\(staff)")
    if !timewise, staff == 1 { try hidden.save("compound-hidden") }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func lexicalInvalidEnumsDoNotAcquireSupportedOrnamentInk(timewise: Bool, staff: Int) async throws {
    let omitted = try await LexicalNotationSnapshot(LexicalNotationFixture.compound(timewise: timewise, staff: staff, omitted: true))
    let cases = [
        ("\u{00A0}yes\u{00A0}", "\u{00A0}down\u{00A0}"),
        ("\u{2003}yes\u{2003}", "\u{2003}down\u{2003}"),
        ("\u{3000}yes\u{3000}", "\u{3000}down\u{3000}"),
        ("YES", "DOWN"), ("", "")
    ]
    for (boolean, direction) in cases {
        let invalid = try await LexicalNotationSnapshot(LexicalNotationFixture.compound(timewise: timewise, staff: staff,
            long: boolean, slash: boolean, accent: direction))
        #expect(invalid.source.notes[0].performanceNotations.first?.ornament == nil)
        #expect(invalid.source.notes[1].performanceNotations.first?.ornament == nil)
        #expect(invalid.source.notes[2].appearance.articulationAppearances.first?.writtenArticulation == nil)
        #expect(invalid.pointMarks.isEmpty && invalid.raster.red == 0)
        #expect(invalid.raster.hash == omitted.raster.hash && invalid.paper == omitted.paper)
        #expect(invalid.source.notes[0].performanceNotations.first?.sourceAttributes.sourceValue(for: "long") == boolean)
        #expect(invalid.source.notes.map(\.writtenPitch) == omitted.source.notes.map(\.writtenPitch))
        #expect(invalid.source.notes.map(\.durationTicks) == omitted.source.notes.map(\.durationTicks))
        if !timewise, staff == 1, boolean.first == "\u{00A0}" { try invalid.save("compound-invalid-nbsp") }
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func lexicalStylesAndAssociationsReachRepeatedGrandStaffPixels(timewise: Bool, staff: Int) async throws {
    let canonical = try await LexicalNotationSnapshot(LexicalNotationFixture.associated(timewise: timewise, staff: staff))
    #expect(canonical.source.partMetadata.map(\.partID) == ["P1"])
    #expect(canonical.source.partMetadata.first?.name == "Piano  Duo")
    #expect(canonical.projection.curvePairing.spans.count == 1)
    #expect(canonical.presentation.notationLayout.slurs.count == 2)
    #expect(canonical.projection.directionLinePairing.performedSpans.count == 2)
    #expect(canonical.presentation.notationLayout.lyrics.labels.count == 4)
    #expect(canonical.raster.red > 0 && canonical.raster.blue > 0)
    for padding in LexicalNotationFixture.whitespace {
        let padded = try await LexicalNotationSnapshot(LexicalNotationFixture.associated(timewise: timewise, staff: staff, padding: padding))
        #expect(padded.source.partMetadata.map(\.partID) == ["P1"])
        #expect(padded.source.notes.map(\.sourceID) == canonical.source.notes.map(\.sourceID))
        #expect(padded.projection.curvePairing.spans.count == 1)
        #expect(padded.presentation.notationLayout.slurs.count == 2)
        #expect(Set(padded.presentation.notationLayout.slurs.map(\.id)).count == 2)
        #expect(padded.presentation.notationLayout.slurs.allSatisfy { $0.appearance.line.lineType == .dashed })
        #expect(padded.projection.directionLinePairing.performedSpans.count == 2)
        #expect(padded.presentation.notationLayout.lyrics.labels.count == 4)
        let lyric = try #require(padded.source.notes.first?.appearance.lyrics.first)
        #expect(lyric.declaredVerse == .init(number: "1", name: "Verse A"))
        #expect(lyric.style.sourceAttributes.sourceValue(for: "name") == padding + "Verse  A" + padding)
        #expect(lyric.components.first { $0.kind == .text }?.text == "la  ")
        let pedal = try #require(padded.source.writtenDirections.first)
        #expect(pedal.content.line?.role == .start && pedal.content.line?.number == 2 && pedal.content.line?.line == .yes)
        #expect(pedal.sourceElement?.attributes["type"] == padding + "start" + padding)
        let words = try #require(padded.source.writtenDirections.first { $0.sourceElement?.name == "words" })
        #expect(words.content.resolvedPoint()?.runs == [.text("  lento  ")])
        #expect(words.content.style.fontFamilies == ["Times New Roman"] && words.content.style.fontStyle == .italic)
        #expect(padded.raster.hash == canonical.raster.hash && padded.paper == canonical.paper)
        padded.checkPerformance(canonical)
        if padding == LexicalNotationFixture.whitespace.last {
            try padded.save("associated-xml-whitespace-\(timewise ? "timewise" : "partwise")-staff-\(staff)")
        }
    }
    try canonical.save("associated-canonical-\(timewise ? "timewise" : "partwise")-staff-\(staff)")
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func lexicalInvalidEditorialPresenceSurvivesMappingAndPixels(timewise: Bool, staff: Int) async throws {
    func document(_ token: String?) -> String {
        func note(_ step: String, level: String) -> String {
            "<note color=\"#0000FF\"><pitch><step>\(step)</step><octave>\(staff == 1 ? 5 : 3)</octave></pitch><duration>4</duration>\(level)<voice>1</voice><type>quarter</type><stem>none</stem><staff>\(staff)</staff></note>"
        }
        let local = token.map { " parentheses=\"\(LexicalNotationFixture.attribute($0))\" bracket=\"\(LexicalNotationFixture.attribute($0))\"" } ?? ""
        let body = LexicalNotationFixture.attributes(beats: 3)
            + note("C", level: "<level type=\"start\" parentheses=\"yes\" bracket=\"yes\">A</level>")
            + note("D", level: "<level\(local)>B</level>")
            + note("E", level: "<level type=\"stop\">A</level>")
            + "<barline><repeat direction=\"backward\"/></barline>"
        return LexicalNotationFixture.document([body], timewise: timewise)
    }
    let omitted = try await LexicalNotationSnapshot(document(nil))
    let no = try await LexicalNotationSnapshot(document("no"))
    #expect(omitted.projection.sourceNotes[1].appearance.editorial?.display.parenthesized == true)
    #expect(omitted.projection.sourceNotes[1].appearance.editorial?.display.bracketed == true)
    #expect(no.raster.hash != omitted.raster.hash && no.paper != omitted.paper)
    for token in ["", "YES", "\u{00A0}yes\u{00A0}", "invalid"] {
        let invalid = try await LexicalNotationSnapshot(document(token))
        let native = try #require(invalid.source.notes[1].appearance.editorial)
        #expect(native.parentheses == nil && native.bracket == nil)
        #expect(native.level?.sourceAttributes.sourceValue(for: "parentheses") == token)
        let mapped = try #require(invalid.projection.sourceNotes[1].appearance.editorial)
        #expect(mapped.display.parenthesized == nil && mapped.display.bracketed == nil)
        #expect(mapped.display.hasParenthesized && mapped.display.hasBracketed && !mapped.display.isEmpty)
        #expect(native.level?.hasParentheses == true && native.level?.hasBracket == true)
        #expect(invalid.raster.hash == no.raster.hash && invalid.paper == no.paper)
        #expect(invalid.raster.hash != omitted.raster.hash)
        invalid.checkPerformance(omitted)
        if !timewise, staff == 1, token.isEmpty { try invalid.save("editorial-invalid-clears-inheritance") }
    }
}

@MainActor
@Test(arguments: [false, true], [1, 2])
private func lexicalTextDecorationCountsPreserveStyledInk(timewise: Bool, staff: Int) async throws {
    func document(_ value: String?) -> String {
        let decoration = value.map {
            let raw = LexicalNotationFixture.attribute($0)
            return " underline=\"\(raw)\" overline=\"\(raw)\" line-through=\"\(raw)\""
        } ?? ""
        let body = LexicalNotationFixture.attributes(beats: 1)
            + "<direction placement=\"above\"><direction-type><words color=\"#FF0000\" font-size=\"20\"\(decoration)>lento</words></direction-type><staff>\(staff)</staff></direction>"
            + LexicalNotationFixture.note("C", staff: staff)
        return LexicalNotationFixture.document([body], timewise: timewise)
    }
    let absent = try await LexicalNotationSnapshot(document(nil))
    var canonical: [LexicalNotationSnapshot] = []
    for count in 0...3 {
        let value = try await LexicalNotationSnapshot(document(String(count)))
        #expect(value.source.writtenDirections.first?.content.style.underline == count)
        #expect(value.source.writtenDirections.first?.content.style.overline == count)
        #expect(value.source.writtenDirections.first?.content.style.lineThrough == count)
        canonical.append(value)
        value.checkPerformance(absent)
    }
    #expect(Set(canonical.map(\.raster.hash)).count == 4)
    #expect(Set(canonical.map(\.paper)).count == 4)
    #expect(canonical[0].raster.hash == absent.raster.hash && canonical[0].paper == absent.paper)
    for padding in LexicalNotationFixture.whitespace {
        let raw = padding + "2" + padding
        let padded = try await LexicalNotationSnapshot(document(raw))
        let source = try #require(padded.source.writtenDirections.first)
        #expect(source.content.style.underline == 2 && source.content.style.overline == 2 && source.content.style.lineThrough == 2)
        #expect(source.sourceElement?.attributes["underline"] == raw)
        #expect(padded.raster.hash == canonical[2].raster.hash && padded.paper == canonical[2].paper)
        padded.checkPerformance(canonical[2])
        if padding == LexicalNotationFixture.whitespace.last {
            try padded.save("text-decorations-xml-whitespace-\(timewise ? "timewise" : "partwise")-staff-\(staff)")
        }
    }
    for raw in ["", "4", "\u{00A0}2\u{00A0}"] {
        let invalid = try await LexicalNotationSnapshot(document(raw))
        let style = try #require(invalid.source.writtenDirections.first?.content.style)
        #expect(style.underline == nil && style.overline == nil && style.lineThrough == nil)
        #expect(style.declaredFields.isSuperset(of: [.underline, .overline, .lineThrough]))
        #expect(invalid.raster.hash == absent.raster.hash && invalid.paper == absent.paper)
    }
}

@Test(arguments: [false, true], [1, 2])
private func lexicalIDREFsReachProductSelectionAndPerformance(timewise: Bool, staff: Int) async throws {
    let songID = UUID()
    let service = ScorePreparationService()
    func prepare(_ padding: String) async throws -> PreparedScorePerformance {
        let data = Data(LexicalNotationFixture.associated(timewise: timewise, staff: staff, padding: padding).utf8)
        let source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
        let input = try await service.preparePerformanceSource(songID: songID, parsedScore: source, options: .referencePlayback)
        #expect(input.sourceScore.partMetadata.map(\.partID) == ["P1"])
        #expect(input.sourceScore.partMetadata.first?.scoreInstruments.map(\.id) == ["P1-I1"])
        #expect(input.sourceScore.partMetadata.first?.midiInstruments.map(\.id) == ["P1-I1"])
        #expect(input.sourceScore.partMetadata.first?.midiInstruments.first?.program == 1)
        #expect(input.sourceScore.source?.originalData == data && input.preparedScore.source?.originalData == data)
        #expect(input.logicalInstrument.memberPartIDs == ["P1"] && input.logicalInstrument.classification == .piano)
        #expect(input.structuralPartID == "P1" && input.orderSelection.applied == .performed)
        #expect(input.sourceScore.notes.count == 4 && input.preparedScore.notes.count == 8)
        let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
        let facts = try input.preparePerformance(handAssignments: hands)
        return try facts.project(performancePlan: facts.performancePlan)
    }
    let canonical = try await prepare("")
    #expect(canonical.performancePlan.noteEvents.count == 8)
    #expect(Set(canonical.performancePlan.noteEvents.map(\.performedNoteID)).count == 8)
    #expect(canonical.measureSpans.count == 4)
    for padding in LexicalNotationFixture.whitespace {
        let padded = try await prepare(padding)
        #expect(padded.identity.songID == canonical.identity.songID && padded.identity.scoreRevision != canonical.identity.scoreRevision)
        #expect(padded.scoreContext.logicalInstrument == canonical.scoreContext.logicalInstrument)
        #expect(padded.performancePlan.noteEvents == canonical.performancePlan.noteEvents)
        #expect(padded.performancePlan.tempoEvents == canonical.performancePlan.tempoEvents)
        #expect(padded.performancePlan.controllerEvents == canonical.performancePlan.controllerEvents)
        #expect(padded.measureSpans == canonical.measureSpans)
        #expect(padded.notationProjection.directionLinePairing.performedSpans.count == 2)
        #expect(padded.scoreContext.sourceScore.notes.map(\.sourceID) == canonical.scoreContext.sourceScore.notes.map(\.sourceID))
    }
}

@Test
private func lexicalEditorialPresenceRetainsProgrammaticValueEdits() {
    let inherited = ScoreEditorial.Display(parenthesized: true, bracketed: true)
    var explicit = ScoreEditorial.Display()
    explicit.parenthesized = false
    explicit.bracketed = false
    #expect(explicit.hasParenthesized && explicit.hasBracketed && !explicit.isEmpty)
    #expect(inherited.merging(explicit).parenthesized == false)
    #expect(inherited.merging(explicit).bracketed == false)
    explicit.parenthesized = nil
    explicit.bracketed = nil
    #expect(!explicit.hasParenthesized && !explicit.hasBracketed && explicit.isEmpty)
    #expect(inherited.merging(explicit).parenthesized == true && inherited.merging(explicit).bracketed == true)
    let invalid = ScoreEditorial.Display(hasParenthesized: true, hasBracketed: true)
    #expect(inherited.merging(invalid).parenthesized == nil && inherited.merging(invalid).bracketed == nil)
    #expect(!inherited.merging(invalid).isEmpty)
}


@MainActor
@Test
private func lexicalSchemaStringLeavesDoNotAcquireSupportedNotationInk() async throws {
    func document(_ transform: (String) -> String) -> String {
        func text(_ raw: String) -> String { LexicalNotationFixture.attribute(transform(raw)) }
        let first = """
        <note color="#0000FF"><pitch><step>C</step><alter>1</alter><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>eighth</type>
        <accidental color="#FF0000">\(text("sharp"))</accidental><stem color="#FF0000">\(text("up"))</stem>
        <notehead color="#FF0000">\(text("diamond"))</notehead><staff>1</staff><beam number="1">\(text("begin"))</beam>
        <notations><fermata color="#FF0000">\(text("angled"))</fermata>
        <articulations><breath-mark color="#FF0000">\(text("comma"))</breath-mark><caesura color="#FF0000">\(text("thick"))</caesura></articulations></notations></note>
        """
        let second = """
        <note color="#0000FF"><pitch><step>D</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>eighth</type>
        <stem>up</stem><staff>1</staff><beam number="1">end</beam></note>
        """
        return LexicalNotationFixture.document([LexicalNotationFixture.attributes(beats: 1) + first + second
            + "<backup><duration>4</duration></backup>" + LexicalNotationFixture.note("C", staff: 2)], timewise: true)
    }
    let canonical = try await LexicalNotationSnapshot(document { $0 })
    let unsupported = try await LexicalNotationSnapshot(document { _ in "unsupported" })
    #expect(canonical.raster.red > 0 && canonical.raster.blue > 0)
    #expect(canonical.raster.hash != unsupported.raster.hash && canonical.paper != unsupported.paper)
    for padding in [" \t\r\n ", "\u{00A0}"] {
        let invalid = try await LexicalNotationSnapshot(document { padding + $0 + padding })
        #expect(invalid.source.notes[0].stem == .unsupported(sourceToken: padding + "up" + padding))
        #expect(invalid.source.notes[0].appearance.accidental.kind == nil)
        #expect(invalid.source.notes[0].appearance.noteheadShape == nil)
        #expect(invalid.source.notes.map(\.sourceID) == canonical.source.notes.map(\.sourceID))
        #expect(invalid.projection.sourceNotes.map(\.id) == canonical.projection.sourceNotes.map(\.id))
        #expect(invalid.raster.hash == unsupported.raster.hash && invalid.paper == unsupported.paper)
        // Written accidental spelling is source metadata; sounding events keep their facts.
        #expect(invalid.plan.noteEvents.map(\.id) == canonical.plan.noteEvents.map(\.id))
        #expect(invalid.plan.noteEvents.map(\.midiNote) == canonical.plan.noteEvents.map(\.midiNote))
        #expect(invalid.plan.noteEvents.map(\.performedOnTick) == canonical.plan.noteEvents.map(\.performedOnTick))
        #expect(invalid.plan.noteEvents.map(\.performedOffTick) == canonical.plan.noteEvents.map(\.performedOffTick))
        #expect(invalid.plan.noteEvents.map(\.velocityResolution) == canonical.plan.noteEvents.map(\.velocityResolution))
        #expect(invalid.plan.noteEvents.map(\.handAssignment) == canonical.plan.noteEvents.map(\.handAssignment))
        #expect(invalid.plan.noteEvents.first { $0.sourceNoteID.sourceOrdinal == 0 }?.writtenPitch?.accidentalToken == padding + "sharp" + padding)
        #expect(invalid.plan.tempoEvents == canonical.plan.tempoEvents && invalid.plan.controllerEvents == canonical.plan.controllerEvents)
        if padding == "\u{00A0}" { try invalid.save("schema-string-invalid-nbsp") }
    }
    try canonical.save("schema-string-canonical")
}

@MainActor
@Test
private func lexicalSchemaStringClefsKeepHistoricalSplitPianoPerformance() async throws {
    let songID = UUID()
    func document(_ signs: [String]) -> String {
        let headers = ["P1", "P2"].map { "<score-part id=\"\($0)\"><part-name>Piano</part-name></score-part>" }.joined()
        let parts = signs.enumerated().map { index, sign in
            """
            <part id="P\(index + 1)"><measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time>
            <clef color="#FF0000"><sign>\(LexicalNotationFixture.attribute(sign))</sign><line>\(index == 0 ? 2 : 4)</line></clef></attributes>
            <note color="#0000FF"><pitch><step>C</step><octave>\(index == 0 ? 5 : 3)</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><stem>none</stem><staff>1</staff></note>
            </measure></part>
            """
        }.joined()
        return "<score-partwise version=\"4.0\"><part-list>\(headers)</part-list>\(parts)</score-partwise>"
    }
    func prepare(_ signs: [String]) async throws -> PreparedScorePerformance {
        let data = Data(document(signs).utf8)
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
        #expect(score.clefEvents.compactMap(\.signToken) == signs)
        #expect(score.source?.originalData == data)
        let input = try await ScorePreparationService().preparePerformanceSource(songID: songID, parsedScore: score, options: .referencePlayback)
        #expect(input.logicalInstrument.memberPartIDs == ["P1", "P2"])
        #expect(input.logicalInstrument.grandStaffPartAssignments.map(\.role) == [.upper, .lower])
        let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
        let facts = try input.preparePerformance(handAssignments: hands)
        return try facts.project(performancePlan: facts.performancePlan)
    }
    func render(_ value: PreparedScorePerformance, name: String) async throws -> (NotationRasterInk, Data) {
        let timeline = try #require(value.attributeTimeline)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: value.notationProjection, measureSpans: value.measureSpans))
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 2000, height: 800), lineSpacing: 16, prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: timeline, atTick: 0), focusedHand: nil, scrollTick: 0)
        let raster = try notationRasterInk(presentation, colorScheme: .light)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: value.notationProjection,
            measureSpans: value.measureSpans, attributeTimeline: timeline,
            title: "XML lexical split piano", composer: "", size: .init(width: 1200, height: 1400), maximumPages: 1)
        let page = try #require(pages.first)
        if let directory = ProcessInfo.processInfo.environment["HAPPYPIANIST_LEXICAL_EVIDENCE"] {
            let folder = URL(fileURLWithPath: directory, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = try #require(CGImageDestinationCreateWithURL(
                folder.appendingPathComponent(name + ".png") as CFURL, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(destination, page, nil)
            #expect(CGImageDestinationFinalize(destination))
            try value.scoreContext.sourceScore.source?.originalData.write(
                to: folder.appendingPathComponent(name + ".musicxml"), options: .atomic)
        }
        return (raster, try #require(page.dataProvider?.data) as Data)
    }

    func sourceWithClefs(_ clefs: String) -> String {
        let attributes = "<attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>\(clefs)</attributes>"
        let body = attributes + LexicalNotationFixture.note("C", staff: 1)
            + "<backup><duration>4</duration></backup>" + LexicalNotationFixture.note("C", staff: 2)
        return LexicalNotationFixture.document([body], timewise: false)
    }
    let absent = try await LexicalNotationSnapshot(sourceWithClefs(""))
    let declared = try await LexicalNotationSnapshot(sourceWithClefs(
        "<clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef>"))
    let none = try await LexicalNotationSnapshot(sourceWithClefs(
        "<clef number=\"1\"><sign>none</sign></clef><clef number=\"2\"><sign>none</sign></clef>"))
    #expect(absent.source.clefEvents.isEmpty && none.source.clefEvents.count == 2)
    #expect(absent.raster.hash == declared.raster.hash && absent.paper == declared.paper)
    #expect(none.raster.hash != declared.raster.hash && none.paper != declared.paper)
    #expect(absent.presentation.notationLayout.context?.trebleClefGlyphToken == .gClef)
    #expect(absent.presentation.notationLayout.context?.bassClefGlyphToken == .fClef)
    #expect(none.presentation.notationLayout.context?.trebleClefGlyphToken == nil)
    #expect(none.presentation.notationLayout.context?.bassClefGlyphToken == nil)
    absent.checkPerformance(none)
    try absent.save("schema-string-clefs-absent")
    try none.save("schema-string-clefs-none")

    let canonical = try await prepare(["G", "F"])
    let canonicalInk = try await render(canonical, name: "schema-string-clefs-canonical")
    #expect(canonical.performancePlan.noteEvents.count == 2)
    #expect(canonicalInk.0.red > 0 && canonicalInk.0.blue > 0)
    for (name, signs) in [("padded", [" G ", " F "]), ("lowercase", ["g", "f"])] {
        let invalid = try await prepare(signs)
        #expect(invalid.scoreContext.sourceScore.clefEvents.allSatisfy { $0.clef.sign == nil && $0.clef.isPrintObjectVisible })
        for partID in ["P1", "P2"] {
            let clef = try #require(invalid.attributeTimeline?.clef(atTick: 0, partID: partID, staffNumber: 1)?.clef)
            #expect(clef.signToken == nil && clef.isPrintObjectVisible)
        }
        #expect(invalid.scoreContext.logicalInstrument == canonical.scoreContext.logicalInstrument)
        #expect(invalid.scoreContext.handAssignments == canonical.scoreContext.handAssignments)
        #expect(invalid.performancePlan.noteEvents == canonical.performancePlan.noteEvents)
        #expect(invalid.performancePlan.tempoEvents == canonical.performancePlan.tempoEvents)
        #expect(invalid.performancePlan.controllerEvents == canonical.performancePlan.controllerEvents)
        #expect(invalid.scoreContext.sourceScore.notes.map(\.sourceID) == canonical.scoreContext.sourceScore.notes.map(\.sourceID))
        let ink = try await render(invalid, name: "schema-string-clefs-" + name)
        #expect(ink.0.red == 0 && ink.0.blue > 0)
        #expect(ink.0.hash != canonicalInk.0.hash && ink.1 != canonicalInk.1)
    }
}

@MainActor
@Test
private func lexicalSchemaStringPitchKeepsPerformanceAndRejectsWrittenSpelling() async throws {
    let songID = UUID()
    func document(_ step: String) -> String {
        let first = """
        <note color="#FF0000"><pitch><step>\(LexicalNotationFixture.attribute(step))</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><stem>none</stem><staff>1</staff>
        <notations><ornaments><mordent/><accidental-mark placement="below">natural</accidental-mark></ornaments></notations></note>
        """
        return LexicalNotationFixture.document([LexicalNotationFixture.attributes(beats: 2)
            + first + LexicalNotationFixture.note("D", staff: 1)], timewise: false)
    }
    func prepare(_ step: String) async throws -> PreparedScorePerformance {
        let data = Data(document(step).utf8)
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
        #expect(score.notes.first?.writtenPitch?.step == step && score.source?.originalData == data)
        let input = try await ScorePreparationService().preparePerformanceSource(
            songID: songID, parsedScore: score, options: .referencePlayback)
        let hands = PianoHandRouter().assignments(for: input.handRoutingInput)
        let facts = try input.preparePerformance(handAssignments: hands)
        return try facts.project(performancePlan: facts.performancePlan)
    }
    func ink(_ value: PreparedScorePerformance) throws -> NotationRasterInk {
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: value.notationProjection, measureSpans: value.measureSpans))
        let presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 2000, height: 800), lineSpacing: 16, prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: try #require(value.attributeTimeline), atTick: 0),
            focusedHand: nil, scrollTick: 0)
        return try notationRasterInk(presentation, colorScheme: .light)
    }
    let canonical = try await prepare("C")
    #expect(canonical.performancePlan.noteEvents.contains { $0.purpose != .source })
    let canonicalInk = try ink(canonical)
    #expect(canonicalInk.red > 0 && canonicalInk.blue > 0)
    for raw in [" \t\r\nC\n ", "\u{00A0}C\u{00A0}", "c"] {
        let invalid = try await prepare(raw)
        let sourceID = try #require(invalid.notationProjection.sourceNotes.first?.id)
        #expect(invalid.scoreContext.sourceScore.notes.first?.writtenPitch?.typedStep == nil)
        #expect(invalid.notationProjection.sourceNotes.count == 2)
        #expect(invalid.notationProjection.sourceNotes.first?.writtenPitch == nil)
        #expect(invalid.notationProjection.sourceNotes.first?.isPrintObjectVisible == true)
        #expect(invalid.notationProjection.sourceNotes.map(\.id) == canonical.notationProjection.sourceNotes.map(\.id))
        let rejection = invalid.notationProjection.fallbacks.first {
            $0.sourceID == sourceID && $0.kind.rawValue == "pitch"
        }
        #expect(rejection?.reason.rawValue == "unsupportedPitchStep" && rejection?.sourceKindToken == raw)
        #expect(rejection?.placeholderPolicy == .reserveRhythmicSpace)
        let rendered = try ink(invalid)
        #expect(rendered.red == 0 && rendered.blue > 0 && rendered.hash != canonicalInk.hash)
        if raw == "c" {
            #expect(invalid.performancePlan.noteEvents.map(\.midiNote) == [74])
            #expect(invalid.performancePlan.noteEvents.map(\.id) == canonical.performancePlan.noteEvents.filter { $0.sourceNoteID.sourceOrdinal == 1 }.map(\.id))
        } else {
            #expect(invalid.scoreContext.handAssignments == canonical.scoreContext.handAssignments)
            #expect(invalid.performancePlan.noteEvents.map(\.id) == canonical.performancePlan.noteEvents.map(\.id))
            #expect(invalid.performancePlan.noteEvents.map(\.midiNote) == canonical.performancePlan.noteEvents.map(\.midiNote))
            #expect(invalid.performancePlan.noteEvents.map(\.performedOnTick) == canonical.performancePlan.noteEvents.map(\.performedOnTick))
            #expect(invalid.performancePlan.noteEvents.map(\.performedOffTick) == canonical.performancePlan.noteEvents.map(\.performedOffTick))
            #expect(invalid.performancePlan.controllerEvents == canonical.performancePlan.controllerEvents)
            #expect(invalid.performancePlan.tempoEvents == canonical.performancePlan.tempoEvents)
        }
        if raw.first == "\u{00A0}" {
            let snapshot = try await LexicalNotationSnapshot(document(raw))
            try snapshot.save("schema-string-pitch-invalid-nbsp")
        }
    }
    let snapshot = try await LexicalNotationSnapshot(document("C"))
    try snapshot.save("schema-string-pitch-canonical")
}

@MainActor
@Test(arguments: [false, true], ["note", "text", "mark"])
private func lexicalAccidentalCanonicalGlyphDoesNotEraseInvalidSourceToken(timewise: Bool, site: String) async throws {
    func document(_ token: String) -> String {
        let attributes = "<attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
        let style = "smufl=\"accidentalSharp\" color=\"#FF0000\""
        let beforeStaff: String
        let afterStaff: String
        switch site {
        case "text":
            beforeStaff = "<notehead-text><accidental-text \(style)>\(token)</accidental-text></notehead-text>"
            afterStaff = ""
        case "mark":
            beforeStaff = ""
            afterStaff = "<notations><accidental-mark \(style)>\(token)</accidental-mark></notations>"
        default:
            beforeStaff = "<accidental \(style)>\(token)</accidental>"
            afterStaff = ""
        }
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>half</type>"
            + beforeStaff + "<staff>1</staff>" + afterStaff + "</note>"
        let header = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
        let root = timewise ? "score-timewise" : "score-partwise"
        let measure = timewise
            ? "<measure number=\"1\"><part id=\"P1\">\(attributes)\(note)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(attributes)\(note)</measure></part>"
        return "<\(root) version=\"4.0\">\(header)\(measure)</\(root)>"
    }

    let canonical = try await LexicalNotationSnapshot(document("sharp"))
    let named = try #require(ScoreNamedAccidentalGlyph(name: "accidentalSharp"))
    #expect(canonical.raster.red > 0)
    for token in ["sharp", "flat", "other", "not-an-accidental"] {
        let value = token == "sharp" ? canonical : try await LexicalNotationSnapshot(document(token))
        let note = try #require(value.source.notes.first)
        let declared: MusicXMLAccidental
        let notationID: ScoreNotationSourceID?
        switch site {
        case "text":
            declared = try #require(note.appearance.noteheadTextRuns.first?.accidental)
            notationID = nil
        case "mark":
            let mark = try #require(note.performanceNotations.first { $0.kind == .accidentalMark })
            declared = try #require(mark.accidental)
            notationID = mark.sourceID.map(MusicXMLCoreMapping.notationID)
        default:
            declared = note.appearance.accidental
            notationID = nil
        }
        let expectedKind: MusicXMLAccidentalKind? = token == "sharp" ? .sharp : token == "flat" ? .flat : nil
        #expect(declared.kind == expectedKind && declared.rawToken == token)
        #expect(declared.style.sourceAttributes.sourceValue(for: "smufl") == "accidentalSharp")
        #expect(MusicXMLCoreMapping.accidental(declared) == .named(named))
        let sourceID = try #require(value.projection.sourceNotes.first?.id)
        let rejections = value.projection.fallbacks.filter { $0.reason == .unsupportedAccidentalToken }
        if token == "not-an-accidental" {
            #expect(rejections.count == 1)
            #expect(rejections.first?.sourceID == sourceID && rejections.first?.sourceKindToken == token)
            #expect(rejections.first?.sourceNotationID == notationID)
        } else {
            #expect(value.projection.fallbacks.isEmpty)
        }
        // A valid explicit canonical glyph remains independent of the invalid source value.
        #expect(value.raster.red == canonical.raster.red && value.raster.hash == canonical.raster.hash)
        #expect(value.paper == canonical.paper)
        #expect(value.projection.sourceNotes.map(\.id) == canonical.projection.sourceNotes.map(\.id))
        #expect(value.plan.noteEvents.map(\.id) == canonical.plan.noteEvents.map(\.id))
        #expect(value.plan.noteEvents.map(\.midiNote) == canonical.plan.noteEvents.map(\.midiNote))
        #expect(value.plan.noteEvents.map(\.performedOnTick) == canonical.plan.noteEvents.map(\.performedOnTick))
        #expect(value.plan.noteEvents.map(\.performedOffTick) == canonical.plan.noteEvents.map(\.performedOffTick))
        #expect(value.plan.controllerEvents == canonical.plan.controllerEvents)
        #expect(value.plan.tempoEvents == canonical.plan.tempoEvents)
        try value.save("canonical-accidental-\(site)-\(timewise ? "timewise" : "partwise")-\(token)")
    }
}


@MainActor
@Test(arguments: [false, true], [false, true])
private func lexicalKeyAccidentalRetainsInvalidDeclarationAcrossAttributes(
    timewise: Bool, laterChange: Bool
) async throws {
    func document(_ token: String, hiddenTarget: Bool = false) -> String {
        func key(_ step: String, token: String, hidden: Bool = false) -> String {
            "<key color=\"#FF0000\" print-object=\"\(hidden ? "no" : "yes")\"><key-step>\(step)</key-step>"
                + "<key-alter>1</key-alter><key-accidental smufl=\"accidentalSharp\">\(token)</key-accidental></key>"
        }
        let target = key("F", token: token, hidden: hiddenTarget)
        let first = LexicalNotationFixture.attributes(beats: 1).replacingOccurrences(
            of: "<time>", with: (laterChange ? "<key><fifths>0</fifths></key>" : target) + "<time>")
        let notes = LexicalNotationFixture.note("G", staff: 1)
            + "<backup><duration>4</duration></backup>" + LexicalNotationFixture.note("G", staff: 2)
        let measures = [
            first + notes,
            (laterChange ? "<attributes>\(target)</attributes>" : "") + notes,
            notes,
            "<attributes>\(key("C", token: "sharp"))</attributes>" + notes
        ]
        return LexicalNotationFixture.document(measures, timewise: timewise)
    }
    let canonical = try await LexicalNotationSnapshot(document("sharp"))
    let hidden = try await LexicalNotationSnapshot(document("sharp", hiddenTarget: true))
    #expect(canonical.raster.red > hidden.raster.red)
    #expect(canonical.raster.hash != hidden.raster.hash && canonical.paper != hidden.paper)
    let canonicalSDK = try #require(canonical.source.keySignatureEvents.flatMap(\.signature.alterations).first { $0.step == "F" })
    let canonicalCore = MusicXMLCoreMapping.keyAlteration(canonicalSDK)
    #expect(!canonicalCore.hasUnsupportedAccidentalDeclaration)
    let named = try #require(ScoreNamedAccidentalGlyph(name: "accidentalSharp"))
    let targetTick = laterChange ? ScoreTimebase.ticksPerQuarter : 0
    let recoveryTick = 3 * ScoreTimebase.ticksPerQuarter

    for token in ["sharp", "other", "not-an-accidental"] {
        let value = token == "sharp" ? canonical : try await LexicalNotationSnapshot(document(token))
        let sdk = try #require(value.source.keySignatureEvents.flatMap(\.signature.alterations).first { $0.step == "F" })
        #expect(sdk.accidentalToken == token && sdk.accidental.rawToken == token)
        #expect(sdk.accidental.kind == (token == "sharp" ? .sharp : nil))
        #expect(sdk.accidental.hasUnsupportedToken == (token == "not-an-accidental"))
        #expect(sdk.accidental.style.sourceAttributes.sourceValue(for: "smufl") == "accidentalSharp")
        let mapped = MusicXMLCoreMapping.keyAlteration(sdk)
        #expect(mapped.accidentalToken == token && mapped.smuflName == "accidentalSharp")
        #expect(mapped.accidental == .symbol(.named(named)))
        #expect(mapped.hasUnsupportedAccidentalDeclaration == (token == "not-an-accidental"))

        let timeline = try MusicXMLCoreMapping.attributeTimeline(value.performed)
        for staff in [1, 2] {
            let atTarget = try #require(timeline.keySignature(atTick: targetTick, staffNumber: staff)?.signature.alterations.first)
            let inherited = try #require(timeline.keySignature(atTick: 2 * ScoreTimebase.ticksPerQuarter, staffNumber: staff)?.signature.alterations.first)
            let recovered = try #require(timeline.keySignature(atTick: recoveryTick, staffNumber: staff)?.signature.alterations.first)
            #expect(atTarget == mapped && inherited == mapped)
            #expect(recovered.step == "C" && recovered.accidentalToken == "sharp")
            #expect(!recovered.hasUnsupportedAccidentalDeclaration)
            #expect(recovered.accidental == .symbol(.named(named)))
            let context = GrandStaffNotationContext(attributeTimeline: timeline, atTick: targetTick)
            #expect(context.keySignatures[staff]?.alterations.first == mapped)
            let recoveryContext = GrandStaffNotationContext(attributeTimeline: timeline, atTick: recoveryTick)
            #expect(recoveryContext.keySignatures[staff]?.alterations.first == recovered)
        }
        if laterChange {
            let changes = value.projection.attributeChanges.filter { $0.tick == targetTick }
            #expect(changes.count == 2)
            #expect(changes.allSatisfy { $0.keySignature?.alterations.first == mapped })
        }
        let targetNotes = value.projection.sourceNotes.filter {
            let measure = $0.id.sourceMeasureIndex
            return measure >= (laterChange ? 2 : 1) && measure <= 3
        }
        #expect(targetNotes.count == (laterChange ? 4 : 6))
        #expect(targetNotes.allSatisfy { $0.keySignature?.alterations.first == mapped })
        #expect(value.projection.fallbacks.isEmpty)
        #expect(value.raster.red == canonical.raster.red && value.raster.hash == canonical.raster.hash)
        #expect(value.paper == canonical.paper)
        #expect(value.projection.sourceNotes.map(\.id) == canonical.projection.sourceNotes.map(\.id))
        #expect(value.plan.noteEvents.map(\.id) == canonical.plan.noteEvents.map(\.id))
        #expect(value.plan.noteEvents.map(\.midiNote) == canonical.plan.noteEvents.map(\.midiNote))
        #expect(value.plan.noteEvents.map(\.performedOnTick) == canonical.plan.noteEvents.map(\.performedOnTick))
        #expect(value.plan.noteEvents.map(\.performedOffTick) == canonical.plan.noteEvents.map(\.performedOffTick))
        #expect(value.plan.tempoEvents == canonical.plan.tempoEvents && value.plan.controllerEvents == canonical.plan.controllerEvents)
        value.checkPerformance(canonical)
        try value.save("key-accidental-\(laterChange ? "change" : "header")-\(timewise ? "timewise" : "partwise")-\(token)")
    }
    hidden.checkPerformance(canonical)
    try hidden.save("key-accidental-\(laterChange ? "change" : "header")-\(timewise ? "timewise" : "partwise")-hidden")
}


@Test
private func lexicalKeyAccidentalDeclarationStateDoesNotParseOpaqueProvenance() throws {
    let named = try #require(ScoreNamedAccidentalGlyph(name: "accidentalSharp"))
    let symbol = ScoreExplicitAccidental.symbol(.named(named))
    let opaque = ScoreKeyAlteration(step: "F", alter: 1, accidentalToken: "not-an-accidental",
        smuflName: "accidentalSharp", accidental: symbol)
    let invalid = ScoreKeyAlteration(step: "F", alter: 1, accidentalToken: "not-an-accidental",
        smuflName: "accidentalSharp", accidental: symbol, hasUnsupportedAccidentalDeclaration: true)
    #expect(!opaque.hasUnsupportedAccidentalDeclaration)
    #expect(invalid.hasUnsupportedAccidentalDeclaration && invalid != opaque)
    #expect(opaque.accidental == symbol && invalid.accidental == symbol)
    #expect(ScoreKeySignature(alterations: [invalid]).alteration(forStep: "F") == 1)
    let absent = ScoreKeyAlteration(step: "F", alter: 1)
    #expect(absent.accidental == .absent && !absent.hasUnsupportedAccidentalDeclaration)
}
