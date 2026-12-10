import MusicCore
@testable import PianoNotation
import Testing

@Test
func fermataShapeAndOrientationMapToMeasuredSMuFLGlyphs() {
    let expected: [(String, UInt32, UInt32)] = [
        ("", 0xE4C0, 0xE4C1), ("normal", 0xE4C0, 0xE4C1),
        ("angled", 0xE4C4, 0xE4C5), ("square", 0xE4C6, 0xE4C7),
        ("double-angled", 0xE4C2, 0xE4C3), ("double-square", 0xE4C8, 0xE4C9),
        ("double-dot", 0xE4CA, 0xE4CB), ("half-curve", 0xE4CC, 0xE4CD),
        ("curlew", 0xE4D6, 0xE4D6),
    ]
    for (shape, upright, inverted) in expected {
        let cases: [(ScoreFermataAppearance.Orientation, GrandStaffNotationPlacement, UInt32)] = [
            (.upright, .above, upright), (.inverted, .below, inverted)
        ]
        for (orientation, placement, code) in cases {
            let fact = ScoreFermataAppearance(shapeToken: shape, attributes: ["type": orientation.rawValue])
            #expect(fact.isRenderable)
            #expect(fact.orientation == orientation)
            let glyph = fact.glyphToken(placement: placement)
            #expect(glyph?.smuflCodePoint == code)
            #expect(glyph.flatMap(GrandStaffEngravingMetrics().bounds)?.width ?? 0 > 0)
        }
    }
    #expect(ScoreFermataAppearance(shapeToken: "future").isRenderable == false)
    #expect(ScoreFermataAppearance(shapeToken: "normal", attributes: ["type": "INVERTED"]).isRenderable == false)
    #expect(ScoreFermataAppearance(shapeToken: "").orientation == .upright)
}
