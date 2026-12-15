import Foundation

public enum ScorePerformanceNotationKind: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
    case slur
    case trillMark = "trill-mark"
    case mordent
    case invertedMordent = "inverted-mordent"
    case turn
    case invertedTurn = "inverted-turn"
    case tremolo
    case glissando
    case accidentalMark = "accidental-mark"
    case breathMark = "breath-mark"
    case caesura
    case dynamics, harmonic, arrow
    case other
}

public struct ScoreNotationSourceID: Codable, Equatable, Hashable, CustomStringConvertible, Sendable {
    public let sourceNoteID: ScoreSourceNoteID
    public let sourceOrdinal: Int

    public init(sourceNoteID: ScoreSourceNoteID, sourceOrdinal: Int) {
        self.sourceNoteID = sourceNoteID
        self.sourceOrdinal = sourceOrdinal
    }

    public var description: String {
        "\(sourceNoteID.description):notation:\(max(0, sourceOrdinal))"
    }
}

/// Resolved written notation and its source identity. Performance policies read
/// their source declarations upstream; this value supplies notation consumers.
public struct ScorePerformanceNotation: Equatable, Sendable {
    public let sourceID: ScoreNotationSourceID?
    public let kind: ScorePerformanceNotationKind
    public let diagnosticKindToken: String
    public let text: String?
    public var style: ScoreWrittenStyle { lineAppearance.style }
    public let lineAppearance: ScoreLineAppearance
    public let isPrintObjectVisible: Bool
    public let editorial: ScoreEditorial?
    public let noteLineKind: ScoreNoteLinePairing.Kind?
    public let hasSupportedNoteLineAppearance: Bool
    public let writtenOrnament: ScoreWrittenOrnament?
    public let writtenSingleTremolo: ScoreSingleTremolo?
    public let isDoubleTremoloEndpoint: Bool
    public let writtenTremoloStrokeCount: Int?
    public let writtenAccidentalMark: ScoreWrittenAccidentalMark?
    public let writtenPauseAppearance: ScoreArticulationAppearance?
    public let writtenPointRuns: [ScoreWrittenPointMark.Run]?

    public init(sourceID: ScoreNotationSourceID?, kind: ScorePerformanceNotationKind,
                diagnosticKindToken: String? = nil, text: String? = nil,
                lineAppearance: ScoreLineAppearance = .init(),
                isPrintObjectVisible: Bool = true, editorial: ScoreEditorial? = nil,
                noteLineKind: ScoreNoteLinePairing.Kind? = nil,
                hasSupportedNoteLineAppearance: Bool = true,
                writtenOrnament: ScoreWrittenOrnament? = nil,
                writtenSingleTremolo: ScoreSingleTremolo? = nil,
                isDoubleTremoloEndpoint: Bool = false, writtenTremoloStrokeCount: Int? = nil,
                writtenAccidentalMark: ScoreWrittenAccidentalMark? = nil,
                writtenPauseAppearance: ScoreArticulationAppearance? = nil,
                writtenPointRuns: [ScoreWrittenPointMark.Run]? = nil) {
        self.sourceID = sourceID
        self.kind = kind
        self.diagnosticKindToken = diagnosticKindToken ?? kind.rawValue
        self.text = text
        self.lineAppearance = lineAppearance
        self.isPrintObjectVisible = isPrintObjectVisible
        self.editorial = editorial
        self.noteLineKind = noteLineKind
        self.hasSupportedNoteLineAppearance = hasSupportedNoteLineAppearance
        self.writtenOrnament = writtenOrnament
        self.writtenSingleTremolo = writtenSingleTremolo
        self.isDoubleTremoloEndpoint = isDoubleTremoloEndpoint
        self.writtenTremoloStrokeCount = writtenTremoloStrokeCount
        self.writtenAccidentalMark = writtenAccidentalMark
        self.writtenPauseAppearance = writtenPauseAppearance
        self.writtenPointRuns = writtenPointRuns
    }
}
