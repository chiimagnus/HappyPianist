import CoreGraphics
import MusicCore

/// A group signature reuses the ordinary meter engraving. Its outline is uniformly
/// enlarged across the real visible member frames; source offsets remain global.
struct GrandStaffGroupMeterInk: Equatable, Sendable {
    struct Declaration {
        let id: String
        let staff: Int
        let meter: ScoreMeter
        var automaticX: Double = 0
    }
    struct Placement {
        let ink: GrandStaffMeterInk.Placement
        /// Downwards from the frame origin, in global staff spaces.
        let centerY: Double
    }
    let identity: ScoreStaffLayout.GroupSpan.Identity
    let staffNumbers: [Int]
    let ownerStaff: Int
    let meter: ScoreMeter
    var sourceIDs: [String]
    var automaticX: Double

    func placed(in frame: GrandStaffStaffGeometry.Frame, metrics: GrandStaffEngravingMetrics) -> Placement? {
        let visible = staffNumbers.filter { frame.staff($0).prints }
        guard let first = visible.first, let last = visible.last, frame.staff(ownerStaff).prints,
              frame.isRepresentable, let ink = GrandStaffMeterInk.make(meter, metrics: metrics) else { return nil }
        let top = Double((frame.staff(first).top - frame.origin) / frame.unit)
        let bottom = Double((frame.staff(last).bottom - frame.origin) / frame.unit)
        let dimensions = frame.staff(ownerStaff).dimensions
        // Group-wide default sizing fits the visible frame. Only a source's
        // explicit notation percentage adjusts that fit; inherited staff size
        // already contributes to the span and must not shrink it again.
        let notationScale = (frame.state.definition(ownerStaff).notationSizePercent ?? 100) / 100
        let scale = bottom > top ? (bottom - top) / 4 * notationScale : dimensions.inkScale
        let center = (top + bottom) / 2
        let ownerTop = Double((frame.staff(ownerStaff).top - frame.origin) / frame.unit)
        guard let placed = ink.placed(meter.style, automaticX: automaticX, scale: scale,
            positionOriginY: center - ownerTop) else { return nil }
        return .init(ink: placed, centerY: center)
    }

    static func make(_ declarations: [Declaration], frame: GrandStaffStaffGeometry.Frame,
                     metrics: GrandStaffEngravingMetrics) -> [Self] {
        var result: [Self] = []
        var cursor = declarations.map(\.automaticX).max() ?? 0
        for group in frame.state.groups where group.hasGroupTime {
            let visible = group.staffNumbers.filter { frame.staff($0).prints }
            var signatures: [Self] = []
            for source in declarations where visible.contains(source.staff) {
                let notationSize = frame.state.definition(source.staff).notationSizePercent ?? 100
                let duplicate = signatures.firstIndex { previous in
                    let previousSize = frame.state.definition(previous.ownerStaff).notationSizePercent ?? 100
                    return previous.meter == source.meter && previousSize == notationSize
                        && (source.meter.style.position.defaultY == nil || previous.ownerStaff == source.staff)
                }
                if let duplicate { signatures[duplicate].sourceIDs.append(source.id) }
                else {
                    signatures.append(.init(identity: group.identity, staffNumbers: group.staffNumbers,
                        ownerStaff: source.staff, meter: source.meter, sourceIDs: [source.id], automaticX: cursor))
                }
            }
            for var signature in signatures {
                signature.automaticX = cursor
                guard let placement = signature.placed(in: frame, metrics: metrics) else { continue }
                result.append(signature)
                cursor = max(cursor, placement.ink.bounds.maxX) + 0.6
            }
        }
        return result
    }
}
