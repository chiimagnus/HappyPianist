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

    public let components: [Component]
    public let symbolToken: String?
    public let isSenzaMisura: Bool
    public let approximation: String?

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
        approximation: String?
    ) {
        self.components = components
        self.symbolToken = symbolToken
        self.isSenzaMisura = isSenzaMisura
        self.approximation = approximation
    }
}
