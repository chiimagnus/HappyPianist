/// Effective written staff state, independent of sounding notes and hand assignment.
/// The source format retains original declarations; these spans describe their
/// meaning over the displayed score's actual timeline.
public struct ScoreStaffLayout: Equatable, Sendable {
    public struct Line: Equatable, Sendable {
        public let appearance: ScoreLineAppearance
        public let isVisible: Bool
        public init(appearance: ScoreLineAppearance = .init(), isVisible: Bool = true) {
            self.appearance = appearance
            self.isVisible = isVisible
        }
    }

    public struct Definition: Equatable, Sendable {
        public enum Kind: String, Equatable, Sendable { case regular, cue, ossia, editorial, alternate }
        public var isPresent: Bool
        public var isVisible: Bool
        public var reservesSpace: Bool
        public var lineCount: Int
        public var lineStyles: [Int: Line]
        public var kind: Kind?
        public var staffSizePercent: Double?
        public var notationSizePercent: Double?

        public init(isPresent: Bool = true, isVisible: Bool = true,
                    reservesSpace: Bool = true, lineCount: Int = 5,
                    lineStyles: [Int: Line] = [:],
                    kind: Kind? = nil, staffSizePercent: Double? = nil,
                    notationSizePercent: Double? = nil) {
            self.isPresent = isPresent
            self.isVisible = isVisible
            self.reservesSpace = reservesSpace
            self.lineCount = lineCount
            self.lineStyles = lineStyles
            self.kind = kind
            self.staffSizePercent = staffSizePercent
            self.notationSizePercent = notationSizePercent
        }

        public var printsStaff: Bool { isPresent && isVisible }
        public var occupiesSpace: Bool { isPresent && (isVisible || reservesSpace) }
    }

    public struct StaffSpan: Equatable, Sendable {
        public let staffNumber: Int
        public let partID: String?
        public let startTick: Int
        public let endTick: Int
        public let definition: Definition
        public let sourceLocation: ScoreSourceLocation?

        public init(staffNumber: Int, partID: String? = nil, startTick: Int, endTick: Int,
                    definition: Definition, sourceLocation: ScoreSourceLocation? = nil) {
            self.staffNumber = staffNumber
            self.partID = partID
            self.startTick = startTick
            self.endTick = endTick
            self.definition = definition
            self.sourceLocation = sourceLocation
        }
    }

    public struct GroupSymbol: Equatable, Sendable {
        public enum Kind: String, Equatable, CaseIterable, Sendable {
            case none, brace, line, bracket, square
        }

        public let kind: Kind
        public let topStaff: Int
        public let bottomStaff: Int
        public let style: ScoreWrittenStyle

        public init(kind: Kind, topStaff: Int, bottomStaff: Int, style: ScoreWrittenStyle = .init()) {
            self.kind = kind
            self.topStaff = topStaff
            self.bottomStaff = bottomStaff
            self.style = style
        }

    }

    public struct GroupSpan: Equatable, Sendable {
        public enum Identity: Hashable, Sendable {
            case part(String)
            case partGroup(sourceOrdinal: Int, number: String)
            case neutral
        }
        public enum Barline: String, Sendable { case yes, no; case mensurstrich = "Mensurstrich" }
        public let identity: Identity
        /// Real source IDs in part-list order, unaffected by display ordering.
        public let memberPartIDs: [String]
        public let staffNumbers: [Int]
        public let startTick: Int
        public let endTick: Int
        public let symbol: GroupSymbol?
        public let barline: Barline?
        public let barlineColor: UInt32?
        public let name: ScorePrintLayout.NameDisplay?
        public let abbreviation: ScorePrintLayout.NameDisplay?
        public let hasGroupTime: Bool
        public let sourceLocation: ScoreSourceLocation?

        public init(identity: Identity, memberPartIDs: [String], staffNumbers: [Int],
                    startTick: Int, endTick: Int, symbol: GroupSymbol?,
                    barline: Barline? = .yes, barlineColor: UInt32? = nil,
                    name: ScorePrintLayout.NameDisplay? = nil,
                    abbreviation: ScorePrintLayout.NameDisplay? = nil, hasGroupTime: Bool = false,
                    sourceLocation: ScoreSourceLocation? = nil) {
            self.identity = identity
            self.memberPartIDs = memberPartIDs
            self.staffNumbers = staffNumbers.sorted()
            self.startTick = startTick
            self.endTick = endTick
            self.symbol = symbol
            self.barline = barline
            self.barlineColor = barlineColor
            self.name = name
            self.abbreviation = abbreviation
            self.hasGroupTime = hasGroupTime
            self.sourceLocation = sourceLocation
        }

    }

