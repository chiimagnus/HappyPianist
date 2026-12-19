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

    public func usesPedal(fromHand: ScoreHand, fromFinger: Int, toHand: ScoreHand, toFinger: Int) -> Bool {
        fromHand == toHand && fromHand != .unknown && fromFinger == toFinger
    }

    public func predictedEvents(leadInSeconds: Double) -> [ScorePerformanceChannelEvent] {
        guard authoredSupport == nil else { return [] }
        return [
            .init(timeSeconds: window.lowerBound + leadInSeconds, kind: .controlChange(controller: 64, value: 127)),
            .init(timeSeconds: window.upperBound + leadInSeconds, kind: .controlChange(controller: 64, value: 0)),
        ]
    }
}
