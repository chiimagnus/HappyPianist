import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing
import SwiftUI

private enum EditorialSpanFamily: String, CaseIterable, Sendable {
    case tie, slur, tuplet, glissando, slide, wavyLine
    case singleTremolo, unmeasuredTremolo, doubleTremolo, arpeggio, nonArpeggiate
}

private enum EditorialSpanStyle: String, CaseIterable, Sendable {
    case ordinary, full, parentheses, brackets, both, cue, graceCue, large

    var attributes: String {
        switch self {
        case .ordinary: ""
        case .full: " size=\"full\" parentheses=\"no\" bracket=\"no\""
        case .parentheses: " parentheses=\"yes\""
        case .brackets: " bracket=\"yes\""
        case .both: " parentheses=\"yes\" bracket=\"yes\""
        case .cue: " size=\"cue\""
        case .graceCue: " size=\"grace-cue\""
        case .large: " size=\"large\""
        }
    }
}

private func editorialSpanFixture(_ family: EditorialSpanFamily, style: EditorialSpanStyle,
                                  timewise: Bool, reference: Bool, endStyle: EditorialSpanStyle? = nil,
                                  hidden: Bool = false, crossStaff: Bool = false) -> String {
    func note(_ step: String, chord: Bool = false, notation: String = "",
              ending: Bool = false, staff: Int = 1) -> String {
        let appearance = ending ? endStyle ?? style : style
        let visibility = hidden ? " print-object=\"no\"" : ""
        let notations = notation.isEmpty ? "" :
            "<notations\(visibility)><level reference=\"\(reference ? "yes" : "no")\"\(appearance.attributes)>Edition</level>\(notation)</notations>"
        return "<note>\(chord ? "<chord/>" : "")<pitch><step>\(step)</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>\(staff)</staff>\(notations)</note>"
    }
    let otherStaff = crossStaff ? 2 : 1
    func endpoints(_ tag: String, color: Bool = true, ornaments: Bool = false) -> (String, String) {
        func endpoint(_ role: String) -> String {
            let raw = "<\(tag) type=\"\(role)\" number=\"1\"\(color ? " color=\"#FF0000\"" : "")/>"
            return ornaments ? "<ornaments>\(raw)</ornaments>" : raw
        }
        return (endpoint("start"), endpoint("stop"))
    }
    let first: String
    let second: String
    switch family {
    case .tie:
        let pair = endpoints("tied")
        first = note("E", notation: pair.0); second = note("E", notation: pair.1, ending: true, staff: otherStaff)
    case .slur, .glissando, .slide, .wavyLine:
        let pair = endpoints(family == .wavyLine ? "wavy-line" : family.rawValue, ornaments: family == .wavyLine)
        first = note("C", notation: pair.0); second = note("G", notation: pair.1, ending: true, staff: otherStaff)
    case .tuplet:
        first = note("C", notation: "<tuplet type=\"start\" bracket=\"yes\"><tuplet-actual><tuplet-number color=\"#FF0000\">3</tuplet-number></tuplet-actual></tuplet>")
        second = note("G", notation: "<tuplet type=\"stop\"/>", ending: true, staff: otherStaff)
    case .singleTremolo:
        first = note("C", notation: "<ornaments><tremolo type=\"single\">3</tremolo></ornaments>")
        second = note("G")
    case .unmeasuredTremolo:
        first = note("C", notation: "<ornaments><tremolo type=\"unmeasured\" smufl=\"buzzRoll\">0</tremolo></ornaments>")
        second = note("G")
    case .doubleTremolo:
        first = note("C", notation: "<ornaments><tremolo type=\"start\">3</tremolo></ornaments>")
        second = note("G", notation: "<ornaments><tremolo type=\"stop\">3</tremolo></ornaments>", ending: true, staff: otherStaff)
    case .arpeggio:
        first = note("C", notation: "<arpeggiate number=\"1\" direction=\"up\" color=\"#FF0000\"/>", staff: otherStaff)
            + note("G", chord: true, notation: "<arpeggiate number=\"1\" direction=\"up\" color=\"#FF0000\"/>", ending: true)
        second = note("F")
    case .nonArpeggiate:
        first = note("C", notation: "<non-arpeggiate type=\"bottom\" number=\"1\" color=\"#FF0000\"/>", staff: otherStaff)
            + note("G", chord: true, notation: "<non-arpeggiate type=\"top\" number=\"1\" color=\"#FF0000\"/>", ending: true)
        second = note("F")
    }
    let attributes = "<attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
    let content = attributes + first + second + note("A") + note("B")
    let root = timewise ? "score-timewise" : "score-partwise"
    let body = timewise ? "<measure number=\"1\"><part id=\"P1\">\(content)</part></measure>" : "<part id=\"P1\"><measure number=\"1\">\(content)</measure></part>"
    return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(body)</\(root)>"
}

