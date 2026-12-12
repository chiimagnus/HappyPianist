import Foundation

public enum MusicXMLScoreOrder: String, Codable, Equatable, Sendable {
    case written
    case performed
}

public struct MusicXMLOrderSelection: Codable, Equatable, Sendable {
    public let requested: MusicXMLScoreOrder
    public let applied: MusicXMLScoreOrder
    public let approximationReason: String?

    public init(
        requested: MusicXMLScoreOrder,
        applied: MusicXMLScoreOrder,
        approximationReason: String? = nil
    ) {
        self.requested = requested
        self.applied = applied
        self.approximationReason = approximationReason
    }

    public var diagnosticValue: String {
        if let approximationReason {
            return "requested=\(requested.rawValue),applied=\(applied.rawValue),approximation=\(approximationReason)"
        }
        return "requested=\(requested.rawValue),applied=\(applied.rawValue)"
    }
}

public struct MusicXMLStructureExpansionResult: Equatable, Sendable {
    public let score: MusicXMLScore
    public let approximationReason: String?
    public let didExpand: Bool

    init(score: MusicXMLScore, approximationReason: String?, didExpand: Bool = false) {
        self.score = score; self.approximationReason = approximationReason; self.didExpand = didExpand
    }
}
