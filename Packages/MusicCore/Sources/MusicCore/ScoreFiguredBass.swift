/// Format-neutral figures. Timing and source associations are supplied by the source adapter.
public struct ScoreFiguredBass: Equatable, Sendable {
    public enum Issue: Equatable, Sendable {
        case missingFollowingNote, unavailableNoteOccurrence, invalidDuration, invalidOffset, invalidStaff, unrepresentablePosition
    }
    public struct Symbol: Equatable, Sendable {
        public enum Stroke: Equatable, Sendable { case slash, backSlash, vertical }
        public enum Kind: Equatable, Sendable { case text(String), accidental(ScoreWrittenAccidental?), plus, overstrike(Stroke) }
        public let kind: Kind
        public let style: ScoreWrittenStyle
        public init(kind: Kind, style: ScoreWrittenStyle = .init()) { self.kind = kind; self.style = style }
    }
    public struct Extension: Equatable, Sendable {
        public enum Role: Equatable, Sendable { case start, continuation, stop, automatic }
        public let role: Role?
        public let style: ScoreWrittenStyle
        public init(role: Role?, style: ScoreWrittenStyle = .init()) { self.role = role; self.style = style }
    }
    public struct Figure: Equatable, Sendable {
        public let prefix: Symbol?
        public let number: ScoreHarmony.Text?
        public let suffix: Symbol?
        public let extensionLine: Extension?
        public let editorial: ScoreEditorial?
        public init(prefix: Symbol? = nil, number: ScoreHarmony.Text? = nil, suffix: Symbol? = nil,
                    extensionLine: Extension? = nil, editorial: ScoreEditorial? = nil) {
            self.prefix = prefix; self.number = number; self.suffix = suffix
            self.extensionLine = extensionLine; self.editorial = editorial
        }
    }
    public struct ExtensionSpan: Equatable, Sendable {
        public struct Endpoint: Equatable, Sendable {
            public let measure: ScoreMeasureOccurrenceID
            public let declarationOrdinal: Int
            public let figureIndex: Int
            public init(measure: ScoreMeasureOccurrenceID, declarationOrdinal: Int, figureIndex: Int) {
                self.measure = measure; self.declarationOrdinal = declarationOrdinal; self.figureIndex = figureIndex
            }
        }
        public let figureIndex: Int
        public let endTick: Int
        public let end: Endpoint?
        public init(figureIndex: Int, endTick: Int, end: Endpoint? = nil) {
            self.figureIndex = figureIndex; self.endTick = endTick; self.end = end
        }
    }
    public let figures: [Figure]
    public let extensionSpans: [ExtensionSpan]
    public let unresolvedExtensionIndices: [Int]
    public let parentheses: Bool?
    public let durationTicks: Int?
    public let issue: Issue?
    public let hasUnsupportedDeclaration: Bool
    public let isPrintObjectVisible: Bool?
    public let hasUnsupportedVisibility: Bool
    public let isPrintSpacingPreserved: Bool?
    public let hasUnsupportedPrintSpacing: Bool
    public init(figures: [Figure], extensionSpans: [ExtensionSpan] = [], unresolvedExtensionIndices: [Int] = [], parentheses: Bool? = nil, durationTicks: Int? = nil, issue: Issue? = nil,
                hasUnsupportedDeclaration: Bool = false, isPrintObjectVisible: Bool? = nil,
                hasUnsupportedVisibility: Bool = false, isPrintSpacingPreserved: Bool? = nil,
                hasUnsupportedPrintSpacing: Bool = false) {
        self.figures = figures; self.extensionSpans = extensionSpans
        self.unresolvedExtensionIndices = unresolvedExtensionIndices; self.parentheses = parentheses; self.durationTicks = durationTicks
        self.issue = issue; self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
        self.isPrintObjectVisible = isPrintObjectVisible; self.hasUnsupportedVisibility = hasUnsupportedVisibility
        self.isPrintSpacingPreserved = isPrintSpacingPreserved
        self.hasUnsupportedPrintSpacing = hasUnsupportedPrintSpacing
    }
}
