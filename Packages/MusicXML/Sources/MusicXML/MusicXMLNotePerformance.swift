import Foundation

/// A present but unsupported lexical value retains its source without inventing a number.
public struct MusicXMLScalar: Equatable, Sendable {
    public let value: Double?
    public let lexicalValue: String?
    public init(value: Double?, lexicalValue: String? = nil) { self.value = value; self.lexicalValue = lexicalValue }
    init(_ lexicalValue: String) {
        self.init(value: MusicXMLLexical.trim(lexicalValue).flatMap(Double.init).flatMap { $0.isFinite ? $0 : nil },
                  lexicalValue: lexicalValue)
    }
}

/// Exact source units and the requested parser-resolution projection.
public struct MusicXMLProjectedDecimal: Equatable, Sendable {
    public let quantity: MusicXMLDecimalQuantity
    public let ticks: Int?
    public init(quantity: MusicXMLDecimalQuantity, ticks: Int?) { self.quantity = quantity; self.ticks = ticks }
}

public struct MusicXMLGrace: Equatable, Sendable {
    public var slash: Bool
    public var stealTimePrevious: MusicXMLScalar?
    public var stealTimeFollowing: MusicXMLScalar?
    public var makeTime: MusicXMLProjectedDecimal?
    public init(slash: Bool = false, stealTimePrevious: MusicXMLScalar? = nil,
                stealTimeFollowing: MusicXMLScalar? = nil, makeTime: MusicXMLProjectedDecimal? = nil) {
        self.slash = slash; self.stealTimePrevious = stealTimePrevious
        self.stealTimeFollowing = stealTimeFollowing; self.makeTime = makeTime
    }
}

public struct MusicXMLNotePerformance: Equatable, Sendable {
    private struct Value: Sendable {
        var attack: MusicXMLProjectedDecimal?
        var release: MusicXMLProjectedDecimal?
        var dynamics: MusicXMLScalar?
        var grace: MusicXMLGrace?

        var isEmpty: Bool {
            attack == nil && release == nil && dynamics == nil && grace == nil
        }
    }

    // Empty storage means four absent declarations; a present empty value is retained.
    private var storage: ContiguousArray<Value>

    public var attack: MusicXMLProjectedDecimal? {
        get { storage.isEmpty ? nil : storage[0].attack }
        set { update { $0.attack = newValue } }
    }
    public var release: MusicXMLProjectedDecimal? {
        get { storage.isEmpty ? nil : storage[0].release }
        set { update { $0.release = newValue } }
    }
    public var dynamics: MusicXMLScalar? {
        get { storage.isEmpty ? nil : storage[0].dynamics }
        set { update { $0.dynamics = newValue } }
    }
    public var grace: MusicXMLGrace? {
        get { storage.isEmpty ? nil : storage[0].grace }
        set { update { $0.grace = newValue } }
    }

    public init(attack: MusicXMLProjectedDecimal? = nil, release: MusicXMLProjectedDecimal? = nil,
                dynamics: MusicXMLScalar? = nil, grace: MusicXMLGrace? = nil) {
        if attack == nil && release == nil && dynamics == nil && grace == nil {
            storage = []
        } else {
            storage = [.init(attack: attack, release: release, dynamics: dynamics, grace: grace)]
        }
    }

    private mutating func update(_ change: (inout Value) -> Void) {
        if storage.isEmpty {
            var value = Value()
            change(&value)
            if !value.isEmpty { storage.append(value) }
        } else {
            change(&storage[0])
            if storage[0].isEmpty { storage = [] }
        }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.attack == rhs.attack && lhs.release == rhs.release
            && lhs.dynamics == rhs.dynamics && lhs.grace == rhs.grace
    }
}

public enum MusicXMLDynamicMark: String, Equatable, Sendable {
    case ppp, pp, p, mp, mf, f, ff, fff, ffff
}
public enum MusicXMLDynamicValue: Equatable, Sendable {
    case mark(MusicXMLDynamicMark)
    case sound(MusicXMLScalar)
}
