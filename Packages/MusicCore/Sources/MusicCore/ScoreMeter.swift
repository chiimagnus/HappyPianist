import Foundation

public struct ScoreMeter: Equatable, Hashable, Sendable {
    public enum Symbol: String, Hashable, Sendable { case normal, common, cut, singleNumber, note, dottedNote }
    public enum Separator: String, Hashable, Sendable { case none, horizontal, diagonal, vertical, adjacent }
    public enum Relation: String, Hashable, Sendable { case parentheses, bracket, equals, slash, space, hyphen }
    public struct Component: Equatable, Hashable, Sendable {
        public let beatGroups: [Int]
        public let beatType: Int

        public init(beatGroups: [Int], beatType: Int) {
            self.beatGroups = beatGroups
            self.beatType = beatType
        }

        public var beats: Int {
            beatGroups.reduce(0, +)
        }

        public var displayText: String {
            "\(beatGroups.map(String.init).joined(separator: "+"))/\(beatType)"
        }
    }

    public struct Interchangeable: Equatable, Hashable, Sendable {
        public let components: [Component]
        public let symbol: Symbol?
        public let separator: Separator?
        public let relation: Relation?

        public init(components: [Component], symbol: Symbol?, separator: Separator?, relation: Relation?) {
            self.components = components
            self.symbol = symbol
            self.separator = separator
            self.relation = relation
        }
    }

    public let components: [Component]
    public let symbol: Symbol?
    public let isSenzaMisura: Bool
    public let approximation: String?
    public let separator: Separator?
    public let isPrintObjectVisible: Bool
    public let senzaMisuraText: String?
    public let interchangeable: Interchangeable?
    public let style: ScoreWrittenStyle
    public let editorial: ScoreEditorial?

    public var displayText: String {
        if isSenzaMisura { return "senza misura" }
        return components.map(\.displayText).joined(separator: " + ")
    }

    public var totalBeats: Int {
        components.reduce(0) { $0 + $1.beats }
    }

    public var primaryBeatType: Int {
        components.first?.beatType ?? 4
    }

    public init(beats: Int, beatType: Int, symbol: Symbol? = nil) {
        self.init(components: [.init(beatGroups: [beats], beatType: beatType)],
                  symbol: symbol, isSenzaMisura: false, approximation: nil)
    }

    public init(
        components: [Component],
        symbol: Symbol?,
        isSenzaMisura: Bool,
        approximation: String?,
        separator: Separator? = nil,
        isPrintObjectVisible: Bool = true,
        senzaMisuraText: String? = nil,
        interchangeable: Interchangeable? = nil,
        style: ScoreWrittenStyle = .init(),
        editorial: ScoreEditorial? = nil
    ) {
        self.components = components
        self.symbol = symbol
        self.isSenzaMisura = isSenzaMisura
        self.approximation = approximation
        self.separator = separator
        self.isPrintObjectVisible = isPrintObjectVisible
        self.senzaMisuraText = senzaMisuraText
        self.interchangeable = interchangeable
        self.style = style
        self.editorial = editorial
    }
}
