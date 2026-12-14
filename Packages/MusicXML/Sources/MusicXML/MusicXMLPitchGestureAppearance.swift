/// Typed empty-line declarations on scoop, plop, doit and falloff.
public struct MusicXMLPitchGestureAppearance: Equatable, Sendable {
    public enum Shape: String, CaseIterable, Sendable { case straight, curved }
    public enum Length: String, CaseIterable, Sendable { case short, medium, long }

    /// Nil retains an omitted declaration; engraving policy resolves it later.
    public let shape: Shape?
    public let length: Length?
    public let lineType: MusicXMLLineType?
    public let dashLength: Double?
    public let spaceLength: Double?

    public init(shape: Shape? = nil, length: Length? = nil,
                lineType: MusicXMLLineType? = nil,
                dashLength: Double? = nil, spaceLength: Double? = nil) {
        self.shape = shape
        self.length = length
        self.lineType = lineType
        self.dashLength = dashLength
        self.spaceLength = spaceLength
    }

    init?(attributes: [String: String]) {
        let shape = MusicXMLLexical.xmlToken(attributes["line-shape"]).flatMap(Shape.init(rawValue:))
        let length = MusicXMLLexical.xmlToken(attributes["line-length"]).flatMap(Length.init(rawValue:))
        let type = MusicXMLLexical.xmlToken(attributes["line-type"]).flatMap(MusicXMLLineType.init(rawValue:))
        guard attributes["line-shape"] == nil || shape != nil,
              attributes["line-length"] == nil || length != nil,
              attributes["line-type"] == nil || type != nil else { return nil }
        let line = MusicXMLLineStyle(attributes: attributes)
        guard attributes["dash-length"] == nil || line.dashLength != nil,
              attributes["space-length"] == nil || line.spaceLength != nil else { return nil }
        self.init(shape: shape, length: length, lineType: type,
                  dashLength: line.dashLength, spaceLength: line.spaceLength)
    }
}
