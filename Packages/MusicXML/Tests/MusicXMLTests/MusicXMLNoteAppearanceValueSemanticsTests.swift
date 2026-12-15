import Foundation
import MusicXML
import Testing

@Suite
struct MusicXMLNoteAppearanceValueSemanticsTests {
    private static var notationID: MusicXMLNotationID {
        .init(sourceNoteID: .init(partID: "P1", sourceMeasureIndex: 0,
            sourceMeasureNumberToken: "1", staff: 1, voice: 1, sourceOrdinal: 0),
            sourceOrdinal: 0)
    }

    @Test func defaultPublicFieldsRemainComplete() {
        let value = MusicXMLNoteAppearance()
        #expect(value.note == .init() && value.dots.isEmpty)
        #expect(value.stem == .init() && value.notehead == .init())
        #expect(value.noteheadShape == .normal)
        #expect(value.accidental == .init(kind: nil, isExplicit: false))
        #expect(value.noteheadTextRuns.isEmpty && value.lyrics.isEmpty)
        #expect(value.restDisplayPosition == nil)
        #expect(value.noteTypeSize == nil && value.unsupportedNoteTypeSizeToken == nil)
        #expect(!value.hasNoteTypeSize)
        #expect(value.nonArpeggiates.isEmpty && value.articulationAppearances.isEmpty)
        #expect(value.editorial == nil && value.notationEditorial.isEmpty)
        #expect(value.printDots == nil && value.printLyrics == nil && value.printLedgerLines == nil)
        #expect(value.reservesInvisibleSpacing && value.filled == nil)
        #expect(!value.noteheadParenthesized && !value.noteheadBracketed)
    }

    @Test(arguments: Array(0..<22))
    func eachPublicFieldCanIndependentlyDiffer(field: Int) {
        let value: MusicXMLNoteAppearance
        switch field {
        case 0:
            value = .init(note: .init(rotation: 0.25))
            #expect(value.note.rotation == 0.25)
        case 1:
            value = .init(dots: [.init()])
            #expect(value.dots == [.init()])
        case 2:
            value = .init(stem: .init(sourceAttributes: .init(["vendor": ""])))
            #expect(value.stem.sourceAttributes.sourceValue(for: "vendor") == "")
        case 3:
            value = .init(notehead: .init(fontFamilies: []))
            #expect(value.notehead.fontFamilies == [])
        case 4:
            value = .init(noteheadShape: nil)
            #expect(value.noteheadShape == nil)
        case 5:
            value = .init(accidental: .init(kind: nil, isExplicit: true))
            #expect(value.accidental.isExplicit && value.accidental.kind == nil)
        case 6:
            value = .init(noteheadTextRuns: [.init(kind: .displayText, text: "")])
            #expect(value.noteheadTextRuns.count == 1 && value.noteheadTextRuns[0].text == "")
        case 7:
            value = .init(lyrics: [.init(verse: .init(number: nil, name: nil), components: [])])
            #expect(value.lyrics.count == 1 && value.lyrics[0].components.isEmpty)
            #expect(value.lyrics[0].verse == .init(number: nil, name: nil))
        case 8:
            value = .init(restDisplayPosition: .init(stepToken: nil, octaveToken: nil))
            #expect(value.restDisplayPosition == .init(stepToken: nil, octaveToken: nil))
        case 9:
            value = .init(noteTypeSize: .cue)
            #expect(value.noteTypeSize == .cue && value.hasNoteTypeSize)
        case 10:
            value = .init(unsupportedNoteTypeSizeToken: "")
            #expect(value.unsupportedNoteTypeSizeToken == "" && value.hasNoteTypeSize)
        case 11:
            value = .init(nonArpeggiates: [.init(sourceID: Self.notationID, end: nil)])
            #expect(value.nonArpeggiates == [.init(sourceID: Self.notationID, end: nil)])
        case 12:
            value = .init(articulationAppearances: [.init(writtenArticulation: nil)])
            #expect(value.articulationAppearances == [.init(writtenArticulation: nil)])
        case 13:
            value = .init(editorial: .init())
            #expect(value.editorial == .init())
        case 14:
            value = .init(notationEditorial: [0: .init()])
            #expect(value.notationEditorial == [0: .init()])
        case 15:
            value = .init(printDots: false)
            #expect(value.printDots == false)
        case 16:
            value = .init(printLyrics: false)
            #expect(value.printLyrics == false)
        case 17:
            value = .init(printLedgerLines: false)
            #expect(value.printLedgerLines == false)
        case 18:
            value = .init(reservesInvisibleSpacing: false)
            #expect(!value.reservesInvisibleSpacing)
        case 19:
            value = .init(filled: false)
            #expect(value.filled == false)
        case 20:
            value = .init(noteheadParenthesized: true)
            #expect(value.noteheadParenthesized)
        default:
            value = .init(noteheadBracketed: true)
            #expect(value.noteheadBracketed)
        }
        #expect(value != MusicXMLNoteAppearance())
        let copy = value
        #expect(copy == value)
    }

