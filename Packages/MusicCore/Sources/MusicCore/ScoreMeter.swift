import Foundation

public struct ScoreMeter: Equatable, Hashable, Sendable {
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
        public let symbolToken: String?
        public let separatorToken: String?
        public let relationToken: String?

        public init(components: [Component], symbolToken: String?, separatorToken: String?, relationToken: String?) {
            self.components = components
            self.symbolToken = symbolToken
            self.separatorToken = separatorToken
            self.relationToken = relationToken
        }
    }

    public let components: [Component]
    public let symbolToken: String?
    public let isSenzaMisura: Bool
    public let approximation: String?
    public let separatorToken: String?
    public let printObjectToken: String?
    public let senzaMisuraText: String?
    public let interchangeable: Interchangeable?
    public let attributes: [String: String]
    public let editorial: ScoreEditorial?

    public var isPrintObjectVisible: Bool { printObjectToken != "no" }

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

    public init(beats: Int, beatType: Int, symbolToken: String? = nil) {
        self.init(components: [.init(beatGroups: [beats], beatType: beatType)],
                  symbolToken: symbolToken, isSenzaMisura: false, approximation: nil)
    }

    public init(
        components: [Component],
        symbolToken: String?,
        isSenzaMisura: Bool,
        approximation: String?,
        separatorToken: String? = nil,
        printObjectToken: String? = nil,
        senzaMisuraText: String? = nil,
        interchangeable: Interchangeable? = nil,
        attributes: [String: String] = [:],
        editorial: ScoreEditorial? = nil
    ) {
        self.components = components
        self.symbolToken = symbolToken
        self.isSenzaMisura = isSenzaMisura
        self.approximation = approximation
        self.separatorToken = separatorToken
        self.printObjectToken = printObjectToken
        self.senzaMisuraText = senzaMisuraText
        self.interchangeable = interchangeable
        self.attributes = attributes
        self.editorial = editorial
    }
}
