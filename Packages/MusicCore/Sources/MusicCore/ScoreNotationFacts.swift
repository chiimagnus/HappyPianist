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

/// Source-associated arpeggiation group and its written direction.
public struct ScoreArpeggiate: Equatable, Hashable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let groupID: String
    public let direction: ScoreArpeggiateDirection?
    public let hasSupportedDirection: Bool
    public let style: ScoreWrittenStyle
    public let isPrintObjectVisible: Bool

    public init(sourceID: ScoreNotationSourceID? = nil, groupID: String,
                direction: ScoreArpeggiateDirection? = nil, hasSupportedDirection: Bool = true, style: ScoreWrittenStyle = .init(),
                isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID
        self.groupID = groupID
        self.direction = direction
        self.hasSupportedDirection = hasSupportedDirection
        self.style = style
        self.isPrintObjectVisible = isPrintObjectVisible
    }
}

/// Explicit graphical units may be omitted or explicitly unsupported; neither
/// case changes the sounding time-modification ratio.
/// Typed edits update their presence flag; nil removes the current declaration.
/// Initializer flags or subsequent explicit flag assignments can override inferred presence.
public struct ScoreTupletPortion: Equatable, Sendable {
    public var number: Int? { didSet { hasNumber = number != nil } }
    public var hasNumber: Bool
    public var noteType: ScoreNoteType? { didSet { hasType = noteType != nil } }
    public var hasType: Bool
    public var numberStyle: ScoreWrittenStyle
    public var typeStyle: ScoreWrittenStyle
    public var dotStyles: [ScoreWrittenStyle]
    public var dotCount: Int { dotStyles.count }

    public init(number: Int? = nil, hasNumber: Bool? = nil,
                noteType: ScoreNoteType? = nil, hasType: Bool? = nil, dotCount: Int = 0,
                numberStyle: ScoreWrittenStyle = .init(), typeStyle: ScoreWrittenStyle = .init(),
                dotStyles: [ScoreWrittenStyle]? = nil) {
        self.number = number
        self.hasNumber = hasNumber ?? (number != nil)
        self.noteType = noteType
        self.hasType = hasType ?? (noteType != nil)
        self.numberStyle = numberStyle
        self.typeStyle = typeStyle
        self.dotStyles = dotStyles ?? Array(repeating: .init(), count: max(0, dotCount))
    }
}

public enum ScoreTupletDisplayMode: String, Equatable, Sendable { case actual, both, none }
public enum ScoreTupletLineShape: String, Equatable, Sendable { case straight, curved }

public struct ScoreTuplet: Equatable, Sendable {
    public enum Role: Equatable, Sendable { case start, stop, continuation }

    public let groupID: String
    public let role: Role?
    public let sourceID: ScoreNotationSourceID?
    /// Opaque declaration label retained for notation diagnostics.
    public let numberToken: String?
    public let bracket: Bool?
    public let placement: ScorePlacement?
    public let showNumber: ScoreTupletDisplayMode
    public let showType: ScoreTupletDisplayMode
    public let lineShape: ScoreTupletLineShape?
    public let actual: ScoreTupletPortion?
    public let normal: ScoreTupletPortion?
    public let isPrintObjectVisible: Bool

    public init(sourceID: ScoreNotationSourceID?, groupID: String, role: Role? = nil,
                numberToken: String? = nil, bracket: Bool? = nil, placement: ScorePlacement? = nil,
                showNumber: ScoreTupletDisplayMode = .actual, showType: ScoreTupletDisplayMode = .none,
                lineShape: ScoreTupletLineShape? = nil,
                actual: ScoreTupletPortion? = nil, normal: ScoreTupletPortion? = nil,
                isPrintObjectVisible: Bool = true) {
        self.sourceID = sourceID
        self.groupID = groupID
        self.role = role
        self.numberToken = numberToken
        self.bracket = bracket
        self.placement = placement
        self.showNumber = showNumber
        self.showType = showType
        self.lineShape = lineShape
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

}

public enum ScoreBeamValue: Equatable, Sendable {
    case begin
    case `continue`
    case end
    case forwardHook
    case backwardHook
    case unsupported(sourceToken: String)

}

public enum ScoreBeamFan: String, CaseIterable, Hashable, Sendable {
    case accel
    case rit
    case none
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
    public let normalType: ScoreNoteType?
    public let hasNormalType: Bool
    public let normalDotCount: Int

    public init(
        actualNotes: Int?,
        normalNotes: Int?,
        normalType: ScoreNoteType? = nil,
        hasNormalType: Bool? = nil,
        normalDotCount: Int = 0
    ) {
        self.actualNotes = actualNotes
        self.normalNotes = normalNotes
        self.normalType = normalType
        self.hasNormalType = hasNormalType ?? (normalType != nil)
        self.normalDotCount = max(0, normalDotCount)
    }
}
