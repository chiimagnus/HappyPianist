import Foundation
import MusicCore

/// One independently permitted acoustic bridge and its two consecutive written attacks.
/// Endpoint names refer to the unchanged mechanical contact timeline.
public struct PianoFingerDamperBridge: Codable, Equatable, Sendable {
    public enum AuthoredSupport: String, Codable, Sendable { case fullSustain }
    public let from: String
    public let to: String
    public let window: ClosedRange<Double>
    public let authoredSupport: AuthoredSupport?

    public init(from: String, to: String, window: ClosedRange<Double>, authoredSupport: AuthoredSupport? = nil) {
        self.from = from
        self.to = to
        self.window = window
        self.authoredSupport = authoredSupport
    }

    public func activatedPrediction(after previous: String, hand: ScoreHand,
                                    fromFinger: Int, toFinger: Int) -> ClosedRange<Double>? {
        guard authoredSupport == nil, from == previous, hand != .unknown, fromFinger == toFinger
        else { return nil }
        return window
    }

    public static func events(for window: ClosedRange<Double>,
                              leadInSeconds: Double) -> [ScorePerformanceChannelEvent] {
        [
            .init(timeSeconds: window.lowerBound + leadInSeconds, kind: .controlChange(controller: 64, value: 127)),
            .init(timeSeconds: window.upperBound + leadInSeconds, kind: .controlChange(controller: 64, value: 0)),
        ]
    }
}
