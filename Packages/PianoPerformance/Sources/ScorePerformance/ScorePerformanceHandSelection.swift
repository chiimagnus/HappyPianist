import MusicCore

public enum ScorePerformanceHandSelection: Equatable, Sendable {
    case both
    case right
    case left

    public var focusedHand: ScoreHand? {
        switch self {
        case .both:
            nil
        case .right:
            .right
        case .left:
            .left
        }
    }

    public func allows(hand: ScoreHand) -> Bool {
        guard let focusedHand else { return true }
        return hand == focusedHand
    }
}
