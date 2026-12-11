import MusicCore
import MusicXML

public extension PreparedPractice {
    /// A printed score follows the written measures once, not the expanded performance.
    /// Reuse the current source-fact projector; remove transport occurrences and highlights.
    func writtenNotationProjection() -> ScoreNotationProjection {
        let source = scoreContext.sourceScore
        let projected = ScoreNotationProjection(plan: performancePlan, sourceScore: source,
            instruments: [scoreContext.logicalInstrument])
        let roles = Dictionary(scoreContext.logicalInstrument.grandStaffPartAssignments.map {
            ($0.partID, $0.role)
        }, uniquingKeysWith: { first, _ in first })
        let continuations = WrittenBarlineProjection.lineContinuations(from: source.writtenBarlines,
            displayStaff: { roles[$0]?.displayStaff })
        return ScoreNotationProjection(sourceNotes: projected.sourceNotes,
            marks: projected.marks, wedgeEndpoints: projected.wedgeEndpoints,
            directionLinePairing: projected.directionLinePairing,
            writtenBarlines: projected.writtenBarlines, endingPairing: projected.endingPairing,
            measureStyleSpans: projected.measureStyleSpans,
            staffLayout: projected.staffLayout, printLayout: projected.printLayout,
            sourceBarlineContinuations: continuations, attributeChanges: projected.attributeChanges)
    }
}
