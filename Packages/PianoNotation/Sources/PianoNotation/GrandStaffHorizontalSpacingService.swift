import Foundation
import MusicCore

struct GrandStaffHorizontalSpacingService {
    struct Position: Equatable, Hashable, Sendable {
        let tick: Int
        var source: ScoreSourceLocation? = nil
    }

    /// A layout boundary between actual measure visits; this does not alter time.
    struct BoundaryPosition: Equatable, Hashable, Sendable {
        let tick: Int
        let visit: Int?
        let afterLastVisit: Bool
        let middleSource: ScoreSourceLocation?
        let isMiddle: Bool
        let writtenAddress: GrandStaffWrittenMeasureLayout.Address?
        let independentOwner: ScoreMeasureOccurrenceID?

        init(tick: Int, source: ScoreSourceLocation? = nil,
             location: ScoreWrittenBarline.Location = .left,
             writtenMeasures: GrandStaffWrittenMeasureLayout = .init()) {
            self.tick = tick
            let boundary = writtenMeasures.boundary(at: tick, source: source, location: location)
            writtenAddress = boundary?.address
            independentOwner = boundary?.independentOwner
            let increment = source?.measure.occurrenceIndex.addingReportingOverflow(location == .right ? 1 : 0)
            visit = boundary?.address.segment ?? increment.map { $0.overflow ? source!.measure.occurrenceIndex : $0.partialValue }
            afterLastVisit = boundary?.afterLastVisit ?? (increment?.overflow == true)
            middleSource = location == .middle ? source : nil
            isMiddle = location == .middle
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            guard lhs.writtenAddress == rhs.writtenAddress, lhs.independentOwner == rhs.independentOwner,
                  lhs.afterLastVisit == rhs.afterLastVisit, lhs.middleSource == rhs.middleSource,
                  lhs.isMiddle == rhs.isMiddle else { return false }
            return lhs.writtenAddress != nil || (lhs.tick == rhs.tick && lhs.visit == rhs.visit)
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(writtenAddress); hasher.combine(independentOwner)
            hasher.combine(afterLastVisit); hasher.combine(middleSource); hasher.combine(isMiddle)
            if writtenAddress == nil { hasher.combine(tick); hasher.combine(visit) }
        }
    }

    struct Anchor: Equatable {
        let tick: Int
        let position: Double
    }

    struct RhythmicColumnID: Equatable, Hashable {
        let tick: Int
        let measureOccurrence: Int?
        let graceChordID: String?

        init(tick: Int, sourceLocation: ScoreSourceLocation?, graceChordID: String? = nil) {
            self.tick = tick
            measureOccurrence = sourceLocation?.measure.occurrenceIndex
            self.graceChordID = graceChordID
        }
    }

    struct RhythmicColumn: Equatable {
        let tick: Int
        let durationTicks: Int
        let leftExtent: Double
        let rightExtent: Double
        var sourceLocation: ScoreSourceLocation? = nil
        var graceChordID: String? = nil
        var id: RhythmicColumnID {
            .init(tick: tick, sourceLocation: sourceLocation, graceChordID: graceChordID)
        }
    }

    struct BoundaryColumn {
        let position: BoundaryPosition
        let sourceLocation: ScoreSourceLocation?
        let leftExtent: Double
        let rightExtent: Double
    }

    struct AttributeColumn {
        let position: Position
        let leftExtent: Double
        let rightExtent: Double
    }

    struct WrittenMeasureSpacing {
        let startTick: Int
        let endTick: Int
        let minimumWidth: Double?
        let leadingDistance: Double
        var sourceLocation: ScoreSourceLocation? = nil
    }

    /// An exact ordering key inside this layout: actual visit plus the offset
    /// from that Part's current measure start. It never replaces source ticks.
    private struct Address: Hashable {
        let visit: Int?
        let localOffset: ScoreMeasureSpan.Offset
        var afterLastVisit = false
        var zeroOrder = 0

        init(tick: Int, start: Int = 0, visit: Int?, afterLastVisit: Bool = false) {
            self.visit = visit
            localOffset = .init(tick: tick, relativeTo: start)
            self.afterLastVisit = afterLastVisit
        }

        init(_ position: ScoreMeasureSpan.Position) {
            visit = position.occurrenceIndex
            localOffset = position.offset
        }

