import MusicCore

/// Derived written boundaries, retaining every real owner and Part-local tick.
/// This is shared by layout consumers and never changes playback positions.
struct GrandStaffWrittenMeasureLayout: Equatable, Sendable {
    struct Address: Equatable, Hashable, Sendable {
        let segment: Int
        let offset: ScoreMeasureSpan.Offset
        /// Zero-duration owners precede the ordinary column in source order.
        /// The following positive-duration owner returns to ordinary order zero.
        let zeroOrder: Int
    }

    struct Boundary: Equatable, Hashable, Sendable {
        let address: Address
        let independentOwner: ScoreMeasureOccurrenceID?
        var afterLastVisit = false
    }

    struct Query {
        let tick: Int
        let source: ScoreSourceLocation?
    }

    private struct Segment: Hashable, Sendable {
        let part: String
        let index: Int
    }

    private struct Entry: Equatable, Sendable {
        let measure: ScoreMeasureSpan
        let segment: Int
        let anchorStart: Int
        let startOffset: ScoreMeasureSpan.Offset
        let order: Int
        let independentOwner: ScoreMeasureOccurrenceID?
        var zeroOrder = 0
        var nextIndependentOwner: ScoreMeasureOccurrenceID?
    }

    let hasIndependentBoundaries: Bool
    private let entries: [ScoreMeasureOccurrenceID: Entry]
    private let segments: [Segment: [Entry]]
    private let zeroOwners: [Segment: [ScoreMeasureSpan.Offset: [Int]]]
    private let commonOrders: [Int: Int]

    init(measures: [ScoreMeasureSpan] = [], printLayout: ScorePrintLayout = .init()) {
        guard measures.contains(where: { printLayout.measure($0.sourceMeasureID).isNonControlling }) else {
            hasIndependentBoundaries = false
            entries = [:]; segments = [:]; zeroOwners = [:]; commonOrders = [:]
            return
        }
        var entries: [ScoreMeasureOccurrenceID: Entry] = [:]
        var segments: [Segment: [Entry]] = [:]
        var zeroOwners: [Segment: [ScoreMeasureSpan.Offset: [Int]]] = [:]
        var commonOrders: [Int: Int] = [:]
        let zero = ScoreMeasureSpan.Offset(tick: 0, relativeTo: 0)
        for (part, measures) in Dictionary(grouping: measures.filter { $0.startTick <= $0.endTick }, by: \.partID) {
            var independentCount = 0
            var anchorStart: Int?
            var values: [Entry] = []
            for measure in measures.sorted(by: {
                if $0.occurrenceIndex != $1.occurrenceIndex { return $0.occurrenceIndex < $1.occurrenceIndex }
                return $0.sourceMeasureID.sourceMeasureIndex < $1.sourceMeasureID.sourceMeasureIndex
            }) {
                let independent = printLayout.measure(measure.sourceMeasureID).isNonControlling
                if independent { independentCount += 1 }
                if !independent || anchorStart == nil { anchorStart = measure.startTick }
                // occurrenceIndex is nonnegative and the finite input count
                // cannot make this subtraction overflow.
                values.append(.init(measure: measure, segment: measure.occurrenceIndex - independentCount,
                    anchorStart: anchorStart!, startOffset: .init(tick: measure.startTick, relativeTo: anchorStart!),
                    order: values.count, independentOwner: independent ? measure.occurrenceID : nil))
            }
            let groups = Dictionary(grouping: values.indices) { values[$0].segment }
            for (segment, indices) in groups {
                let key = Segment(part: part, index: segment)
                // Ordinary zero-duration measures keep their original visit
                // ordering even when another segment contains a subdivision.
                if indices.contains(where: { values[$0].independentOwner != nil }) {
                    let zeros = Dictionary(grouping: indices.filter {
                        values[$0].measure.startTick == values[$0].measure.endTick
                    }) { values[$0].startOffset }
                    zeroOwners[key] = zeros
                    for orders in zeros.values {
                        for (ordinal, index) in orders.enumerated() { values[index].zeroOrder = ordinal - orders.count }
                    }
                    commonOrders[segment] = min(commonOrders[segment] ?? 0, -(zeros[zero]?.count ?? 0))
                }
            }
            for index in values.indices {
                if index + 1 < values.count { values[index].nextIndependentOwner = values[index + 1].independentOwner }
                let entry = values[index]
                entries[entry.measure.occurrenceID] = entry
                segments[.init(part: part, index: entry.segment), default: []].append(entry)
            }
        }
        self.entries = entries
        self.segments = segments
        self.zeroOwners = zeroOwners
        self.commonOrders = commonOrders
        hasIndependentBoundaries = true
    }

