import MusicCore
@testable import PianoNotation
import Testing

@Test
func compoundOrnamentStrokesJoinAtMeasuredAdvancesAndReserveTheirActualInk() throws {
    let metrics = GrandStaffEngravingMetrics()
    let directions: [ScoreWrittenOrnament.Direction?] = [nil, .above, .below]
    for inverted in [false, true] {
        for long in [false, true] {
            for approach in directions {
                for departure in directions {
                    guard approach != nil || departure != nil else { continue }
                    let shape = ScoreWrittenOrnament.Shape.compoundMordent(isInverted: inverted, isLong: long,
                        approach: approach, departure: departure)
                    let ink = try #require(GrandStaffOrnamentInk(.init(shape: shape), accidentals: [], metrics: metrics))
                    #expect(ink.glyphToken == nil)
                    #expect(ink.glyphs.filter { $0.token == .ornamentZigZagLineNoRightEnd }.count == (long ? 2 : 1))
                    #expect(ink.glyphs.filter { $0.token == .ornamentMiddleVerticalStroke }.count == (inverted ? 0 : 1))
                    if let approach {
                        #expect(ink.glyphs.first?.token == (approach == .above
                            ? .ornamentTopLeftConvexStroke : .ornamentBottomLeftConcaveStroke))
                    } else { #expect(ink.glyphs.first?.token == .ornamentZigZagLineNoRightEnd) }
                    let ending: GrandStaffGlyphToken = switch departure {
                    case .above: .ornamentTopRightConvexStroke
                    case .below: .ornamentBottomRightConcaveStroke
                    case nil: .ornamentZigZagLineWithRightEnd
                    }
                    #expect(ink.glyphs.last?.token == ending)
                    for (left, right) in zip(ink.glyphs, ink.glyphs.dropFirst()) {
                        let a = try #require(metrics.ornamentCombiningAdvance(for: left.token))
                        let b = try #require(metrics.ornamentCombiningAdvance(for: right.token))
                        #expect(abs(right.x - left.x - (a + b) * ink.scale / 2) < 1e-9)
                    }
                    for glyph in ink.glyphs {
                        let bounds = try #require(metrics.bounds(for: glyph.token))
                        #expect(glyph.x + bounds.minX * ink.scale >= ink.bounds.minX - 1e-9)
                        #expect(glyph.x + bounds.maxX * ink.scale <= ink.bounds.maxX + 1e-9)
                        #expect(bounds.minY * ink.scale >= ink.bounds.minY - 1e-9)
                        #expect(bounds.maxY * ink.scale <= ink.bounds.maxY + 1e-9)
                    }
                    #expect(ink.bounds.width > 0 && ink.bounds.height > 0)
                }
            }
        }
    }
    let turn = try #require(GrandStaffOrnamentInk(.init(shape: .glyph(.slashedTurn)), accidentals: [], metrics: metrics))
    let inverted = try #require(GrandStaffOrnamentInk(.init(shape: .invertedSlashedTurn, timing: .delayed),
        accidentals: [], metrics: metrics))
    #expect(inverted.glyphToken == nil)
    #expect(inverted.glyphs.first?.token == .ornamentTurnSlash)
    #expect(inverted.glyphs.first?.reflectedHorizontally == true)
    #expect(inverted.timing == .delayed)
    #expect(inverted.bounds.minX == -turn.bounds.maxX)
    #expect(inverted.bounds.maxX == -turn.bounds.minX)
    #expect(inverted.bounds.minY == turn.bounds.minY && inverted.bounds.maxY == turn.bounds.maxY)
}