        init(_ position: GrandStaffWrittenMeasureLayout.Address, afterLastVisit: Bool = false) {
            visit = position.segment
            localOffset = position.offset
            zeroOrder = position.zeroOrder
            self.afterLastVisit = afterLastVisit
        }

        var offset: Double { localOffset.ticks }

        func precedes(_ other: Self, visitsFirst: Bool) -> Bool {
            if visitsFirst, visit != other.visit { return (visit ?? Int.min) < (other.visit ?? Int.min) }
            if afterLastVisit != other.afterLastVisit { return !afterLastVisit }
            if localOffset != other.localOffset { return localOffset < other.localOffset }
            if zeroOrder != other.zeroOrder { return zeroOrder < other.zeroOrder }
            return (visit ?? Int.min) < (other.visit ?? Int.min)
        }
    }

    private static func address(_ position: Position, measures: [ScoreMeasureOccurrenceID: ScoreMeasureSpan],
                                primary: [ScoreMeasureSpan], writtenMeasures: GrandStaffWrittenMeasureLayout) -> Address {
        if writtenMeasures.hasIndependentBoundaries, let source = position.source,
           let address = writtenMeasures.address(at: position.tick, source: source) { return .init(address) }
        if let source = position.source, let measure = measures[source.measure] {
            return .init(measure.position(atTick: position.tick))
        }
        if position.source == nil, let measure = primary.first(where: {
            $0.startTick <= position.tick && position.tick < $0.endTick
        }) ?? primary.last(where: { $0.startTick <= position.tick }) ?? primary.first {
            // Unsourced callers keep the existing primary Part's tick contract;
            // this supplies an ordering key, never a fabricated source owner.
            if writtenMeasures.hasIndependentBoundaries,
               let address = writtenMeasures.address(at: position.tick, source: .init(measure: measure.occurrenceID)) {
                return .init(address)
            }
            return .init(measure.position(atTick: position.tick))
        }
        return .init(tick: position.tick, visit: position.source?.measure.occurrenceIndex)
    }

    struct Layout: Equatable {
        let rhythmicPositions: [Position: Double]
        let barlinePositions: [BoundaryPosition: Double]
        let attributePositions: [Position: Double]
        var rhythmicPositionsByTick: [Int: Double] {
            Dictionary(rhythmicPositions.map { ($0.key.tick, $0.value) }, uniquingKeysWith: min)
        }
        var barlinePositionsByTick: [Int: Double] {
            Dictionary(barlinePositions.map { ($0.key.tick, $0.value) }, uniquingKeysWith: min)
        }
        var attributePositionsByTick: [Int: Double] {
            Dictionary(attributePositions.map { ($0.key.tick, $0.value) }, uniquingKeysWith: min)
        }
        private let rhythmicAnchors: [Anchor]
        private let measureSpans: [ScoreMeasureSpan]
        private let measuresByID: [ScoreMeasureOccurrenceID: ScoreMeasureSpan]
        private let primaryMeasures: [ScoreMeasureSpan]
        private let structuralPartID: String?
        private let writtenMeasures: GrandStaffWrittenMeasureLayout
        // Source-address buckets preserve exact measure-local coordinates and avoid
        // walking every score column for each staff-state or rhythm query.
        private let rhythmByAddress: [Address: [Position: Double]]
        private let attributesByAddress: [Address: [Position: Double]]
        private let anchorsByVisit: [Int: [Double: Double]]
        private let endOffsetByVisit: [Int: Double]

        private static func index(_ positions: [Position: Double],
                                  measures: [ScoreMeasureOccurrenceID: ScoreMeasureSpan],
                                  primary: [ScoreMeasureSpan],
                                  writtenMeasures: GrandStaffWrittenMeasureLayout) -> [Address: [Position: Double]] {
            var result: [Address: [Position: Double]] = [:]
            for (position, value) in positions {
                let key = GrandStaffHorizontalSpacingService.address(position, measures: measures,
                    primary: primary, writtenMeasures: writtenMeasures)
                result[key, default: [:]][position] = value
            }
            return result
        }

