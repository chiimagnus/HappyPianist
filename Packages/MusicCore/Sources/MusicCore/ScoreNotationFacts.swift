import Foundation

public enum ScoreArticulation: String, CaseIterable, Equatable, Hashable, Sendable {
    case staccato
    case accent
    case tenuto
    case marcato
    case staccatissimo
    case detachedLegato = "detached-legato"
}

public enum ScoreArpeggiateDirection: String, Codable, Equatable, Hashable, Sendable {
    case up
    case down
}

public struct ScoreArpeggiate: Equatable, Hashable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let attributes: [String: String]
    public let isPrintObjectVisible: Bool

    public var numberToken: String? { normalizedToken("number") }
    public var directionToken: String? { normalizedToken("direction") }

    public var normalizedNumberToken: String {
        let token = numberToken ?? "1"
        return Int(token).map(String.init) ?? token
    }

    public var direction: ScoreArpeggiateDirection? {
        directionToken.flatMap { ScoreArpeggiateDirection(rawValue: $0.lowercased()) }
    }

    public init(
        sourceID: ScoreNotationSourceID? = nil,
        attributes: [String: String],
        isPrintObjectVisible: Bool = true
    ) {
        self.sourceID = sourceID
        self.attributes = attributes
        self.isPrintObjectVisible = isPrintObjectVisible
    }

    private func normalizedToken(_ key: String) -> String? {
        guard let token = attributes[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !token.isEmpty else { return nil }
        return token
    }
}

public enum ScoreTieSourceElement: String, Equatable, Sendable {
    case sound = "tie"
    case notation = "tied"
}

/// The source declaration is authoritative; typed tokens are derived without
/// discarding notation-only geometry or sound-only attributes.
public struct ScoreTie: Equatable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let sourceElement: ScoreTieSourceElement
    public let attributes: [String: String]
    public let isPrintObjectVisible: Bool

    public var typeToken: String? { curveToken(attributes["type"]) }
    public var numberToken: String? { curveToken(attributes["number"]) }
    public var placementToken: String? { curveToken(attributes["placement"]) }

    public init(sourceID: ScoreNotationSourceID?, sourceElement: ScoreTieSourceElement,
                attributes: [String: String], isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID
        self.sourceElement = sourceElement
        self.attributes = attributes
        self.isPrintObjectVisible = sourceElement == .notation && isPrintObjectVisible
    }
}

public struct ScoreSlur: Equatable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let attributes: [String: String]
    public let isPrintObjectVisible: Bool

    public var typeToken: String? { curveToken(attributes["type"]) }
    public var numberToken: String? { curveToken(attributes["number"]) }
    public var placementToken: String? { curveToken(attributes["placement"]) }

    public init(sourceID: ScoreNotationSourceID?, attributes: [String: String],
                isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID
        self.attributes = attributes
        self.isPrintObjectVisible = isPrintObjectVisible
    }
}

private func curveToken(_ raw: String?) -> String? {
    guard let token = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
          !token.isEmpty else { return nil }
    return token
}

/// Explicit graphical tuplet units are independent of the sounding time-modification ratio.
public struct ScoreTupletPortion: Equatable, Sendable {
    public var numberToken: String?
    public var typeToken: String?
    public var numberAttributes: [String: String]
    public var typeAttributes: [String: String]
    public var dotAttributes: [[String: String]]
    public var dotCount: Int { dotAttributes.count }

    public init(numberToken: String? = nil, typeToken: String? = nil, dotCount: Int = 0,
                numberAttributes: [String: String] = [:], typeAttributes: [String: String] = [:],
                dotAttributes: [[String: String]]? = nil) {
        self.numberToken = numberToken
        self.typeToken = typeToken
        self.numberAttributes = numberAttributes
        self.typeAttributes = typeAttributes
        self.dotAttributes = dotAttributes ?? Array(repeating: [:], count: max(0, dotCount))
    }
}

public enum ScoreTupletDisplayMode: String, Equatable, Sendable {
    case actual
    case both
    case none
}

public struct ScoreTuplet: Equatable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let typeToken: String?
    public let numberToken: String?
    public let bracketToken: String?
    public let placementToken: String?
    public let showNumberToken: String?
    public let showTypeToken: String?
    public let lineShapeToken: String?
    public let actual: ScoreTupletPortion?
    public let normal: ScoreTupletPortion?
    public let isPrintObjectVisible: Bool

    public init(
        sourceID: ScoreNotationSourceID?,
        typeToken: String?,
        numberToken: String?,
        bracketToken: String?,
        placementToken: String?,
        showNumberToken: String? = nil,
        showTypeToken: String? = nil,
        lineShapeToken: String? = nil,
        actual: ScoreTupletPortion? = nil,
        normal: ScoreTupletPortion? = nil,
        isPrintObjectVisible: Bool = true
    ) {
        self.sourceID = sourceID
        self.typeToken = typeToken
        self.numberToken = numberToken
        self.bracketToken = bracketToken
        self.placementToken = placementToken
        self.showNumberToken = showNumberToken
        self.showTypeToken = showTypeToken
        self.lineShapeToken = lineShapeToken
        self.actual = actual
        self.normal = normal
        self.isPrintObjectVisible = isPrintObjectVisible
    }
}

