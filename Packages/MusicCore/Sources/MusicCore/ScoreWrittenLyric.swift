/// Ordered lyric underlay attached to one written note.
public struct ScoreWrittenLyric: Equatable, Sendable {
    public struct Verse: Equatable, Hashable, Sendable {
        public let number: String?
        public let name: String?
        public init(number: String?, name: String?) {
            self.number = number
            self.name = name
        }
    }

    public enum Syllabic: Equatable, Sendable { case single, begin, middle, end }
    public enum Extension: Equatable, Sendable { case start, continuation, stop, automatic }

    public struct Component: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case text, elision, syllabic(Syllabic?), extend(Extension?), endLine, endParagraph, unsupported
        }
        public let kind: Kind
        public let text: String
        public let style: ScoreWrittenStyle

        public init(kind: Kind, text: String = "", style: ScoreWrittenStyle = .init()) {
            self.kind = kind
            self.text = text
            self.style = style
        }
    }

    public let initialSyllabic: Syllabic?
    public let finalSyllabic: Syllabic?
    public let declaredVerse: Verse
    public let verse: Verse
    public let style: ScoreWrittenStyle
    public let components: [Component]
    public let isPrintObjectVisible: Bool?
    public let timeOnlyPasses: [Int]?
    public let editorial: ScoreEditorial?

    public init(verse: Verse, declaredVerse: Verse, initialSyllabic: Syllabic? = nil, finalSyllabic: Syllabic? = nil, style: ScoreWrittenStyle = .init(), components: [Component],
                isPrintObjectVisible: Bool? = nil, timeOnlyPasses: [Int]? = nil,
                editorial: ScoreEditorial? = nil) {
        self.initialSyllabic = initialSyllabic
        self.finalSyllabic = finalSyllabic
        self.declaredVerse = declaredVerse
        self.verse = verse
        self.style = style
        self.components = components
        self.isPrintObjectVisible = isPrintObjectVisible
        self.timeOnlyPasses = timeOnlyPasses
        self.editorial = editorial
    }

    public func isPrinted(note: ScoreNoteAppearance, isNotePrinted: Bool) -> Bool {
        isPrintObjectVisible ?? note.printsLyrics(isObjectVisible: isNotePrinted)
    }

    public func applies(toRepeatPass pass: Int?) -> Bool {
        guard let pass, let timeOnlyPasses else { return true }
        return timeOnlyPasses.contains(pass)
    }
}
