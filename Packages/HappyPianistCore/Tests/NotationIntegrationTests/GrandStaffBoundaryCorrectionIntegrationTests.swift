import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import SwiftUI
import Testing

private func boundaryDocument(_ measures: [String]) -> String {
    let body = measures.enumerated().map { "<measure number=\"\($0.offset + 1)\">\($0.element)</measure>" }.joined()
    return """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1">\(body)</part></score-partwise>
    """
}

@MainActor
private struct BoundarySnapshot {
    let source: MusicXMLScore
    let plan: ScorePerformancePlan
    let projection: ScoreNotationProjection
    let prepared: GrandStaffNotationLayoutService.Prepared
    let presentation: GrandStaffNotationPresentation

    init(_ xml: String, scrollTick: Int = 0, classifySplitParts: Bool = false) throws {
        source = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        plan = makeTestScorePerformancePlan(from: source)
        let instruments = classifySplitParts ? MusicXMLPianoInstrumentClassifier().classify(in: source) : []
        projection = try ScoreNotationProjection(sourceScore: source, instruments: instruments)
            .associatingPerformance(plan: plan, sourceScore: source, performedScore: source, instruments: instruments)
        prepared = GrandStaffNotationLayoutService().prepare(input: .init(
            projection: projection, measureSpans: source.measures.map(MusicXMLCoreMapping.measure)))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 1200, height: 500), lineSpacing: 14,
            prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: try instruments.first?.attributeTimeline(for: source)
                ?? MusicXMLCoreMapping.attributeTimeline(source), atTick: 0),
            focusedHand: nil, scrollTick: Double(scrollTick))
    }

    var layout: GrandStaffNotationLayout { presentation.notationLayout }
    func ink() throws -> NotationRasterInk { try notationRasterInk(presentation) }
}

@MainActor
@Test
func p2BoundaryAdditionalClefDeclaredLinesKeepTheSameFinalInk() throws {
    try PianoNotationFont.register()
    let q = ScoreTimebase.ticksPerQuarter
    let signs: [(String, GrandStaffGlyphToken, Int)] = [("G", .gClef, 2), ("F", .fClef, 6), ("C", .cClef, 4)]
    for staff in [1, 2] {
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>\(staff)</staff></note>"
        let first = """
        <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="\(staff)"><sign>G</sign><line>2</line></clef></attributes>\(note)
        """
        let control = try BoundarySnapshot(boundaryDocument([first, note]), scrollTick: q)
        let omittedInk = try control.ink().hash
        for (sign, glyph, step) in signs {
            for size in [ScoreNoteSize.full, .cue, .graceCue, .large] {
                var lineInks: [String] = []
                for line in 1...5 {
                    let second = """
                    <attributes><clef number="\(staff)" additional="yes" size="\(size.rawValue)">
                    <sign>\(sign)</sign><line>\(line)</line></clef></attributes>\(note)
                    """
                    let actual = try BoundarySnapshot(boundaryDocument([first, second]), scrollTick: q)
                    let native = try #require(actual.source.clefEvents.first { $0.clef.isAdditional }?.clef)
                    #expect(native.line == line && native.effectiveDisplayLine == nil)
                    #expect(native.style.sourceAttributes.sourceValue(for: "size") == size.rawValue)
                    let run = try #require(actual.layout.attributeChanges.flatMap(\.clefPlacements).first { $0.source.isAdditional })
                    #expect(run.source == MusicXMLCoreMapping.clef(native))
                    #expect(run.source.line == nil && run.glyph == glyph && run.staffStep == step)
                    #expect(run.scale == GrandStaffEngravingMetrics().glyphScale(size: size))
                    #expect(!run.ink.path.isEmpty)
                    #expect(actual.plan.noteEvents == control.plan.noteEvents)
                    lineInks.append(try actual.ink().hash)
                    let hidden = try BoundarySnapshot(boundaryDocument([first,
                        second.replacingOccurrences(of: "additional=\"yes\"", with: "additional=\"yes\" print-object=\"no\"")]), scrollTick: q)
                    let hiddenNative = try #require(hidden.source.clefEvents.first { $0.clef.isAdditional }?.clef)
                    #expect(hiddenNative.line == line && hiddenNative.effectiveDisplayLine == nil)
                    #expect(hiddenNative.isPrintObjectVisible == false)
                    #expect(hidden.layout.attributeChanges.flatMap(\.clefPlacements).allSatisfy { !$0.source.isAdditional })
                    #expect(try hidden.ink().hash == omittedInk)
                    #expect(hidden.plan.noteEvents == control.plan.noteEvents)
                }
                #expect(Set(lineInks).count == 1)
                #expect(lineInks.allSatisfy { $0 != omittedInk })
            }
        }
    }
}

@MainActor
@Test
func p2BoundaryInvalidClefSizeResetsEditorialCueInActualInk() throws {
    try PianoNotationFont.register()
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>"
    let first = "<attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>" + note
    var scales: [Double] = [], hashes: [String] = []
    for size in [nil, "INVALID", "full"] as [String?] {
        let sizeAttribute = size.map { " size=\"\($0)\"" } ?? ""
        let second = """
        <attributes><level reference="yes" size="cue">Original</level>
        <clef additional="yes"\(sizeAttribute)><sign>G</sign><line>5</line></clef></attributes>\(note)
        """
        let actual = try BoundarySnapshot(boundaryDocument([first, second]), scrollTick: ScoreTimebase.ticksPerQuarter)
        let visits = try actual.source.referenceAttributeVisits()
        #expect(visits.count == 1 && visits[0].tick == ScoreTimebase.ticksPerQuarter)
        let native = try #require(visits.flatMap(\.group.clefs).first { $0.clef.isAdditional }?.clef)
        #expect(actual.source.clefEvents.allSatisfy { !$0.clef.isAdditional })
        #expect(native.editorial?.isReference == true && native.editorial?.size == .cue)
        #expect(native.style.sourceAttributes.sourceValue(for: "size") == size)
        let run = try #require(actual.layout.attributeChanges.flatMap(\.clefPlacements).first { $0.source.isAdditional })
        #expect(run.source == MusicXMLCoreMapping.clef(native))
        #expect(run.source.style.declaredFields.contains(.symbolSize) == (size != nil))
        #expect(run.staffStep == 2 && !run.ink.path.isEmpty)
        scales.append(run.scale)
        hashes.append(try actual.ink().hash)
    }
    #expect(scales == [GrandStaffEngravingMetrics().noteSizeRatio(.cue), 1, 1])
    #expect(hashes[0] != hashes[1] && hashes[1] == hashes[2])
}