public enum ScoreStem: Equatable, Sendable {
    case unspecified
    case up
    case down
    case none
    case double
    case unsupported(sourceToken: String)

    public init(sourceToken: String?) {
        let token = sourceToken?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        self = switch token {
        case "": .unspecified
        case "up": .up
        case "down": .down
        case "none": .none
        case "double": .double
        default: .unsupported(sourceToken: token)
        }
    }
}

public enum ScoreBeamValue: Equatable, Sendable {
    case begin
    case `continue`
    case end
    case forwardHook
    case backwardHook
    case unsupported(sourceToken: String)

    public init(sourceToken: String) {
        let token = sourceToken.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self = switch token {
        case "begin": .begin
        case "continue": .continue
        case "end": .end
        case "forward hook": .forwardHook
        case "backward hook": .backwardHook
        default: .unsupported(sourceToken: token)
        }
    }
}

public enum ScoreBeamFan: String, CaseIterable, Hashable, Sendable {
    case accel
    case rit
    case none
}

public struct ScoreBeam: Equatable, Sendable {
    public let numberToken: String?
    public let value: ScoreBeamValue
    public let repeaterToken: String?
    public let fanToken: String?
    public let colorToken: String?
    public let idToken: String?

    public init(
        numberToken: String?,
        value: ScoreBeamValue,
        repeaterToken: String?,
        fanToken: String?,
        colorToken: String? = nil,
        idToken: String? = nil
    ) {
        self.numberToken = numberToken
        self.value = value
        self.repeaterToken = repeaterToken
        self.fanToken = fanToken
        self.colorToken = colorToken
        self.idToken = idToken
    }
}

public enum ScoreNoteType: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case oneThousandTwentyFourth = "1024th"
    case fiveHundredTwelfth = "512th"
    case twoHundredFiftySixth = "256th"
    case oneHundredTwentyEighth = "128th"
    case sixtyFourth = "64th"
    case thirtySecond = "32nd"
    case sixteenth = "16th"
    case eighth
    case quarter
    case half
    case whole
    case breve
    case long
    case maxima
}

public struct ScoreWrittenRhythm: Equatable, Sendable {
    /// Original graphical type, absent when the source does not declare one.
    public let noteType: ScoreNoteType?
    public let dotCount: Int
    public let timeModification: ScoreTimeModification?
    public let omittedTypeDuration: Duration?

    /// Exact duration in source units, before conversion to playback ticks.
    public struct Duration: Equatable, Sendable {
        public let units: Int
        public let unitsPerQuarter: Int

        public init(units: Int, unitsPerQuarter: Int) {
            self.units = units
            self.unitsPerQuarter = unitsPerQuarter
        }
    }

    public init(
        noteType: ScoreNoteType?,
        dotCount: Int = 0,
        timeModification: ScoreTimeModification? = nil,
        omittedTypeDuration: Duration? = nil
    ) {
        self.noteType = noteType
        self.dotCount = max(0, dotCount)
        self.timeModification = timeModification
        self.omittedTypeDuration = omittedTypeDuration
    }

    /// A display inference, not a replacement for the original written fact.
    public var resolvedNoteType: ScoreNoteType? {
        if let noteType { return noteType }
        guard let duration = omittedTypeDuration,
              duration.units > 0, duration.unitsPerQuarter > 0,
              dotCount < 126 else { return nil }
        let actual: Int
        let normal: Int
        if let timeModification {
            guard let a = timeModification.actualNotes, a > 0,
                  let n = timeModification.normalNotes, n > 0 else { return nil }
            actual = a
            normal = n
        } else {
            actual = 1
            normal = 1
        }

        // Undo the sounding tuplet ratio and the explicitly written dots.
        // Each product of two positive Int values fits in UInt128. The odd
        // dot multiplier must divide the reduced numerator for a dyadic type.
        var numerator = UInt128(duration.units) * UInt128(actual)
        var denominator = UInt128(duration.unitsPerQuarter) * UInt128(normal)
        var a = numerator
        var b = denominator
        while b != 0 { (a, b) = (b, a % b) }
        numerator /= a
        denominator /= a
        let dotMultiplier = (UInt128(1) << (dotCount + 1)) - 1
        guard numerator % dotMultiplier == 0 else { return nil }
        numerator /= dotMultiplier
        guard numerator.nonzeroBitCount == 1, denominator.nonzeroBitCount == 1 else { return nil }
        let exponent = numerator.trailingZeroBitCount + dotCount - denominator.trailingZeroBitCount
        // The 14 standard types ascend by powers of two from 1/256 quarter.
        let index = exponent + 8
        return ScoreNoteType.allCases.indices.contains(index) ? ScoreNoteType.allCases[index] : nil
    }
}

public struct ScoreTimeModification: Equatable, Sendable {
    public let actualNotes: Int?
    public let normalNotes: Int?
    public let normalTypeToken: String?
    public let normalDotCount: Int

    public init(
        actualNotes: Int?,
        normalNotes: Int?,
        normalTypeToken: String? = nil,
        normalDotCount: Int = 0
    ) {
        self.actualNotes = actualNotes
        self.normalNotes = normalNotes
        let trimmedType = normalTypeToken?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.normalTypeToken = trimmedType?.isEmpty == false ? trimmedType : nil
        self.normalDotCount = max(0, normalDotCount)
    }
}
