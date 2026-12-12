import MusicCore
import MusicXML

public extension PreparedPractice {
    var writtenMeasureSpans: [ScoreMeasureSpan] {
        scoreContext.sourceScore.measures.filter { $0.partID == scoreContext.structuralPartID }
            .map(MusicXMLCoreMapping.measure)
    }

    /// A printed score follows the written measures once, without transport occurrences or highlights.
    func writtenNotationProjection() throws -> ScoreNotationProjection {
        let source = scoreContext.sourceScore
        let projected = try ScoreNotationProjection(plan: performancePlan, sourceScore: source,
            instruments: [scoreContext.logicalInstrument])
        let roles = Dictionary(scoreContext.logicalInstrument.grandStaffPartAssignments.map {
            ($0.partID, $0.role)
        }, uniquingKeysWith: { first, _ in first })
        let continuations = source.writtenBarlines.flatMap(\.lineContinuations).map {
            MusicXMLCoreMapping.barlineContinuation($0, displayStaff: roles[$0.sourceID.measure.partID]?.displayStaff)
        }
        return ScoreNotationProjection(
            sourceNotes: projected.sourceNotes, marks: projected.marks,
            wedgeEndpoints: projected.wedgeEndpoints, wedgePairing: projected.wedgePairing,
            nonArpeggiatePairing: projected.nonArpeggiatePairing,
            curveSpans: projected.curvePairing.spans,
            invalidCurveEndpoints: projected.curvePairing.invalidEndpoints,
            doubleTremoloSpans: projected.doubleTremoloPairing.spans,
            invalidDoubleTremoloEndpoints: projected.doubleTremoloPairing.invalidEndpoints,
            noteLineSpans: projected.noteLinePairing.spans,
            invalidNoteLineEndpoints: projected.noteLinePairing.invalidEndpoints,
            unresolvedBarlineContinuations: projected.noteLinePairing.unresolvedBarlineContinuations,
            directionLinePairing: projected.directionLinePairing,
            writtenBarlines: projected.writtenBarlines, endingPairing: projected.endingPairing,
            measureStyleSpans: projected.measureStyleSpans,
            staffLayout: projected.staffLayout, printLayout: projected.printLayout,
            performedBarlineContinuations: continuations, attributeChanges: projected.attributeChanges)
    }
}