        init(rhythmicPositionsByTick: [Int: Double], barlinePositionsByTick: [Int: Double],
             attributePositionsByTick: [Int: Double], rhythmicAnchors: [Anchor]) {
            rhythmicPositions = Dictionary(uniqueKeysWithValues: rhythmicPositionsByTick.map { (Position(tick: $0.key), $0.value) })
            barlinePositions = Dictionary(uniqueKeysWithValues: barlinePositionsByTick.map { (BoundaryPosition(tick: $0.key), $0.value) })
            attributePositions = Dictionary(uniqueKeysWithValues: attributePositionsByTick.map { (Position(tick: $0.key), $0.value) })
            self.rhythmicAnchors = rhythmicAnchors
            measureSpans = []; measuresByID = [:]; primaryMeasures = []; structuralPartID = nil
            writtenMeasures = .init()
            rhythmByAddress = Self.index(rhythmicPositions, measures: [:], primary: [], writtenMeasures: .init())
            attributesByAddress = Self.index(attributePositions, measures: [:], primary: [], writtenMeasures: .init())
            anchorsByVisit = [:]; endOffsetByVisit = [:]
        }

        init(rhythmicPositions: [Position: Double], barlinePositions: [BoundaryPosition: Double],
             attributePositions: [Position: Double], measureSpans: [ScoreMeasureSpan] = [],
             structuralPartID: String? = nil, writtenMeasures: GrandStaffWrittenMeasureLayout = .init()) {
            self.writtenMeasures = writtenMeasures
            self.rhythmicPositions = rhythmicPositions
            self.barlinePositions = barlinePositions
            self.attributePositions = attributePositions
            self.measureSpans = measureSpans
            measuresByID = Dictionary(measureSpans.map { ($0.occurrenceID, $0) }, uniquingKeysWith: { first, _ in first })
            let part = structuralPartID ?? measureSpans.first?.partID
            self.structuralPartID = part
            primaryMeasures = measureSpans.filter { $0.partID == part }.sorted { $0.occurrenceIndex < $1.occurrenceIndex }
            let primaryRhythm = rhythmicPositions.filter {
                part == nil || $0.key.source == nil || $0.key.source?.measure.sourceMeasureID.partID == part
            }
            let ticks = Dictionary(primaryRhythm.map { ($0.key.tick, $0.value) }, uniquingKeysWith: min)
            rhythmicAnchors = ticks.map { Anchor(tick: $0.key, position: $0.value) }.sorted { $0.tick < $1.tick }
            let rhythmIndex = Self.index(rhythmicPositions, measures: measuresByID, primary: primaryMeasures,
                writtenMeasures: writtenMeasures)
            rhythmByAddress = rhythmIndex
            attributesByAddress = Self.index(attributePositions, measures: measuresByID, primary: primaryMeasures,
                writtenMeasures: writtenMeasures)
            if writtenMeasures.hasIndependentBoundaries {
                anchorsByVisit = [:]; endOffsetByVisit = [:]
            } else {
                var localAnchors: [Int: [Double: Double]] = [:]
                for (address, bucket) in rhythmIndex {
                    for (position, value) in bucket {
                        guard let visit = position.source?.measure.occurrenceIndex else { continue }
                        let offset = address.offset
                        localAnchors[visit, default: [:]][offset] = min(localAnchors[visit]?[offset] ?? value, value)
                    }
                }
                anchorsByVisit = localAnchors
                endOffsetByVisit = Dictionary(measureSpans.map {
                    ($0.occurrenceIndex, $0.position(atTick: $0.endTick).offset.ticks)
                }, uniquingKeysWith: max)
            }
        }

        func sourceLocation(atTick tick: Int, within selected: Set<ScoreMeasureOccurrenceID>? = nil) -> ScoreSourceLocation? {
            let visits = selected.map { Set($0.map { writtenMeasures.segment(of: $0) }) }
            let owned = primaryMeasures.filter { selected?.contains($0.occurrenceID) ?? true }
            let candidates = writtenMeasures.hasIndependentBoundaries && !owned.isEmpty ? owned : primaryMeasures.filter {
                visits?.contains(writtenMeasures.segment(of: $0.occurrenceID)) ?? true
            }
            let owner = candidates.first { $0.startTick == tick }
                ?? candidates.first { $0.startTick <= tick && tick < $0.endTick }
                ?? candidates.last { $0.startTick <= tick } ?? candidates.first
            return owner.map { .init(measure: $0.occurrenceID) }
        }

