import Foundation

public enum MusicXMLNoteSize: String, CaseIterable, Hashable, Sendable {
    case full, cue, graceCue = "grace-cue", large
}
public enum MusicXMLNoteheadShape: String, CaseIterable, Sendable {
    case normal, none, diamond, square, rectangle, cluster, x, cross, circleX = "circle-x", triangle
    case invertedTriangle = "inverted triangle", leftTriangle = "left triangle", circled, slashed
    case backSlashed = "back slashed", arrowUp = "arrow up", arrowDown = "arrow down", slash, circleDot = "circle dot"
    case shapeDo = "do", shapeRe = "re", shapeMi = "mi", shapeFa = "fa", shapeFaUp = "fa up"
    case shapeSo = "so", shapeLa = "la", shapeTi = "ti"
}
public enum MusicXMLAccidentalKind: String, CaseIterable, Sendable {
    case sharp, flat, natural, doubleSharp = "double-sharp", sharpSharp = "sharp-sharp", doubleFlat = "flat-flat"
    case tripleSharp = "triple-sharp", tripleFlat = "triple-flat", naturalSharp = "natural-sharp", naturalFlat = "natural-flat"
    case quarterSharp = "quarter-sharp", quarterFlat = "quarter-flat"
    case threeQuarterSharp = "three-quarters-sharp", threeQuarterFlat = "three-quarters-flat"
    case sharpUp = "sharp-up", sharpDown = "sharp-down", flatUp = "flat-up", flatDown = "flat-down"
    case naturalUp = "natural-up", naturalDown = "natural-down"
    case doubleSharpUp = "double-sharp-up", doubleSharpDown = "double-sharp-down"
    case doubleFlatUp = "flat-flat-up", doubleFlatDown = "flat-flat-down"
    case arrowUp = "arrow-up", arrowDown = "arrow-down", slashQuarterSharp = "slash-quarter-sharp"
    case slashSharp = "slash-sharp", slashFlat = "slash-flat", doubleSlashFlat = "double-slash-flat"
    case sharp1 = "sharp-1", sharp2 = "sharp-2", sharp3 = "sharp-3", sharp5 = "sharp-5"
    case flat1 = "flat-1", flat2 = "flat-2", flat3 = "flat-3", flat4 = "flat-4", sori, koron
}

/// Explicit spelling only. Alter-to-symbol inference and glyph catalog lookup stay with the consumer.
public struct MusicXMLAccidental: Equatable, Sendable {
    public let kind: MusicXMLAccidentalKind?
    public var smuflName: String? { style.smuflName }
    public let isExplicit: Bool
    public let isSupportedToken: Bool
    public let style: MusicXMLStyle
    public let parentheses: Bool
    public let bracket: Bool
    public let cautionary: Bool?
    public let editorial: Bool?
    public let rawToken: String?
    /// Whether a retained accidental-value is invalid. The schema's `other` value delegates glyph selection to smufl.
    public var hasUnsupportedToken: Bool {
        guard let rawToken else { return false }
        return kind == nil && rawToken != "other"
    }
    public init(kind: MusicXMLAccidentalKind?, smuflName: String? = nil, isExplicit: Bool = true,
                style: MusicXMLStyle = .init(), parentheses: Bool = false, bracket: Bool = false,
                cautionary: Bool? = nil, editorial: Bool? = nil) {
        self.kind = kind; self.isExplicit = isExplicit
        isSupportedToken = kind != nil
        var resolvedStyle = style
        if let smuflName { resolvedStyle.smuflName = smuflName }
        self.style = resolvedStyle
        self.parentheses = parentheses; self.bracket = bracket
        self.cautionary = cautionary; self.editorial = editorial; rawToken = nil
    }
    init(token: String?, attributes: [String: String], isExplicit: Bool? = nil) {
        kind = token.flatMap(MusicXMLAccidentalKind.init(rawValue:))
        self.isExplicit = isExplicit ?? (token != nil || !attributes.isEmpty)
        isSupportedToken = kind != nil; style = .init(attributes: attributes)
        parentheses = MusicXMLLexical.yesNo(attributes["parentheses"]) == true
        bracket = MusicXMLLexical.yesNo(attributes["bracket"]) == true
        cautionary = MusicXMLLexical.yesNo(attributes["cautionary"]); editorial = MusicXMLLexical.yesNo(attributes["editorial"])
        rawToken = token
    }
}

