import MusicCore

/// Written position values use global tenths, independent of glyph size.
/// Both coordinates are positive right/up; callers supply the owning origin.
struct GrandStaffWrittenPosition: Equatable, Sendable {
    let defaultX: Double?
    let defaultY: Double?
    let relativeX: Double?
    let relativeY: Double?

    init?(_ attributes: ScoreWrittenStyle) {
        defaultX = GrandStaffLineStyle.staffSpaces(attributes.position.defaultX)
        relativeX = GrandStaffLineStyle.staffSpaces(attributes.position.relativeX)
        defaultY = GrandStaffLineStyle.staffSpaces(attributes.position.defaultY)
        relativeY = GrandStaffLineStyle.staffSpaces(attributes.position.relativeY)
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
