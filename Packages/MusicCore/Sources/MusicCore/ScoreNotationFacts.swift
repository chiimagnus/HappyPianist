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
    public let numberToken: String?
    public let directionToken: String?

    public var normalizedNumberToken: String {
        guard let trimmed = numberToken?.trimmingCharacters(in: .whitespacesAndNewlines),
              trimmed.isEmpty == false
        else {
            return "1"
        }
        return trimmed
    }

    public var direction: ScoreArpeggiateDirection? {
        guard let token = directionToken?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return nil
        }
        return ScoreArpeggiateDirection(rawValue: token)
    }

    public init(
        numberToken: String?,
        directionToken: String?
    ) {
        self.numberToken = numberToken
        self.directionToken = directionToken
    }
}

public enum ScoreTieSourceElement: String, Equatable, Sendable {
    case sound = "tie"
    case notation = "tied"
}

public struct ScoreTie: Equatable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let sourceElement: ScoreTieSourceElement
    public let typeToken: String?
    public let numberToken: String?
    public let placementToken: String?

    public init(
        sourceID: ScoreNotationSourceID?,
        sourceElement: ScoreTieSourceElement,
        typeToken: String?,
        numberToken: String?,
        placementToken: String?
    ) {
        self.sourceID = sourceID
        self.sourceElement = sourceElement
        self.typeToken = typeToken
        self.numberToken = numberToken
        self.placementToken = placementToken
    }
}

public struct ScoreSlur: Equatable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let typeToken: String?
    public let numberToken: String?
    public let placementToken: String?

    public init(
        sourceID: ScoreNotationSourceID?,
        typeToken: String?,
        numberToken: String?,
        placementToken: String?
    ) {
        self.sourceID = sourceID
        self.typeToken = typeToken
        self.numberToken = numberToken
        self.placementToken = placementToken
    }
}

/// Explicit graphical tuplet units are independent of the sounding time-modification ratio.
public struct ScoreTupletPortion: Equatable, Sendable {
    public var numberToken: String?
    public var typeToken: String?
    public var dotCount: Int

    public init(numberToken: String? = nil, typeToken: String? = nil, dotCount: Int = 0) {
        self.numberToken = numberToken
        self.typeToken = typeToken
        self.dotCount = max(0, dotCount)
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

    public init(
        numberToken: String?,
        value: ScoreBeamValue,
        repeaterToken: String?,
        fanToken: String?
    ) {
        self.numberToken = numberToken
        self.value = value
        self.repeaterToken = repeaterToken
        self.fanToken = fanToken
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
    public let noteType: ScoreNoteType
    public let dotCount: Int
    public let timeModification: ScoreTimeModification?

    public init(
        noteType: ScoreNoteType,
        dotCount: Int = 0,
        timeModification: ScoreTimeModification? = nil
    ) {
        self.noteType = noteType
        self.dotCount = max(0, dotCount)
        self.timeModification = timeModification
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
