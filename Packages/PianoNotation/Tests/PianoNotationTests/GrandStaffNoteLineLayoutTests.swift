import MusicCore
import SwiftUI
@testable import PianoNotation
import Testing

@Test func everyWrittenLineGlyphHasItsExactMeasuredFontAdvance() throws {
    let metrics = GrandStaffEngravingMetrics()
    let glyphs = ScoreNoteLineGlyph.allCases
    #expect(glyphs.count == 84)
    var codepoints = Set<UInt32>()
    for glyph in glyphs {
        let token = try #require(GrandStaffGlyphToken(rawValue: glyph.rawValue))
        let ink = try #require(metrics.lineGlyphMetrics(for: token))
        #expect(codepoints.insert(token.smuflCodePoint).inserted)
        #expect(ink.advance > 0 && ink.bounds.width > 0 && ink.bounds.height > 0)
        #expect(metrics.bounds(for: token) == ink.bounds)
        #expect(ink.bounds.minX.isFinite && ink.bounds.maxX.isFinite)
        #expect(ink.bounds.minY.isFinite && ink.bounds.maxY.isFinite)
    }
    #expect(codepoints == Set(0xEAA0...0xEAF3))
}

@Test func noteLineClippingKeepsSourcePhaseCrossStaffSlopeAndSingleTextAnchor() throws {
    let source = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: 0)
    let end = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
        sourceMeasureNumberToken: "1", staff: 2, voice: 1, sourceOrdinal: 1)
    let startID = ScoreNotationSourceID(sourceNoteID: source, sourceOrdinal: 0)
    let endID = ScoreNotationSourceID(sourceNoteID: end, sourceOrdinal: 0)
    let segment = GrandStaffNoteLineSegment(kind: .slide,
        startIdentity: .note(source: startID, visit: .init(sourceID: source, occurrenceIndex: 1)),
        endIdentity: .note(source: endID, visit: .init(sourceID: end, occurrenceIndex: 1)),
        startTick: 0, endTick: 960,
        start: .init(x: 10, staffAnchor: .init(1), y: 3), end: .init(x: 30, staffAnchor: .init(2), y: 1),
        appearance: .init(lineType: .dashed, dashLength: 0.8, spaceLength: 0.4, argb: 0xFF123456),
        wave: nil, label: .init(text: "slide", path: Path(GrandStaffWrittenTextInk.measure(
            "slide", attributes: .init(fontStyle: .italic), referenceEmStaffSpaces: 0.85).path)),
        sourceWidth: 20, phase: 0)
    let left = try #require(segment.clipped(lower: 12, upper: 20, origin: 12))
    let right = try #require(segment.clipped(lower: 20, upper: 28, origin: 20))
    #expect(left.start.x == 0 && left.end.x == 8 && left.phase == 2)
    #expect(right.start.x == 0 && right.end.x == 8 && right.phase == 10)
    #expect(abs(Double(left.start.staffAnchor.y { $0.staff == 1 ? 0 : 1 }) - 0.1) < 1e-9)
    #expect(left.end.staffAnchor == right.start.staffAnchor)
    #expect(left.end.y == right.start.y)
    #expect(left.labelFraction == nil)
    #expect(right.labelFraction == 0)
    #expect(left.startIdentity == right.startIdentity && left.endIdentity == right.endIdentity)
    #expect(left.appearance == segment.appearance && right.appearance == segment.appearance)
    #expect(left.label == segment.label && right.label == segment.label)
    #expect(segment.clipped(lower: 30, upper: 40, origin: 30) == nil)
    #expect(segment.clipped(lower: 0, upper: 10, origin: 0) == nil)
}

