import Foundation
@testable import MusicXML
import Testing

// Source-language portions of the frozen Core tests. Core glyph selection and
// contextual size remain covered by the mapper's original input matrices.
@Test func writtenAppearanceRetainsUninterpretedSourceAttributes() {
    let appearance = MusicXMLNoteAppearance(
        noteheadAttributes: ["filled": "no", "parentheses": "yes", "smufl": "noteheadDiamondBlackWide", "color": "#112233"],
        accidentalAttributes: ["parentheses": "yes", "bracket": "yes", "editorial": "yes", "smufl": "accidentalSharp"])
    #expect(appearance.filled == false)
    #expect(appearance.noteheadParenthesized)
    #expect(appearance.accidental.parentheses && appearance.accidental.bracket)
    #expect(appearance.notehead.smuflName == "noteheadDiamondBlackWide")
    #expect(appearance.notehead.sourceAttributes.sourceValue(for: "color") == "#112233")
    #expect(appearance.accidental.style.sourceAttributes.sourceValue(for: "smufl") == "accidentalSharp")
}

@Test func explicitNoteSizeSourceTokensRemainIndependentOfContext() {
    for (grace, cue) in [(false, false), (true, false), (false, true), (true, true)] {
        for size in MusicXMLNoteSize.allCases {
            let appearance = MusicXMLNoteAppearance(noteheadAttributes: [:], noteTypeSizeToken: size.rawValue)
            #expect(appearance.noteTypeSize == size, "\(grace), \(cue)")
            #expect(appearance.unsupportedNoteTypeSizeToken == nil)
        }
        let unsupported = MusicXMLNoteAppearance(noteheadAttributes: [:], noteTypeSizeToken: "unknown")
        #expect(unsupported.unsupportedNoteTypeSizeToken == "unknown")
        #expect(unsupported.noteTypeSize == nil)
    }
}

@Test func contextualGraceIsNotAnExplicitMusicXMLSize() {
    #expect(MusicXMLNoteSize(rawValue: "grace") == nil)
    let invalid = MusicXMLNoteAppearance(noteheadAttributes: [:], noteTypeSizeToken: "grace")
    #expect(invalid.noteTypeSize == nil && invalid.unsupportedNoteTypeSizeToken == "grace")
    #expect(MusicXMLNoteAppearance(noteheadAttributes: [:], noteTypeSizeToken: "cue").noteTypeSize == .cue)
}

@Test func explicitPrintoutComponentTokensRemainOptional() {
    for body in [false, true] {
        for dots in [nil, "yes", "no"] as [String?] {
            for ledger in [nil, "yes", "no"] as [String?] {
                let attributes = ["print-dot": dots, "print-leger": ledger].compactMapValues { $0 }
                let appearance = MusicXMLNoteAppearance(noteheadAttributes: [:], noteAttributes: attributes)
                #expect(appearance.printDots == dots.map { $0 == "yes" }, "\(body)")
                #expect(appearance.printLedgerLines == ledger.map { $0 == "yes" }, "\(body)")
                #expect(appearance.note.sourceAttributes == .init(attributes))
            }
        }
    }
}

@Test func sourceNoteheadAndAccidentalSpellingsStayTypedWithoutGlyphInference() {
    for shape in MusicXMLNoteheadShape.allCases {
        #expect(MusicXMLNoteAppearance(noteheadAttributes: [:], noteheadToken: shape.rawValue).noteheadShape == shape)
    }
    #expect(MusicXMLNoteAppearance(noteheadAttributes: [:]).noteheadShape == .normal)
    #expect(MusicXMLNoteAppearance(noteheadAttributes: [:], noteheadToken: "other").noteheadShape == nil)
    for kind in MusicXMLAccidentalKind.allCases {
        #expect(MusicXMLAccidental(token: kind.rawValue, attributes: [:]).kind == kind)
    }
    // accidental-value restricts xs:string; only the standard flat-flat spelling is written.
    #expect(MusicXMLAccidental(token: "flat-flat", attributes: [:]).kind == .doubleFlat)
    #expect(MusicXMLAccidental(token: "sharp", attributes: [:]).kind == .sharp)
    for token: String? in [nil, "other", "SHARP", "", "unknown", "double-flat", " flat-flat ", "\u{00A0}flat-flat\u{00A0}"] {
        let accidental = MusicXMLAccidental(token: token, attributes: [:])
        #expect(accidental.kind == nil)
        #expect(accidental.rawToken == token)
        #expect(!accidental.isSupportedToken)
    }
    let display = MusicXMLNoteheadTextRun(kind: .displayText, text: "sharp")
    #expect(display.accidental == nil)
}