@MainActor
private struct EditorialSpanSnapshot {
    let plan: ScorePerformancePlan
    let presentation: GrandStaffNotationPresentation
    let raster: NotationRasterInk
    let paper: Data
    let paperWidth: Int
    let paperHeight: Int
    let paperRowBytes: Int

    init(family: EditorialSpanFamily, style: EditorialSpanStyle, timewise: Bool, reference: Bool,
         endStyle: EditorialSpanStyle? = nil, hidden: Bool = false, crossStaff: Bool = false) async throws {
        let xml = editorialSpanFixture(family, style: style, timewise: timewise, reference: reference,
            endStyle: endStyle, hidden: hidden, crossStaff: crossStaff)
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        plan = makeTestScorePerformancePlan(from: score)
        let projection = try ScoreNotationProjection(sourceScore: score)
            .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
        let timeline = try MusicXMLCoreMapping.attributeTimeline(score)
        let prepared = GrandStaffNotationLayoutService().prepare(input: .init(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure)))
        presentation = GrandStaffNotationPresentationViewModel().makePresentation(
            size: .init(width: 2000, height: 950), lineSpacing: 16, prepared: prepared, overlay: .empty,
            context: .init(attributeTimeline: timeline, atTick: 0), focusedHand: nil, scrollTick: 0)
        raster = try notationRasterInk(presentation)
        let pages = try await GrandStaffScorePaperRenderer.openingPages(projection: projection,
            measureSpans: score.measures.map(MusicXMLCoreMapping.measure), attributeTimeline: timeline, title: "Editorial spans",
            composer: "", size: .init(width: 1000, height: 1300), maximumPages: 1)
        let image = try #require(pages.first)
        paper = try #require(image.dataProvider?.data) as Data
        paperWidth = image.width
        paperHeight = image.height
        paperRowBytes = image.bytesPerRow
    }

    // Assert the actual prepared geometry and enclosing paths, not merely
    // that an unrelated layout shift produces a different raster hash.
    func measuredStyle(_ family: EditorialSpanFamily) throws -> (scale: Double, enclosures: [Path]) {
        let layout = presentation.notationLayout
        let metrics = presentation.viewportLayout.engravingMetrics
        switch family {
        case .tie:
            let a = try #require(layout.ties.first).appearance
            return (a.editorialScale, [a.leadingEnclosure, a.trailingEnclosure])
        case .slur:
            let a = try #require(layout.slurs.first).appearance
            return (a.editorialScale, [a.leadingEnclosure, a.trailingEnclosure])
        case .tuplet:
            let display = try #require(layout.tuplets.first).display
            let enclosures = display.editorial.enclosures.isEmpty ? []
                : [try #require(display.label?.runs.last).path]
            return (display.editorial.scale, enclosures)
        case .glissando, .slide, .wavyLine:
            let line = try #require(layout.noteLines.first)
            if let wave = line.wave {
                #expect(abs(wave.fontScale / metrics.musicSizeRatio - line.editorialScale) < 0.000001)
            }
            return (line.editorialScale, [line.leadingEnclosure, line.trailingEnclosure])
        case .singleTremolo, .unmeasuredTremolo:
            let chord = try #require(layout.chords.first { !$0.singleTremolos.isEmpty })
            let ink = GrandStaffSingleTremoloEngraving(signs: chord.singleTremolos, metrics: metrics)
            let scale = try #require(ink.glyphs.first).scale
            #expect(ink.glyphs.allSatisfy { $0.scale == scale })
            return (scale, ink.runs.map(\.enclosure))
        case .doubleTremolo:
            let span = try #require(layout.doubleTremolos.first)
            return (span.scale / metrics.musicSizeRatio, [span.leadingEnclosure, span.trailingEnclosure])
        case .arpeggio:
            let mark = try #require(layout.marks.compactMap(\.arpeggioInk).first)
            let geometry = try #require(mark.geometry(staffBottom: { Double($0 - 1) * 8 }))
            return (geometry.scale / metrics.musicSizeRatio, [geometry.enclosure])
        case .nonArpeggiate:
            let mark = try #require(layout.marks.compactMap(\.nonArpeggiateInk).first)
            let geometry = try #require(mark.geometry(staffBottom: { Double($0 - 1) * 8 }, collisionLevel: 0))
            return (geometry.lineWidth / GrandStaffNonArpeggiateInk.lineWidth, [geometry.enclosure])
        }
    }

    func visibleCount(_ family: EditorialSpanFamily) -> Int {
        let layout = presentation.notationLayout
        switch family {
        case .tie: return layout.ties.count
        case .slur: return layout.slurs.count
        case .tuplet: return layout.tuplets.count
        case .glissando, .slide, .wavyLine: return layout.noteLines.count
        case .singleTremolo, .unmeasuredTremolo: return layout.chords.flatMap(\.singleTremolos).count
        case .doubleTremolo: return layout.doubleTremolos.count
        case .arpeggio: return layout.marks.filter { $0.arpeggioInk != nil }.count
        case .nonArpeggiate: return layout.marks.filter { $0.nonArpeggiateInk != nil }.count
        }
    }
}

