import MusicCore
import Testing

@Test func writtenAccidentalMarksRetainExplicitStyleAndAttachmentWithoutPitchInference() throws {
    let source = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
        staff: 1, voice: 1, sourceOrdinal: 0)
    let owner = ScoreNotationSourceID(sourceNoteID: source, sourceOrdinal: 0)
    let id = ScoreNotationSourceID(sourceNoteID: source, sourceOrdinal: 1)
    for kind in ScoreAccidentalKind.allCases where kind != .unsupported {
        let accidental = try #require(ScoreWrittenAccidental(kind: kind))
        for attachment in [ScoreAccidentalMarkAttachment.note, .ornament(owner)] {
            for size in [nil] + [ScoreNoteSize.cue, .grace, .graceCue, .large].map(Optional.some) {
                for placement: ScorePlacement? in [nil, .above, .below] {
                    for (parens, brackets) in [(false, false), (true, false), (false, true), (true, true)] {
                        for visible in [true, false] {
                            let mark = ScoreWrittenAccidentalMark(sourceID: id, attachment: attachment,
                                accidental: accidental, size: size, parenthesized: parens, bracketed: brackets,
                                style: .init(placement: placement), isPrintObjectVisible: visible)
                            #expect(mark.accidental == .standard(kind) && mark.sourceID == id && mark.attachment == attachment)
                            #expect(mark.size == size && mark.style.placement == placement)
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
    let orphan = ScoreWrittenAccidentalMark(sourceID: id, attachment: .ornament(nil), accidental: .standard(.natural))
    #expect(!orphan.hasSupportedAttachment(ornamentIDs: [owner]))
    let differentOwner = ScoreNotationSourceID(sourceNoteID: source, sourceOrdinal: 7)
    let other = ScoreWrittenAccidentalMark(sourceID: id, attachment: .ornament(differentOwner), accidental: .standard(.natural))
    #expect(!other.hasSupportedAttachment(ornamentIDs: [owner]))
}

@Test func namedAccidentalMarksRetainTheCanonicalSymbolAndRejectInvalidNames() throws {
    for named in ScoreNamedAccidentalGlyph.allCases {
        for kind in [ScoreAccidentalKind.unsupported, .sharp] {
            let accidental = try #require(ScoreWrittenAccidental(kind: kind, smuflName: named.name))
            let mark = ScoreWrittenAccidentalMark(sourceID: nil, attachment: .note, accidental: accidental,
                parenthesized: true, style: .init(placement: .below))
            #expect(mark.accidental == .named(named) && mark.parenthesized && mark.style.placement == .below)
        }
    }
    for name in ["accidentalNotARealGlyph", "accSagittalUnused1", "noteheadBlack"] {
        #expect(ScoreWrittenAccidental(kind: .sharp, smuflName: name) == nil)
    }
}
