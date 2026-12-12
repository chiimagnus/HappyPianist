/// Ordered lyric underlay attached to one written note. It has no sounding
/// interpretation in the piano performance plan.
public struct ScoreWrittenLyric: Equatable, Sendable {
    public struct Verse: Equatable, Hashable, Sendable {
        public let number: String?
        public let name: String?

        public init(number: String?, name: String?) {
            self.number = number
            self.name = name
        }
    }

    public struct Component: Equatable, Sendable {
        public let element: String
        public let text: String
        public let attributes: [String: String]

        public init(element: String, text: String, attributes: [String: String] = [:]) {
            self.element = element
            self.text = text
            self.attributes = attributes
        }
    }

    public let attributes: [String: String]
    public let components: [Component]
    public let timeOnlyPasses: [Int]?
    public let editorial: ScoreEditorial?

    public init(attributes: [String: String], components: [Component], timeOnlyPasses: [Int]? = nil,
                editorial: ScoreEditorial? = nil) {
        self.attributes = attributes
        self.components = components
        self.timeOnlyPasses = timeOnlyPasses
        self.editorial = editorial
    }

    public func verse(ordinal: Int) -> Verse {
        let name = attributes["name"]
        return .init(number: attributes["number"] ?? (name == nil ? String(ordinal + 1) : nil), name: name)
    }

    public func isPrinted(note: ScoreNoteAppearance, isNotePrinted: Bool) -> Bool {
        switch attributes["print-object"] {
        case "yes": true
        case "no": false
        default: note.printsLyrics(isObjectVisible: isNotePrinted)
        }
    }

    public func applies(toRepeatPass pass: Int?) -> Bool {
        guard let pass, let timeOnlyPasses else { return true }
        return timeOnlyPasses.contains(pass)
    }
}
