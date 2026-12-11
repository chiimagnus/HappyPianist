/// Effective written staff state, independent of sounding notes and hand assignment.
/// The source format retains original declarations; these spans describe their
/// meaning over the displayed score's actual timeline.
public struct ScoreStaffLayout: Equatable, Sendable {
    public struct Definition: Equatable, Sendable {
        public var isPresent: Bool
        public var isVisible: Bool
        public var reservesSpace: Bool
        public var lineCount: Int
        public var lineAttributes: [Int: [String: String]]
        public var typeToken: String?
        public var staffSizePercent: Double?
        public var notationSizePercent: Double?

        public init(isPresent: Bool = true, isVisible: Bool = true,
                    reservesSpace: Bool = true, lineCount: Int = 5,
                    lineAttributes: [Int: [String: String]] = [:],
                    typeToken: String? = nil, staffSizePercent: Double? = nil,
                    notationSizePercent: Double? = nil) {
            self.isPresent = isPresent
            self.isVisible = isVisible
            self.reservesSpace = reservesSpace
            self.lineCount = lineCount
            self.lineAttributes = lineAttributes
            self.typeToken = typeToken
            self.staffSizePercent = staffSizePercent
            self.notationSizePercent = notationSizePercent
        }

        public var printsStaff: Bool { isPresent && isVisible }
        public var occupiesSpace: Bool { isPresent && (isVisible || reservesSpace) }
        public var staffScale: Double {
            if let staffSizePercent { return staffSizePercent / 100 }
            switch typeToken {
            case "cue", "ossia", "editorial": return 0.7
            default: return 1
            }
        }
        public var notationScale: Double { notationSizePercent.map { $0 / 100 } ?? staffScale }
    }

    public struct StaffSpan: Equatable, Sendable {
        public let staffNumber: Int
        public let startTick: Int
        public let endTick: Int
        public let definition: Definition

        public init(staffNumber: Int, startTick: Int, endTick: Int, definition: Definition) {
            self.staffNumber = staffNumber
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
        public let attributes: [String: String]

        public init(kind: Kind, topStaff: Int, bottomStaff: Int, attributes: [String: String] = [:]) {
            self.kind = kind
            self.topStaff = topStaff
            self.bottomStaff = bottomStaff
            self.attributes = attributes
        }

        public static let grandStaff = Self(kind: .brace, topStaff: 1, bottomStaff: 2)
    }

    public struct GroupSpan: Equatable, Sendable {
        public let partID: String
        public let startTick: Int
        public let endTick: Int
        public let symbol: GroupSymbol

        public init(partID: String, startTick: Int, endTick: Int, symbol: GroupSymbol) {
            self.partID = partID
            self.startTick = startTick
            self.endTick = endTick
            self.symbol = symbol
        }
    }

    public let staves: [Int: [StaffSpan]]
    public let groupSpans: [GroupSpan]

    public init(staffSpans: [StaffSpan] = [], groupSpans: [GroupSpan] = []) {
        staves = Dictionary(grouping: staffSpans, by: \.staffNumber).mapValues {
            $0.sorted { $0.startTick < $1.startTick }
        }
        self.groupSpans = groupSpans.sorted {
            if $0.startTick != $1.startTick { return $0.startTick < $1.startTick }
            return $0.partID < $1.partID
        }
    }

    public func definition(staffNumber: Int, atTick tick: Int) -> Definition {
        guard let spans = staves[staffNumber], !spans.isEmpty else { return .init() }
        var lower = 0, upper = spans.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if spans[middle].startTick <= tick { lower = middle + 1 } else { upper = middle }
        }
        guard lower > 0 else { return .init() }
        let span = spans[lower - 1]
        return tick < span.endTick || (lower == spans.count && tick == span.endTick)
            ? span.definition : .init()
    }

    public func symbols(atTick tick: Int) -> [GroupSymbol] {
        let active = groupSpans.filter { $0.startTick <= tick && tick < $0.endTick }.map(\.symbol)
        if !active.isEmpty { return active }
        if tick == groupSpans.map(\.endTick).max() {
            return groupSpans.filter { $0.endTick == tick }.map(\.symbol)
        }
        return [.grandStaff]
    }
}