@MainActor
@Test(arguments: EditorialSpanFamily.allCases, [false, true])
private func editorialSpanStylesReachNativeInk(family: EditorialSpanFamily, timewise: Bool) async throws {
    for reference in [false, true] {
        let base = try await EditorialSpanSnapshot(family: family, style: .ordinary, timewise: timewise, reference: reference)
        #expect(base.visibleCount(family) == 1)
        var hashes: Set<String> = [base.raster.hash]
        for style in EditorialSpanStyle.allCases where style != .ordinary {
            let value = try await EditorialSpanSnapshot(family: family, style: style, timewise: timewise, reference: reference)
            #expect(value.visibleCount(family) == base.visibleCount(family))
            #expect(value.plan.noteEvents == base.plan.noteEvents)
            #expect(value.plan.tempoEvents == base.plan.tempoEvents)
            #expect(value.plan.controllerEvents == base.plan.controllerEvents)
            let measured = try value.measuredStyle(family)
            let metrics = value.presentation.viewportLayout.engravingMetrics
            let expectedScale: Double = switch style {
            case .cue: metrics.noteSizeRatio(.cue)
            case .graceCue: metrics.noteSizeRatio(.graceCue)
            case .large: metrics.noteSizeRatio(.large)
            default: 1
            }
            #expect(abs(measured.scale - expectedScale) < 0.000001)
            let paths = measured.enclosures.filter { !$0.isEmpty }
            switch style {
            case .parentheses, .brackets, .both:
                #expect(!paths.isEmpty)
                #expect(paths.allSatisfy { $0.boundingRect.width > 0 && $0.boundingRect.height > 0 })
            default:
                #expect(paths.isEmpty)
            }
            if style == .full {
                #expect(value.raster.hash == base.raster.hash, "Explicit full/no must not create extra notation")
                #expect(value.paper == base.paper)
            } else {
                #expect(hashes.insert(value.raster.hash).inserted, "Distinct \(family.rawValue) \(style.rawValue) style must change native ink")
                #expect(value.paper != base.paper, "Paper must show \(family.rawValue) \(style.rawValue)")
            }
        }
    }
}


