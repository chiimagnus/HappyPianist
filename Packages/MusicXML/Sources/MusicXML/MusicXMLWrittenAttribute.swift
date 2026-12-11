import MusicCore

/// Ordered source declaration for written staff layout and measure abbreviations.
/// Keep the XML tree and its source coordinate, not a derived playback event.
public struct MusicXMLWrittenAttribute: Equatable, Sendable {
    public let sourceMeasureID: ScoreSourceMeasureID
    public let sourceOrdinal: Int
    public let offsetTicks: Int
    public let declaredStaffCount: Int?
    public let element: MusicXMLWrittenElement
}
