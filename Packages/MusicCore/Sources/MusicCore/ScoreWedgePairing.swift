import Foundation

/// Already-associated written endpoints, independent of dynamics interpolation and engraving.
public struct ScoreWedgePairing: Equatable, Sendable {
    public struct Span: Equatable, Sendable {
        public let startIndex: Int
        public let continuationIndices: [Int]
        public let stopIndex: Int
        public init(startIndex: Int, continuationIndices: [Int] = [], stopIndex: Int) {
            self.startIndex = startIndex
            self.continuationIndices = continuationIndices
            self.stopIndex = stopIndex
        }
    }

    public struct Issue: Equatable, Sendable {
        public enum Reason: String, Sendable {
            case invalidNumber = "wedge-invalid-number"
            case unsupportedType = "wedge-unsupported-type"
            case replacedStart = "wedge-start-replaced-before-stop"
            case missingStop = "wedge-start-without-stop"
            case missingStart = "wedge-stop-without-start"
            case orphanContinuation = "wedge-continue-without-start"
            case ambiguousEndpoint = "wedge-ambiguous-endpoint"
        }

        public let index: Int
        public let reason: Reason
        public init(index: Int, reason: Reason) {
            self.index = index
            self.reason = reason
        }
    }

    public let spans: [Span]
    public let issues: [Issue]

    public init(spans: [Span] = [], issues: [Issue] = []) {
        self.spans = spans
        self.issues = issues
    }
}