    @Test func combinedFieldsAndDerivedQueriesRemainIndependent() {
        let style = MusicXMLStyle(rotation: -0.25, sourceAttributes: .init(["vendor": " raw "]))
        let dot = MusicXMLStyle(fontFamilies: [])
        let accidental = MusicXMLAccidental(kind: .quarterSharp, smuflName: "custom",
            isExplicit: true, style: style, parentheses: true, bracket: true,
            cautionary: false, editorial: true)
        let text = MusicXMLNoteheadTextRun(kind: .displayText, text: "x", style: style)
        let lyric = MusicXMLWrittenLyric(verse: .init(number: "", name: ""),
            components: [.init(kind: .text, text: "la", style: style)])
        let rest = MusicXMLRestDisplayPosition(stepToken: "C", octaveToken: "4")
        let nonArpeggiate = MusicXMLNonArpeggiate(sourceID: Self.notationID, end: .top, style: style)
        let articulation = MusicXMLArticulationAppearance(sourceID: Self.notationID,
            writtenArticulation: .accent, style: style)
        let editorial = MusicXMLEditorial(level: .init(text: "", reference: true))
        let value = MusicXMLNoteAppearance(note: style, dots: [dot], stem: style, notehead: style,
            noteheadShape: MusicXMLNoteheadShape.none, accidental: accidental, noteheadTextRuns: [text],
            lyrics: [lyric], restDisplayPosition: rest, unsupportedNoteTypeSizeToken: "custom",
            nonArpeggiates: [nonArpeggiate], articulationAppearances: [articulation],
            editorial: editorial, notationEditorial: [7: editorial], printDots: false,
            printLyrics: true, printLedgerLines: false, reservesInvisibleSpacing: false,
            filled: true, noteheadParenthesized: true, noteheadBracketed: true)
        #expect(value.note == style && value.dots == [dot])
        #expect(value.stem == style && value.notehead == style)
        #expect(value.noteheadShape == MusicXMLNoteheadShape.none && value.accidental == accidental)
        #expect(value.noteheadTextRuns == [text] && value.lyrics == [lyric])
        #expect(value.restDisplayPosition == rest)
        #expect(value.noteTypeSize == nil && value.unsupportedNoteTypeSizeToken == "custom")
        #expect(value.hasNoteTypeSize)
        #expect(value.nonArpeggiates == [nonArpeggiate] && value.articulationAppearances == [articulation])
        #expect(value.editorial == editorial && value.notationEditorial == [7: editorial])
        #expect(value.printDots == false && value.printLyrics == true && value.printLedgerLines == false)
        #expect(!value.reservesInvisibleSpacing && value.filled == true)
        #expect(value.noteheadParenthesized && value.noteheadBracketed)
        #expect(value.isReferenceNotation(nil) && value.isReferenceNotation(7))
        #expect(MusicXMLNoteAppearance(notationEditorial: [7: editorial]).isReferenceNotation(7))
        #expect(!MusicXMLNoteAppearance(notationEditorial: [7: editorial]).isReferenceNotation(8))
        #expect(value == value)
    }

    @Test(arguments: [nil, false, true] as [Bool?])
    func optionalBooleansRetainPresence(flag: Bool?) {
        let value = MusicXMLNoteAppearance(printDots: flag, printLyrics: flag,
            printLedgerLines: flag, filled: flag)
        #expect(value.printDots == flag && value.printLyrics == flag)
        #expect(value.printLedgerLines == flag && value.filled == flag)
        #expect((value == MusicXMLNoteAppearance()) == (flag == nil))
    }

    @Test(arguments: [false, true])
    func nonoptionalBooleansRetainBothStates(flag: Bool) {
        let value = MusicXMLNoteAppearance(reservesInvisibleSpacing: flag,
            noteheadParenthesized: flag, noteheadBracketed: flag)
        #expect(value.reservesInvisibleSpacing == flag)
        #expect(value.noteheadParenthesized == flag && value.noteheadBracketed == flag)
    }

