import MusicCore
import MusicXML
@testable import ScorePreparation

func mappedAssociationProjection(
    notes: [MusicXMLNoteEvent],
    sourceBarlineContinuations: [MusicXMLBarlineLineContinuation] = []
) throws -> ScoreNotationProjection {
    let barlines = sourceBarlineContinuations.map {
        MusicXMLWrittenBarline(measureOccurrenceID: $0.measureOccurrenceID,
            sourceOrdinal: $0.barlineOrdinal, tick: $0.tick,
            content: .init(elements: [.init(sourceOrdinal: $0.elementOrdinal, content: .wavyLine($0.content))]),
            editorial: $0.editorial)
    }
    let score = MusicXMLScore(ticksPerQuarter: ScoreTimebase.ticksPerQuarter,
        notes: notes, writtenBarlines: barlines)
    return try ScoreNotationProjection(sourceScore: score)
        .associatingPerformance(plan: typedMappingPlan(score), sourceScore: score, performedScore: score)
}

func mappedAssociationBoundary(_ value: MusicXMLBarlineLineContinuation) -> ScoreBarlineLineContinuation {
    MusicXMLCoreMapping.barlineContinuation(value, displayStaff: nil)
}

func mappedAssociationNoteID(_ note: MusicXMLNoteEvent) -> ScoreSourceNoteID {
    MusicXMLCoreMapping.noteID(note.sourceID!)
}
