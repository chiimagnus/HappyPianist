import MusicCore
import SwiftUI

/// Resolved ink at one written boundary. Spacing and the renderer consume
/// the same strokes, including independent styles on every displayed staff.
struct GrandStaffBarlineAppearance: Equatable, Sendable {
    struct Layer: Equatable, Sendable {
        let ink: GrandStaffBarlineInk
        let argb: UInt32?
        let offset: Double
    }

    struct Wing: Equatable, Sendable {
        let offset: Double
        let width: Double
        let direction: ScoreWrittenBarline.RepeatDirection
        let curved: Bool
        let argb: UInt32?

        static let reach = 1.65
        static let rise = 1.2

        var side: Double { direction == .forward ? 1 : -1 }
        var horizontalExtent: Double {
            max(abs(offset), abs(offset + side * Self.reach)) + width / 2
        }
    }

    let layers: [Layer]
    let forward: Bool
    let backward: Bool
    var wings: [Wing] = []
    var repeatDotFontRatio: Double = 1
    var editorialScale: Double = 1
    var enclosure: Path = .init()

    var repeatDotOffset: Double { strokeExtent * editorialScale + 0.35 * repeatDotFontRatio }

    var strokeExtent: Double {
        layers.map { abs($0.offset) + $0.ink.horizontalExtent }.max() ?? 0
    }

    var bodyExtent: Double {
        max(strokeExtent + (forward || backward ? 0.65 * repeatDotFontRatio / editorialScale : 0),
            wings.map(\.horizontalExtent).max() ?? 0) * editorialScale
    }

    var horizontalExtent: Double {
        enclosure.isEmpty ? bodyExtent : max(bodyExtent, abs(enclosure.boundingRect.minX), abs(enclosure.boundingRect.maxX))
    }

    var isVisible: Bool { !layers.isEmpty || forward || backward }
}

enum GrandStaffBarlineLayout {
    struct Boundary: Equatable, Sendable {
        let staffAnchors: [GrandStaffStaffAnchor.Reference]
        let appearance: GrandStaffBarlineAppearance
        var connection: ScoreStaffLayout.GroupSpan.Barline = .no
        var xOffset: Double = 0
        var position: GrandStaffHorizontalSpacingService.BoundaryPosition? = nil
        var staffNumbers: [Int] { staffAnchors.map(\.staff) }
    }