@Test func writtenBarlineSourceDefaultsAreIndependentOfRepeatDirection() {
    func make(_ direction: MusicXMLBarlineContent.RepeatDirection?) -> MusicXMLBarlineContent {
        let children: [MusicXMLWrittenElement] = direction.map {
            [.init(name: "repeat", attributes: ["direction": $0.rawValue])]
        } ?? []
        return .init(element: .init(name: "barline", attributes: ["location": "middle"], children: children))
    }
    #expect(make(nil).style == .regular)
    #expect(make(.forward).repeatWing == .none)
    #expect(make(.forward).style == .heavyLight)
    #expect(make(.backward).style == .lightHeavy)
}

@Test func sourceNoneClefIsImplicitlyInvisible() throws {
    let xml = """
    <score-partwise><part-list><score-part id="P1"><part-name>Instrument</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><clef><sign>none</sign></clef></attributes>
    <note><rest/><duration>1</duration></note></measure></part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
    #expect(score.clefEvents.first?.clef.isPrintObjectVisible == false)
}

@Test func writtenAccidentalMarksRetainExplicitStyleAndAttachmentWithoutPitchInference() throws {
    let source = MusicXMLNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
        staff: 1, voice: 1, sourceOrdinal: 0)
    let owner = MusicXMLNotationID(sourceNoteID: source, sourceOrdinal: 0)
    let id = MusicXMLNotationID(sourceNoteID: source, sourceOrdinal: 1)
    for kind in MusicXMLAccidentalKind.allCases {
        for attachment in [MusicXMLAccidentalMarkAttachment.note, .ornament(owner)] {
            for size in [nil] + MusicXMLNoteSize.allCases.map(Optional.some) {
                for placement in [nil, "above", "below"] as [String?] {
                    for (parens, brackets) in [(false, false), (true, false), (false, true), (true, true)] {
                        var attributes = ["parentheses": parens ? "yes" : "no", "bracket": brackets ? "yes" : "no"]
                        attributes["size"] = size?.rawValue
                        for visible in [true, false] {
                            let notation = MusicXMLPerformanceNotation(sourceID: id, kind: .accidentalMark,
                                rawElementToken: "accidental-mark", typeToken: nil, numberToken: nil,
                                placementToken: placement, textToken: kind.rawValue, attributes: attributes,
                                isPrintObjectVisible: visible, accidentalMarkAttachment: attachment)
                            let mark = try #require(notation.writtenAccidentalMark)
                            #expect(mark.accidental.kind == kind && mark.sourceID == id && mark.attachment == attachment)
                            #expect(mark.size == size && mark.style.placement?.rawValue == placement)
                            #expect(mark.parenthesized == parens && mark.bracketed == brackets)
                            #expect(mark.isPrintObjectVisible == visible)
                            #expect(mark.style.sourceAttributes == .init(attributes))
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
        let notation = MusicXMLPerformanceNotation(sourceID: id, kind: .accidentalMark,
            rawElementToken: "accidental-mark", typeToken: nil, numberToken: nil,
            placementToken: placement, textToken: token, attributes: attributes, accidentalMarkAttachment: .note)
        if token == nil || placement != nil || !attributes.isEmpty {
            #expect(notation.writtenAccidentalMark == nil)
        } else {
            #expect(notation.accidental?.kind == nil && notation.accidental?.isSupportedToken == false)
            #expect(notation.writtenAccidentalMark?.accidental.rawToken == token)
        }
    }
    let orphan = MusicXMLPerformanceNotation(sourceID: id, kind: .accidentalMark,
        rawElementToken: "accidental-mark", typeToken: nil, numberToken: nil,
        placementToken: nil, textToken: "natural", attributes: [:], accidentalMarkAttachment: .ornament(nil))
    let orphanMark = try #require(orphan.writtenAccidentalMark)
    #expect(orphanMark.attachment == .ornament(nil))
}

@Test func writtenAccidentalMarkColorsRemainSourceTokens() throws {
    let colors: [String: UInt32] = ["#FF0000": 0xFFFF0000, "#0000FF": 0xFF0000FF,
        "#80FF0000": 0x80FF0000, "#00FF0000": 0x00FF0000]
    for color: String? in [nil, "#FF0000", "#0000FF", "#80FF0000", "#00FF0000", "invalid"] {
        let notation = MusicXMLPerformanceNotation(sourceID: nil, kind: .accidentalMark,
            rawElementToken: "accidental-mark", typeToken: nil, numberToken: nil,
            placementToken: nil, textToken: "sharp", attributes: color.map { ["color": $0] } ?? [:],
            accidentalMarkAttachment: .note)
        let mark = try #require(notation.writtenAccidentalMark)
        #expect(mark.style.sourceAttributes.sourceValue(for: "color") == color)
        #expect(mark.accidental.kind == .sharp)
        #expect(mark.style.color == color.flatMap { colors[$0] })
    }
}
