import MusicCore
@testable import PianoNotation
import Testing

@Test
func fermataShapeAndOrientationMapToMeasuredSMuFLGlyphs() {
    let expected: [(ScoreFermataAppearance.Shape, UInt32, UInt32)] = [
        (.normal, 0xE4C0, 0xE4C1), (.normal, 0xE4C0, 0xE4C1),
        (.angled, 0xE4C4, 0xE4C5), (.square, 0xE4C6, 0xE4C7),
        (.doubleAngled, 0xE4C2, 0xE4C3), (.doubleSquare, 0xE4C8, 0xE4C9),
        (.doubleDot, 0xE4CA, 0xE4CB), (.halfCurve, 0xE4CC, 0xE4CD),
        (.curlew, 0xE4D6, 0xE4D6),
    ]
    for (shape, upright, inverted) in expected {
        let cases: [(ScoreFermataAppearance.Orientation, GrandStaffNotationPlacement, UInt32)] = [
            (.upright, .above, upright), (.inverted, .below, inverted)
        ]
        for (orientation, placement, code) in cases {
            let fact = ScoreFermataAppearance(shape: shape, orientation: orientation)
            #expect(fact.isRenderable)
            #expect(fact.orientation == orientation)
            let glyph = fact.glyphToken(placement: placement)
            #expect(glyph?.smuflCodePoint == code)
            #expect(glyph.flatMap(GrandStaffEngravingMetrics().bounds)?.width ?? 0 > 0)
        }
    }
    #expect(ScoreFermataAppearance(shape: nil).isRenderable == false)
    #expect(ScoreFermataAppearance(shape: .normal, orientation: nil).isRenderable == false)
    #expect(ScoreFermataAppearance(shape: .normal).orientation == .upright)
}

@Test func fermataTypedPlacementDoesNotChangeItsLocalPointGlyph() throws {
    let directionID = ScoreDirectionOccurrenceID(sourceID: .init(partID: "P1",
        sourceMeasureIndex: 0, sourceMeasureNumberToken: "1", sourceOrdinal: 0), occurrenceIndex: 0)
    let point = ScoreWrittenPointMark(owner: .direction(directionID), sourceElementOrdinal: 0,
        horizontalOriginTick: 0, style: .init(), runs: [.fermata])
    for orientation in ScoreFermataAppearance.Orientation.allCases {
        let appearance = ScoreFermataAppearance(shape: .angled, orientation: orientation)
        let expectedInk = try #require(GrandStaffPointInk.make(source: point, kind: .fermata,
            fermataAppearance: appearance))
        for placement: ScorePlacement? in [nil, .above, .below, .unsupported("side")] {
            for voice in [1, 2] {
                let source = ScoreNotationProjection.Mark(id: "fermata", tick: 0, staff: 1, voice: voice,
                    kind: .fermata, text: nil, placement: placement, fermataAppearance: appearance,
                    writtenPoint: point)
                let prepared = GrandStaffNotationLayoutService().prepare(
                    input: .init(projection: .init(sourceNotes: [], marks: [source]), measureSpans: []))
                let mark = try #require(prepared.writtenPointMarks.first)
                let expected: GrandStaffNotationPlacement = switch placement {
                case .above: .above
                case .below: .below
                default: orientation == .upright ? .above : .below
                }
                #expect(mark.placement == expected)
                #expect(mark.pointInk?.path == expectedInk.path)
                #expect(mark.fermataAppearance == appearance)
            }
        }
    }
    for voice in [1, 2] {
        let source = ScoreNotationProjection.Mark(id: "ordinary", tick: 0, staff: 1, voice: voice,
            kind: .fermata, text: nil, placement: nil)
        let service = GrandStaffNotationLayoutService()
        let prepared = service.prepare(
            input: .init(projection: .init(sourceNotes: [], marks: [source]), measureSpans: []))
        let layout = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 100, scrollTick: 0)
        #expect(layout.marks.first { $0.id == "ordinary" }?.placement == (voice == 1 ? .above : .below))
    }
}
