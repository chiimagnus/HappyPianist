/// A single-note indeterminate pitch gesture. Dash distances use global tenths;
/// source position and visibility remain owned by its articulation appearance.
public struct ScorePitchGestureAppearance: Equatable, Sendable {
    public enum Shape: String, CaseIterable, Sendable { case straight, curved }
    public enum Length: String, CaseIterable, Sendable { case short, medium, long }

    /// Nil retains an omitted declaration; engraving policy resolves it later.
    public let shape: Shape?
    public let length: Length?
    public let lineType: ScoreWrittenLineType?
    public let dashLength: Double?
    public let spaceLength: Double?

    public init(shape: Shape? = nil, length: Length? = nil,
                lineType: ScoreWrittenLineType? = nil,
                dashLength: Double? = nil, spaceLength: Double? = nil) {
        self.shape = shape
        self.length = length
        self.lineType = lineType
        self.dashLength = dashLength
        self.spaceLength = spaceLength
    }
}
