import Foundation

/// MusicXML's declared note type. Display inference belongs to the music model.
public enum MusicXMLNoteType: String, CaseIterable, Sendable {
    case maxima, long, breve, whole, half, quarter, eighth
    case sixteenth = "16th", thirtySecond = "32nd", sixtyFourth = "64th"
    case oneHundredTwentyEighth = "128th", twoHundredFiftySixth = "256th"
    case fiveHundredTwelfth = "512th", oneThousandTwentyFourth = "1024th"
}

public struct MusicXMLDivisions: Equatable, Sendable {
    public let unitsPerQuarter: Int
    /// Nil identifies the implicit initial value, not an explicit divisions of one.
    public let lexicalValue: String?
    public let sourceReference: MusicXMLSourceReference?

    public init(unitsPerQuarter: Int, lexicalValue: String? = nil,
                sourceReference: MusicXMLSourceReference? = nil) {
        self.unitsPerQuarter = unitsPerQuarter
        self.lexicalValue = lexicalValue
        self.sourceReference = sourceReference
    }
}

public struct MusicXMLIntegerQuantity: Equatable, Sendable {
    public let lexicalValue: String?
    public let units: Int?
    public let divisions: MusicXMLDivisions
    public let sourceReference: MusicXMLSourceReference?
    public var isPresent: Bool { units != nil || lexicalValue != nil }

    public init(units: Int?, divisions: MusicXMLDivisions, lexicalValue: String? = nil,
                sourceReference: MusicXMLSourceReference? = nil) {
        self.lexicalValue = lexicalValue
        self.units = units
        self.divisions = divisions
        self.sourceReference = sourceReference
    }
}

public struct MusicXMLDecimalQuantity: Equatable, Sendable {
    public let lexicalValue: String?
    public let units: Double?
    public let divisions: MusicXMLDivisions
    public let sourceReference: MusicXMLSourceReference?
    public var isPresent: Bool { units != nil || lexicalValue != nil }

    public init(units: Double?, divisions: MusicXMLDivisions, lexicalValue: String? = nil,
                sourceReference: MusicXMLSourceReference? = nil) {
        self.lexicalValue = lexicalValue
        self.units = units
        self.divisions = divisions
        self.sourceReference = sourceReference
    }
}

public struct MusicXMLTimeModification: Equatable, Sendable {
    public let actualNotes: Int?
    public let normalNotes: Int?
    public let normalType: MusicXMLNoteType?
    public let hasNormalType: Bool
    public let normalDotCount: Int
    public let normalTypeToken: String?
    public let actualNotesToken: String?
    public let normalNotesToken: String?

    public init(actualNotes: Int?, normalNotes: Int?, normalType: MusicXMLNoteType? = nil,
                hasNormalType: Bool = false, normalDotCount: Int = 0) {
        self.actualNotes = actualNotes; self.normalNotes = normalNotes; self.normalType = normalType
        self.hasNormalType = hasNormalType || normalType != nil; self.normalDotCount = normalDotCount
        normalTypeToken = nil; actualNotesToken = nil; normalNotesToken = nil
    }
    init(actualNotes: Int?, normalNotes: Int?, normalTypeToken: String?,
         normalDotCount: Int, actualNotesToken: String? = nil, normalNotesToken: String? = nil) {
        self.actualNotes = actualNotes; self.normalNotes = normalNotes
        self.normalTypeToken = normalTypeToken; self.hasNormalType = normalTypeToken != nil
        self.normalType = normalTypeToken.flatMap(MusicXMLNoteType.init(rawValue:))
        self.normalDotCount = normalDotCount; self.actualNotesToken = actualNotesToken; self.normalNotesToken = normalNotesToken
    }
}

public struct MusicXMLRhythm: Equatable, Sendable {
    public let noteType: MusicXMLNoteType?
    public let noteTypeToken: String?
    public let dotCount: Int
    public let timeModification: MusicXMLTimeModification?
    /// Preserved for every note, including an explicit type and whole-measure rests.
    public let duration: MusicXMLIntegerQuantity

    public init(noteType: MusicXMLNoteType?, noteTypeToken: String? = nil, dotCount: Int,
                timeModification: MusicXMLTimeModification? = nil, duration: MusicXMLIntegerQuantity) {
        self.noteType = noteType
        self.noteTypeToken = noteTypeToken
        self.dotCount = dotCount
        self.timeModification = timeModification
        self.duration = duration
    }
}

/// A source time declaration and the result of the SDK's single cursor operation.
public struct MusicXMLTimeDeclaration: Equatable, Sendable {
    public enum Kind: String, Sendable { case divisions, noteDuration, backup, forward, directionOffset, soundOffset }
    public let kind: Kind
    public let partID: String
    public let sourceMeasureIndex: Int
    public let lexicalValue: String
    public let integerValue: Int?
    public let decimalValue: Double?
    public let divisions: MusicXMLDivisions
    public let tickBefore: Int
    public let tickAfter: Int
    public let projectedTicks: Int?
    public let sourceReference: MusicXMLSourceReference?

    public init(kind: Kind, partID: String, sourceMeasureIndex: Int, lexicalValue: String,
                integerValue: Int? = nil, decimalValue: Double? = nil, divisions: MusicXMLDivisions,
                tickBefore: Int, tickAfter: Int, projectedTicks: Int?,
                sourceReference: MusicXMLSourceReference? = nil) {
        self.kind = kind
        self.partID = partID
        self.sourceMeasureIndex = sourceMeasureIndex
        self.lexicalValue = lexicalValue
        self.integerValue = integerValue
        self.decimalValue = decimalValue
        self.divisions = divisions
        self.tickBefore = tickBefore
        self.tickAfter = tickAfter
        self.projectedTicks = projectedTicks
        self.sourceReference = sourceReference
    }
}
