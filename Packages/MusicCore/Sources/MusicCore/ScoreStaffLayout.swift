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

        public init(staffNumber: Int, partID: String? = nil, startTick: Int, endTick: Int, definition: Definition) {
            self.staffNumber = staffNumber
            self.partID = partID
            self.startTick = startTick
            self.endTick = endTick
            self.definition = definition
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

        public init(identity: Identity, memberPartIDs: [String], staffNumbers: [Int],
                    startTick: Int, endTick: Int, symbol: GroupSymbol?,
                    barline: Barline? = .yes, barlineColor: UInt32? = nil,
                    name: ScorePrintLayout.NameDisplay? = nil,
                    abbreviation: ScorePrintLayout.NameDisplay? = nil, hasGroupTime: Bool = false) {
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
        }

    }

    public let staves: [Int: [StaffSpan]]
    public let groupSpans: [GroupSpan]

    public init(staffSpans: [StaffSpan] = [], groupSpans: [GroupSpan] = []) {
        staves = Dictionary(grouping: staffSpans, by: \.staffNumber).mapValues {
            $0.sorted { $0.startTick < $1.startTick }
        }
        self.groupSpans = groupSpans.enumerated().sorted {
            if $0.element.startTick != $1.element.startTick { return $0.element.startTick < $1.element.startTick }
            return $0.offset < $1.offset
        }.map(\.element)
    }

    public func definition(staffNumber: Int, atTick tick: Int) -> Definition? {
        guard let spans = staves[staffNumber], !spans.isEmpty else { return nil }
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

    public func groups(atTick tick: Int) -> [GroupSpan] {
        let active = groupSpans.filter { $0.startTick <= tick && tick < $0.endTick }
        if !active.isEmpty { return active }
        if tick == groupSpans.map(\.endTick).max() {
            return groupSpans.filter { $0.endTick == tick }
        }
        return []
    }

    public func symbols(atTick tick: Int) -> [GroupSymbol] { groups(atTick: tick).compactMap(\.symbol) }

    public func staffNumbers(inPart partID: String) -> [Int] {
        staves.keys.filter { staves[$0]?.contains { $0.partID == partID } == true }.sorted()
    }
}
