/// MusicXML position values use global tenths, independent of glyph size.
/// Both coordinates are positive right/up; callers supply the owning origin.
struct GrandStaffWrittenPosition: Equatable, Sendable {
    let defaultX: Double?
    let defaultY: Double?
    let relativeX: Double?
    let relativeY: Double?

    init?(_ attributes: [String: String]) {
        defaultX = GrandStaffLineStyle.staffSpaces(attributes["default-x"], within: -256...256)
        relativeX = GrandStaffLineStyle.staffSpaces(attributes["relative-x"], within: -256...256)
        defaultY = GrandStaffLineStyle.staffSpaces(attributes["default-y"], within: -64...64)
        relativeY = GrandStaffLineStyle.staffSpaces(attributes["relative-y"], within: -64...64)
        guard defaultX != nil || defaultY != nil || relativeX != nil || relativeY != nil else { return nil }
    }

    var hasHorizontal: Bool { defaultX != nil || relativeX != nil }

    func x(automatic: Double, origin: Double) -> Double {
        defaultX.map { origin + ($0 + (relativeX ?? 0)) } ?? (automatic + (relativeX ?? 0))
    }

    func y(automatic: Double, origin: Double) -> Double {
        defaultY.map { origin + ($0 + (relativeY ?? 0)) } ?? (automatic + (relativeY ?? 0))
    }
}
