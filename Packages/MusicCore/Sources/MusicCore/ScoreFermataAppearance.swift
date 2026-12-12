import Foundation

/// The written hold sign does not determine the duration of the performed hold.
public struct ScoreFermataAppearance: Equatable, Sendable {
    public enum Shape: String, CaseIterable, Sendable {
        case normal, angled, square
        case doubleAngled = "double-angled"
        case doubleSquare = "double-square"
        case doubleDot = "double-dot"
        case halfCurve = "half-curve"
        case curlew
    }

    public enum Orientation: String, CaseIterable, Sendable {
        case upright, inverted
    }

    public let shape: Shape?
    public let orientation: Orientation?
    public let style: ScoreWrittenStyle
    public let isPrintObjectVisible: Bool

    public init(shape: Shape? = .normal, orientation: Orientation? = .upright,
                style: ScoreWrittenStyle = .init(), isPrintObjectVisible: Bool = true) {
        self.shape = shape
        self.orientation = orientation
        self.style = style
        self.isPrintObjectVisible = isPrintObjectVisible
    }

    public var isRenderable: Bool { shape != nil && orientation != nil }
}
