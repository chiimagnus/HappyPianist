import MusicCore

/// Resolved engraving attributes of the visible source note owning a shared stem.
/// Coordinates remain in global staff spaces until viewport projection.
struct GrandStaffWrittenStem: Equatable, Sendable {
    let position: GrandStaffWrittenPosition?
    let argb: UInt32?
    let noteARGB: UInt32?
    let staffNumber: Int
    let noteheadLeft: Double

    init?(attributes: ScoreWrittenStyle, staffNumber: Int, noteheadLeft: Double, noteARGB: UInt32? = nil) {
        let position = GrandStaffWrittenPosition(attributes)
        let argb = attributes.color ?? noteARGB
        guard position != nil || argb != nil else { return nil }
        self.position = position
        self.argb = argb
        self.noteARGB = noteARGB
        self.staffNumber = staffNumber
        self.noteheadLeft = noteheadLeft
    }

    func tipX(automatic: Double) -> Double {
        position?.x(automatic: automatic, origin: noteheadLeft) ?? automatic
    }

    func horizontalBounds(automatic: Double, halfStroke: Double) -> ClosedRange<Double>? {
        let tip = tipX(automatic: automatic)
        let lower = min(automatic, tip) - halfStroke, upper = max(automatic, tip) + halfStroke
        guard GrandStaffStaffGeometry.Dimensions.canRepresent([lower, upper, upper - lower]) else { return nil }
        return lower...upper
    }

    /// Positive relative-y extends either stem direction. A shortening request
    /// that reverses the extension is ignored, as required by MusicXML.
    /// All y coordinates are positive upwards, in one common coordinate system.
    func tipY(automatic: Double, noteCenter: Double, staffTop: Double,
              direction: GrandStaffStemDirection) -> Double {
        let sign = direction == .up ? 1.0 : -1.0
        var base = automatic
        if let absolute = position?.defaultY {
            let proposed = staffTop + absolute
            if (proposed - noteCenter) * sign >= 0 { base = proposed }
        }
        if let relative = position?.relativeY {
            let proposed = base + relative * sign
            if (proposed - noteCenter) * sign >= 0 { base = proposed }
        }
        return base
    }
}
