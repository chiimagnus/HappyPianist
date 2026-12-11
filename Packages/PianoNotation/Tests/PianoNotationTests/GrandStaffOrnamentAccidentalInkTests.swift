import MusicCore
@testable import PianoNotation
import Testing

@Test func ornamentAccidentalInkUsesSharedBoundsForEveryStandardGlyphSizeAndEnclosure() throws {
    let metrics = GrandStaffEngravingMetrics()
    let source = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
        staff: 1, voice: 1, sourceOrdinal: 0)
    let owner = ScoreNotationSourceID(sourceNoteID: source, sourceOrdinal: 0)
    func ink(_ kind: ScoreAccidentalKind, size: ScoreNoteSize?, placement: String?,
             attachment: ScoreAccidentalMarkAttachment, parentheses: Bool = false,
             brackets: Bool = false, visible: Bool = true, ordinal: Int = 1) throws -> GrandStaffAccidentalMarkInk? {
        var attrs = ["parentheses": parentheses ? "yes" : "no", "bracket": brackets ? "yes" : "no"]
        attrs["size"] = size?.rawValue
        let notation = ScorePerformanceNotation(sourceID: .init(sourceNoteID: source, sourceOrdinal: ordinal),
            kind: .accidentalMark, rawElementToken: "accidental-mark", typeToken: nil, numberToken: nil,
            placementToken: placement, textToken: kind.rawValue, attributes: attrs,
            isPrintObjectVisible: visible, accidentalMarkAttachment: attachment)
        return GrandStaffAccidentalMarkInk(try #require(notation.writtenAccidentalMark), metrics: metrics)
    }
    for kind in ScoreAccidentalKind.allCases where kind != .unsupported {
        for size in [nil] + ScoreNoteSize.writtenSizes.map(Optional.some) {
            for (parens, brackets) in [(false, false), (true, false), (false, true), (true, true)] {
                for attachment in [ScoreAccidentalMarkAttachment.note, .ornament(owner)] {
                    let mark = try #require(try ink(kind, size: size, placement: "above",
                        attachment: attachment, parentheses: parens, brackets: brackets))
                    let token = try #require(kind.glyphToken)
                    let bounds = try #require(metrics.bounds(for: token, enclosures: mark.glyphInk.enclosures))
                    #expect(mark.glyphInk.glyphName == token.rawValue)
                    #expect(mark.scale == (size.map(metrics.glyphScale) ?? (attachment == .note ? 0.72 : 0.55)))
                    #expect(mark.glyphInk.enclosures.count == (parens ? 1 : 0) + (brackets ? 1 : 0))
                    #expect(mark.bounds.width > 0 && mark.bounds.height > 0)
                    #expect(abs(mark.bounds.width - bounds.width * mark.scale) < 1e-9)
                    #expect(abs(mark.bounds.height - bounds.height * mark.scale) < 1e-9)
                    #expect(try ink(kind, size: size, placement: "above", attachment: attachment,
                        parentheses: parens, brackets: brackets, visible: false) == nil)
                    if attachment == .note {
                        let standalone = try #require(mark.standaloneMark(occurrenceID: "note", index: 0,
                            tick: 0, staff: 1, voice: 1, staffStep: 8))
                        #expect(standalone.measuredInkBounds == mark.bounds)
                        let baseline = try #require(standalone.measuredInkBaselineFromStaffBottom(metrics: metrics))
                        #expect(abs(baseline - mark.bounds.minY + 4 + metrics.markNoteGap) < 1e-9)
                    }
                }
            }
        }
    }
    let first = try #require(try ink(.sharp, size: .large, placement: "above",
        attachment: .ornament(owner), brackets: true, ordinal: 1))
    let second = try #require(try ink(.flat, size: .cue, placement: nil,
        attachment: .ornament(owner), parentheses: true, ordinal: 2))
    let third = try #require(try ink(.quarterSharp, size: .graceCue, placement: "below",
        attachment: .ornament(owner), ordinal: 3))
    for shape in ScoreOrnamentGlyph.allCases {
        let token = shape.glyphToken
        let base = try #require(metrics.bounds(for: token))
        let group = try #require(GrandStaffOrnamentInk(.init(shape: .glyph(shape)),
            accidentals: [first, second, third], metrics: metrics))
        #expect(group.accidentals.map(\.ink) == [first, second, third])
        let a = group.accidentals[0], b = group.accidentals[1], c = group.accidentals[2]
        #expect(a.x + a.ink.bounds.maxX < b.x + b.ink.bounds.minX)
        #expect(a.y + a.ink.bounds.minY > base.maxY * metrics.ordinaryMarkScale)
        #expect(b.y + b.ink.bounds.minY > base.maxY * metrics.ordinaryMarkScale)
        #expect(c.y + c.ink.bounds.maxY < base.minY * metrics.ordinaryMarkScale)
        for component in group.accidentals {
            #expect(component.x + component.ink.bounds.minX >= group.bounds.minX - 1e-9)
            #expect(component.x + component.ink.bounds.maxX <= group.bounds.maxX + 1e-9)
            #expect(component.y + component.ink.bounds.minY >= group.bounds.minY - 1e-9)
            #expect(component.y + component.ink.bounds.maxY <= group.bounds.maxY + 1e-9)
        }
        for placement in [GrandStaffNotationPlacement.above, .below] {
            let mark = GrandStaffNotationMark(id: "ornament", tick: 0, xPosition: 0.5, staffNumber: 1,
                voice: 1, kind: .ornament(group), text: nil, placement: placement, collisionLevel: 2,
                minimumStaffStep: 8, maximumStaffStep: 8)
            let baseline = try #require(mark.measuredInkBaselineFromStaffBottom(metrics: metrics))
            let gap = metrics.markNoteGap + 2 * metrics.markCollisionStride
            let noteY = -4.0
            if placement == .above {
                #expect(abs(baseline - group.bounds.minY - (noteY - gap)) < 1e-9)
            } else {
                #expect(abs(baseline - group.bounds.maxY - (noteY + gap)) < 1e-9)
            }
        }
    }
}