    @Test func noteheadOptionalAndSizeNormalizationRemainExact() {
        let absent = MusicXMLNoteAppearance(noteheadShape: nil)
        let normal = MusicXMLNoteAppearance(noteheadShape: .normal)
        let hidden = MusicXMLNoteAppearance(noteheadShape: MusicXMLNoteheadShape.none)
        #expect(absent != normal && absent != hidden && normal != hidden)
        for size in MusicXMLNoteSize.allCases {
            let value = MusicXMLNoteAppearance(noteTypeSize: size, unsupportedNoteTypeSizeToken: "")
            #expect(value.noteTypeSize == size && value.unsupportedNoteTypeSizeToken == nil)
            #expect(value.hasNoteTypeSize)
        }
        for token in ["", "unknown", " cue "] {
            let value = MusicXMLNoteAppearance(unsupportedNoteTypeSizeToken: token)
            #expect(value.noteTypeSize == nil && value.unsupportedNoteTypeSizeToken == token)
            #expect(value.hasNoteTypeSize)
        }
    }

    @Test func allAccidentalFieldsRetainIndependentDeclarations() {
        let values: [MusicXMLAccidental] = [
            .init(kind: nil, isExplicit: true),
            .init(kind: .sharp, isExplicit: false),
            .init(kind: nil, smuflName: "", isExplicit: false),
            .init(kind: nil, isExplicit: false, style: .init(sourceAttributes: .init(["vendor": ""]))),
            .init(kind: nil, isExplicit: false, parentheses: true),
            .init(kind: nil, isExplicit: false, bracket: true),
            .init(kind: nil, isExplicit: false, cautionary: false),
            .init(kind: nil, isExplicit: false, cautionary: true),
            .init(kind: nil, isExplicit: false, editorial: false),
            .init(kind: nil, isExplicit: false, editorial: true)
        ]
        for accidental in values {
            let value = MusicXMLNoteAppearance(accidental: accidental)
            #expect(value.accidental == accidental)
            #expect(value != MusicXMLNoteAppearance())
        }
        for kind in MusicXMLAccidentalKind.allCases {
            let value = MusicXMLNoteAppearance(accidental: .init(kind: kind, isExplicit: false))
            #expect(value.accidental.kind == kind && value.accidental.isSupportedToken)
            #expect(!value.accidental.isExplicit && value.accidental.rawToken == nil)
        }
    }

    @Test(arguments: [nil, "", "unknown", "normal", "none"] as [String?])
    func parsedNoteheadTokensRemainDistinct(token: String?) throws {
        let notehead = token.map { "<notehead>\($0)</notehead>" } ?? ""
        let value = try Self.parseAppearance(body: "<type>quarter</type>" + notehead)
        let expected: MusicXMLNoteheadShape? = token == nil ? .normal
            : token.flatMap(MusicXMLNoteheadShape.init(rawValue:))
        #expect(value.noteheadShape == expected)
    }

    @Test(arguments: ["", "unknown", "sharp", " sharp ", " SHARP ", "\u{00A0}sharp\u{00A0}"])
    func parsedAccidentalTokensAndOpaqueAttributesRemainVisible(token: String) throws {
        let value = try Self.parseAppearance(
            body: "<type size=\"\">quarter</type><accidental parentheses=\"no\" bracket=\"yes\" cautionary=\"other\" editorial=\"no\" vendor=\"\">\(token)</accidental>",
            attributes: "print-dot=\"other\" print-lyric=\"\" print-leger=\"no\" print-spacing=\"no\" vendor=\"raw\"")
        // accidental-value restricts xs:string; the raw spelling and presence remain intact.
        #expect(value.accidental.kind == MusicXMLAccidentalKind(rawValue: token))
        #expect(value.accidental.rawToken == token)
        #expect(value.accidental.isExplicit)
        #expect(value.accidental.isSupportedToken == (MusicXMLAccidentalKind(rawValue: token) != nil))
        #expect(!value.accidental.parentheses && value.accidental.bracket)
        #expect(value.accidental.cautionary == nil && value.accidental.editorial == false)
        #expect(value.accidental.style.sourceAttributes.sourceValue(for: "vendor") == "")
        #expect(value.note.sourceAttributes.sourceValue(for: "vendor") == "raw")
        #expect(value.note.sourceAttributes.sourceValue(for: "print-dot") == "other")
        #expect(value.printDots == nil && value.printLyrics == nil && value.printLedgerLines == false)
        #expect(!value.reservesInvisibleSpacing)
        #expect(value.noteTypeSize == nil && value.unsupportedNoteTypeSizeToken == "" && value.hasNoteTypeSize)
    }

