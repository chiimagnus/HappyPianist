import MusicCore

/// Ordered source declaration of a notational measure abbreviation.
/// The underlying MusicXML notes still describe every performed event.
public struct MusicXMLWrittenMeasureStyle: Equatable, Sendable {
    public let sourceMeasureID: ScoreSourceMeasureID
    public let sourceOrdinal: Int
    public let offsetTicks: Int
    public let declaredStaffCount: Int?
    public let element: MusicXMLWrittenElement
}