@MainActor
@Test
func p2BoundaryLyricInvalidLocalColorResetsTextHyphenAndExtension() throws {
    try PianoNotationFont.register()
    let cases: [(String?, UInt32?)] = [(nil, 0xFFFF0000), ("INVALID", nil), ("#0000FF", 0xFF0000FF)]
    var inks: [NotationRasterInk] = []
    for (color, expected) in cases {
        let local = color.map { " color=\"\($0)\"" } ?? ""
        let body = """
        <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff>
        <lyric number="1" color="#FF0000"><syllabic>begin</syllabic><text\(local)>la</text></lyric>
        <lyric number="2" color="#FF0000"><text\(local)>one</text><extend type="start"\(local)/></lyric></note>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff>
        <lyric number="1"><syllabic>end</syllabic><text>di</text></lyric><lyric number="2"><extend type="stop"/></lyric></note>
        """
        let actual = try BoundarySnapshot(boundaryDocument([body]))
        let native = actual.source.notes[0].appearance.lyrics
        let mapped = actual.projection.sourceNotes[0].appearance.lyrics
        #expect(mapped == native.map(MusicXMLCoreMapping.lyric))
        #expect(native.allSatisfy { $0.style.sourceAttributes.sourceValue(for: "color") == "#FF0000" })
        let nativeText = try #require(native[0].components.first { $0.kind == .text })
        let mappedText = try #require(mapped[0].components.first { $0.kind == .text })
        #expect(nativeText.style.sourceAttributes.sourceValue(for: "color") == color)
        #expect(mappedText.style.declaredFields.contains(.color) == (color != nil))
        let firstID = MusicXMLCoreMapping.noteID(try #require(actual.source.notes[0].sourceID))
        let labels = actual.prepared.lyrics.labels.filter { $0.owner.sourceID == firstID }
        #expect(labels.count == 2)
        #expect(labels.allSatisfy { $0.runs.count == 1 && !$0.runs[0].path.isEmpty && $0.runs[0].argb == expected })
        let connectors = actual.prepared.lyrics.connectors
        #expect(connectors.count == 2)
        #expect(connectors.contains { if case .hyphens = $0.kind { true } else { false } })
        #expect(connectors.contains { if case .extend = $0.kind { true } else { false } })
        #expect(connectors.allSatisfy { $0.argb == expected && $0.body.start.x < $0.body.end.x })
        inks.append(try actual.ink())
    }
    #expect(Set(inks.map(\.hash)).count == 3)
    #expect(inks[0].red > 0 && inks[0].blue == 0)
    #expect(inks[1].red == 0 && inks[1].blue == 0)
    #expect(inks[2].red == 0 && inks[2].blue > 0)
}

@MainActor
@Test
func p2BoundaryLyricAutomaticEndpointUsesActualPrintedAnchors() throws {
    try PianoNotationFont.register()
    for visibleNext in [false, true] {
        for suppression in ["none", "hidden", "zero"] {
            var measures: [String] = []
            for index in 0...4 {
                var attributes = index == 0
                    ? "<attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>" : ""
                if index == 2 && suppression == "hidden" {
                    attributes += "<attributes><staff-details number=\"1\" print-object=\"no\"/></attributes>"
                } else if index == 2 && suppression == "zero" {
                    attributes += "<attributes><staff-details number=\"1\"><staff-size scaling=\"0\">100</staff-size></staff-details></attributes>"
                } else if index == 3 && suppression != "none" {
                    attributes += "<attributes><staff-details number=\"1\" print-object=\"yes\"><staff-size scaling=\"100\">100</staff-size></staff-details></attributes>"
                }
                let lyric = index == 0 ? "<lyric number=\"1\"><text>la</text><extend/></lyric>"
                    : index == 3 ? "<lyric number=\"1\" print-object=\"\(visibleNext ? "yes" : "no")\"><elision smufl=\"lyricsMissingGlyph\"/><extend type=\"stop\"/></lyric>" : ""
                measures.append(attributes + "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff>\(lyric)</note>")
            }
            let actual = try BoundarySnapshot(boundaryDocument(measures))
            let expectedIndex = visibleNext ? 3 : suppression == "none" ? 2 : 1
            let endID = MusicXMLCoreMapping.noteID(try #require(actual.source.notes[expectedIndex].sourceID))
            let lyrics = actual.prepared.lyrics
            #expect(lyrics.labels.count == 1 && lyrics.connectors.count == 1)
            #expect(lyrics.labels[0].runs.allSatisfy { !$0.path.isEmpty })
            #expect(lyrics.connectors[0].endOwner.sourceID == endID)
            #expect(lyrics.connectors[0].body.start.x < lyrics.connectors[0].body.end.x)
            #expect(actual.source.notes.count == 5 && actual.plan.noteEvents.count == 5)
            let coreLyrics = actual.projection.sourceNotes.flatMap(\.appearance.lyrics)
            #expect(coreLyrics == actual.source.notes.flatMap(\.appearance.lyrics).map(MusicXMLCoreMapping.lyric))
            let omitted = try BoundarySnapshot(boundaryDocument(measures).replacingOccurrences(of: "<extend/>", with: ""))
            #expect(omitted.prepared.lyrics.connectors.isEmpty)
            #expect(actual.plan.noteEvents == omitted.plan.noteEvents)
            #expect(try actual.ink().hash != omitted.ink().hash)
        }
    }
}

@MainActor
@Test
func p2BoundaryFermataRootPlacementAndLocalOrientationKeepBothLegacyConsumers() throws {
    try PianoNotationFont.register()
    let roots: [(String?, MusicXMLPlacement?)] = [(nil, nil), ("above", .above), ("below", .below)]
    let locals: [(String?, MusicXMLFermataAppearance.Orientation?)] = [
        (nil, .upright), ("upright", .upright), ("inverted", .inverted), ("INVALID", nil), ("", nil)
    ]
    for voice in [1, 2] {
        let attributes = "<attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>"
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>\(voice)</voice><type>quarter</type><staff>1</staff></note>"
        let omitted = try BoundarySnapshot(boundaryDocument([attributes + note]))
        let omittedHash = try omitted.ink().hash
        for editorial in [false, true] {
            for (local, orientation) in locals {
                var pointInks: [GrandStaffPointInk] = []
                for (root, rootPlacement) in roots {
                    let rootAttribute = root.map { " placement=\"\($0)\"" } ?? ""
                    let localAttribute = local.map { " type=\"\($0)\"" } ?? ""
                    let level = editorial ? "<level reference=\"yes\">Original</level>" : ""
                    let direction = """
                    <direction\(rootAttribute)><direction-type><fermata\(localAttribute)>angled</fermata></direction-type>
                    \(level)<voice>\(voice)</voice><staff>1</staff></direction>
                    """
                    let actual = try BoundarySnapshot(boundaryDocument([attributes + direction + note]))
                    let event = try #require(actual.source.writtenFermataEvents.first)
                    let appearance = try #require(event.appearance)
                    let expectedPlacement: MusicXMLPlacement? = orientation == nil ? rootPlacement
                        : local == nil && root == "below" ? .below : orientation == .upright ? .above : .below
                    #expect(event.source == .directionType && event.sourceNoteID == nil)
                    // The legacy direction-fermata fact has no voice scope.
                    #expect(event.scope.voice == nil)
                    #expect(actual.source.notes.map(\.voice) == [voice])
                    #expect(appearance.orientation == orientation)
                    #expect(appearance.hasExplicitOrientation == (local != nil))
                    #expect(appearance.style.sourceAttributes.sourceValue(for: "type") == local)
                    #expect(event.resolvedPlacement == expectedPlacement)
                    #expect((event.editorial?.isReference == true) == editorial)
                    let sourceMark = try #require(actual.projection.marks.first { $0.kind == .fermata })
                    #expect(sourceMark.fermataAppearance == MusicXMLCoreMapping.fermata(appearance))
                    #expect(sourceMark.placement == expectedPlacement.map(MusicXMLCoreMapping.placement))
                    #expect((sourceMark.writtenPoint != nil) == editorial)
                    let marks = actual.layout.marks.filter { $0.kind == .fermata }
                    if orientation == nil {
                        #expect(marks.isEmpty)
                        #expect(try actual.ink().hash == omittedHash)
                    } else {
                        let mark = try #require(marks.first)
                        #expect(marks.count == 1)
                        #expect(mark.placement == (expectedPlacement == .below ? .below : .above))
                        if editorial {
                            let ink = try #require(mark.pointInk)
                            #expect(!ink.path.isEmpty && ink.bounds.width > 0 && ink.bounds.height > 0)
                            pointInks.append(ink)
                        } else {
                            #expect(mark.pointInk == nil)
                            #expect(mark.glyphToken == (expectedPlacement == .below ? .fermataShortBelow : .fermataShortAbove))
                        }
                        #expect(try actual.ink().hash != omittedHash)
                    }
                }
                if editorial && orientation != nil {
                    #expect(pointInks.count == 3)
                    #expect(pointInks.allSatisfy { $0.path == pointInks[0].path })
                }
            }
        }
    }
}

@MainActor
@Test
func p2BoundaryTupletEndpointSelectionPrecedesPairingAndGroupReuse() throws {
    try PianoNotationFont.register()
    for suppression in ["note", "staff", "zero", "repeat"] {
        for crossStaff in [false, true] {
            func xml(tuplets: Bool) -> String {
                let measures = (0...4).map { index in
                    var attributes = index == 0
                        ? "<attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>" : ""
                    if index == 1 {
                        switch suppression {
                        case "staff": attributes += "<attributes><staff-details number=\"1\" print-object=\"no\"/></attributes>"
                        case "zero": attributes += "<attributes><staff-details number=\"1\"><staff-size scaling=\"0\">100</staff-size></staff-details></attributes>"
                        case "repeat": attributes += "<attributes><measure-style number=\"1\"><beat-repeat type=\"start\"><slash-type>quarter</slash-type></beat-repeat></measure-style></attributes>"
                        default: break
                        }
                    } else if index == 2 {
                        if suppression == "staff" || suppression == "zero" {
                            attributes += "<attributes><staff-details number=\"1\" print-object=\"yes\"><staff-size scaling=\"100\">100</staff-size></staff-details></attributes>"
                        } else if suppression == "repeat" {
                            attributes += "<attributes><measure-style number=\"1\"><beat-repeat type=\"stop\"/></measure-style></attributes>"
                        }
                    }
                    let hidden = suppression == "note" && index == 1 ? " print-object=\"no\"" : ""
                    let staff = crossStaff && (index == 2 || index == 4) ? 2 : 1
                    let role = index == 0 || index == 3 ? "start" : "stop"
                    let tuplet = tuplets ? "<notations><tuplet type=\"\(role)\" number=\"1\" bracket=\"yes\"><tuplet-actual><tuplet-number>3</tuplet-number></tuplet-actual></tuplet></notations>" : ""
                    return attributes + "<note\(hidden)><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff>\(tuplet)</note>"
                }
                return boundaryDocument(measures)
            }
            let actual = try BoundarySnapshot(xml(tuplets: true))
            let control = try BoundarySnapshot(xml(tuplets: false))
            #expect(actual.source.notes.count == 5 && actual.plan.noteEvents.count == 5)
            #expect(actual.plan.noteEvents == control.plan.noteEvents)
            #expect(actual.projection.sourceNotes.map(\.tuplets)
                == actual.source.notes.map { $0.tuplets.map(MusicXMLCoreMapping.tuplet) })
            let ids = try actual.source.notes.map {
                ScoreNoteOccurrenceID(sourceID: MusicXMLCoreMapping.noteID(try #require($0.sourceID)), occurrenceIndex: 0).description
            }
            // Only suppressed staves and repeat ink remove these occurrences before pairing.
            // A hidden note body or zero notation scale retains the original endpoint identity.
            let removesOccurrence = suppression == "staff" || suppression == "repeat"
            if removesOccurrence {
                #expect(actual.layout.items.count == 4)
                #expect(actual.layout.items.allSatisfy { $0.id != ids[1] })
            }
            if suppression == "note" {
                #expect(actual.source.notes[1].isPrintObjectVisible == false)
                #expect(actual.projection.sourceNotes[1].isPrintObjectVisible == false)
            } else if suppression == "zero" {
                #expect(actual.projection.staffLayout.pianoDefinition(
                    staffNumber: 1, atTick: ScoreTimebase.ticksPerQuarter).notationSizePercent == 0)
            }
            let tuplets = actual.layout.tuplets
            #expect(tuplets.count == (removesOccurrence ? 2 : 3))
            let first = try #require(tuplets.first { $0.startOccurrenceID == ids[0] })
            let last = try #require(tuplets.first { $0.startOccurrenceID == ids[3] })
            #expect(first.startOccurrenceID == ids[0])
            #expect(first.endOccurrenceID == ids[removesOccurrence ? 2 : 1])
            #expect(last.startOccurrenceID == ids[3] && last.endOccurrenceID == ids[4])
            #expect(!first.continuesFromPrevious && !last.continuesFromPrevious)
            #expect(tuplets.allSatisfy { !$0.continuesToNext && $0.nestingLevel == 0 })
            if !removesOccurrence {
                let unmatched = try #require(tuplets.first { $0.endOccurrenceID == ids[2] })
                #expect(unmatched.startOccurrenceID == nil && unmatched.continuesFromPrevious)
            }
            for tuplet in tuplets {
                let label = try #require(tuplet.display.label)
                #expect(!label.runs.isEmpty && !label.bounds.isNull)
                #expect(label.runs.allSatisfy { !$0.path.isEmpty })
            }
            #expect(try actual.ink().hash != control.ink().hash)
        }
    }
}


@MainActor
@Test
func p2BoundaryLyricAliasesUseTheActualStaffVoiceAndVisibleOccurrenceSet() throws {
    try PianoNotationFont.register()
    for conflict in ["none", "visible", "hidden"] {
        func xml(explicit: Bool) -> String {
            var measures: [String] = []
            for index in 0...1 {
                var body = index == 0
                    ? "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>" : ""
                for (staff, voice, verse) in [(1, 1, "1"), (1, 2, "2"), (2, 1, "3"), (2, 2, "4")] {
                    let number = index == 0 || explicit ? " number=\"\(verse)\"" : ""
                    body += """
                    <note><pitch><step>C</step><octave>\(staff == 1 ? 4 : 3)</octave></pitch><duration>1</duration><voice>\(voice)</voice><type>quarter</type><staff>\(staff)</staff>
                    <lyric\(number) name="shared"><text>\(index == 0 ? "la" : "di")</text></lyric></note>
                    """
                }
                measures.append(body)
            }
            if conflict != "none" {
                let visibility = conflict == "hidden" ? "<attributes><staff-details number=\"1\" print-object=\"no\"/></attributes>" : ""
                measures.append(visibility + """
                <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff>
                <lyric number="9" name="shared"><text>conflict</text></lyric></note>
                """)
            }
            return boundaryDocument(measures)
        }
        let actual = try BoundarySnapshot(xml(explicit: false))
        let control = try BoundarySnapshot(xml(explicit: true))
        #expect(actual.plan.noteEvents == control.plan.noteEvents)
        #expect(actual.projection.sourceNotes.map(\.appearance.lyrics)
            == actual.source.notes.map { $0.appearance.lyrics.map(MusicXMLCoreMapping.lyric) })
        let labels = actual.prepared.lyrics.labels
        #expect(labels.count == (conflict == "visible" ? 9 : 8))
        for (index, expected) in [(4, "1"), (5, "2"), (6, "3"), (7, "4")] {
            let native = try #require(actual.source.notes[index].appearance.lyrics.first)
            #expect(native.declaredVerse.number == nil && native.verse.number == nil)
            #expect(native.declaredVerse.name == "shared")
            let id = MusicXMLCoreMapping.noteID(try #require(actual.source.notes[index].sourceID))
            let label = try #require(labels.first { $0.owner.sourceID == id })
            #expect(label.staff == (index < 6 ? 1 : 2))
            #expect(label.verse.name == "shared")
            #expect(label.verse.number == (conflict == "visible" && index == 4 ? nil : expected))
            #expect(label.runs.count == 1 && !label.runs[0].path.isEmpty)
        }
        if conflict == "visible" {
            #expect(actual.prepared.lyrics != control.prepared.lyrics)
            #expect(try actual.ink().hash != control.ink().hash)
        } else {
            #expect(actual.prepared.lyrics == control.prepared.lyrics)
            #expect(try actual.ink().hash == control.ink().hash)
        }
    }
}

@MainActor
@Test
func p2BoundaryLyricAliasesFollowTheRealSplitPianoDisplayStaves() throws {
    try PianoNotationFont.register()
    for lowerFirst in [false, true] {
        func xml(explicit: Bool) -> String {
            let order = lowerFirst ? ["lower", "upper"] : ["upper", "lower"]
            let list = order.map { id in
                "<score-part id=\"\(id)\"><part-name>Piano \(id == "upper" ? "RH" : "LH")</part-name></score-part>"
            }.joined()
            let parts = order.map { id in
                let upper = id == "upper", verse = id == "upper" ? "1" : "2"
                let secondNumber = explicit ? " number=\"\(verse)\"" : ""
                return """
                <part id="\(id)"><measure number="1">
                <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>\(upper ? "G" : "F")</sign><line>\(upper ? 2 : 4)</line></clef></attributes>
                <note><pitch><step>C</step><octave>\(upper ? 5 : 3)</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><lyric number="\(verse)" name="shared"><text>la</text></lyric></note>
                <note><pitch><step>D</step><octave>\(upper ? 5 : 3)</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><lyric\(secondNumber) name="shared"><text>di</text></lyric></note>
                </measure></part>
                """
            }.joined()
            return "<score-partwise version=\"4.0\"><part-list>\(list)</part-list>\(parts)</score-partwise>"
        }
        let actual = try BoundarySnapshot(xml(explicit: false), classifySplitParts: true)
        let control = try BoundarySnapshot(xml(explicit: true), classifySplitParts: true)
        let instruments = MusicXMLPianoInstrumentClassifier().classify(in: actual.source)
        #expect(instruments.count == 1 && instruments.first?.grandStaffPartAssignments.count == 2)
        #expect(actual.plan.noteEvents == control.plan.noteEvents)
        #expect(actual.source.notes.count == 4 && actual.prepared.lyrics.labels.count == 4)
        #expect(actual.source.notes.allSatisfy { $0.sourceID?.staff == 1 })
        for note in actual.projection.sourceNotes {
            let staff = note.id.partID == "upper" ? 1 : 2
            #expect(note.staff == staff && note.id.staff == 1)
            let native = try #require(actual.source.notes.first { $0.sourceID.map(MusicXMLCoreMapping.noteID) == note.id })
            #expect(note.appearance.lyrics == native.appearance.lyrics.map(MusicXMLCoreMapping.lyric))
            let label = try #require(actual.prepared.lyrics.labels.first { $0.owner.sourceID == note.id })
            #expect(label.staff == staff && label.verse.number == String(staff) && label.verse.name == "shared")
            #expect(label.runs.count == 1 && !label.runs[0].path.isEmpty)
        }
        #expect(actual.prepared.lyrics == control.prepared.lyrics)
        #expect(try actual.ink().hash == control.ink().hash)
    }
}


private func boundaryNoteLineDocument(start: String, end: String, boundary: String? = nil) -> String {
    let middle = boundary.map {
        "<barline location=\"middle\"><bar-style>dotted</bar-style><wavy-line type=\"continue\" number=\"1\" \($0)/></barline>"
    } ?? ""
    return boundaryDocument(["""
    <attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><ornaments><wavy-line type="start" number="1" \(start)/></ornaments></notations></note>
    \(middle)<note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    <note><pitch><step>A</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff><notations><ornaments><wavy-line type="stop" number="1" \(end)/></ornaments></notations></note>
    """])
}

@MainActor
@Test
func p2BoundaryNoteLineUnknownPlacementKeepsExactIdentityAndInheritance() throws {
    try PianoNotationFont.register()
    var hashes: [String] = []
    let placements: [(String?, ScorePlacement?, Bool)] = [
        (nil, nil, true), ("first", .unsupported("first"), true),
        ("second", .unsupported("second"), false), ("", .unsupported(""), false),
        (" \t\r\n ", .unsupported(""), false), (" \t\r\nfirst\t\r\n ", .unsupported("first"), true),
        ("\u{00A0}first\u{00A0}", .unsupported("\u{00A0}first\u{00A0}"), false),
        ("FIRST", .unsupported("FIRST"), false)
    ]
    for (token, expectedPlacement, sharesStartAnchor) in placements {
        let end = token.map {
            let raw = $0.replacingOccurrences(of: "\t", with: "&#x9;")
                .replacingOccurrences(of: "\r", with: "&#xD;").replacingOccurrences(of: "\n", with: "&#xA;")
            return "placement=\"\(raw)\""
        } ?? ""
        let document = boundaryNoteLineDocument(start: "placement=\"first\"", end: end)
        let actual = try BoundarySnapshot(document)
        let span = try #require(actual.projection.noteLinePairing.spans.first)
        #expect(actual.projection.noteLinePairing.spans.count == 1 && span.endpoints.count == 2)
        let nativeStart = try #require(actual.source.notes[0].performanceNotations.first)
        let nativeEnd = try #require(actual.source.notes[2].performanceNotations.first)
        #expect(span.endpoints[0].notation == MusicXMLCoreMapping.performanceNotation(nativeStart))
        #expect(span.endpoints[1].notation == MusicXMLCoreMapping.performanceNotation(nativeEnd))
        #expect(nativeEnd.line.style.sourceAttributes.sourceValue(for: "placement") == token)
        #expect(span.endpoints[0].notation.style.placement == .unsupported("first"))
        #expect(span.endpoints[1].notation.style.placement == expectedPlacement)
        #expect(span.endpoints[1].notation.style.declaredFields.contains(.placement) == (token != nil))
        let line = try #require(actual.prepared.noteLines.first)
        #expect(actual.prepared.noteLines.count == 1 && line.wave != nil)
        #expect(line.start.x < line.end.x)
        #expect((line.start.y == line.end.y) == sharesStartAnchor)
        #expect(actual.source.source?.originalData == Data(document.utf8))
        #expect(actual.source.notes.compactMap(\.sourceID?.sourceOrdinal) == [0, 1, 2])
        #expect(actual.plan.noteEvents.map(\.midiNote) == [60, 64, 81])
        hashes.append(try actual.ink().hash)
    }
    #expect(hashes[0] == hashes[1] && hashes[0] == hashes[5])
    #expect(hashes[0] != hashes[2] && hashes[0] != hashes[3] && hashes[3] == hashes[4])
    #expect(hashes[0] != hashes[6] && hashes[0] != hashes[7])

    for atBarline in [false, true] {
        let actual = try BoundarySnapshot(boundaryNoteLineDocument(
            start: "placement=\"below\"", end: atBarline ? "" : "placement=\"side\"",
            boundary: atBarline ? "placement=\"side\"" : nil))
        let inherited = try BoundarySnapshot(boundaryNoteLineDocument(
            start: "placement=\"below\"", end: "", boundary: atBarline ? "" : nil))
        #expect(actual.plan.noteEvents == inherited.plan.noteEvents)
        let lines = actual.prepared.noteLines
        #expect(lines.count == (atBarline ? 2 : 1))
        let first = try #require(lines.first), last = try #require(lines.last)
        #expect(first.start.y > 0 && last.end.y < 0)
        #expect(first.wave != nil && last.wave != nil)
        if atBarline {
            let boundary = try #require(actual.projection.noteLinePairing.spans.first?.barlineContinuations.first)
            let native = try #require(actual.source.writtenBarlines.flatMap(\.lineContinuations).first)
            #expect(boundary == MusicXMLCoreMapping.barlineContinuation(native, displayStaff: boundary.displayStaff))
            #expect(boundary.appearance.style.placement == .unsupported("side"))
            #expect(first.endIdentity == .barline(boundary.occurrenceID))
            #expect(first.end == last.start && first.end.y < 0)
        } else {
            #expect(actual.projection.noteLinePairing.spans.first?.endpoints.last?.notation.style.placement == .unsupported("side"))
        }
        #expect(try actual.ink().hash != inherited.ink().hash)
    }
}

@MainActor
@Test
func p2BoundaryNoteLineInvalidWrittenYBlocksFlatteningWithoutInventingAValue() throws {
    try PianoNotationFont.register()
    let fields: [(String, ScoreWrittenStyle.Field)] = [("default-y", .defaultY), ("relative-y", .relativeY)]
    for atBarline in [false, true] {
        let control = try BoundarySnapshot(boundaryNoteLineDocument(
            start: "placement=\"above\"", end: "", boundary: atBarline ? "" : nil))
        let firstControl = try #require(control.prepared.noteLines.first)
        let lastControl = try #require(control.prepared.noteLines.last)
        #expect(firstControl.start.y == lastControl.end.y)
        for (attribute, field) in fields {
            let invalid = "\(attribute)=\"INVALID\""
            let actual = try BoundarySnapshot(boundaryNoteLineDocument(
                start: "placement=\"above\"", end: atBarline ? "" : invalid,
                boundary: atBarline ? invalid : nil))
            #expect(actual.plan.noteEvents == control.plan.noteEvents)
            let style: ScoreWrittenStyle
            if atBarline {
                let mapped = try #require(actual.projection.noteLinePairing.spans.first?.barlineContinuations.first)
                let native = try #require(actual.source.writtenBarlines.flatMap(\.lineContinuations).first)
                #expect(native.content.style.style.sourceAttributes.sourceValue(for: attribute) == "INVALID")
                #expect(mapped == MusicXMLCoreMapping.barlineContinuation(native, displayStaff: mapped.displayStaff))
                style = mapped.appearance.style
            } else {
                let endpoint = try #require(actual.projection.noteLinePairing.spans.first?.endpoints.last)
                let native = try #require(actual.source.notes[2].performanceNotations.first)
                #expect(native.line.style.sourceAttributes.sourceValue(for: attribute) == "INVALID")
                #expect(endpoint.notation == MusicXMLCoreMapping.performanceNotation(native))
                style = endpoint.notation.style
            }
            #expect(style.declaredFields.contains(field))
            #expect(style.position.defaultY == nil && style.position.relativeY == nil)
            let lines = actual.prepared.noteLines
            #expect(lines.count == (atBarline ? 2 : 1))
            let first = try #require(lines.first), last = try #require(lines.last)
            #expect(first.start.y != last.end.y)
            #expect(lines.allSatisfy { $0.start.x < $0.end.x && $0.wave != nil })
            if atBarline { #expect(first.end == last.start) }
            #expect(try actual.ink().hash != control.ink().hash)
        }
    }
}


@MainActor
@Test
func p2BoundaryDynamicInvalidLocalFontsResetTheInheritedTraitsInFinalInk() throws {
    try PianoNotationFont.register()
    let cases: [(String, String, Bool, Bool)] = [
        ("", "font-style=\"italic\" font-weight=\"bold\"", false, false),
        ("font-style=\"INVALID\"", "font-style=\"normal\" font-weight=\"bold\"", true, false),
        ("font-weight=\"INVALID\"", "font-style=\"italic\" font-weight=\"normal\"", false, true),
        ("font-style=\"INVALID\" font-weight=\"INVALID\"", "font-style=\"normal\" font-weight=\"normal\"", true, true)
    ]
    var hashes: [String] = []
    for (local, explicit, declaresStyle, declaresWeight) in cases {
        func xml(_ textAttributes: String) -> String {
            boundaryDocument(["""
            <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
            <direction placement="above"><direction-type><dynamics font-style="italic" font-weight="bold"><other-dynamics \(textAttributes)>dolce</other-dynamics></dynamics></direction-type><staff>1</staff></direction>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
            """])
        }
        let actual = try BoundarySnapshot(xml(local)), control = try BoundarySnapshot(xml(explicit))
        #expect(actual.plan.noteEvents == control.plan.noteEvents)
        let pairing = MusicXMLDirectionLinePairing(source: actual.source.directionLineEndpoints,
            performed: actual.source.directionLineEndpoints, measures: actual.source.measures)
        let native = try #require(actual.source.resolvedPointDirections(linePairing: pairing).first { $0.point.kind == .dynamic })
        let mark = try #require(actual.projection.marks.first { $0.kind == .dynamic })
        #expect(mark == MusicXMLCoreMapping.pointMark(native, displayStaff: 1,
            sourceLocation: MusicXMLCoreMapping.sourceLocation(actual.source.measures.first {
                $0.sourceMeasureID == native.declaration.sourceID.measureID
            }?.occurrenceID, native.declaration.sourceReference)))
        let nativeStyles = native.point.runs.compactMap { run -> MusicXMLStyle? in
            if case let .text(_, style) = run { style } else { nil }
        }
        let mappedStyles = mark.writtenPoint?.runs.compactMap { run -> ScoreWrittenStyle? in
            if case let .text(_, style) = run { style } else { nil }
        } ?? []
        #expect(nativeStyles.count == 1 && mappedStyles.count == 1)
        let nativeStyle = try #require(nativeStyles.first), mappedStyle = try #require(mappedStyles.first)
        #expect(mappedStyle == MusicXMLCoreMapping.style(nativeStyle))
        // P1 consumes the dynamics container. Its other-dynamics leaf contributes only text.
        let leaf = try #require(native.declaration.sourceElement?.children.first { $0.name == "other-dynamics" })
        #expect(leaf.attributes["font-style"] == (declaresStyle ? "INVALID" : nil))
        #expect(leaf.attributes["font-weight"] == (declaresWeight ? "INVALID" : nil))
        #expect(nativeStyle.sourceAttributes == MusicXMLOpaqueAttributes())
        #expect(mappedStyle.fontStyle == nil && mappedStyle.fontWeight == nil)
        #expect(!mappedStyle.declaredFields.contains(.fontStyle))
        #expect(!mappedStyle.declaredFields.contains(.fontWeight))
        #expect(native.declaration.content.style.fontStyle == .italic)
        #expect(native.declaration.content.style.fontWeight == .bold)
        let ink = try #require(actual.layout.marks.first { $0.kind == .dynamic }?.pointInk)
        let expected = try #require(control.layout.marks.first { $0.kind == .dynamic }?.pointInk)
        #expect(!ink.path.isEmpty && ink.path == expected.path && ink.bounds == expected.bounds)
        let hash = try actual.ink().hash
        #expect(try hash == control.ink().hash)
        hashes.append(hash)
    }
    #expect(Set(hashes).count == 1)

    var containerHashes: [String] = []
    for (local, explicit, declaresStyle, declaresWeight) in cases {
        func xml(_ attributes: String) -> String {
            boundaryDocument(["""
            <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
            <direction placement="above"><direction-type><dynamics \(attributes)><other-dynamics>dolce</other-dynamics></dynamics></direction-type><staff>1</staff></direction>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
            """]).replacingOccurrences(of: "<part-list>", with:
                "<defaults><word-font font-style=\"italic\" font-weight=\"bold\"/></defaults><part-list>")
        }
        let actual = try BoundarySnapshot(xml(local)), control = try BoundarySnapshot(xml(explicit))
        #expect(actual.plan.noteEvents == control.plan.noteEvents)
        let pairing = MusicXMLDirectionLinePairing(source: actual.source.directionLineEndpoints,
            performed: actual.source.directionLineEndpoints, measures: actual.source.measures)
        let native = try #require(actual.source.resolvedPointDirections(linePairing: pairing).first { $0.point.kind == .dynamic })
        let mark = try #require(actual.projection.marks.first { $0.kind == .dynamic })
        #expect(mark == MusicXMLCoreMapping.pointMark(native, displayStaff: 1,
            sourceLocation: MusicXMLCoreMapping.sourceLocation(actual.source.measures.first {
                $0.sourceMeasureID == native.declaration.sourceID.measureID
            }?.occurrenceID, native.declaration.sourceReference)))
        let nativeStyle = native.declaration.content.style
        let mappedStyle = try #require(mark.writtenPoint?.style)
        #expect(mappedStyle == MusicXMLCoreMapping.style(nativeStyle))
        #expect(nativeStyle.sourceAttributes.sourceValue(for: "font-style") == (declaresStyle ? "INVALID" : nil))
        #expect(nativeStyle.sourceAttributes.sourceValue(for: "font-weight") == (declaresWeight ? "INVALID" : nil))
        #expect(mappedStyle.fontStyle == nil && mappedStyle.fontWeight == nil)
        #expect(mappedStyle.declaredFields.contains(.fontStyle) == declaresStyle)
        #expect(mappedStyle.declaredFields.contains(.fontWeight) == declaresWeight)
        let ink = try #require(actual.layout.marks.first { $0.kind == .dynamic }?.pointInk)
        let expected = try #require(control.layout.marks.first { $0.kind == .dynamic }?.pointInk)
        #expect(!ink.path.isEmpty && ink.path == expected.path && ink.bounds == expected.bounds)
        let hash = try actual.ink().hash
        #expect(try hash == control.ink().hash)
        containerHashes.append(hash)
    }
    #expect(Set(containerHashes).count == 4)
}