private func preparedNoteLine(_ styles: [ScoreWrittenStyle],
                              boundaryStyle: ScoreWrittenStyle? = nil) -> [GrandStaffNoteLineSegment] {
    let notes = (0..<2).map { index in
        let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
            sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: index)
        return ScoreNotationProjection.SourceNote(id: id, chordID: id, writtenOnTick: index * 960,
            writtenDurationTicks: 960, writtenPitch: .init(step: "C", octave: 4),
            writtenRhythm: .init(noteType: .quarter))
    }
    let endpoints = notes.enumerated().map { index, note in
        ScoreNoteLinePairing.Endpoint(sourceNoteID: note.id, notation: .init(
            sourceID: .init(sourceNoteID: note.id, sourceOrdinal: 0), kind: .other,
            lineAppearance: .init(style: styles[index]), noteLineKind: .wavyLine),
            tick: note.writtenOnTick)
    }
    let boundaries: [ScoreBarlineLineContinuation] = boundaryStyle.map { style in [
        .init(measureOccurrenceID: .init(sourceMeasureID: .init(partID: "P1", sourceMeasureIndex: 0),
            occurrenceIndex: 0), barlineOrdinal: 0, elementOrdinal: 0, tick: 480,
            displayStaff: nil, appearance: .init(style: style))
    ] } ?? []
    let projection = ScoreNotationProjection(sourceNotes: notes,
        noteLineSpans: [.init(kind: .wavyLine, endpoints: endpoints, barlineContinuations: boundaries)],
        performedBarlineContinuations: boundaries)
    let anchors = Dictionary(uniqueKeysWithValues: notes.enumerated().map { index, note in
        (ScoreNoteOccurrenceID(sourceID: note.id, occurrenceIndex: 0),
         GrandStaffNoteLineLayout.Anchor(tick: note.writtenOnTick, staff: 1, staffStep: index * 12))
    })
    let spacing = GrandStaffHorizontalSpacingService.Layout(rhythmicPositionsByTick: [0: 0, 960: 20],
        barlinePositionsByTick: [480: 10], attributePositionsByTick: [:],
        rhythmicAnchors: [.init(tick: 0, position: 0), .init(tick: 960, position: 20)])
    return GrandStaffNoteLineLayout.prepare(pairing: projection.noteLinePairing, anchors: anchors,
        items: [], marks: [], spacing: spacing)
}

@Test func noteLineUnknownPlacementsPreserveInheritanceAndDistinctGroups() throws {
    for last: ScorePlacement? in [nil, .unsupported("first"), .unsupported("other"), .unsupported("")] {
        let result = preparedNoteLine([.init(placement: .unsupported("first")), .init(placement: last)])
        let segment = try #require(result.first)
        #expect(result.count == 1)
        let same = last == nil || last == .unsupported("first")
        #expect((segment.start.y == segment.end.y) == same)
    }
    let unknown = try #require(preparedNoteLine([
        .init(placement: .below), .init(placement: .unsupported("side"))
    ]).first)
    #expect(unknown.start.y > 4 && unknown.end.y < 0)
    let boundary = preparedNoteLine([.init(placement: .below), .init()],
        boundaryStyle: .init(placement: .unsupported("side")))
    #expect(boundary.count == 2)
    #expect(boundary.first?.start.y ?? 0 > 4)
    #expect(boundary.first?.end.y ?? 0 < 0)
    #expect(boundary.last?.end.y ?? 0 < 0)
}

@Test func noteLineExplicitUnusableVerticalDeclarationKeepsIndividualAnchors() throws {
    let automatic = try #require(preparedNoteLine([.init(), .init()]).first)
    #expect(automatic.start.y == automatic.end.y)
    for field: ScoreWrittenStyle.Field in [.defaultY, .relativeY] {
        let note = try #require(preparedNoteLine([.init(), .init(declaredFields: [field])]).first)
        #expect(note.start.y != note.end.y)
        let boundary = preparedNoteLine([.init(), .init()], boundaryStyle: .init(declaredFields: [field]))
        #expect(boundary.count == 2)
        #expect(boundary.first?.start.y != boundary.last?.end.y)
    }
}