        private func address(_ position: Position) -> Address {
            GrandStaffHorizontalSpacingService.address(position, measures: measuresByID, primary: primaryMeasures,
                writtenMeasures: writtenMeasures)
        }

        func rhythmicPosition(atTick tick: Int, atSource source: ScoreSourceLocation? = nil) -> Double? {
            if let exact = rhythmicPositions[.init(tick: tick, source: source)] { return exact }
            guard let source = source ?? sourceLocation(atTick: tick) else { return rhythmicPositionsByTick[tick] }
            let target = address(.init(tick: tick, source: source))
            let local = rhythmByAddress[target] ?? [:]
            let samePart = local.filter {
                $0.key.source?.measure.sourceMeasureID.partID == source.measure.sourceMeasureID.partID
            }
            let following = samePart.filter { !source.isAfter($0.key.source!) }.values.min()
            return following ?? samePart.values.max() ?? local.values.min()
                ?? (measuresByID[source.measure] == nil ? rhythmicPositionsByTick[tick] : nil)
        }

        func barlinePosition(atTick tick: Int, atSource source: ScoreSourceLocation? = nil,
                             location: ScoreWrittenBarline.Location = .left) -> Double? {
            let owner = source ?? primaryMeasures.first(where: {
                location == .right ? $0.endTick == tick : $0.startTick == tick
            }).map { ScoreSourceLocation(measure: $0.occurrenceID) }
            let key = BoundaryPosition(tick: tick, source: owner, location: location, writtenMeasures: writtenMeasures)
            return barlinePositions[key] ?? barlinePositions[.init(tick: tick)]
        }

        func attributePosition(atTick tick: Int, atSource source: ScoreSourceLocation? = nil) -> Double? {
            if let exact = attributePositions[.init(tick: tick, source: source)] { return exact }
            guard let source else {
                guard let owner = sourceLocation(atTick: tick) else { return attributePositionsByTick[tick] }
                let target = address(.init(tick: tick, source: owner))
                return attributesByAddress[target]?.values.min()
            }
            let target = address(.init(tick: tick, source: source))
            return (attributesByAddress[target] ?? [:]).filter {
                $0.key.tick == tick && $0.key.source?.measure == source.measure
                    && $0.key.source?.elementPath.map { Array($0.dropLast()) }
                        == source.elementPath.map { Array($0.dropLast()) }
            }.values.min()
        }

        /// Locate a physical staff change between its actual written columns.
        func statePosition(atTick tick: Int, atSource source: ScoreSourceLocation?) -> Double {
            guard let source = source ?? sourceLocation(atTick: tick) else {
                return barlinePositionsByTick[tick] ?? rhythmicPositionsByTick[tick] ?? position(at: Double(tick))
            }
            if let attribute = attributePosition(atTick: tick, atSource: source) { return attribute }
            let target = address(.init(tick: tick, source: source))
            let candidates = (rhythmByAddress[target] ?? [:]).filter {
                $0.key.source?.measure == source.measure
            }
            let preceding = candidates.filter { source.isAfter($0.key.source!) }.values.max()
            let following = candidates.filter { !source.isAfter($0.key.source!) }.values.min()
            if let boundary = barlinePosition(atTick: tick, atSource: source),
               preceding.map({ $0 < boundary }) ?? true,
               following.map({ boundary < $0 }) ?? true { return boundary }
            if let preceding, let following, preceding < following { return (preceding + following) / 2 }
            return following ?? preceding ?? position(at: Double(tick), atSource: source)
        }