    func segment(of owner: ScoreMeasureOccurrenceID) -> Int {
        entries[owner]?.segment ?? owner.occurrenceIndex
    }

    func isIndependent(_ owner: ScoreMeasureOccurrenceID) -> Bool {
        entries[owner]?.independentOwner != nil
    }

    func anchorStart(for owner: ScoreMeasureOccurrenceID) -> Int? {
        entries[owner]?.anchorStart
    }

    func address(at tick: Int, source: ScoreSourceLocation) -> Address? {
        guard let entry = entries[source.measure] else { return nil }
        let offset = ScoreMeasureSpan.Offset(tick: tick, relativeTo: entry.anchorStart)
        if tick == entry.measure.startTick {
            return .init(segment: entry.segment, offset: offset, zeroOrder: entry.zeroOrder)
        }
        // A late element in the preceding positive-duration measure still
        // precedes zero-duration owners at that same offset.
        let orders = zeroOwners[.init(part: entry.measure.partID, index: entry.segment)]?[offset] ?? []
        var lower = 0, upper = orders.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if orders[middle] < entry.order { lower = middle + 1 } else { upper = middle }
        }
        return .init(segment: entry.segment, offset: offset, zeroOrder: lower - orders.count)
    }

    private func commonAddress(_ segment: Int) -> Address {
        .init(segment: segment, offset: .init(tick: 0, relativeTo: 0), zeroOrder: commonOrders[segment] ?? 0)
    }

    func boundary(at tick: Int, source: ScoreSourceLocation?,
                  location: ScoreWrittenBarline.Location) -> Boundary? {
        guard hasIndependentBoundaries, let source, let entry = entries[source.measure] else { return nil }
        if location == .middle, let address = address(at: tick, source: source) {
            return .init(address: address, independentOwner: nil)
        }
        if location == .left {
            if let owner = entry.independentOwner {
                return .init(address: .init(segment: entry.segment, offset: entry.startOffset, zeroOrder: entry.zeroOrder),
                    independentOwner: owner)
            }
            return .init(address: commonAddress(entry.segment), independentOwner: nil)
        }
        // non-controlling describes the NEXT measure's left boundary.
        // This measure's final right boundary still joins the common endpoint.
        if let owner = entry.nextIndependentOwner, let next = entries[owner] {
            return .init(address: .init(segment: next.segment, offset: next.startOffset, zeroOrder: next.zeroOrder),
                independentOwner: owner)
        }
        let next = entry.segment.addingReportingOverflow(1)
        return .init(address: commonAddress(next.overflow ? entry.segment : next.partialValue),
            independentOwner: nil, afterLastVisit: next.overflow)
    }

    /// Query another Part through its real owner, without borrowing a foreign
    /// element path or changing the Core source-query contract.
    func query(at tick: Int, source: ScoreSourceLocation?, in part: String) -> Query? {
        guard hasIndependentBoundaries, let source, let entry = entries[source.measure] else {
            return .init(tick: tick, source: source)
        }
        guard source.measure.sourceMeasureID.partID != part else { return .init(tick: tick, source: source) }
        guard let address = address(at: tick, source: source) else { return nil }
        let candidates = segments[.init(part: part, index: entry.segment)] ?? []
        let target = candidates.last {
            $0.startOffset < address.offset
                || ($0.startOffset == address.offset && $0.zeroOrder <= address.zeroOrder)
        } ?? candidates.first { $0.startOffset == address.offset }
        guard let target else { return nil }
        // Rebase only this query argument. Exact Offset comparison rejects
        // wrapping beyond Int's representable range.
        let mapped = Int(bitPattern: UInt(bitPattern: tick) &- UInt(bitPattern: entry.anchorStart)
            &+ UInt(bitPattern: target.anchorStart))
        guard ScoreMeasureSpan.Offset(tick: mapped, relativeTo: target.anchorStart) == address.offset else { return nil }
        return .init(tick: mapped, source: .init(measure: target.measure.occurrenceID))
    }
}