    @Test func materializedDefaultStylesRemainEqualToDirectDefaults() {
        var style = MusicXMLStyle()
        style.color = 0xff112233
        style.color = nil
        style.declaredFields = [.color]
        style.declaredFields = []
        style.sourceAttributes = .init(["vendor": "temporary"])
        style.sourceAttributes = .init()
        #expect(style == MusicXMLStyle())
        let direct = MusicXMLNoteAppearance()
        let materialized = MusicXMLNoteAppearance(note: style, stem: style, notehead: style,
            accidental: .init(kind: nil, isExplicit: false, style: style))
        #expect(materialized == direct && direct == materialized)
        let copy = materialized
        #expect(copy == direct && copy == materialized)
    }

    @Test(arguments: Array(0..<4))
    func directNaNFieldsRemainNonreflexive(field: Int) {
        let style = MusicXMLStyle(rotation: Double(bitPattern: 0x7ff8000000001234))
        let value: MusicXMLNoteAppearance
        switch field {
        case 0: value = .init(note: style)
        case 1: value = .init(stem: style)
        case 2: value = .init(notehead: style)
        default: value = .init(accidental: .init(kind: nil, isExplicit: false, style: style))
        }
        let observed = [value.note, value.stem, value.notehead, value.accidental.style][field]
        #expect(observed.rotation?.bitPattern == 0x7ff8000000001234)
        #expect(value != value)
        let sharedCopy = value
        #expect(value != sharedCopy && sharedCopy != value)
    }

    @Test func signedZeroBitsSurviveEqualityAndCopies() {
        let negative = MusicXMLNoteAppearance(note: .init(rotation: -0.0))
        let positive = MusicXMLNoteAppearance(note: .init(rotation: 0.0))
        #expect(negative == positive)
        #expect(negative.note.rotation?.bitPattern == (-0.0 as Double).bitPattern)
        #expect(positive.note.rotation?.bitPattern == (0.0 as Double).bitPattern)
        let copy = negative
        #expect(copy.note.rotation?.bitPattern == (-0.0 as Double).bitPattern)
    }

    @Test func returnedCollectionsAndStylesHaveIndependentCopies() {
        let style = MusicXMLStyle(color: 0xff112233, sourceAttributes: .init(["vendor": "original"]))
        let editorial = MusicXMLEditorial(level: .init(text: "original", reference: true))
        let lyric = MusicXMLWrittenLyric(verse: .init(number: "1", name: nil), components: [])
        let source = MusicXMLNoteAppearance(note: style, dots: [style], lyrics: [lyric],
            editorial: editorial, notationEditorial: [0: editorial])
        let shared = source
        var note = shared.note
        note.color = 0xff445566
        note.sourceAttributes = .init(["vendor": "changed"])
        var dots = shared.dots
        dots[0].color = nil
        dots.append(.init())
        var lyrics = shared.lyrics
        lyrics[0].verse = .init(number: "2", name: nil)
        var returnedEditorial = shared.editorial
        returnedEditorial?.level = .init(text: "changed")
        var notationEditorial = shared.notationEditorial
        notationEditorial[0]?.level = .init(text: "changed")
        notationEditorial[1] = .init()
        var collection = [source, shared]
        collection[0] = .init(note: note, dots: dots, lyrics: lyrics,
            editorial: returnedEditorial, notationEditorial: notationEditorial)
        #expect(source == shared && collection[1] == source && collection[0] != source)
        #expect(source.note.color == 0xff112233)
        #expect(source.note.sourceAttributes.sourceValue(for: "vendor") == "original")
        #expect(source.dots == [style] && source.lyrics == [lyric])
        #expect(source.editorial == editorial && source.notationEditorial == [0: editorial])
    }

    @Test func valuesTransferAcrossTasksWithoutSharedMutation() async {
        let original = MusicXMLNoteAppearance(note: .init(color: 0xff112233), dots: [.init()],
            editorial: .init(), notationEditorial: [0: .init()])
        let result = await Task.detached { @Sendable in
            var note = original.note
            note.color = 0xff445566
            var dots = original.dots
            dots.append(.init(rotation: 0.25))
            return (original, MusicXMLNoteAppearance(note: note, dots: dots,
                editorial: original.editorial, notationEditorial: original.notationEditorial))
        }.value
        #expect(result.0 == original && result.1 != original)
        #expect(result.0.note.color == 0xff112233 && result.1.note.color == 0xff445566)
        #expect(original.dots.count == 1 && result.1.dots.count == 2)
    }

    private static func parseAppearance(body: String, attributes: String = "") throws -> MusicXMLNoteAppearance {
        let xml = """
        <score-partwise version="4.0">
        <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <note \(attributes)><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration>\(body)</note>
        </measure></part></score-partwise>
        """
        let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
        return try #require(score.notes.first).appearance
    }
}