        /// Written widths expand the existing ink-safe measure columns, including
        /// a zero-duration measure whose two boundaries share a musical tick.
        func applyingWrittenMeasures(_ measures: [WrittenMeasureSpacing]) -> Self {
            guard measures.contains(where: { $0.minimumWidth != nil || $0.leadingDistance > 0 }) else { return self }
            if writtenMeasures.hasIndependentBoundaries, measures.count > 1 {
                // Independent measures can overlap another Part's longer
                // measure. Compose the existing expansion in endpoint order:
                // every expansion preserves all earlier minimum-width bounds.
                let ordered = measures.sorted { a, b in
                    let endA = barlinePosition(atTick: a.endTick, atSource: a.sourceLocation, location: .right)
                        ?? position(at: Double(a.endTick), atSource: a.sourceLocation)
                    let endB = barlinePosition(atTick: b.endTick, atSource: b.sourceLocation, location: .right)
                        ?? position(at: Double(b.endTick), atSource: b.sourceLocation)
                    if endA != endB { return endA < endB }
                    let startA = barlinePosition(atTick: a.startTick, atSource: a.sourceLocation) ?? 0
                    let startB = barlinePosition(atTick: b.startTick, atSource: b.sourceLocation) ?? 0
                    return startA > startB
                }
                return ordered.reduce(self) { $0.applyingWrittenMeasures([$1]) }
            }
            struct Region {
                let start: Double
                let end: Double
                let offset: Double
                let gap: Double
                let scale: Double
                let trailingOffset: Double
            }
            let spans = measures.map { measure in
                (measure: measure,
                 start: barlinePosition(atTick: measure.startTick, atSource: measure.sourceLocation)
                    ?? position(at: Double(measure.startTick), atSource: measure.sourceLocation),
                 end: barlinePosition(atTick: measure.endTick, atSource: measure.sourceLocation, location: .right)
                    ?? position(at: Double(measure.endTick), atSource: measure.sourceLocation))
            }.sorted { $0.start < $1.start }
            var regions: [Region] = []
            var offset = 0.0
            for span in spans {
                let width = span.end - span.start
                guard width > 0 else { continue }
                let desired = max(width, span.measure.minimumWidth ?? width)
                let gap = max(0, span.measure.leadingDistance)
                let next = offset + gap + desired - width
                regions.append(.init(start: span.start, end: span.end, offset: offset,
                    gap: gap, scale: desired / width, trailingOffset: next))
                offset = next
            }
            func transformed(_ x: Double, boundary: Bool) -> Double {
                guard let region = regions.last(where: { $0.start <= x }) else { return x }
                if x >= region.end { return x + region.trailingOffset }
                if boundary && x == region.start { return x + region.offset }
                return region.start + region.offset + region.gap + (x - region.start) * region.scale
            }
            return .init(rhythmicPositions: rhythmicPositions.mapValues { transformed($0, boundary: false) },
                barlinePositions: barlinePositions.mapValues { transformed($0, boundary: true) },
                attributePositions: attributePositions.mapValues { transformed($0, boundary: false) },
                measureSpans: measureSpans, structuralPartID: structuralPartID, writtenMeasures: writtenMeasures)
        }

        func position(at tick: Double, atSource source: ScoreSourceLocation? = nil) -> Double {
            if let source, let measure = measuresByID[source.measure] {
                let independent = writtenMeasures.hasIndependentBoundaries
                var anchors: [Double: Double]
                if independent {
                    let segment = writtenMeasures.segment(of: source.measure)
                    let local = rhythmicPositions.filter {
                        guard let owner = $0.key.source?.measure else { return false }
                        return writtenMeasures.segment(of: owner) == segment
                    }
                    anchors = Dictionary(local.map { (address($0.key).offset, $0.value) }, uniquingKeysWith: min)
                    let own = local.filter { $0.key.source?.measure == source.measure }
                    // Equal-tick zero owners have separate columns. An owner's
                    // interpolation uses its own ink, not another owner's minimum.
                    let ownAnchors = Dictionary(own.map { (address($0.key).offset, $0.value) }, uniquingKeysWith: min)
                    anchors.merge(ownAnchors, uniquingKeysWith: { _, own in own })
                    let startOffset = address(.init(tick: measure.startTick, source: source)).offset
                    if let start = barlinePosition(atTick: measure.startTick, atSource: source) {
                        if measure.startTick == measure.endTick { return ownAnchors[startOffset] ?? start }
                        anchors[startOffset] = ownAnchors[startOffset] ?? start
                    }
                    let endOffset = address(.init(tick: measure.endTick, source: source)).offset
                    if let end = barlinePosition(atTick: measure.endTick, atSource: source, location: .right) {
                        anchors[endOffset] = ownAnchors[endOffset] ?? end
                    }
                } else {
                    anchors = anchorsByVisit[measure.occurrenceIndex] ?? [:]
                    if let start = barlinePosition(atTick: measure.startTick, atSource: source) {
                        anchors[0] = anchors[0] ?? start
                    }
                    let endOffset = endOffsetByVisit[measure.occurrenceIndex] ?? 0
                    if let end = barlinePosition(atTick: measure.endTick, atSource: source, location: .right) {
                        anchors[endOffset] = anchors[endOffset] ?? end
                    }
                }
                let ordered = anchors.sorted { $0.key < $1.key }
                let start = independent ? writtenMeasures.anchorStart(for: source.measure) ?? measure.startTick : measure.startTick
                let offset = tick - Double(start)
                if let first = ordered.first, let last = ordered.last {
                    if offset <= first.key { return first.value }
                    if offset >= last.key { return last.value }
                    let upper = ordered.firstIndex { $0.key >= offset }!
                    let a = ordered[upper - 1], b = ordered[upper]
                    return a.value + (b.value - a.value) * (offset - a.key) / (b.key - a.key)
                }
            }
            guard let first = rhythmicAnchors.first, let last = rhythmicAnchors.last else { return 0 }
            if tick <= Double(first.tick) { return first.position }
            if tick >= Double(last.tick) { return last.position }
            var lowerIndex = 0
            var upperIndex = rhythmicAnchors.count - 1
            while lowerIndex < upperIndex {
                let middle = (lowerIndex + upperIndex) / 2
                if Double(rhythmicAnchors[middle].tick) < tick { lowerIndex = middle + 1 }
                else { upperIndex = middle }
            }
            let upper = rhythmicAnchors[upperIndex]
            let lower = rhythmicAnchors[upperIndex - 1]
            let progress = (tick - Double(lower.tick)) / max(1, Double(upper.tick) - Double(lower.tick))
            return lower.position + (upper.position - lower.position) * progress
        }
    }

