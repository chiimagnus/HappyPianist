import Foundation
import MusicCore
import MusicXML
import ScorePerformance

public struct PreparedScoreContext: Equatable, Sendable {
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

/// A selected source in its requested order, before the caller chooses performance hands.
public struct ScorePreparationInput: Sendable {
    public let identity: ScorePreparationIdentity
    public let sourceScore: MusicXMLScore
    public let preparedScore: MusicXMLScore
    public let logicalInstrument: MusicXMLLogicalInstrument
    public let structuralPartID: String
    public let orderSelection: MusicXMLOrderSelection
    public let options: ScorePreparationOptions
    let displayStaves: MusicXMLDisplayStaves

    public var handRoutingInput: ScoreHandRoutingInput {
        .init(musicXMLScore: preparedScore, instruments: [logicalInstrument])
    }
}

/// Prepared musical facts awaiting the caller's optional professional planning and final projection.
public struct ScorePerformancePreparation: Sendable {
    public let performancePlan: ScorePerformancePlan
    public let repeatTurnBasis: ScorePerformancePlan?
    let identity: ScorePreparationIdentity
    let attributeTimeline: ScoreAttributeTimeline?
    let unsupportedNoteCount: Int
    let scoreContext: PreparedScoreContext
    let displayStaves: MusicXMLDisplayStaves
}

public struct PreparedScorePerformance: Sendable {
    public let identity: ScorePreparationIdentity
    public let performancePlan: ScorePerformancePlan
    public let notationProjection: ScoreNotationProjection
    public let writtenNotationProjection: ScoreNotationProjection
    public let attributeTimeline: ScoreAttributeTimeline?
    public let measureSpans: [ScoreMeasureSpan]
    public let unsupportedNoteCount: Int
    public let scoreContext: PreparedScoreContext

    public var writtenMeasureSpans: [ScoreMeasureSpan] {
        scoreContext.sourceScore.measures.filter { $0.partID == scoreContext.structuralPartID }
            .map(MusicXMLCoreMapping.measure)
    }

    public init(
        identity: ScorePreparationIdentity,
        performancePlan: ScorePerformancePlan,
        notationProjection: ScoreNotationProjection,
        writtenNotationProjection: ScoreNotationProjection,
        attributeTimeline: ScoreAttributeTimeline?,
        measureSpans: [ScoreMeasureSpan],
        unsupportedNoteCount: Int,
        scoreContext: PreparedScoreContext
    ) {
        self.identity = identity
        self.performancePlan = performancePlan
        self.notationProjection = notationProjection
        self.writtenNotationProjection = writtenNotationProjection
        self.attributeTimeline = attributeTimeline
        self.measureSpans = measureSpans
        self.unsupportedNoteCount = unsupportedNoteCount
        self.scoreContext = scoreContext
    }
}

/// Written facts selected independently of performance eligibility or physical planning.
public struct PreparedWrittenScore: Sendable {
    public let identity: ScorePreparationIdentity
    public let sourceScore: MusicXMLScore
    public let logicalInstrument: MusicXMLLogicalInstrument
    public let structuralPartID: String
    public let notationProjection: ScoreNotationProjection
    public let attributeTimeline: ScoreAttributeTimeline?
    public let measureSpans: [ScoreMeasureSpan]
}
