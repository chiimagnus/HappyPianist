import MusicCore
import Testing

@Test
func extendedWrittenOrnamentsDoNotInferUnsupportedSourceShapes() {
    func shape(_ token: String, _ attributes: [String: String] = [:]) -> ScoreWrittenOrnament? {
        ScorePerformanceNotation(sourceID: nil, kind: .other, rawElementToken: token,
            typeToken: nil, numberToken: nil, placementToken: nil, textToken: nil,
            attributes: attributes).writtenOrnament
    }
    #expect(shape("mordent", ["long": "yes"]) == .precompTrillWithMordent)
    #expect(shape("inverted-mordent", ["long": "yes"]) == .tremblement)
    #expect(shape("mordent", ["long": "no"]) == .mordent)
    #expect(shape("inverted-mordent") == .invertedMordent)
    #expect(shape("shake") == .tremblement)
    #expect(shape("haydn") == .haydn)
    #expect(shape("schleifer") == .schleifer)
    #expect(shape("other-ornament", ["smufl": "ornamentPrecompTrillLowerSuffix"]) == .precompTrillLowerSuffix)
    #expect(shape("other-ornament", ["smufl": "ornamentShake3"]) == .shake3)
    #expect(shape("mordent", ["long": "invalid"]) == nil)
    #expect(shape("mordent", ["approach": "above"]) == nil)
    #expect(shape("inverted-mordent", ["long": "yes", "departure": "below"]) == nil)
    #expect(shape("other-ornament", ["smufl": "accidentalSharp"]) == nil)
    #expect(shape("other-ornament", ["smufl": "ornamentUnknown"]) == nil)
    #expect(shape("other-ornament") == nil)
}
