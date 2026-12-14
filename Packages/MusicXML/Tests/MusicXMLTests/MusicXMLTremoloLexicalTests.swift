@testable import MusicXML
import Testing

@Test func writtenSingleTremoloRetainsAllOriginalCountsRolesAndGlyphRequests() {
    func notation(_ marks: String?, type: String? = nil, glyph: String? = nil, visible: Bool = true) -> MusicXMLPerformanceNotation {
        .init(sourceID: nil, kind: .tremolo, rawElementToken: "tremolo", typeToken: type,
            numberToken: nil, placementToken: nil, textToken: marks,
            attributes: glyph.map { ["smufl": $0] } ?? [:], isPrintObjectVisible: visible)
    }
    for count in 0...8 {
        #expect(notation(String(count)).tremolo == .init(role: .single, strokes: count))
        #expect(notation(" \(count) ", type: "single", visible: false).tremolo == .init(role: .single, strokes: count))
        #expect(notation(String(count)).writtenTremoloStrokeCount == count)
    }
    #expect(notation("0", type: "unmeasured").tremolo == .init(role: .unmeasured, strokes: 0))
    // Frozen 2ec7521 input vocabulary; the mapping suite checks the Core catalog.
    for glyph in ["tremolo1", "tremolo2", "tremolo3", "tremolo4", "tremolo5",
        "tremoloFingered1", "tremoloFingered2", "tremoloFingered3", "tremoloFingered4", "tremoloFingered5",
        "buzzRoll", "pendereckiTremolo", "unmeasuredTremolo", "unmeasuredTremoloSimple",
        "tremoloDivisiDots2", "tremoloDivisiDots3", "tremoloDivisiDots4", "tremoloDivisiDots6",
        "stockhausenTremolo", "oneHandedRollStevens", "doubleLateralRollStevens"] {
        let source = notation("0", type: "unmeasured", glyph: glyph)
        #expect(source.tremolo == .init(role: .unmeasured, strokes: 0, smuflName: glyph))
        #expect(source.sourceAttributes.sourceValue(for: "smufl") == glyph)
    }
    for marks in [nil, "-1", "9", "1.5", "x"] as [String?] {
        #expect(notation(marks).writtenTremoloStrokeCount == nil)
    }
    #expect(notation("1", type: "unmeasured").tremolo == .init(role: .unmeasured, strokes: 1))
    #expect(notation("0", type: "unmeasured", glyph: "gClef").tremolo?.smuflName == "gClef")
    for type in ["start", "stop", "unknown"] {
        #expect(notation("3", type: type).tremolo?.role == MusicXMLNotationRole(rawValue: type))
        #expect(notation("3", type: type).tremolo?.strokes == 3)
    }
}

@Test func tremoloPlaybackKeepsFullIntegersAndTolerantRolesSeparateFromWrittenSupport() {
    let roles: [(String?, MusicXMLNotationRole?, MusicXMLNotationRole?)] = [
        (nil, .single, .single), ("single", .single, .single),
        (" SINGLE ", nil, .single), ("START", nil, .start), (" stop ", .stop, .stop),
        ("\u{00A0}stop\u{00A0}", nil, .stop), // tremolo-type is xs:token; playback retains its legacy tolerance.
        ("", nil, .single), (" ", nil, .single), ("unknown", nil, nil),
        ("unmeasured", .unmeasured, .unmeasured)
    ]
    for (token, strict, playback) in roles {
        for count in [Int.min, -1, 0, 1, 8, 9, Int.max] {
            let sign = MusicXMLPerformanceNotation(sourceID: nil, kind: .tremolo,
                rawElementToken: "tremolo", typeToken: token, numberToken: nil,
                placementToken: nil, textToken: String(count), attributes: [:])
            #expect(sign.tremolo?.role == strict)
            #expect(sign.playbackRole == playback)
            #expect(sign.tremolo?.strokes == count)
            #expect(sign.playbackTremoloMarks == count)
            #expect(sign.writtenTremoloStrokeCount == ((0...8).contains(count) ? count : nil))
        }
    }
}
