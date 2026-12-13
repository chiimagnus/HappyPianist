import MusicCore
import Testing

@Suite struct ScoreDynamicCurveTests {
    @Test func interpolationIncludesBothEndpointsAndPreservesFractionalVelocity() {
        let rising = curve(startTick: 10, endTick: 14, startVelocity: 40, endVelocity: 99)
        let falling = curve(startTick: 10, endTick: 14, startVelocity: 99, endVelocity: 40)
        let flat = curve(startTick: 10, endTick: 14, startVelocity: 67, endVelocity: 67)
        let expected = [40.0, 54.75, 69.5, 84.25, 99.0]
        for (offset, velocity) in expected.enumerated() {
            #expect(rising.interpolatedVelocity(at: 10 + offset) == velocity)
            #expect(falling.interpolatedVelocity(at: 10 + offset) == expected[4 - offset])
            #expect(flat.interpolatedVelocity(at: 10 + offset) == 67)
        }
        for tick in [9, 15] {
            #expect(rising.interpolatedVelocity(at: tick) == nil)
            #expect(falling.interpolatedVelocity(at: tick) == nil)
            #expect(flat.interpolatedVelocity(at: tick) == nil)
        }
    }

    @Test func invalidIntervalsHaveNoInterpolatedVelocity() {
        for (start, end) in [(7, 7), (8, 7), (-3, -3), (0, -2)] {
            let value = curve(startTick: start, endTick: end)
            for tick in [start - 1, start, end, end + 1] {
                #expect(value.interpolatedVelocity(at: tick) == nil)
            }
        }
    }

    @Test func negativeAndLargeTicksKeepTheSameRelativeCurve() {
        for start in [-4, Int.min, Int.max - 4] {
            let value = curve(startTick: start, endTick: start + 4, startVelocity: 0, endVelocity: 127)
            #expect(value.interpolatedVelocity(at: start) == 0)
            #expect(value.interpolatedVelocity(at: start + 1) == 31.75)
            #expect(value.interpolatedVelocity(at: start + 2) == 63.5)
            #expect(value.interpolatedVelocity(at: start + 3) == 95.25)
            #expect(value.interpolatedVelocity(at: start + 4) == 127)
        }
    }

    @Test func curveDoesNotApplyProductVelocityClamping() {
        let value = curve(startTick: 0, endTick: 2, startVelocity: -20, endVelocity: 160)
        #expect(value.interpolatedVelocity(at: 0) == -20)
        #expect(value.interpolatedVelocity(at: 1) == 70)
        #expect(value.interpolatedVelocity(at: 2) == 160)
    }

    @Test func sourceScopeKindAndProvenanceRemainOpaqueFacts() {
        let start = ScoreDirectionSourceID(
            partID: "上声部", sourceMeasureIndex: 3, sourceMeasureNumberToken: "4a", sourceOrdinal: 2
        )
        let stop = ScoreDirectionSourceID(
            partID: "上声部", sourceMeasureIndex: 4, sourceMeasureNumberToken: "5", sourceOrdinal: 0
        )
        let scope = ScoreEventScope(partID: "上声部", staff: 2, voice: 3)
        let provenance = ScoreDynamicCurveProvenance.explicitWedge(
            startSourceID: start, stopSourceID: stop, targetSourceID: nil
        )
        let value = ScoreDynamicCurve(
            startTick: 0, endTick: 4, startVelocity: 40, endVelocity: 80,
            scope: scope, numberToken: " 02 ", kind: .unsupported("future"), provenance: provenance
        )
        #expect(value.scope == scope)
        #expect(value.numberToken == " 02 ")
        #expect(value.kind == .unsupported("future"))
        #expect(value.provenance == provenance)
        #expect(value.interpolatedVelocity(at: 2) == 60)
        #expect(curve(startTick: 0, endTick: 4).provenance == .approximation(reason: "fixture"))
    }

    private func curve(
        startTick: Int,
        endTick: Int,
        startVelocity: Int = 40,
        endVelocity: Int = 80
    ) -> ScoreDynamicCurve {
        ScoreDynamicCurve(
            startTick: startTick, endTick: endTick,
            startVelocity: startVelocity, endVelocity: endVelocity,
            scope: .init(partID: "P1", staff: nil, voice: nil),
            numberToken: "1", kind: .crescendoStart, provenance: .approximation(reason: "fixture")
        )
    }
}