    public let staves: [Int: [StaffSpan]]
    public let groupSpans: [GroupSpan]
    /// A staff with exactly one declared Part owner, independent of visit.
    public let uniquePartByStaff: [Int: String]
    private let staffNumbersByPart: [String: [Int]]
    private let measuresByID: [ScoreMeasureOccurrenceID: ScoreMeasureSpan]
    private let staffVisitIndices: [Int: VisitIndex]
    private let groupVisitIndex: VisitIndex

    // Sourced spans only compete within their actual structural visit.
    // Neutral spans still participate in absolute-time order, even when the
    // query has no matching measure. Index declaration ordinals, not copies.
    private struct VisitIndex: Equatable, Sendable {
        let byVisit: [Int: [Int]]
        let neutral: [Int]

        init<Span>(_ spans: [Span], location: (Span) -> ScoreSourceLocation?) {
            var visits: [Int: [Int]] = [:]
            var neutral: [Int] = []
            for (index, span) in spans.enumerated() {
                if let source = location(span) {
                    visits[source.measure.occurrenceIndex, default: []].append(index)
                } else {
                    neutral.append(index)
                }
            }
            byVisit = visits
            self.neutral = neutral
        }

        func candidates(visit: Int?) -> [Int] {
            let sourced = visit.flatMap { byVisit[$0] } ?? []
            if neutral.isEmpty { return sourced }
            if sourced.isEmpty { return neutral }
            // Both arrays retain the original sorted declaration order.
            return (sourced + neutral).sorted()
        }
    }

    public init(staffSpans: [StaffSpan] = [], groupSpans: [GroupSpan] = [], measureSpans: [ScoreMeasureSpan] = []) {
        measuresByID = Dictionary(measureSpans.map { ($0.occurrenceID, $0) }, uniquingKeysWith: { first, _ in first })
        staves = Dictionary(grouping: staffSpans, by: \.staffNumber).mapValues {
            $0.sorted { $0.startTick < $1.startTick }
        }
        let staffParts = staves.mapValues { Set($0.compactMap(\.partID)) }
        uniquePartByStaff = staffParts.compactMapValues { $0.count == 1 ? $0.first : nil }
        var numbersByPart: [String: [Int]] = [:]
        for (staff, parts) in staffParts.sorted(by: { $0.key < $1.key }) {
            for part in parts { numbersByPart[part, default: []].append(staff) }
        }
        staffNumbersByPart = numbersByPart
        self.groupSpans = groupSpans.enumerated().sorted {
            if $0.element.startTick != $1.element.startTick { return $0.element.startTick < $1.element.startTick }
            return $0.offset < $1.offset
        }.map(\.element)
        staffVisitIndices = staves.mapValues { VisitIndex($0, location: \.sourceLocation) }
        groupVisitIndex = VisitIndex(self.groupSpans, location: \.sourceLocation)
    }

