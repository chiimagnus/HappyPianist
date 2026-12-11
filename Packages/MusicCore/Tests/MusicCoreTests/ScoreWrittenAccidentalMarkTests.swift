import MusicCore
import Testing

@Test func writtenAccidentalMarksRetainExplicitStyleAndAttachmentWithoutPitchInference() throws {
    let source = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
        staff: 1, voice: 1, sourceOrdinal: 0)
    let owner = ScoreNotationSourceID(sourceNoteID: source, sourceOrdinal: 0)
    let id = ScoreNotationSourceID(sourceNoteID: source, sourceOrdinal: 1)
    for kind in ScoreAccidentalKind.allCases where kind != .unsupported {
        for attachment in [ScoreAccidentalMarkAttachment.note, .ornament(owner)] {
            for size in [nil] + ScoreNoteSize.writtenSizes.map(Optional.some) {
                for placement in [nil, "above", "below"] as [String?] {
                    for (parens, brackets) in [(false, false), (true, false), (false, true), (true, true)] {
                        var attributes = ["parentheses": parens ? "yes" : "no", "bracket": brackets ? "yes" : "no"]
                        attributes["size"] = size?.rawValue
                        for visible in [true, false] {
                            let notation = ScorePerformanceNotation(sourceID: id, kind: .accidentalMark,
                                rawElementToken: "accidental-mark", typeToken: nil, numberToken: nil,
                                placementToken: placement, textToken: kind.rawValue, attributes: attributes,
                                isPrintObjectVisible: visible, accidentalMarkAttachment: attachment)
                            let mark = try #require(notation.writtenAccidentalMark)
                            #expect(mark.accidental == .standard(kind) && mark.sourceID == id && mark.attachment == attachment)
                            #expect(mark.size == size && mark.placementToken == placement)
                            #expect(mark.parenthesized == parens && mark.bracketed == brackets)
                            #expect(mark.isPrintObjectVisible == visible)
                            #expect(mark.hasSupportedAttachment(ornamentIDs: [owner]))
                            #expect(mark.hasSupportedAttachment(ornamentIDs: []) == (attachment == .note))
                        }
                    }
                }
            }
        }
    }
    for (token, placement, attributes) in [
        (nil, nil, [:]), ("", nil, [:]), ("other", nil, [:]),
        ("unknown", nil, [:]), ("sharp", "left", [:]), ("sharp", nil, ["size": "huge"]),
        ("sharp", nil, ["parentheses": "maybe"]), ("sharp", nil, ["bracket": "1"])
    ] as [(String?, String?, [String: String])] {
        let notation = ScorePerformanceNotation(sourceID: id, kind: .accidentalMark,
            rawElementToken: "accidental-mark", typeToken: nil, numberToken: nil,
            placementToken: placement, textToken: token, attributes: attributes, accidentalMarkAttachment: .note)
        #expect(notation.writtenAccidentalMark == nil)
    }
    let orphan = ScorePerformanceNotation(sourceID: id, kind: .accidentalMark,
        rawElementToken: "accidental-mark", typeToken: nil, numberToken: nil,
        placementToken: nil, textToken: "natural", attributes: [:], accidentalMarkAttachment: .ornament(nil))
    let orphanMark = try #require(orphan.writtenAccidentalMark)
    #expect(!orphanMark.hasSupportedAttachment(ornamentIDs: [owner]))
}

@Test func writtenAccidentalMarkColorsRemainSourceTokens() throws {
    for color: String? in [nil, "#FF0000", "#0000FF", "#80FF0000", "#00FF0000", "invalid"] {
        let notation = ScorePerformanceNotation(sourceID: nil, kind: .accidentalMark,
            rawElementToken: "accidental-mark", typeToken: nil, numberToken: nil,
            placementToken: nil, textToken: "sharp", attributes: color.map { ["color": $0] } ?? [:],
            accidentalMarkAttachment: .note)
        let mark = try #require(notation.writtenAccidentalMark)
        #expect(mark.colorToken == color)
        #expect(mark.accidental == .standard(.sharp))
    }
}

@Test func namedAccidentalMarksRetainTheCanonicalSymbolAndRejectInvalidNames() throws {
    for named in ScoreNamedAccidentalGlyph.allCases {
        for value in ["other", "sharp"] {
            let notation = ScorePerformanceNotation(sourceID: nil, kind: .accidentalMark, rawElementToken: "accidental-mark",
                typeToken: nil, numberToken: nil, placementToken: "below", textToken: value,
                attributes: ["smufl": named.name, "parentheses": "yes"], accidentalMarkAttachment: .note)
            let mark = try #require(notation.writtenAccidentalMark)
            #expect(mark.accidental == .named(named) && mark.parenthesized && mark.placementToken == "below")
        }
    }
    for name in ["accidentalNotARealGlyph", "accSagittalUnused1", "noteheadBlack"] {
        let notation = ScorePerformanceNotation(sourceID: nil, kind: .accidentalMark, rawElementToken: "accidental-mark",
            typeToken: nil, numberToken: nil, placementToken: nil, textToken: "sharp",
            attributes: ["smufl": name], accidentalMarkAttachment: .note)
        #expect(notation.writtenAccidentalMark == nil)
    }
}
