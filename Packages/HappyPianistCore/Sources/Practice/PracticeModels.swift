import Foundation
import MusicCore
import ScorePerformance
import MusicXML

public struct PreparedPracticeScoreContext: Equatable, Sendable {
    public let sourceScore: MusicXMLScore
    public let preparedScore: MusicXMLScore
    public let logicalInstrument: MusicXMLLogicalInstrument
    public let structuralPartID: String
    public let orderSelection: MusicXMLOrderSelection
    public let handAssignments: [ScoreSourceNoteID: ScoreHandAssignment]

    public init(
        sourceScore: MusicXMLScore,
        preparedScore: MusicXMLScore,
        logicalInstrument: MusicXMLLogicalInstrument,
        structuralPartID: String,
        orderSelection: MusicXMLOrderSelection,
        handAssignments: [ScoreSourceNoteID: ScoreHandAssignment]
    ) {
        self.sourceScore = sourceScore
        self.preparedScore = preparedScore
        self.logicalInstrument = logicalInstrument
        self.structuralPartID = structuralPartID
        self.orderSelection = orderSelection
        self.handAssignments = handAssignments
    }
}

public struct PreparedPractice: Sendable {
    public let identity: PracticeSongIdentity
    public let performancePlan: ScorePerformancePlan
    public let notationProjection: ScoreNotationProjection
    public let file: ImportedMusicXMLFile
    public let attributeTimeline: ScoreAttributeTimeline?
    public let measureSpans: [ScoreMeasureSpan]
    public let unsupportedNoteCount: Int
    public let scoreContext: PreparedPracticeScoreContext

    public init(
        identity: PracticeSongIdentity,
        performancePlan: ScorePerformancePlan,
        notationProjection: ScoreNotationProjection,
        file: ImportedMusicXMLFile,
        attributeTimeline: ScoreAttributeTimeline?,
        measureSpans: [ScoreMeasureSpan],
        unsupportedNoteCount: Int,
        scoreContext: PreparedPracticeScoreContext
    ) {
        self.identity = identity
        self.performancePlan = performancePlan
        self.notationProjection = notationProjection
        self.file = file
        self.attributeTimeline = attributeTimeline
        self.measureSpans = measureSpans
        self.unsupportedNoteCount = unsupportedNoteCount
        self.scoreContext = scoreContext
    }
}