    static func prepare(
        implicitTicks: Set<Int>,
        written: [ScoreWrittenBarline],
        marks: [ScoreNotationProjection.Mark],
        metrics: GrandStaffEngravingMetrics = .init(),
        staffLayout: ScoreStaffLayout = .init(),
        measures: [ScoreMeasureSpan] = [],
        writtenMeasures: GrandStaffWrittenMeasureLayout = .init(),
        activeMeasureOccurrences: Set<ScoreMeasureOccurrenceID>? = nil,
        firstContentSource: (Int, ScoreMeasureOccurrenceID) -> ScoreSourceLocation? = { _, _ in nil }
    ) -> [Int: [Boundary]] {
        typealias Position = GrandStaffHorizontalSpacingService.BoundaryPosition
        struct SourceBoundary {
            let tick: Int
            let source: ScoreSourceLocation?
            let location: ScoreWrittenBarline.Location
            let implicit: Bool
            func position(_ writtenMeasures: GrandStaffWrittenMeasureLayout) -> Position {
                .init(tick: tick, source: source, location: location, writtenMeasures: writtenMeasures)
            }
        }
        struct BoundaryContext {
            let beforeTick: Int
            let afterTick: Int
            let beforeSource: ScoreSourceLocation?
            let afterSource: ScoreSourceLocation?
            let before: GrandStaffStaffGeometry.State
            let after: GrandStaffStaffGeometry.State
        }
        struct GroupSide {
            let group: ScoreStaffLayout.GroupSpan
            var members: Set<Int>
            let isBefore: Bool
        }
        let partByStaff = staffLayout.uniquePartByStaff
        // Index source declarations by actual measure occurrence once, not
        // by traversing the whole score at each boundary.
        let lastStaffSourceByMeasure = Dictionary(grouping: staffLayout.staves.values
            .flatMap { $0 }.compactMap(\.sourceLocation), by: \.measure)
            .compactMapValues { $0.sorted { $1.isAfter($0) }.last }
        func includes(_ source: ScoreSourceLocation?) -> Bool {
            guard let selected = activeMeasureOccurrences else { return true }
            return source.map { selected.contains($0.measure) } ?? false
        }
        let written = written.filter { includes($0.sourceLocation) }
        let validMeasures = measures.filter { $0.startTick <= $0.endTick }
        let firstVisit = validMeasures.map(\.occurrenceIndex).min()
        let initialTicks = Set(validMeasures.filter { $0.occurrenceIndex == firstVisit }.map(\.startTick))
        let measures = validMeasures.filter { activeMeasureOccurrences?.contains($0.occurrenceID) ?? true }
        // A typed barline owns its repeat ink, including its actual location,
        // color, wing and editorial treatment. Its projected mark is metadata,
        // not another boundary. Only genuinely unowned repeat marks supply ink.
        struct RepeatOwner: Hashable {
            let source: ScoreSourceLocation
            let tick: Int
            let staff: Int?
            let direction: ScoreWrittenBarline.RepeatDirection
        }
        let repeatOwners = Set(written.compactMap { bar in
            bar.repeatDirection.map { RepeatOwner(source: bar.sourceLocation, tick: bar.tick,
                staff: bar.staff, direction: $0) }
        })
        let repeats = marks.filter { mark in
            guard mark.kind == .repeatForward || mark.kind == .repeatBackward,
                  includes(mark.sourceLocation) else { return false }
            guard let source = mark.sourceLocation else { return true }
            let direction: ScoreWrittenBarline.RepeatDirection = mark.kind == .repeatForward ? .forward : .backward
            return !repeatOwners.contains(.init(source: source, tick: mark.tick,
                staff: mark.staff, direction: direction))
        }
        let writtenByPosition = Dictionary(grouping: written) {
            Position(tick: $0.tick, source: $0.sourceLocation, location: $0.location, writtenMeasures: writtenMeasures)
        }
        let repeatsByPosition = Dictionary(grouping: repeats) {
            Position(tick: $0.tick, source: $0.sourceLocation,
                location: $0.kind == .repeatBackward ? .right : .left, writtenMeasures: writtenMeasures)
        }
        var sources = measures.flatMap { measure in
            let right = SourceBoundary(tick: measure.endTick, source: .init(measure: measure.occurrenceID), location: .right, implicit: true)
            // The fixed header already owns the full score's first implicit
            // opening. Later visits retain their boundary even at the same tick.
            guard measure.occurrenceIndex != firstVisit else { return [right] }
            return [SourceBoundary(tick: measure.startTick, source: .init(measure: measure.occurrenceID), location: .left, implicit: true), right]
        }
        sources += written.map { .init(tick: $0.tick, source: $0.sourceLocation, location: $0.location, implicit: false) }
        sources += repeats.map { .init(tick: $0.tick, source: $0.sourceLocation,
            location: $0.kind == .repeatBackward ? .right : .left, implicit: false) }
        let ownedTicks = Set(sources.map(\.tick))
        if activeMeasureOccurrences == nil {
            sources += implicitTicks.subtracting(ownedTicks).subtracting(initialTicks)
                .map { .init(tick: $0, source: nil, location: .right, implicit: true) }
        }
        let byPosition = Dictionary(grouping: sources) { $0.position(writtenMeasures) }
        let ordered = byPosition.keys.sorted {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            if $0.visit != $1.visit { return ($0.visit ?? Int.min) < ($1.visit ?? Int.min) }
            if let a = $0.writtenAddress, let b = $1.writtenAddress {
                if a.offset != b.offset { return a.offset < b.offset }
                if a.zeroOrder != b.zeroOrder { return a.zeroOrder < b.zeroOrder }
            }
            if let a = $0.independentOwner, let b = $1.independentOwner, a != b {
                let left = a.sourceMeasureID, right = b.sourceMeasureID
                return (a.occurrenceIndex, left.sourceMeasureIndex, left.partID)
                    < (b.occurrenceIndex, right.sourceMeasureIndex, right.partID)
            }
            return !$0.isMiddle && $1.isMiddle
        }
        let resolved = ordered.map { position -> (Int, [Boundary]) in
            let tick = position.tick
            let declarations = writtenByPosition[position] ?? []
            let repeatMarks = repeatsByPosition[position] ?? []
            let owners = byPosition[position] ?? []
            // With no supplied measure spans, the caller's implicit tick
            // still supplies each staff's default. Local explicit none wins.
            let implicit = owners.contains(where: \.implicit)
                || (validMeasures.isEmpty && activeMeasureOccurrences == nil && implicitTicks.contains(tick))
            let implicitBefore = implicit && (activeMeasureOccurrences == nil
                || owners.contains { $0.implicit && $0.location == .right })
            let implicitAfter = implicit && (activeMeasureOccurrences == nil
                || owners.contains { $0.implicit && $0.location != .right })
            func context(_ owner: SourceBoundary) -> ScoreSourceLocation? {
                guard let source = owner.source else { return nil }
                guard source.elementPath == nil else { return source }
                if owner.location == .left {
                    // An empty measure has no content address: its owner query
                    // keeps the final effective attributes at the opening tick.
                    return firstContentSource(owner.tick, source.measure) ?? source
                }
                return lastStaffSourceByMeasure[source.measure] ?? source
            }
            func resolve(_ values: [SourceBoundary]) -> BoundaryContext {
                let before = values.filter { $0.location == .right }.compactMap { owner in
                    context(owner).map { (tick: owner.tick, source: $0) }
                }.max { $1.source.isAfter($0.source) }
                let after = values.filter { $0.location != .right }.compactMap { owner in
                    context(owner).map { (tick: owner.tick, source: $0) }
                }.min { $1.source.isAfter($0.source) }
                // A common boundary may join unequal Part-local clocks.
                // Resolve each side using its own actual source and tick.
                let localTick = after?.tick ?? before?.tick ?? tick
                let beforeTick = before?.tick ?? (localTick > .min ? localTick - 1 : localTick)
                let afterTick = after?.tick ?? before?.tick ?? tick
                return .init(beforeTick: beforeTick, afterTick: afterTick,
                    beforeSource: before?.source, afterSource: after?.source,
                    before: .init(staffLayout, at: beforeTick, atSource: before?.source, writtenMeasures: writtenMeasures),
                    after: .init(staffLayout, at: afterTick, atSource: after?.source, writtenMeasures: writtenMeasures))
            }
            let shared = resolve(owners)
            var ownersByPart: [String: [SourceBoundary]] = [:]
            var partOrder: [String] = []
            for owner in owners {
                guard let part = owner.source?.measure.sourceMeasureID.partID else { continue }
                if ownersByPart[part] == nil { partOrder.append(part) }
                ownersByPart[part, default: []].append(owner)
            }
            let contextsByPart = ownersByPart.mapValues(resolve)
            func context(for staff: Int) -> BoundaryContext {
                // A Part's element order applies only to its own staff. Neutral
                // or unowned boundaries retain the existing shared clock query.
                partByStaff[staff].flatMap { contextsByPart[$0] } ?? shared
            }
            let staffNumbers = Set(shared.before.staffNumbers + shared.after.staffNumbers).sorted().filter {
                let value = context(for: $0)
                return value.before.definition($0).isPresent || value.after.definition($0).isPresent
            }
            func sourceStaves(_ value: ScoreWrittenBarline) -> [Int] {
                if let staff = value.staff { return [staff] }
                let owned = staffLayout.staffNumbers(inPart: value.measureOccurrenceID.sourceMeasureID.partID)
                return owned.isEmpty && staffLayout.staves.isEmpty ? staffNumbers : owned
            }
            func staffAppearance(local: [ScoreWrittenBarline], localMarks: [ScoreNotationProjection.Mark],
                                 implicit: Bool) -> GrandStaffBarlineAppearance? {
                guard implicit || !local.isEmpty || !localMarks.isEmpty else { return nil }
                let forward = local.contains { $0.repeatDirection == .forward }
                    || localMarks.contains { $0.kind == .repeatForward }
                let backward = local.contains { $0.repeatDirection == .backward }
                    || localMarks.contains { $0.kind == .repeatBackward }

                // A left/right declaration that contains only an ending does
                // not erase the explicit style at the same shared boundary.
                let explicit = local.filter { $0.hasExplicitStyle || $0.repeatDirection != nil }
                var inks: [GrandStaffBarlineAppearance.Layer] = []
                for source in explicit {
                    let layer = GrandStaffBarlineAppearance.Layer(
                        ink: .init(style: source.style, metrics: metrics),
                        argb: source.color, offset: 0)
                    if !layer.ink.strokes.isEmpty && !inks.contains(layer) {
                        inks.append(layer)
                    }
                }
                if explicit.isEmpty {
                    let style: ScoreWrittenBarline.Style = forward ? .heavyLight : backward ? .lightHeavy : .regular
                    inks = [.init(ink: .init(style: style, metrics: metrics), argb: nil, offset: 0)]
                }
                // Opposing standard repeats share their thick center stroke.
                if forward && backward,
                   (explicit.isEmpty || (inks.count == 2
                    && inks[0].argb == inks[1].argb
                    && inks.contains(where: { $0.ink == .init(style: .lightHeavy, metrics: metrics) })
                    && inks.contains(where: { $0.ink == .init(style: .heavyLight, metrics: metrics) }))) {
                    inks = [.init(ink: .joinedRepeats(metrics: metrics), argb: inks.first?.argb, offset: 0)]
                } else if inks.count > 1 {
                    // Preserve distinct explicit boundary appearances without
                    // drawing coincident strokes over one another.
                    let gap = 0.4
                    let width = inks.reduce(0.0) { $0 + 2 * $1.ink.horizontalExtent }
                        + Double(inks.count - 1) * gap
                    var x = -width / 2
                    inks = inks.map { layer in
                        let extent = layer.ink.horizontalExtent
                        defer { x += 2 * extent + gap }
                        return .init(ink: layer.ink, argb: layer.argb, offset: x + extent)
                    }
                }
                var wings: [GrandStaffBarlineAppearance.Wing] = []
                for source in local {
                    let shape = source.repeatWing
                    guard shape != .none, let direction = source.repeatDirection else { continue }
                    let argb = source.color
                    let sourceInk = GrandStaffBarlineInk(style: source.style, metrics: metrics)
                    let merged = source.style == .lightHeavy || source.style == .heavyLight
                    guard let layer = inks.first(where: {
                        $0.argb == argb && ($0.ink == sourceInk || (merged && $0.ink == .joinedRepeats(metrics: metrics)))
                    }) else { continue }
                    let side: Double = direction == .forward ? 1 : -1
                    let full = layer.ink.strokes.filter { $0.range == .full }
                    guard let primary = full.max(by: {
                        $0.width == $1.width ? side * $0.offset > side * $1.offset : $0.width < $1.width
                    }) else { continue }
                    var strokes = [primary]
                    if shape == .doubleStraight || shape == .doubleCurved,
                       let secondary = full.filter({ $0 != primary }).max(by: { side * $0.offset < side * $1.offset }) {
                        strokes.append(secondary)
                    }
                    for stroke in strokes {
                        let wing = GrandStaffBarlineAppearance.Wing(offset: layer.offset + stroke.offset,
                            width: stroke.width, direction: direction,
                            curved: shape == .curved || shape == .doubleCurved, argb: layer.argb)
                        if !wings.contains(wing) { wings.append(wing) }
                    }
                }
                return .init(layers: inks, forward: forward, backward: backward, wings: wings,
                    repeatDotFontRatio: forward || backward ? metrics.musicSizeRatio : 1)
            }

            func makeBoundaries(_ staff: Int, local: [ScoreWrittenBarline], localMarks: [ScoreNotationProjection.Mark],
                                at anchorTick: Int, source: ScoreSourceLocation?, implicit: Bool) -> [Boundary] {
                let anchor = GrandStaffStaffAnchor.Reference(staff: staff, tick: anchorTick, sourceLocation: source)
                let styled = local.filter {
                    $0.editorial?.isReference == true || $0.editorial?.display.isEmpty == false
                }
                guard !styled.isEmpty else {
                    return staffAppearance(local: local, localMarks: localMarks,
                        implicit: implicit).map { [.init(staffAnchors: [anchor], appearance: $0, position: position)] } ?? []
                }
                // Each editorial declaration has its own ink. Never join its
                // repeat strokes or dots with a different effective boundary.
                let regular = local.filter { !styled.contains($0) }
                let unmatchedMarks = localMarks.filter { mark in
                    !styled.contains { source in
                        (source.repeatDirection == .forward && mark.kind == .repeatForward)
                            || (source.repeatDirection == .backward && mark.kind == .repeatBackward)
                    }
                }
                var appearances: [GrandStaffBarlineAppearance] = []
                if let ordinary = staffAppearance(local: regular, localMarks: unmatchedMarks, implicit: false) {
                    appearances.append(ordinary)
                }
                let dimensions = GrandStaffStaffGeometry.Dimensions(staffLayout.pianoDefinition(staffNumber: staff, atTick: anchorTick, atSource: source))
                for source in styled {
                    guard var ink = staffAppearance(local: [source], localMarks: [], implicit: false) else { continue }
                    ink.editorialScale = metrics.editorialScale(source.editorial)
                    ink.repeatDotFontRatio *= ink.editorialScale
                    let h = max(1, dimensions.height) * ink.editorialScale / 2
                    let wing = ink.wings.isEmpty ? 0 : GrandStaffBarlineAppearance.Wing.rise * ink.editorialScale
                    let extent = max(0.1, ink.bodyExtent)
                    ink.enclosure = metrics.editorialEnclosurePath(
                        bounds: CGRect(x: -extent, y: -h - wing, width: extent * 2, height: (h + wing) * 2),
                        editorial: source.editorial)
                    appearances.append(ink)
                }
                var right: Double?
                return appearances.map { appearance in
                    let offset = right.map { $0 + 0.4 + appearance.horizontalExtent } ?? 0
                    right = offset + appearance.horizontalExtent
                    return .init(staffAnchors: [anchor], appearance: appearance, xOffset: offset, position: position)
                }
            }
            func localBoundaries(_ staff: Int) -> [Boundary] {
                let value = context(for: staff)
                let before = value.before, after = value.after
                let beforeTick = value.beforeTick, afterTick = value.afterTick
                let beforeSource = value.beforeSource, afterSource = value.afterSource
                let local = declarations.filter { sourceStaves($0).contains(staff) }
                let localMarks = repeatMarks.filter { mark in
                    guard mark.staff == nil || mark.staff == staff else { return false }
                    guard writtenMeasures.hasIndependentBoundaries, let part = partByStaff[staff],
                          let source = mark.sourceLocation else { return true }
                    return source.measure.sourceMeasureID.partID == part
                }
                // Only this Part's real boundary can confer implicit ink.
                // Presence in the complete staff frame does not create a boundary.
                let owned = writtenMeasures.hasIndependentBoundaries && !validMeasures.isEmpty
                    ? partByStaff[staff].map { ownersByPart[$0] ?? [] } : nil
                let localBefore = owned.map { $0.contains { $0.implicit && $0.location == .right } } ?? implicitBefore
                let localAfter = owned.map { $0.contains { $0.implicit && $0.location != .right } } ?? implicitAfter
                if before == after {
                    let usesBefore = before.definition(staff).isPresent
                        && (local.isEmpty || local.contains { $0.location == .right })
                        && (activeMeasureOccurrences == nil || beforeSource != nil)
                    return makeBoundaries(staff, local: local, localMarks: localMarks,
                        at: usesBefore ? beforeTick : afterTick, source: usesBefore ? beforeSource : afterSource,
                        implicit: usesBefore ? localBefore : localAfter)
                }
                // A changed staff system can have two different sides at one
                // time boundary. Each declaration keeps its own source geometry.
                let unownedMarks = localMarks.filter { mark in
                    !local.contains { source in
                        (mark.kind == .repeatForward && source.repeatDirection == .forward)
                            || (mark.kind == .repeatBackward && source.repeatDirection == .backward)
                    }
                }
                var result: [Boundary] = []
                if before.definition(staff).isPresent {
                    result += makeBoundaries(staff, local: local.filter { $0.location == .right },
                        localMarks: unownedMarks.filter { $0.kind == .repeatBackward },
                        at: beforeTick, source: beforeSource, implicit: localBefore)
                }
                if after.definition(staff).isPresent {
                    let opening = !before.staffNumbers.contains { before.definition($0).isPresent }
                        || (activeMeasureOccurrences != nil && beforeSource == nil)
                    result += makeBoundaries(staff, local: local.filter { $0.location != .right },
                        localMarks: unownedMarks.filter { $0.kind == .repeatForward },
                        at: afterTick, source: afterSource, implicit: opening && localAfter)
                }
                return result
            }
            var boundaries = staffNumbers.flatMap(localBoundaries)
            var scopes: [(part: String?, context: BoundaryContext)] = [(nil, shared)]
            for part in partOrder {
                if let value = contextsByPart[part] { scopes.append((part, value)) }
            }
            let groups = [true, false].flatMap { isBefore -> [GroupSide] in
                var result: [GroupSide] = []
                var indices: [ScoreStaffLayout.GroupSpan.Identity: Int] = [:]
                for scope in scopes {
                    let state = isBefore ? scope.context.before : scope.context.after
                    for group in state.groups {
                        if case let .part(part) = group.identity,
                           contextsByPart[part] != nil, scope.part != part { continue }
                        // Each cross-Part group contributes the members present
                        // in their own boundary context, preserving declaration order.
                        let members = Set(group.staffNumbers.filter { staff in
                            let own = context(for: staff)
                            let state = isBefore ? own.before : own.after
                            return state.definition(staff).isPresent && state.groups.contains {
                                $0.identity == group.identity && $0.staffNumbers.contains(staff)
                            }
                        })
                        if let index = indices[group.identity] {
                            result[index].members.formUnion(members)
                        } else {
                            indices[group.identity] = result.count
                            result.append(.init(group: group, members: members, isBefore: isBefore))
                        }
                    }
                }
                return result
            }
            // Inner groups establish their own connection first. A larger
            // declared common barline may then join matching boundary ink.
            for side in groups.sorted(by: { $0.members.count < $1.members.count }) {
                let group = side.group
                guard let connection = group.barline, connection != .no else { continue }
                let members = side.members.intersection(staffNumbers)
                guard members.count > 1 else { continue }
                let selected = boundaries.indices.filter {
                    boundaries[$0].staffAnchors.allSatisfy { anchor in
                        let own = context(for: anchor.staff)
                        return anchor.tick == (side.isBefore ? own.beforeTick : own.afterTick)
                            && anchor.sourceLocation == (side.isBefore ? own.beforeSource : own.afterSource)
                    }
                        && !Set(boundaries[$0].staffNumbers).isDisjoint(with: members)
                }
                guard !selected.isEmpty, let first = selected.first else { continue }
                let prototype = boundaries[first]
                guard prototype.appearance.enclosure.isEmpty, prototype.appearance.editorialScale == 1,
                      selected.allSatisfy({ boundaries[$0].appearance == prototype.appearance && boundaries[$0].xOffset == 0 }),
                      Set(selected.flatMap { boundaries[$0].staffNumbers }).isSuperset(of: members) else { continue }
                let anchors = selected.flatMap { boundaries[$0].staffAnchors }.sorted { $0.staff < $1.staff }
                guard Set(anchors.map(\.staff)).count == anchors.count else { continue }
                var appearance = prototype.appearance
                if let color = group.barlineColor {
                    appearance = .init(layers: appearance.layers.map { .init(ink: $0.ink, argb: color, offset: $0.offset) },
                        forward: appearance.forward, backward: appearance.backward, wings: appearance.wings,
                        repeatDotFontRatio: appearance.repeatDotFontRatio)
                }
                boundaries = boundaries.enumerated().filter { !selected.contains($0.offset) }.map(\.element)
                boundaries.append(.init(staffAnchors: anchors, appearance: appearance, connection: connection, position: position))
            }
            // A boundary keeps its actual source position even when all of
            // its staves are hidden. Identity does not depend on visible ink.
            if boundaries.isEmpty {
                boundaries = [.init(staffAnchors: [],
                    appearance: .init(layers: [], forward: false, backward: false), position: position)]
            }
            return (tick, boundaries.sorted {
                ($0.staffNumbers.first ?? 0) < ($1.staffNumbers.first ?? 0)
            })
        }
        return Dictionary(grouping: resolved, by: { $0.0 }).mapValues { $0.flatMap { $0.1 } }
    }
}
