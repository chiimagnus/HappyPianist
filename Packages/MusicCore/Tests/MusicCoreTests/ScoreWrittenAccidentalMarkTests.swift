import MusicCore
import Testing

@Test func writtenAccidentalMarksRetainExplicitStyleAndAttachmentWithoutPitchInference() throws {
    let source = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
        staff: 1, voice: 1, sourceOrdinal: 0)
    let owner = ScoreNotationSourceID(sourceNoteID: source, sourceOrdinal: 0)
    let id = ScoreNotationSourceID(sourceNoteID: source, sourceOrdinal: 1)
    for kind in ScoreAccidentalKind.allCases where kind != .unsupported {
        for attachment in [ScoreAccidentalMarkAttachment.note, .ornament(owner)] {
            for size in [nil] + ScoreNoteSize.allCases.map(Optional.some) {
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
                            #expect(mark.kind == kind && mark.sourceID == id && mark.attachment == attachment)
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
        (nil, nil, [:]), ("", nil, [:]), ("other", nil, ["smufl": "accidentalSharp"]),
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