@MainActor
@Test
private func identicalHiddenSpanPaperRendersMatchExactly() async throws {
    for family in [EditorialSpanFamily.tie, .slur, .glissando] {
        let first = try await EditorialSpanSnapshot(family: family, style: .ordinary,
            timewise: false, reference: false, hidden: true)
        #expect(first.paperWidth == 2_000 && first.paperHeight == 2_600)
        #expect(first.paperRowBytes == 8_000)
        for style in [EditorialSpanStyle.ordinary, .both, .ordinary] {
            let next = try await EditorialSpanSnapshot(family: family, style: style,
                timewise: false, reference: false, hidden: true)
            #expect(first.raster.hash == next.raster.hash)
            #expect(first.paperWidth == next.paperWidth && first.paperHeight == next.paperHeight)
            #expect(first.paperRowBytes == next.paperRowBytes)
            #expect(first.paper == next.paper)
        }
    }
}

@MainActor
@Test(arguments: EditorialSpanFamily.allCases, [false, true])
private func editorialSpanHiddenAndCrossStaffInk(family: EditorialSpanFamily, timewise: Bool) async throws {
    for reference in [false, true] {
        let hidden = try await EditorialSpanSnapshot(family: family, style: .ordinary, timewise: timewise,
            reference: reference, hidden: true)
        let hiddenStyled = try await EditorialSpanSnapshot(family: family, style: .both, timewise: timewise,
            reference: reference, hidden: true)
        #expect(hidden.visibleCount(family) == 0)
        #expect(hiddenStyled.visibleCount(family) == 0)
        #expect(hiddenStyled.raster.hash == hidden.raster.hash)
        #expect(hiddenStyled.paper == hidden.paper)
        #expect(hiddenStyled.plan.noteEvents == hidden.plan.noteEvents)
        if family == .singleTremolo || family == .unmeasuredTremolo { continue }
        let cross = try await EditorialSpanSnapshot(family: family, style: .ordinary, timewise: timewise,
            reference: reference, crossStaff: true)
        let styled = try await EditorialSpanSnapshot(family: family, style: .ordinary, timewise: timewise,
            reference: reference, endStyle: .both, crossStaff: true)
        #expect(cross.visibleCount(family) == 1)
        #expect(styled.visibleCount(family) == 1)
        #expect(styled.plan.noteEvents == cross.plan.noteEvents)
        let measured = try styled.measuredStyle(family)
        #expect(measured.scale == 1)
        #expect(measured.enclosures.contains { !$0.isEmpty })
        #expect(styled.raster.hash != cross.raster.hash)
        #expect(styled.paper != cross.paper)
    }
}

@MainActor
@Test(arguments: [EditorialSpanFamily.tie, .slur, .tuplet, .glissando, .slide, .wavyLine, .doubleTremolo],
      [false, true])