@MainActor
@Test
func p2BoundaryEndingInvalidFontWeightResetsTheBoldDefaultInFinalInk() throws {
    try PianoNotationFont.register()
    var paths: [Path] = [], hashes: [String] = []
    var events: [ScorePerformanceNoteEvent]?
    for (weight, expected) in [(nil, nil), ("bold", ScoreFontWeight.bold),
                               ("normal", ScoreFontWeight.normal), ("INVALID", nil)] as [(String?, ScoreFontWeight?)] {
        let local = weight.map { " font-weight=\"\($0)\"" } ?? ""
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>"
        let actual = try BoundarySnapshot(boundaryDocument([
            """
            <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
            <barline location="left"><ending number="1" type="start"\(local)>Prima</ending></barline>\(note)
            """,
            note + "<barline location=\"right\"><ending number=\"1\" type=\"stop\"/></barline>"
        ]))
        if let events { #expect(actual.plan.noteEvents == events) } else { events = actual.plan.noteEvents }
        let native = try #require(actual.source.writtenBarlines.flatMap(\.endingEndpoints).first)
        let mapped = try #require(actual.projection.endingPairing.sourceSpans.first?.start)
        #expect(mapped == MusicXMLCoreMapping.endingEndpoint(native, displayStaff: mapped.displayStaff))
        #expect(native.content.style.sourceAttributes.sourceValue(for: "font-weight") == weight)
        #expect(mapped.style.fontWeight == expected)
        #expect(mapped.style.declaredFields.contains(.fontWeight) == (weight != nil))
        let path = try #require(actual.prepared.endings.first?.label?.path)
        #expect(!path.isEmpty)
        paths.append(path)
        hashes.append(try actual.ink().hash)
    }
    #expect(paths[0] == paths[1] && paths[2] == paths[3] && paths[0] != paths[3])
    #expect(hashes[0] == hashes[1] && hashes[2] == hashes[3] && hashes[0] != hashes[3])
}

@MainActor
@Test
func p2BoundaryMeasureRepeatInvalidFontWeightResetsTheBoldCountInFinalInk() throws {
    try PianoNotationFont.register()
    var paths: [Path] = [], hashes: [String] = []
    var events: [ScorePerformanceNoteEvent]?
    for (weight, expected) in [(nil, nil), ("bold", ScoreFontWeight.bold),
                               ("normal", ScoreFontWeight.normal), ("INVALID", nil)] as [(String?, ScoreFontWeight?)] {
        let local = weight.map { " font-weight=\"\($0)\"" } ?? ""
        let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>"
        let actual = try BoundarySnapshot(boundaryDocument([
            "<attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>" + note,
            note,
            "<attributes><measure-style number=\"1\"\(local)><measure-repeat type=\"start\">2</measure-repeat></measure-style></attributes>" + note,
            note
        ]), scrollTick: 3 * ScoreTimebase.ticksPerQuarter)
        if let events { #expect(actual.plan.noteEvents == events) } else { events = actual.plan.noteEvents }
        let native = actual.source.resolvedMeasureStyles(performedMeasures: actual.source.measures)
        let timeline = try MusicXMLCoreMapping.attributeTimeline(actual.source)
        #expect(!native.isEmpty)
        #expect(actual.projection.measureStyleSpans == native.map {
            MusicXMLCoreMapping.measureStyle($0, timeline: timeline, displayStaff: { _, staff in staff })
        })
        #expect(native.allSatisfy { $0.style.sourceAttributes.sourceValue(for: "font-weight") == weight })
        #expect(actual.projection.measureStyleSpans.allSatisfy {
            $0.style.fontWeight == expected && $0.style.declaredFields.contains(.fontWeight) == (weight != nil)
        })
        let path = try #require(actual.layout.measureStyles.first?.symbol.path)
        #expect(!path.isEmpty)
        paths.append(path)
        hashes.append(try actual.ink().hash)
    }
    #expect(paths[0] == paths[1] && paths[2] == paths[3] && paths[0] != paths[3])
    #expect(hashes[0] == hashes[1] && hashes[2] == hashes[3] && hashes[0] != hashes[3])
}