public struct MusicXMLRestDisplayPosition: Equatable, Sendable {
    public let step: String?
    public let octave: Int?
    public let stepToken: String?
    public let octaveToken: String?
    public var isValid: Bool { step != nil && octave != nil }
    public init(stepToken: String?, octaveToken: String?) {
        self.stepToken = stepToken; self.octaveToken = octaveToken
        step = stepToken.flatMap { ["C","D","E","F","G","A","B"].contains($0) ? $0 : nil }
        octave = MusicXMLLexical.xmlToken(octaveToken).flatMap(Int.init).flatMap { (0...9).contains($0) ? $0 : nil }
    }
}

public struct MusicXMLNoteAppearance: Equatable, Sendable {
    private struct Value: Sendable {
        let note: MusicXMLStyle
        let dots: [MusicXMLStyle]
        let stem: MusicXMLStyle
        let notehead: MusicXMLStyle
        let noteheadShape: MusicXMLNoteheadShape?
        let accidental: MusicXMLAccidental
        let noteheadTextRuns: [MusicXMLNoteheadTextRun]
        let lyrics: [MusicXMLWrittenLyric]
        let restDisplayPosition: MusicXMLRestDisplayPosition?
        let noteTypeSize: MusicXMLNoteSize?
        let unsupportedNoteTypeSizeToken: String?
        let nonArpeggiates: [MusicXMLNonArpeggiate]
        let articulationAppearances: [MusicXMLArticulationAppearance]
        let editorial: MusicXMLEditorial?
        let notationEditorial: [Int: MusicXMLEditorial]
        let printDots: Bool?
        let printLyrics: Bool?
        let printLedgerLines: Bool?
        let reservesInvisibleSpacing: Bool
        let filled: Bool?
        let noteheadParenthesized: Bool
        let noteheadBracketed: Bool
    }

    // Empty storage represents the defaults; a populated buffer holds one immutable value.
    private let storage: ContiguousArray<Value>

    public var note: MusicXMLStyle {
        storage.isEmpty ? .init(attributes: [:]) : storage[0].note
    }
    public var dots: [MusicXMLStyle] {
        storage.isEmpty ? [] : storage[0].dots
    }
    public var stem: MusicXMLStyle {
        storage.isEmpty ? .init(attributes: [:]) : storage[0].stem
    }
    public var notehead: MusicXMLStyle {
        storage.isEmpty ? .init(attributes: [:]) : storage[0].notehead
    }
    public var noteheadShape: MusicXMLNoteheadShape? {
        storage.isEmpty ? .normal : storage[0].noteheadShape
    }
    public var accidental: MusicXMLAccidental {
        storage.isEmpty ? .init(kind: nil, isExplicit: false, style: .init(attributes: [:])) : storage[0].accidental
    }
    public var noteheadTextRuns: [MusicXMLNoteheadTextRun] {
        storage.isEmpty ? [] : storage[0].noteheadTextRuns
    }
    public var lyrics: [MusicXMLWrittenLyric] {
        storage.isEmpty ? [] : storage[0].lyrics
    }
    public var restDisplayPosition: MusicXMLRestDisplayPosition? {
        storage.isEmpty ? nil : storage[0].restDisplayPosition
    }
    public var noteTypeSize: MusicXMLNoteSize? {
        storage.isEmpty ? nil : storage[0].noteTypeSize
    }
    public var unsupportedNoteTypeSizeToken: String? {
        storage.isEmpty ? nil : storage[0].unsupportedNoteTypeSizeToken
    }
    public var hasNoteTypeSize: Bool { noteTypeSize != nil || unsupportedNoteTypeSizeToken != nil }
    public var nonArpeggiates: [MusicXMLNonArpeggiate] {
        storage.isEmpty ? [] : storage[0].nonArpeggiates
    }
    public var articulationAppearances: [MusicXMLArticulationAppearance] {
        storage.isEmpty ? [] : storage[0].articulationAppearances
    }
    public var editorial: MusicXMLEditorial? {
        storage.isEmpty ? nil : storage[0].editorial
    }
    public var notationEditorial: [Int: MusicXMLEditorial] {
        storage.isEmpty ? [:] : storage[0].notationEditorial
    }
    public var printDots: Bool? {
        storage.isEmpty ? nil : storage[0].printDots
    }
    public var printLyrics: Bool? {
        storage.isEmpty ? nil : storage[0].printLyrics
    }
    public var printLedgerLines: Bool? {
        storage.isEmpty ? nil : storage[0].printLedgerLines
    }
    public var reservesInvisibleSpacing: Bool {
        storage.isEmpty ? true : storage[0].reservesInvisibleSpacing
    }
    public var filled: Bool? {
        storage.isEmpty ? nil : storage[0].filled
    }
    public var noteheadParenthesized: Bool {
        storage.isEmpty ? false : storage[0].noteheadParenthesized
    }
    public var noteheadBracketed: Bool {
        storage.isEmpty ? false : storage[0].noteheadBracketed
    }

