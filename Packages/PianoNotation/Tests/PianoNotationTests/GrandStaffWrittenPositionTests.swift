import MusicCore
@testable import PianoNotation
import Testing

@Test
func writtenPositionResolvesEachAxisIndependentlyInGlobalTenths() throws {
    let origins = [-3.25, 0, 4.0, 6.125]
    for origin in origins {
        for automatic in [-12.5, 0, 8.0] {
            let relative = try #require(GrandStaffWrittenPosition(.init(position: .init(relativeX: -12.5, relativeY: 7.5))))
            #expect(relative.x(automatic: automatic, origin: origin) == automatic - 1.25)
            #expect(relative.y(automatic: automatic, origin: origin) == automatic + 0.75)
            let absolute = try #require(GrandStaffWrittenPosition(.init(position: .init(defaultX: 0, defaultY: 0))))
            #expect(absolute.x(automatic: automatic, origin: origin) == origin)
            #expect(absolute.y(automatic: automatic, origin: origin) == origin)
            let combined = try #require(GrandStaffWrittenPosition(.init(position: .init(defaultX: 30, defaultY: -80, relativeX: -10, relativeY: 15))))
            #expect(combined.x(automatic: automatic, origin: origin) == origin + 2)
            #expect(combined.y(automatic: automatic, origin: origin) == origin - 6.5)
        }
    }
    for value: Double? in [nil, .nan, .infinity, -.infinity] {
        #expect(GrandStaffWrittenPosition(.init(position: .init(defaultX: value, defaultY: value))) == nil)
        let partial = try #require(GrandStaffWrittenPosition(.init(position: .init(defaultX: value, relativeY: 10))))
        #expect(!partial.hasHorizontal && partial.x(automatic: 2, origin: 5) == 2)
        #expect(partial.y(automatic: 3, origin: 4) == 4)
    }
    for value in [-2560.0, 2560.0] {
        #expect(GrandStaffWrittenPosition(.init(position: .init(defaultX: value))) != nil)
    }
    for value in [-640.0, 640.0] {
        #expect(GrandStaffWrittenPosition(.init(position: .init(defaultY: value))) != nil)
    }
    // Finite source distances remain global tenths even beyond an ordinary
    // page. The owning geometry validates the composed result for rendering.
    for value in [-1e20, -2560.1, 2560.1, 1e20] {
        let position = try #require(GrandStaffWrittenPosition(.init(position: .init(defaultX: value))))
        #expect(position.defaultX == value / 10)
        #expect(position.x(automatic: 2, origin: 0) == value / 10)
    }
    for value in [-640.1, 640.1] {
        let position = try #require(GrandStaffWrittenPosition(.init(position: .init(relativeY: value))))
        #expect(position.y(automatic: 0, origin: 4) == value / 10)
    }
}

@Test
func auxiliaryAccidentalPositionsMeasureFromOrnamentRatherThanStaff() throws {
    let metrics = GrandStaffEngravingMetrics()
    let note = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
        staff: 1, voice: 1, sourceOrdinal: 0)
    let owner = ScoreNotationSourceID(sourceNoteID: note, sourceOrdinal: 0)
    for shape in ScoreOrnamentGlyph.allCases {
        for side in [ScorePlacement.above, .below] {
            for size in [ScoreNoteSize.full, .cue, .graceCue, .large] {
                func group(_ position: ScoreWrittenPosition) throws -> GrandStaffOrnamentInk {
                    let accidental = ScoreWrittenAccidentalMark(
                        sourceID: .init(sourceNoteID: note, sourceOrdinal: 1), attachment: .ornament(owner),
                        accidental: .standard(.sharp), size: size, parenthesized: true,
                        style: .init(position: position, placement: side))
                    let ink = try #require(GrandStaffAccidentalMarkInk(accidental, metrics: metrics))
                    return try #require(GrandStaffOrnamentInk(.init(shape: .glyph(shape)), accidentals: [ink], metrics: metrics))
                }
                let automatic = try group(.init())
                let relative = try group(.init(relativeX: -15, relativeY: 20))
                let absolute = try group(.init(defaultX: 30, defaultY: 25, relativeX: -10, relativeY: -5))
                let a = automatic.accidentals[0], r = relative.accidentals[0], b = absolute.accidentals[0]
                #expect(abs(r.x - a.x + 1.5) < 1e-9)
                #expect(abs(r.y - a.y - 2) < 1e-9)
                let ownerBounds = try #require(metrics.bounds(for: shape.glyphToken))
                #expect(abs(b.x - ownerBounds.minX * metrics.ordinaryMarkScale - 2) < 1e-9)
                #expect(b.y == 2)
                #expect(automatic.glyphs == absolute.glyphs)
                for g in [relative, absolute] {
                    let c = g.accidentals[0]
                    #expect(c.x + c.ink.bounds.minX >= g.bounds.minX - 1e-9)
                    #expect(c.x + c.ink.bounds.maxX <= g.bounds.maxX + 1e-9)
                    #expect(c.y + c.ink.bounds.minY >= g.bounds.minY - 1e-9)
                    #expect(c.y + c.ink.bounds.maxY <= g.bounds.maxY + 1e-9)
                }
            }
        }
    }
}