@MainActor
@Test
func p2BoundaryTupletInvalidNumberFontWeightResetsTheBoldDefaultInFinalInk() throws {
    try PianoNotationFont.register()
    var labels: [GrandStaffTupletDisplay.Label] = [], hashes: [String] = []
    var events: [ScorePerformanceNoteEvent]?
    for (weight, expected) in [(nil, nil), ("bold", ScoreFontWeight.bold),
                               ("normal", ScoreFontWeight.normal), ("INVALID", nil)] as [(String?, ScoreFontWeight?)] {
        let local = weight.map { " font-weight=\"\($0)\"" } ?? ""
        let notes = ["C", "D", "E"].enumerated().map { index, step in
            let tuplet = index == 0 ? """
                <notations><tuplet type="start" number="1" bracket="yes"><tuplet-actual><tuplet-number\(local)>3</tuplet-number></tuplet-actual></tuplet></notations>
                """ : index == 2 ? "<notations><tuplet type=\"stop\" number=\"1\"/></notations>" : ""
            return "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff>\(tuplet)</note>"
        }.joined()
        let actual = try BoundarySnapshot(boundaryDocument([
            "<attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>" + notes
        ]))
        if let events { #expect(actual.plan.noteEvents == events) } else { events = actual.plan.noteEvents }
        #expect(actual.projection.sourceNotes.map(\.tuplets)
            == actual.source.notes.map { $0.tuplets.map(MusicXMLCoreMapping.tuplet) })
        let native = try #require(actual.source.notes.first?.tuplets.first?.actual?.numberStyle)
        let mapped = try #require(actual.projection.sourceNotes.first?.tuplets.first?.actual?.numberStyle)
        #expect(native.sourceAttributes.sourceValue(for: "font-weight") == weight)
        #expect(mapped == MusicXMLCoreMapping.style(native) && mapped.fontWeight == expected)
        #expect(mapped.declaredFields.contains(.fontWeight) == (weight != nil))
        #expect(actual.layout.tuplets.count == 1)
        let label = try #require(actual.layout.tuplets.first?.display.label)
        #expect(!label.runs.isEmpty && !label.bounds.isNull)
        #expect(label.runs.allSatisfy { !$0.path.isEmpty })
        labels.append(label)
        hashes.append(try actual.ink().hash)
    }
    #expect(labels[0] == labels[1] && labels[2] == labels[3] && labels[0] != labels[3])
    #expect(hashes[0] == hashes[1] && hashes[2] == hashes[3] && hashes[0] != hashes[3])
}