    public func definition(staffNumber: Int, atTick tick: Int,
                           atSource source: ScoreSourceLocation? = nil) -> Definition? {
        guard let spans = staves[staffNumber], !spans.isEmpty else { return nil }
        if let source {
            if !measuresByID.isEmpty, let index = staffVisitIndices[staffNumber] {
                let candidates = index.candidates(visit: measuresByID[source.measure]?.occurrenceIndex)
                return candidates.last {
                    let span = spans[$0]
                    return contains(tick, source: source, start: span.startTick, end: span.endTick,
                                    location: span.sourceLocation)
                }.map { spans[$0].definition }
            }
            return spans.last {
                contains(tick, source: source, start: $0.startTick, end: $0.endTick,
                              location: $0.sourceLocation)
            }?.definition
        }
        var lower = 0, upper = spans.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if spans[middle].startTick <= tick { lower = middle + 1 } else { upper = middle }
        }
        guard lower > 0 else { return nil }
        let span = spans[lower - 1]
        return tick < span.endTick || (lower == spans.count && tick == span.endTick)
            ? span.definition : nil
    }

    public func groups(atTick tick: Int, atSource source: ScoreSourceLocation? = nil) -> [GroupSpan] {
        let active: [GroupSpan]
        if let source {
            let candidates = measuresByID.isEmpty ? groupSpans
                : groupVisitIndex.candidates(visit: measuresByID[source.measure]?.occurrenceIndex).map { groupSpans[$0] }
            active = candidates.filter {
                contains(tick, source: source, start: $0.startTick, end: $0.endTick,
                              location: $0.sourceLocation)
            }
        } else {
            let interior = groupSpans.filter { $0.startTick <= tick && tick < $0.endTick }
            if !interior.isEmpty { return presentMembers(interior, atTick: tick, atSource: nil) }
            guard tick == groupSpans.map(\.endTick).max() else { return [] }
            active = groupSpans.filter { $0.endTick == tick }
        }
        // At a source address or the score's final point, several states can
        // share the same tick. Resolve each group to its last effective state.
        var seen: Set<GroupSpan.Identity> = []
        let latest = active.reversed().filter { seen.insert($0.identity).inserted }
        return presentMembers(Array(latest.reversed()), atTick: tick, atSource: source)
    }

    private func presentMembers(_ groups: [GroupSpan], atTick tick: Int,
                                atSource source: ScoreSourceLocation?) -> [GroupSpan] {
        groups.compactMap { group in
            // An empty membership is a clearing state, consumed after the last
            // state for each identity is selected. Explicit none/label/barline
            // groups with actual members remain valid groups.
            guard !group.staffNumbers.isEmpty else { return nil }
            guard case .partGroup = group.identity, !staves.isEmpty else { return group }
            // A part-list group keeps its declared candidates. Effective member
            // presence comes from the same staff state used by notes and lines.
            let numbers = group.staffNumbers.filter {
                definition(staffNumber: $0, atTick: tick, atSource: source)?.isPresent == true
            }
            guard let first = numbers.first, let last = numbers.last else { return nil }
            return .init(identity: group.identity, memberPartIDs: group.memberPartIDs, staffNumbers: numbers,
                startTick: group.startTick, endTick: group.endTick,
                symbol: group.symbol.map { .init(kind: $0.kind, topStaff: first, bottomStaff: last, style: $0.style) },
                barline: group.barline, barlineColor: group.barlineColor, name: group.name,
                abbreviation: group.abbreviation, hasGroupTime: group.hasGroupTime, sourceLocation: group.sourceLocation)
        }
    }

    private func contains(_ tick: Int, source: ScoreSourceLocation, start: Int, end: Int,
                          location: ScoreSourceLocation?) -> Bool {
        if !measuresByID.isEmpty, let location {
            guard let queryMeasure = measuresByID[source.measure],
                  let spanMeasure = measuresByID[location.measure] else { return false }
            let query = queryMeasure.position(atTick: tick)
            let lower = spanMeasure.position(atTick: start)
            guard query.occurrenceIndex == lower.occurrenceIndex, lower <= query else { return false }
            if query == lower, location.measure.sourceMeasureID.partID == source.measure.sourceMeasureID.partID,
               location.isAfter(source) { return false }
            // A locally short/empty Part still owns its final state throughout
            // this structural visit; another Part's clock cannot hide its staff.
            return end == spanMeasure.endTick || query <= spanMeasure.position(atTick: end)
        }
        guard start <= tick else { return false }
        if start == tick, let location, location.isAfter(source) { return false }
        if tick < end { return true }
        // The right edge, including a zero-length measure, belongs to its
        // actual visit. A later visit at the same tick must not replace it.
        return tick == end && location.map {
            $0.measure.occurrenceIndex == source.measure.occurrenceIndex
                && $0.measure.sourceMeasureID.sourceMeasureIndex == source.measure.sourceMeasureID.sourceMeasureIndex
        } == true
    }

    public func symbols(atTick tick: Int) -> [GroupSymbol] { groups(atTick: tick).compactMap(\.symbol) }

    public func staffNumbers(inPart partID: String) -> [Int] {
        staffNumbersByPart[partID] ?? []
    }
}