    public init(note: MusicXMLStyle = .init(), dots: [MusicXMLStyle] = [], stem: MusicXMLStyle = .init(),
                notehead: MusicXMLStyle = .init(), noteheadShape: MusicXMLNoteheadShape? = .normal,
                accidental: MusicXMLAccidental = .init(kind: nil, isExplicit: false),
                noteheadTextRuns: [MusicXMLNoteheadTextRun] = [], lyrics: [MusicXMLWrittenLyric] = [],
                restDisplayPosition: MusicXMLRestDisplayPosition? = nil, noteTypeSize: MusicXMLNoteSize? = nil,
                unsupportedNoteTypeSizeToken: String? = nil,
                nonArpeggiates: [MusicXMLNonArpeggiate] = [], articulationAppearances: [MusicXMLArticulationAppearance] = [],
                editorial: MusicXMLEditorial? = nil, notationEditorial: [Int: MusicXMLEditorial] = [:],
                printDots: Bool? = nil, printLyrics: Bool? = nil, printLedgerLines: Bool? = nil,
                reservesInvisibleSpacing: Bool = true, filled: Bool? = nil,
                noteheadParenthesized: Bool = false, noteheadBracketed: Bool = false) {
        let unsupportedSize = noteTypeSize == nil ? unsupportedNoteTypeSizeToken : nil
        if note.hasEmptyStorage && dots.isEmpty && stem.hasEmptyStorage && notehead.hasEmptyStorage
            && noteheadShape == .normal
            && accidental.kind == nil && !accidental.isExplicit && !accidental.isSupportedToken
            && accidental.style.hasEmptyStorage && !accidental.parentheses && !accidental.bracket
            && accidental.cautionary == nil && accidental.editorial == nil && accidental.rawToken == nil
            && noteheadTextRuns.isEmpty && lyrics.isEmpty && restDisplayPosition == nil
            && noteTypeSize == nil && unsupportedSize == nil
            && nonArpeggiates.isEmpty && articulationAppearances.isEmpty
            && editorial == nil && notationEditorial.isEmpty
            && printDots == nil && printLyrics == nil && printLedgerLines == nil
            && reservesInvisibleSpacing && filled == nil && !noteheadParenthesized && !noteheadBracketed {
            storage = []
        } else {
            storage = [Value(note: note, dots: dots, stem: stem, notehead: notehead,
                noteheadShape: noteheadShape, accidental: accidental, noteheadTextRuns: noteheadTextRuns,
                lyrics: lyrics, restDisplayPosition: restDisplayPosition, noteTypeSize: noteTypeSize,
                unsupportedNoteTypeSizeToken: unsupportedSize, nonArpeggiates: nonArpeggiates,
                articulationAppearances: articulationAppearances, editorial: editorial,
                notationEditorial: notationEditorial, printDots: printDots, printLyrics: printLyrics,
                printLedgerLines: printLedgerLines, reservesInvisibleSpacing: reservesInvisibleSpacing,
                filled: filled, noteheadParenthesized: noteheadParenthesized, noteheadBracketed: noteheadBracketed)]
        }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.note == rhs.note
        && lhs.dots == rhs.dots
        && lhs.stem == rhs.stem
        && lhs.notehead == rhs.notehead
        && lhs.noteheadShape == rhs.noteheadShape
        && lhs.accidental == rhs.accidental
        && lhs.noteheadTextRuns == rhs.noteheadTextRuns
        && lhs.lyrics == rhs.lyrics
        && lhs.restDisplayPosition == rhs.restDisplayPosition
        && lhs.noteTypeSize == rhs.noteTypeSize
        && lhs.unsupportedNoteTypeSizeToken == rhs.unsupportedNoteTypeSizeToken
        && lhs.nonArpeggiates == rhs.nonArpeggiates
        && lhs.articulationAppearances == rhs.articulationAppearances
        && lhs.editorial == rhs.editorial
        && lhs.notationEditorial == rhs.notationEditorial
        && lhs.printDots == rhs.printDots
        && lhs.printLyrics == rhs.printLyrics
        && lhs.printLedgerLines == rhs.printLedgerLines
        && lhs.reservesInvisibleSpacing == rhs.reservesInvisibleSpacing
        && lhs.filled == rhs.filled
        && lhs.noteheadParenthesized == rhs.noteheadParenthesized
        && lhs.noteheadBracketed == rhs.noteheadBracketed
    }
    init(noteheadAttributes: [String:String], noteheadTextRuns: [MusicXMLNoteheadTextRun] = [],
         accidentalAttributes: [String:String] = [:], restDisplayPosition: MusicXMLRestDisplayPosition? = nil,
         noteTypeSizeToken: String? = nil, nonArpeggiates: [MusicXMLNonArpeggiate] = [],
         articulationAppearances: [MusicXMLArticulationAppearance] = [], noteAttributes: [String:String] = [:],
         dotAttributes: [[String:String]] = [], stemAttributes: [String:String] = [:],
         lyrics: [MusicXMLWrittenLyric] = [], editorial: MusicXMLEditorial? = nil,
         notationEditorial: [Int:MusicXMLEditorial] = [:], noteheadToken: String? = nil,
         accidentalToken: String? = nil, hasAccidental: Bool = false) {
        self.init(note: .init(attributes: noteAttributes), dots: dotAttributes.map(MusicXMLStyle.init(attributes:)),
            stem: .init(attributes: stemAttributes), notehead: .init(attributes: noteheadAttributes),
            noteheadShape: noteheadToken.map { MusicXMLNoteheadShape(rawValue: $0) } ?? .normal,
            accidental: .init(token: accidentalToken, attributes: accidentalAttributes, isExplicit: hasAccidental),
            noteheadTextRuns: noteheadTextRuns, lyrics: lyrics, restDisplayPosition: restDisplayPosition,
            noteTypeSize: MusicXMLLexical.xmlToken(noteTypeSizeToken).flatMap(MusicXMLNoteSize.init(rawValue:)),
            unsupportedNoteTypeSizeToken: noteTypeSizeToken,
            nonArpeggiates: nonArpeggiates, articulationAppearances: articulationAppearances,
            editorial: editorial, notationEditorial: notationEditorial,
            printDots: MusicXMLLexical.yesNo(noteAttributes["print-dot"]),
            printLyrics: MusicXMLLexical.yesNo(noteAttributes["print-lyric"]),
            printLedgerLines: MusicXMLLexical.yesNo(noteAttributes["print-leger"]),
            reservesInvisibleSpacing: MusicXMLLexical.yesNo(noteAttributes["print-spacing"]) != false,
            filled: MusicXMLLexical.yesNo(noteheadAttributes["filled"]),
            noteheadParenthesized: noteheadAttributes["parentheses"].map { MusicXMLLexical.yesNo($0) == true } ?? editorial?.parentheses ?? false,
            noteheadBracketed: editorial?.bracket == true)
    }
    public func isReferenceNotation(_ ordinal: Int?) -> Bool {
        editorial?.isReference == true || ordinal.flatMap { notationEditorial[$0] }?.isReference == true
    }
}