    private enum Kind: Int { case barline, attribute, rhythm }

    private struct Column {
        let address: Address
        let kind: Kind
        let durationTicks: Int
        let leftExtent: Double
        let rightExtent: Double
        var positions: [Position] = []
        var sources: [ScoreSourceLocation] = []
        var boundaries: [BoundaryPosition] = []
    }

    private let minimumGap = 0.75
    private let barlineExtent = 0.12
    private let attributeExtent = 1.1

    func makeLayout(
        rhythmicColumns: [RhythmicColumn],
        barlineTicks: Set<Int> = [],
        attributeTicks: Set<Int> = [],
        barlineExtentsByTick: [Int: Double] = [:],
        barlineLeftExtentsByTick: [Int: Double] = [:],
        attributeLeftExtentsByTick: [Int: Double] = [:],
        attributeRightExtentsByTick: [Int: Double] = [:],
        boundaryColumns: [BoundaryColumn] = [],
        attributeColumns: [AttributeColumn] = [],
        measureSpans: [ScoreMeasureSpan] = [],
        structuralPartID: String? = nil,
        writtenMeasures: GrandStaffWrittenMeasureLayout = .init()
    ) -> Layout {
        let measures = Dictionary(measureSpans.map { ($0.occurrenceID, $0) }, uniquingKeysWith: { first, _ in first })
        let primary = measureSpans.filter { $0.partID == (structuralPartID ?? measureSpans.first?.partID) }
            .sorted { $0.occurrenceIndex < $1.occurrenceIndex }
        func address(_ position: Position) -> Address {
            Self.address(position, measures: measures, primary: primary, writtenMeasures: writtenMeasures)
        }
        struct RhythmKey: Hashable { let address: Address; let graceChordID: String? }
        func rhythmKey(_ column: RhythmicColumn) -> RhythmKey {
            .init(address: address(.init(tick: column.tick, source: column.sourceLocation)),
                  graceChordID: column.graceChordID)
        }
        let rhythmGroups = Dictionary(grouping: rhythmicColumns.indices, by: { rhythmKey(rhythmicColumns[$0]) })
            .values.sorted { $0[0] < $1[0] }
        var columns = rhythmGroups.map { indices -> Column in
            let group = indices.map { rhythmicColumns[$0] }
            return .init(address: rhythmKey(group[0]).address, kind: .rhythm,
                durationTicks: max(1, group.map(\.durationTicks).min() ?? 1),
                leftExtent: group.map(\.leftExtent).max() ?? 0,
                rightExtent: group.map(\.rightExtent).max() ?? 0,
                positions: group.map { .init(tick: $0.tick, source: $0.sourceLocation) },
                sources: group.compactMap(\.sourceLocation))
        }
        let suppliedBoundaries = Set(boundaryColumns.map { $0.position.tick })
        let boundaries = boundaryColumns + barlineTicks.subtracting(suppliedBoundaries).sorted().map {
            .init(position: .init(tick: $0), sourceLocation: nil,
                leftExtent: barlineLeftExtentsByTick[$0] ?? barlineExtentsByTick[$0] ?? barlineExtent,
                rightExtent: barlineExtentsByTick[$0] ?? barlineExtent)
        }
        struct BoundaryKey: Hashable {
            let address: Address
            let middleSource: ScoreSourceLocation?
            let isMiddle: Bool
            let independentOwner: ScoreMeasureOccurrenceID?
        }
        func boundaryKey(_ column: BoundaryColumn) -> BoundaryKey {
            let position = column.position
            let key: Address
            if let written = position.writtenAddress {
                key = .init(written, afterLastVisit: position.afterLastVisit)
            } else if position.isMiddle {
                key = address(.init(tick: position.tick, source: position.middleSource))
            } else if !measureSpans.isEmpty, let visit = position.visit {
                key = .init(tick: 0, visit: visit, afterLastVisit: position.afterLastVisit)
            } else {
                key = .init(tick: position.tick, visit: position.visit, afterLastVisit: position.afterLastVisit)
            }
            return .init(address: key, middleSource: position.middleSource, isMiddle: position.isMiddle,
                independentOwner: position.independentOwner)
        }
        let boundaryGroups = Dictionary(grouping: boundaries.indices, by: { boundaryKey(boundaries[$0]) })
            .values.sorted { $0[0] < $1[0] }
        columns += boundaryGroups.map { indices in
            let group = indices.map { boundaries[$0] }
            return .init(address: boundaryKey(group[0]).address, kind: .barline,
                durationTicks: 0, leftExtent: group.map(\.leftExtent).max() ?? 0,
                rightExtent: group.map(\.rightExtent).max() ?? 0,
                sources: group.compactMap {
                    $0.position.independentOwner.map { ScoreSourceLocation(measure: $0) } ?? $0.sourceLocation
                }, boundaries: group.map(\.position))
        }
        let suppliedAttributes = Set(attributeColumns.map { $0.position.tick })
        let attributes = attributeColumns + attributeTicks.subtracting(suppliedAttributes).sorted().map {
            .init(position: .init(tick: $0), leftExtent: attributeLeftExtentsByTick[$0] ?? attributeExtent,
                rightExtent: attributeRightExtentsByTick[$0] ?? attributeExtent)
        }
        struct AttributeKey: Hashable {
            let address: Address
            let preceding: RhythmKey?
        }
        let rhythmByAddress = Dictionary(grouping: rhythmicColumns) { rhythmKey($0).address }
        let attributeGroups = Dictionary(grouping: attributes.indices) { index in
            let attribute = attributes[index]
            let source = attribute.position.source
            let preceding = source.flatMap { source in
                (rhythmByAddress[address(attribute.position)] ?? []).filter {
                    $0.sourceLocation?.measure == source.measure
                        && $0.sourceLocation.map(source.isAfter) == true
                }.max {
                    guard let a = $0.sourceLocation, let b = $1.sourceLocation else { return false }
                    return b.isAfter(a)
                }.map(rhythmKey)
            }
            return AttributeKey(address: address(attribute.position), preceding: preceding)
        }.values.sorted { $0[0] < $1[0] }
        columns += attributeGroups.map { indices in
            let group = indices.map { attributes[$0] }
            return .init(address: address(group[0].position), kind: .attribute, durationTicks: 0,
                leftExtent: group.map(\.leftExtent).max() ?? 0, rightExtent: group.map(\.rightExtent).max() ?? 0,
                positions: group.map(\.position), sources: group.compactMap { $0.position.source })
        }

        var rhythmicPositions: [Position: Double] = [:]
        var barlinePositions: [BoundaryPosition: Double] = [:]
        var attributePositions: [Position: Double] = [:]
        var previous: (column: Column, position: Double)?
        for column in ordered(columns, visitsFirst: !measureSpans.isEmpty) {
            let x: Double
            if let previous {
                let optical = previous.column.rightExtent + minimumGap + column.leftExtent
                let rhythmic = column.kind == .rhythm && previous.column.kind == .rhythm
                    ? rhythmicDistance(durationTicks: previous.column.durationTicks) : 0
                x = previous.position + max(optical, rhythmic)
            } else { x = column.leftExtent }
            switch column.kind {
            case .rhythm:
                for position in column.positions { rhythmicPositions[position] = x }
            case .barline:
                for boundary in column.boundaries { barlinePositions[boundary] = x }
            case .attribute:
                for position in column.positions { attributePositions[position] = x }
            }
            previous = (column, x)
        }
        // Retain the first measure's written origin without adding an ink
        // column or optical gap. Explicit left boundaries already have a column.
        if let firstVisit = measureSpans.filter({ $0.startTick <= $0.endTick }).map(\.occurrenceIndex).min() {
            for measure in measureSpans where measure.occurrenceIndex == firstVisit {
                let origin = BoundaryPosition(tick: measure.startTick, source: .init(measure: measure.occurrenceID),
                    writtenMeasures: writtenMeasures)
                if barlinePositions[origin] == nil { barlinePositions[origin] = 0 }
            }
        }
        return .init(rhythmicPositions: rhythmicPositions, barlinePositions: barlinePositions,
                     attributePositions: attributePositions, measureSpans: measureSpans, structuralPartID: structuralPartID,
                     writtenMeasures: writtenMeasures)
    }