private func editorialSpanClippingRetainsOnlyTrueEndpoints(family: EditorialSpanFamily, timewise: Bool) throws {
    let xml = editorialSpanFixture(family, style: .both, timewise: timewise, reference: true)
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let projection = try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: plan, sourceScore: score, performedScore: score)
    let service = GrandStaffNotationLayoutService()
    let prepared = service.prepare(input: .init(projection: projection, measureSpans: score.measures.map(MusicXMLCoreMapping.measure)))
    let notes = projection.performedOccurrences.sorted { $0.writtenOnTick < $1.writtenOnTick }
    let first = try #require(notes.first).writtenOnTick
    let next = try #require(notes.first { $0.writtenOnTick > first }).writtenOnTick
    let midpoint = (first + next) / 2
    let following = try #require(notes.first { $0.writtenOnTick > next }).writtenOnTick
    #expect(first < midpoint && midpoint < next && next < following)
    let wide = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 240, scrollTick: 0)
    let leading = service.makeLayout(prepared: prepared,
        overlay: .init(activeEventIDs: [], activeTickRange: first..<midpoint),
        viewportWidthStaffSpaces: 240, scrollTick: 0)
    let trailing = service.makeLayout(prepared: prepared,
        overlay: .init(activeEventIDs: [], activeTickRange: midpoint..<following),
        viewportWidthStaffSpaces: 240, scrollTick: Double(midpoint))
    switch family {
    case .tie:
        let full = try #require(wide.ties.first), a = try #require(leading.ties.first), b = try #require(trailing.ties.first)
        #expect(a.id == full.id && b.id == full.id)
        #expect(!full.appearance.leadingEnclosure.isEmpty && !full.appearance.trailingEnclosure.isEmpty)
        #expect(!a.continuesFromPrevious && a.continuesToNext)
        #expect(b.continuesFromPrevious && !b.continuesToNext)
    case .slur:
        let full = try #require(wide.slurs.first), a = try #require(leading.slurs.first), b = try #require(trailing.slurs.first)
        #expect(a.id == full.id && b.id == full.id)
        #expect(!full.appearance.leadingEnclosure.isEmpty && !full.appearance.trailingEnclosure.isEmpty)
        #expect(!a.continuesFromPrevious && a.continuesToNext)
        #expect(b.continuesFromPrevious && !b.continuesToNext)
    case .tuplet:
        let full = try #require(wide.tuplets.first), a = try #require(leading.tuplets.first), b = try #require(trailing.tuplets.first)
        #expect(a.id == full.id && b.id == full.id)
        #expect(a.display == full.display && b.display == full.display)
        #expect(!a.continuesFromPrevious && a.continuesToNext)
        #expect(b.continuesFromPrevious && !b.continuesToNext)
    case .glissando, .slide, .wavyLine:
        let full = try #require(wide.noteLines.first), a = try #require(leading.noteLines.first), b = try #require(trailing.noteLines.first)
        #expect(a.startIdentity == full.startIdentity && b.endIdentity == full.endIdentity)
        #expect(a.leadingEnclosure == full.leadingEnclosure && a.trailingEnclosure.isEmpty)
        #expect(b.leadingEnclosure.isEmpty && b.trailingEnclosure == full.trailingEnclosure)
        #expect(a.phase == 0 && b.phase > 0 && a.sourceWidth == b.sourceWidth)
        if family == .wavyLine {
            // A wavy-line endpoint follows the stop note's right ink edge.
            // Including its onset alone does not make the graphical endpoint visible.
            let cut = service.makeLayout(prepared: prepared,
                overlay: .init(activeEventIDs: [], activeTickRange: midpoint..<(next + 1)),
                viewportWidthStaffSpaces: 240, scrollTick: Double(midpoint))
            let piece = try #require(cut.noteLines.first)
            #expect(piece.startIdentity == full.startIdentity && piece.endIdentity == full.endIdentity)
            #expect(piece.leadingEnclosure.isEmpty && piece.trailingEnclosure.isEmpty)
            #expect(piece.end.x - piece.start.x + piece.phase < full.sourceWidth)
        }
    case .doubleTremolo:
        let full = try #require(wide.doubleTremolos.first), a = try #require(leading.doubleTremolos.first), b = try #require(trailing.doubleTremolos.first)
        #expect(a.occurrence == full.occurrence && b.occurrence == full.occurrence)
        #expect(a.leadingEnclosure == full.leadingEnclosure && a.trailingEnclosure.isEmpty)
        #expect(b.leadingEnclosure.isEmpty && b.trailingEnclosure == full.trailingEnclosure)
        #expect(a.scale == full.scale && b.scale == full.scale)
    default: Issue.record("Unexpected non-span fixture")
    }
}
