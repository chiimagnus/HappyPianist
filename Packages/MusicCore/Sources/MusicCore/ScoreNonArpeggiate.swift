/// A written bracket endpoint; never changes the performed onset.
public struct ScoreNonArpeggiate: Equatable, Sendable {
    public enum End: String, Sendable { case top, bottom }
    public let sourceID: ScoreNotationSourceID
    public let end: End?
    public let style: ScoreWrittenStyle
    public let isPrintObjectVisible: Bool

    public init(sourceID: ScoreNotationSourceID, end: End?, style: ScoreWrittenStyle = .init(),
                isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID
        self.end = end
        self.style = style
        self.isPrintObjectVisible = isPrintObjectVisible
    }
}

/// Source-associated brackets, supplied by the format adapter.
public struct ScoreNonArpeggiatePairing: Equatable, Sendable {
    public struct Span: Equatable, Sendable {
        public let top: ScoreNonArpeggiate
        public let bottom: ScoreNonArpeggiate

        public init(top: ScoreNonArpeggiate, bottom: ScoreNonArpeggiate) {
            self.top = top
            self.bottom = bottom
        }
    }

    public let spans: [Span]
    public let invalidEndpoints: [ScoreNonArpeggiate]

    public init(spans: [Span] = [], invalidEndpoints: [ScoreNonArpeggiate] = []) {
        self.spans = spans
        self.invalidEndpoints = invalidEndpoints
    }
}
