import Foundation

/// 本机回放的二值踏板判定，不改变源 CC 深度或各处的时序规则。
public enum PianoPedalSwitch {
    public static func isDown(_ value: UInt8) -> Bool { value >= 64 }

    public static func binaryOutputValue(_ sourceValue: UInt8) -> UInt8 {
        isDown(sourceValue) ? 127 : 0
    }
}

public struct ScorePerformanceChannelEvent: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case noteOn(midi: Int, velocity: UInt8)
        case noteOff(midi: Int)
        case controlChange(controller: UInt8, value: UInt8)
        case pitchBend(value: UInt16)
        case programChange(program: UInt8)
        case channelPressure(value: UInt8)
        case polyPressure(midi: Int, value: UInt8)
    }

    public let sourceEventID: String?
    public let timeSeconds: TimeInterval
    public let kind: Kind

    public init(
        sourceEventID: String? = nil,
        timeSeconds: TimeInterval,
        kind: Kind
    ) {
        self.sourceEventID = sourceEventID
        self.timeSeconds = timeSeconds
        self.kind = kind
    }

    /// Stable playback order, retaining input order among equal-time peers.
    public static func playbackOrdered(_ events: [ScorePerformanceChannelEvent]) -> [ScorePerformanceChannelEvent] {
        events.enumerated().sorted { lhs, rhs in
            if lhs.element.timeSeconds != rhs.element.timeSeconds {
                return lhs.element.timeSeconds < rhs.element.timeSeconds
            }
            if eventPriority(lhs.element.kind) != eventPriority(rhs.element.kind) {
                return eventPriority(lhs.element.kind) < eventPriority(rhs.element.kind)
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    private static func eventPriority(_ kind: Kind) -> Int {
        switch kind {
        case .noteOff: 0
        case .controlChange, .programChange, .pitchBend, .channelPressure, .polyPressure: 1
        case .noteOn: 2
        }
    }
}
