import MusicCore
@testable import PianoNotation
import Testing

@Test
func writtenPositionResolvesEachAxisIndependentlyInGlobalTenths() throws {
    let origins = [-3.25, 0, 4.0, 6.125]
    for origin in origins {
        for automatic in [-12.5, 0, 8.0] {
            let relative = try #require(GrandStaffWrittenPosition(["relative-x": "-12.5", "relative-y": "+7.5"]))
            #expect(relative.x(automatic: automatic, origin: origin) == automatic - 1.25)
            #expect(relative.y(automatic: automatic, origin: origin) == automatic + 0.75)
            let absolute = try #require(GrandStaffWrittenPosition(["default-x": "0", "default-y": "0"]))
            #expect(absolute.x(automatic: automatic, origin: origin) == origin)
            #expect(absolute.y(automatic: automatic, origin: origin) == origin)
            let combined = try #require(GrandStaffWrittenPosition([
                "default-x": "30", "relative-x": "-10", "default-y": "-80", "relative-y": "15"
            ]))
            #expect(combined.x(automatic: automatic, origin: origin) == origin + 2)
            #expect(combined.y(automatic: automatic, origin: origin) == origin - 6.5)
        }
    }
    for value in ["", "nan", "inf", "1e2", "1,2", "1.2.3", "99999999999999999999999"] {
        #expect(GrandStaffWrittenPosition(["default-x": value, "default-y": value]) == nil)
        let partial = try #require(GrandStaffWrittenPosition(["default-x": value, "relative-y": "10"]))
        #expect(!partial.hasHorizontal && partial.x(automatic: 2, origin: 5) == 2)
        #expect(partial.y(automatic: 3, origin: 4) == 4)
    }
    for value in ["-2560", "2560"] {
        #expect(GrandStaffWrittenPosition(["default-x": value]) != nil)
    }
    for value in ["-640", "640"] {
        #expect(GrandStaffWrittenPosition(["default-y": value]) != nil)
    }
    #expect(GrandStaffWrittenPosition(["default-x": "2560.1", "relative-y": "640.1"]) == nil)
}

@Test
func auxiliaryAccidentalPositionsMeasureFromOrnamentRatherThanStaff() throws {
    let metrics = GrandStaffEngravingMetrics()
    let note = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
        staff: 1, voice: 1, sourceOrdinal: 0)
    let owner = ScoreNotationSourceID(sourceNoteID: note, sourceOrdinal: 0)
    for shape in ScoreOrnamentGlyph.allCases {
        for side in ["above", "below"] {
            for size in ScoreNoteSize.writtenSizes {
                func group(_ position: [String: String]) throws -> GrandStaffOrnamentInk {
                    var attrs = position
                    attrs["size"] = size.rawValue
                    attrs["parentheses"] = "yes"
                    let notation = ScorePerformanceNotation(sourceID: .init(sourceNoteID: note, sourceOrdinal: 1),
                        kind: .accidentalMark, rawElementToken: "accidental-mark", typeToken: nil, numberToken: nil,
                        placementToken: side, textToken: "sharp", attributes: attrs, accidentalMarkAttachment: .ornament(owner))
                    let accidental = try #require(notation.writtenAccidentalMark)
                    let ink = try #require(GrandStaffAccidentalMarkInk(accidental, metrics: metrics))
                    return try #require(GrandStaffOrnamentInk(.init(shape: .glyph(shape)), accidentals: [ink], metrics: metrics))
                }
                let automatic = try group([:])
                let relative = try group(["relative-x": "-15", "relative-y": "20"])
                let absolute = try group(["default-x": "30", "relative-x": "-10", "default-y": "25", "relative-y": "-5"])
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