private struct BoundaryPaperBuffer: Equatable {
    let format: String
    let colorSpaceICC: Data
    let data: Data
}

private func boundaryPaperDifference(_ actual: [BoundaryPaperBuffer], _ control: [BoundaryPaperBuffer]) -> String {
    guard actual.count == control.count else { return "page counts \(actual.count) / \(control.count)" }
    for (index, pair) in zip(actual, control).enumerated() where pair.0 != pair.1 {
        let a = pair.0, b = pair.1
        var differences: [String] = []
        for (offset, bytes) in zip(a.data, b.data).enumerated() where bytes.0 != bytes.1 {
            differences.append("\(offset):\(bytes.0)/\(bytes.1)")
            if differences.count == 8 { break }
        }
        return "page \(index) \(a.format) / \(b.format), bytes \(a.data.count)/\(b.data.count), first differences \(differences)"
    }
    return "identical"
}

@MainActor
private func boundaryPaperBuffers(_ snapshot: BoundarySnapshot) async throws -> [BoundaryPaperBuffer] {
    let pages = try await GrandStaffScorePaperRenderer.openingPages(
        projection: snapshot.projection,
        measureSpans: snapshot.source.measures.map(MusicXMLCoreMapping.measure),
        attributeTimeline: try MusicXMLCoreMapping.attributeTimeline(snapshot.source),
        title: "Presence", composer: "", size: .init(width: 900, height: 1250), maximumPages: 1)
    #expect(pages.count == 1)
    return try pages.map { page in
        let space = try #require(page.colorSpace)
        try #require(page.bitsPerComponent == 8 && page.bitsPerPixel == 32)
        try #require(space.model == .rgb && space.numberOfComponents == 3)
        try #require(page.alphaInfo == .noneSkipLast && page.bitmapInfo.intersection(.byteOrderMask).isEmpty)
        try #require(page.bytesPerRow == page.width * 4)
        let bytes = try #require(page.dataProvider?.data) as Data
        try #require(bytes.count == page.bytesPerRow * page.height)
        let profile = try #require(space.copyICCData()) as Data
        let format = "\(page.width)x\(page.height) row=\(page.bytesPerRow) bpp=\(page.bitsPerPixel) bpc=\(page.bitsPerComponent) info=\(page.bitmapInfo.rawValue)"
            + " alpha=\(page.alphaInfo.rawValue) byteOrder=\(page.bitmapInfo.intersection(.byteOrderMask).rawValue)"
            + " mask=\(page.isMask) interpolate=\(page.shouldInterpolate) intent=\(page.renderingIntent.rawValue)"
            + " space=\(String(describing: space.name)) model=\(space.model.rawValue) components=\(space.numberOfComponents)"
        return .init(format: format, colorSpaceICC: profile, data: bytes)
    }
}