    /// Shared ordinary columns align voices and parts. Source-order constraints
    /// are formed only within each part; another part's path is not a clock.
    private func ordered(_ columns: [Column], visitsFirst: Bool) -> [Column] {
        let visits = Dictionary(grouping: columns.indices) { columns[$0].address }
        var result: [Column] = []
        for visit in visits.keys.sorted(by: { $0.precedes($1, visitsFirst: visitsFirst) }) {
            let indices = visits[visit]!
            var outgoing: [Int: Set<Int>] = [:]
            var incoming: [Int: Int] = [:]
            var byPart: [String: [Int: ScoreSourceLocation]] = [:]
            for index in indices {
                for source in columns[index].sources {
                    let part = source.measure.sourceMeasureID.partID
                    if let previous = byPart[part]?[index], !previous.isAfter(source) { continue }
                    byPart[part, default: [:]][index] = source
                }
            }
            func isEntry(_ index: Int) -> Bool {
                columns[index].boundaries.contains { !$0.isMiddle && !$0.afterLastVisit }
            }
            for local in byPart.values {
                let order = local.keys.sorted {
                    // Independent left boundaries follow the preceding real
                    // owner, including zero-duration owners at this offset.
                    if let a = local[$0], let b = local[$1], a.measure != b.measure {
                        if a.isAfter(b) { return false }
                        if b.isAfter(a) { return true }
                    }
                    if isEntry($0) != isEntry($1) { return isEntry($0) }
                    if let a = local[$0], let b = local[$1] {
                        if a.isAfter(b) { return false }
                        if b.isAfter(a) { return true }
                    }
                    return columns[$0].kind != columns[$1].kind
                        ? columns[$0].kind.rawValue < columns[$1].kind.rawValue : $0 < $1
                }
                for (a, b) in zip(order, order.dropFirst()) {
                    if outgoing[a, default: []].insert(b).inserted { incoming[b, default: 0] += 1 }
                }
            }
            var remaining = Set(indices)
            while !remaining.isEmpty {
                let ready = remaining.filter { incoming[$0, default: 0] == 0 }
                // Aligned columns can span independent voice declarations. If
                // their constraints conflict, retain that alignment and the
                // deterministic existing column order rather than split time.
                let next = (ready.isEmpty ? remaining : ready).min {
                    if isEntry($0) != isEntry($1) { return isEntry($0) }
                    return columns[$0].kind != columns[$1].kind
                        ? columns[$0].kind.rawValue < columns[$1].kind.rawValue : $0 < $1
                }!
                result.append(columns[next])
                remaining.remove(next)
                for following in outgoing[next] ?? [] { incoming[following, default: 0] -= 1 }
            }
        }
        return result
    }

    private func rhythmicDistance(durationTicks: Int) -> Double {
        let quarterRatio = Double(max(1, durationTicks)) / Double(ScoreTimebase.ticksPerQuarter)
        return 3.4 * sqrt(quarterRatio)
    }
}