@MainActor
@Suite
struct GrandStaffAlignmentPresenceIntegrationTests {
    @Test(arguments: ["bracket", "dashes", "pedal", "octave-shift", "staff", "barline", "wedge", "curve"])
    func p2BoundaryLineTypeContextReachesActualLinesAndStaffInk(_ context: String) throws {
        try PianoNotationFont.register()
        let q = ScoreTimebase.ticksPerQuarter
        // Every existing consumer shares the line-type xs:token decoder.
        let cases: [(String?, ScoreWrittenLineType?)] = [
            (nil, nil), ("", nil),
            ("solid", .solid), ("dashed", .dashed), ("dotted", .dotted), ("wavy", .wavy),
            (" solid ", .solid), (" dashed ", .dashed), (" dotted ", .dotted), (" wavy ", .wavy),
            (" \t\r\ndashed\t\r\n ", .dashed), ("\u{00A0}dashed\u{00A0}", nil),
            ("\u{3000}dashed\u{3000}", nil), ("DASHED", nil), ("unknown", nil)
        ]
        let attributes = "<attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
        func note(_ notation: String = "") -> String {
            let written = notation.isEmpty ? "" : "<notations>\(notation)</notations>"
            return "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff>\(written)</note>"
        }
        func lineAttributes(_ token: String?) -> String {
            (token.map {
                let raw = $0.replacingOccurrences(of: "\t", with: "&#x9;")
                    .replacingOccurrences(of: "\r", with: "&#xD;").replacingOccurrences(of: "\n", with: "&#xA;")
                return "line-type=\"\(raw)\" "
            } ?? "") + "dash-length=\"6.25\" space-length=\"4.75\""
        }
        func xml(_ token: String?) -> String {
            let local = lineAttributes(token)
            switch context {
            case "staff":
                return boundaryDocument([
                    attributes + "<attributes><staff-details number=\"1\"><line-detail line=\"1\" line-type=\"solid\"/></staff-details></attributes>" + note(),
                    "<attributes><staff-details number=\"1\"><line-detail line=\"1\" \(local)/></staff-details></attributes>" + note()
                ])
            case "barline":
                return boundaryDocument([
                    attributes + note("<ornaments><wavy-line type=\"start\" number=\"1\" line-type=\"solid\"/></ornaments>")
                        + "<barline location=\"right\"><wavy-line type=\"continue\" number=\"1\" \(local)/></barline>",
                    note(), note("<ornaments><wavy-line type=\"stop\" number=\"1\"/></ornaments>")
                ])
            case "wedge":
                return boundaryDocument([
                    attributes + "<direction><direction-type><wedge type=\"crescendo\" number=\"1\" \(local)/></direction-type></direction>" + note(),
                    "<direction><direction-type><wedge type=\"stop\" number=\"1\"/></direction-type></direction>" + note()
                ])
            case "curve":
                return boundaryDocument([
                    attributes + note("<tied type=\"start\" number=\"1\" \(local)/><slur type=\"start\" number=\"1\" \(local)/>"),
                    note("<tied type=\"stop\" number=\"1\"/><slur type=\"stop\" number=\"1\"/>")
                ])
            default:
                let start = context == "octave-shift" ? "down" : "start"
                let extra = context == "pedal" ? "line=\"yes\" sign=\"no\"" : "size=\"8\""
                func direction(_ role: String, _ style: String) -> String {
                    "<direction><direction-type><\(context) type=\"\(role)\" number=\"1\" \(extra) \(style)/></direction-type><staff>1</staff></direction>"
                }
                return boundaryDocument([
                    attributes + direction(start, lineAttributes("solid")) + note(),
                    direction("continue", local) + note(), direction("stop", "") + note()
                ])
            }
        }
        for (token, expected) in cases {
            let effective: ScoreWrittenLineType
            switch context {
            case "barline": effective = expected ?? (token == nil ? .solid : .wavy)
            case "dashes", "octave-shift": effective = expected ?? (token == nil ? .solid : .dashed)
            default: effective = expected ?? .solid
            }
            let actual = try BoundarySnapshot(xml(token), scrollTick: context == "staff" ? q : 0)
            let control = try BoundarySnapshot(xml(effective.rawValue), scrollTick: context == "staff" ? q : 0)
            let native: MusicXMLLineStyle
            let mapped: ScoreLineAppearance
            switch context {
            case "staff":
                let timeline = try MusicXMLStaffLayoutTimeline(measures: actual.source.measures,
                    attributes: actual.source.writtenAttributes, notes: actual.source.notes)
                let definition = timeline.definition(measure: actual.source.measures[1].sourceMeasureID, offset: 0, staff: 1)
                let core = try #require(actual.projection.staffLayout.definition(staffNumber: 1, atTick: q))
                #expect(core == MusicXMLCoreMapping.staffDefinition(definition))
                native = try #require(definition.lineStyles[1]?.appearance)
                mapped = try #require(core.lineStyles[1]?.appearance)
                #expect(core.printsStaff && core.lineCount == 5)
                #expect(actual.presentation.viewportLayout.prints(atTick: q, staffNumber: 1))
            case "barline":
                let boundary = try #require(actual.source.writtenBarlines.flatMap(\.lineContinuations).first)
                let core = try #require(actual.projection.noteLinePairing.spans.first?.barlineContinuations.first)
                native = boundary.content.style
                mapped = core.appearance
                #expect(boundary.isValid && actual.projection.noteLinePairing.spans.count == 1)
                #expect(core == MusicXMLCoreMapping.barlineContinuation(boundary, displayStaff: core.displayStaff))
                #expect(actual.prepared.noteLines.count == 2)
                let first = try #require(actual.prepared.noteLines.first), last = try #require(actual.prepared.noteLines.last)
                #expect(first.endIdentity == .barline(core.occurrenceID) && first.end == last.start)
                #expect(first.appearance.lineType == .solid && last.appearance.lineType == effective)
                #expect(last.start.x < last.end.x && (last.wave != nil) == (effective == .wavy))
                #expect(actual.prepared.noteLines.map(\.appearance) == control.prepared.noteLines.map(\.appearance))
            case "wedge":
                let wedge = try #require(actual.source.wedgeEvents.first)
                let core = try #require(actual.projection.wedgeEndpoints.first?.source)
                #expect(core == MusicXMLCoreMapping.wedge(wedge))
                native = wedge.appearance.line
                mapped = core.appearance.line
                #expect(actual.prepared.wedges.count == 1)
                let line = try #require(actual.prepared.wedges.first)
                #expect(line.start.x < line.end.x && line.appearance.lineType == effective)
                #expect(actual.prepared.wedges == control.prepared.wedges)
            case "curve":
                let tie = try #require(actual.source.notes.first?.ties.first { $0.sourceElement == .notation })
                let slur = try #require(actual.source.notes.first?.slurs.first)
                native = tie.appearance.line
                let tieEndpoint = try #require(actual.projection.curvePairing.spans.first { $0.kind == .tie }?.endpoints.first)
                mapped = tieEndpoint.appearance.line
                #expect(actual.projection.curvePairing.spans
                    == MusicXMLCurvePairing(notes: actual.source.notes).spans.map(MusicXMLCoreMapping.curveSpan))
                #expect(slur.appearance.line.lineType.map(MusicXMLCoreMapping.lineType) == expected)
                #expect(actual.layout.ties.count == 1 && actual.layout.slurs.count == 1)
                #expect(actual.layout.ties.allSatisfy { $0.appearance.line.lineType == effective })
                #expect(actual.layout.slurs.allSatisfy { $0.appearance.line.lineType == effective })
                #expect(actual.layout.ties == control.layout.ties && actual.layout.slurs == control.layout.slurs)
            default:
                let endpoint = actual.source.directionLineEndpoints[1]
                let core = try #require(actual.projection.directionLinePairing.performedSpans.first?.endpoints[1])
                native = endpoint.content.style
                mapped = core.appearance
                #expect(core == MusicXMLCoreMapping.directionLineEndpoint(endpoint, displayStaff: 1))
                #expect(actual.prepared.directionLines.count == 2)
                #expect(actual.prepared.directionLines.first?.appearance.lineType == .solid)
                #expect(actual.prepared.directionLines.last?.appearance.lineType == effective)
                #expect(actual.prepared.directionLines.allSatisfy { $0.body.map { $0.start.x < $0.end.x } == true })
                #expect(actual.prepared.directionLines.map(\.body) == control.prepared.directionLines.map(\.body))
                #expect(actual.prepared.directionLines.map(\.appearance) == control.prepared.directionLines.map(\.appearance))
            }
            #expect(native.style.sourceAttributes.sourceValue(for: "line-type") == token)
            #expect(native.lineType.map(MusicXMLCoreMapping.lineType) == expected)
            #expect(mapped.lineType == expected)
            #expect(mapped.declaredFields.contains(.lineType) == (token != nil))
            #expect(mapped.dashLength == 6.25 && mapped.spaceLength == 4.75)
            #expect(actual.source.source?.originalData == Data(xml(token).utf8))
            #expect(actual.source.notes.map(\.sourceID) == control.source.notes.map(\.sourceID))
            #expect(actual.plan.noteEvents == control.plan.noteEvents)
            #expect(try actual.ink().hash == control.ink().hash)
        }
    }

    @Test(arguments: ["words", "rehearsal", "lyric", "display-text"])
    func p2BoundaryHorizontalPresenceReachesActualTextConsumers(_ entry: String) async throws {
        try PianoNotationFont.register()
        let cases: [(String?, ScoreHorizontalAlignment?)] = [
            (nil, nil), ("", nil), ("UNKNOWN", nil),
            ("left", .left), ("center", .center), ("right", .right)
        ]
        func xml(_ token: String?) -> String {
            let local = token.map { " halign=\"\($0)\"" } ?? ""
            let style = "justify=\"right\" rotation=\"27\" default-x=\"20\"\(local)"
            let text = "Long line&#10;short"
            let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff>"
            let content: String
            switch entry {
            case "words", "rehearsal":
                content = "<direction><direction-type><\(entry) \(style)>\(text)</\(entry)></direction-type><staff>1</staff></direction>" + note + "</note>"
            case "lyric":
                content = note + "<lyric number=\"1\"><text \(style)>\(text)</text></lyric></note>"
            default:
                content = "<print><part-name-display><display-text \(style)>\(text)</display-text></part-name-display></print>" + note + "</note>"
            }
            return boundaryDocument(["<attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>" + content])
        }
        for (token, typed) in cases {
            let pointConsumer = entry == "words" || entry == "rehearsal"
            let expected: ScoreHorizontalAlignment = typed ?? (token == nil ? .right : pointConsumer ? .left : .center)
            let actual = try BoundarySnapshot(xml(token))
            let control = try BoundarySnapshot(xml(expected.rawValue))
            #expect(actual.plan.noteEvents == control.plan.noteEvents)
            let native: MusicXMLStyle
            let mapped: ScoreWrittenStyle
            switch entry {
            case "words", "rehearsal":
                let pairing = MusicXMLDirectionLinePairing(source: actual.source.directionLineEndpoints,
                    performed: actual.source.directionLineEndpoints, measures: actual.source.measures)
                let event = try #require(actual.source.resolvedPointDirections(linePairing: pairing).first)
                let mark = try #require(actual.projection.marks.first { $0.writtenPoint != nil })
                #expect(mark == MusicXMLCoreMapping.pointMark(event, displayStaff: 1,
                    sourceLocation: MusicXMLCoreMapping.sourceLocation(actual.source.measures.first {
                        $0.sourceMeasureID == event.declaration.sourceID.measureID
                    }?.occurrenceID, event.declaration.sourceReference)))
                native = event.declaration.content.style
                mapped = try #require(mark.writtenPoint?.style)
                let ink = try #require(actual.layout.marks.first { $0.pointInk != nil }?.pointInk)
                let expectedInk = try #require(control.layout.marks.first { $0.pointInk != nil }?.pointInk)
                #expect(!ink.path.isEmpty && ink.path == expectedInk.path)
                #expect(ink.bounds == expectedInk.bounds && ink.coloredRuns == expectedInk.coloredRuns)
            case "lyric":
                let lyric = try #require(actual.source.notes.first?.appearance.lyrics.first)
                let mappedLyric = try #require(actual.projection.sourceNotes.first?.appearance.lyrics.first)
                #expect(mappedLyric == MusicXMLCoreMapping.lyric(lyric))
                native = try #require(lyric.components.first { $0.kind == .text }?.style)
                mapped = try #require(mappedLyric.components.first { $0.kind == .text }?.style)
                #expect(actual.prepared.lyrics.labels.count == 1)
                let label = try #require(actual.prepared.lyrics.labels.first)
                #expect(label.runs.contains { !$0.path.isEmpty })
                #expect(label == control.prepared.lyrics.labels.first)
            default:
                let measure = try #require(actual.source.measures.first)
                let name = try #require(actual.source.resolvedPrintLayout(primaryPartID: "P1")
                    .measures[measure.sourceMeasureID]?.partLabels.first?.name)
                let mappedName = try #require(actual.projection.printLayout
                    .measure(MusicXMLCoreMapping.measureID(measure.sourceMeasureID)).partLabels.first?.name)
                #expect(mappedName == MusicXMLCoreMapping.nameDisplay(name))
                native = try #require(name.runs.first?.style)
                mapped = try #require(mappedName.runs.first?.style)
                let run = try #require(mappedName.runs.first)
                var explicit = mapped
                explicit.horizontalAlignment = expected
                let ink = GrandStaffWrittenTextInk.measure(run.text, attributes: mapped,
                    referenceEmStaffSpaces: 0.85, metrics: actual.prepared.metrics)
                let expectedInk = GrandStaffWrittenTextInk.measure(run.text, attributes: explicit,
                    referenceEmStaffSpaces: 0.85, metrics: actual.prepared.metrics)
                #expect(!ink.path.isEmpty && ink == expectedInk)
            }
            #expect(native.sourceAttributes.sourceValue(for: "halign") == token)
            #expect(mapped == MusicXMLCoreMapping.style(native))
            #expect(mapped.horizontalAlignment == typed && mapped.justification == .right)
            #expect(mapped.declaredFields.contains(.horizontalAlignment) == (token != nil))
            if entry == "display-text" {
                let actualBuffers = try await boundaryPaperBuffers(actual)
                let controlBuffers = try await boundaryPaperBuffers(control)
                #expect(actualBuffers == controlBuffers, "\(entry) halign=\(String(describing: token)): \(boundaryPaperDifference(actualBuffers, controlBuffers))")
            } else {
                #expect(try actual.ink().hash == control.ink().hash)
            }
        }
    }

    @Test(arguments: ["halign", "valign"])
    func p2BoundaryMeasureNumberingPresenceReachesActualPaper(_ attribute: String) async throws {
        try PianoNotationFont.register()
        let cases: [(String?, String)] = attribute == "halign"
            ? [(nil, "left"), ("", "center"), ("UNKNOWN", "center"),
               ("left", "left"), ("center", "center"), ("right", "right")]
            : [(nil, "bottom"), ("", "middle"), ("UNKNOWN", "middle"),
               ("top", "top"), ("middle", "middle"), ("bottom", "bottom"), ("baseline", "baseline")]
        func xml(_ token: String?) -> String {
            let local = token.map { " \(attribute)=\"\($0)\"" } ?? ""
            let other = attribute == "halign" ? "valign=\"middle\"" : "halign=\"center\""
            return boundaryDocument(["""
                <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
                <print><measure-numbering \(other)\(local)>measure</measure-numbering></print>
                <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>
                """])
        }
        for (token, explicit) in cases {
            let actual = try BoundarySnapshot(xml(token)), control = try BoundarySnapshot(xml(explicit))
            let measure = try #require(actual.source.measures.first)
            let native = try #require(actual.source.resolvedPrintLayout(primaryPartID: "P1")
                .measures[measure.sourceMeasureID]?.numbering?.value.style)
            let mapped = try #require(actual.projection.printLayout
                .measure(MusicXMLCoreMapping.measureID(measure.sourceMeasureID)).numbering?.style)
            #expect(native.sourceAttributes.sourceValue(for: attribute) == token)
            #expect(mapped == MusicXMLCoreMapping.style(native))
            #expect(mapped.declaredFields.contains(attribute == "halign" ? .horizontalAlignment : .verticalAlignment)
                == (token != nil))
            if token == nil || token == "" || token == "UNKNOWN" {
                if attribute == "halign" { #expect(mapped.horizontalAlignment == nil) }
                else { #expect(mapped.verticalAlignment == nil) }
            }
            #expect(actual.plan.noteEvents == control.plan.noteEvents)
            let actualBuffers = try await boundaryPaperBuffers(actual)
            let controlBuffers = try await boundaryPaperBuffers(control)
            #expect(actualBuffers == controlBuffers, "measure numbering \(attribute)=\(String(describing: token)): \(boundaryPaperDifference(actualBuffers, controlBuffers))")
        }
    }

    @Test(arguments: ["pedal", "octave-shift", "dashes"])
    func p2BoundaryDirectionPlacementPresenceReachesActualSegments(_ family: String) throws {
        try PianoNotationFont.register()
        let cases: [(String?, ScorePlacement?)] = [
            (nil, nil), ("", nil), ("UNKNOWN", nil), ("above", .above), ("below", .below)
        ]
        func xml(_ token: String?) -> String {
            let placement = token.map { " placement=\"\($0)\"" } ?? ""
            let start = family == "octave-shift" ? "up" : "start"
            let style = family == "pedal" ? " line=\"yes\" sign=\"no\"" : " size=\"8\""
            let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><staff>1</staff></note>"
            return boundaryDocument(["""
                <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
                <direction\(placement)><direction-type><\(family) type="\(start)" number="1"\(style)/></direction-type><staff>1</staff></direction>
                \(note)
                <direction\(placement)><direction-type><\(family) type="stop" number="1"\(style)/></direction-type><staff>1</staff></direction>
                \(note)
                """])
        }
        for (token, typed) in cases {
            let below = typed == .below || (token == nil && family != "dashes")
            let actual = try BoundarySnapshot(xml(token)), control = try BoundarySnapshot(xml(below ? "below" : "above"))
            let native = try #require(actual.source.directionLineEndpoints.first)
            let mapped = try #require(actual.projection.directionLinePairing.performedSpans.first?.endpoints.first)
            #expect(mapped == MusicXMLCoreMapping.directionLineEndpoint(native, displayStaff: 1))
            #expect(native.hasPlacement == (token != nil))
            #expect(mapped.appearance.style.placement == typed)
            #expect(mapped.appearance.style.declaredFields.contains(.placement) == (token != nil))
            #expect(actual.prepared.directionLines.count == 1)
            let segment = try #require(actual.prepared.directionLines.first)
            let expected = try #require(control.prepared.directionLines.first)
            let body = try #require(segment.body)
            #expect(body.start.x < body.end.x)
            #expect(segment.body == expected.body && segment.decorations == expected.decorations)
            #expect(segment.appearance == expected.appearance)
            if family != "octave-shift" {
                #expect(body.start.y == (below ? 6.2 : -4.2))
            } else {
                // The actual octave label supplies its anchor; the cap still consumes the line placement.
                #expect(!actual.layout.marks.isEmpty)
                #expect(segment.decorations.map(\.kind) == [.jog([below ? -0.8 : 0.8])])
            }
            #expect(actual.plan.noteEvents == control.plan.noteEvents)
            #expect(try actual.ink().hash == control.ink().hash)
        }
    }
}
