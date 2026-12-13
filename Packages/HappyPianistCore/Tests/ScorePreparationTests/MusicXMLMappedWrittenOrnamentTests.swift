import MusicCore
@testable import ScorePreparation
import Testing

@Test
func mappedExtendedWrittenOrnamentsDoNotInferUnsupportedSourceShapes() {
    func shape(_ token: String, _ attributes: [String: String] = [:]) -> ScoreWrittenOrnament.Shape? {
        mappedRawNotationFixture(sourceID: nil, kind: .other, rawElementToken: token,
            typeToken: nil, numberToken: nil, placementToken: nil, textToken: nil,
            attributes: attributes).writtenOrnament?.shape
    }
    #expect(shape("mordent", ["long": "yes"]) == .glyph(.precompTrillWithMordent))
    #expect(shape("inverted-mordent", ["long": "yes"]) == .glyph(.tremblement))
    #expect(shape("mordent", ["long": "no"]) == .glyph(.mordent))
    #expect(shape("inverted-mordent") == .glyph(.invertedMordent))
    #expect(shape("shake") == .glyph(.tremblement))
    #expect(shape("haydn") == .glyph(.haydn))
    #expect(shape("schleifer") == .glyph(.schleifer))
    #expect(shape("other-ornament", ["smufl": "ornamentPrecompTrillLowerSuffix"]) == .glyph(.precompTrillLowerSuffix))
    #expect(shape("other-ornament", ["smufl": "ornamentShake3"]) == .glyph(.shake3))
    #expect(shape("mordent", ["long": "invalid"]) == nil)
    #expect(shape("mordent", ["approach": "above"]) == .compoundMordent(isInverted: false, isLong: false, approach: .above, departure: nil))
    #expect(shape("inverted-mordent", ["long": "yes", "departure": "below"]) == .compoundMordent(isInverted: true, isLong: true, approach: nil, departure: .below))
    #expect(shape("other-ornament", ["smufl": "accidentalSharp"]) == nil)
    #expect(shape("other-ornament", ["smufl": "ornamentUnknown"]) == nil)
    #expect(shape("other-ornament") == nil)
    #expect(shape("mordent", ["approach": "invalid"]) == nil)
    #expect(shape("inverted-mordent", ["departure": "invalid"]) == nil)
    #expect(shape("delayed-turn", ["slash": "invalid"]) == nil)
}

@Test
func mappedEveryCompoundMordentAndTurnModifierHasExplicitWrittenSemantics() throws {
    let directions: [ScoreWrittenOrnament.Direction?] = [nil, .above, .below]
    func written(_ token: String, _ attributes: [String: String]) -> ScoreWrittenOrnament? {
        mappedRawNotationFixture(sourceID: nil, kind: .other, rawElementToken: token,
            typeToken: nil, numberToken: nil, placementToken: nil, textToken: nil,
            attributes: attributes).writtenOrnament
    }
    for inverted in [false, true] {
        for long in [false, true] {
            for approach in directions {
                for departure in directions {
                    var attributes = ["long": long ? "yes" : "no"]
                    attributes["approach"] = approach?.rawValue
                    attributes["departure"] = departure?.rawValue
                    let ornament = try #require(written(inverted ? "inverted-mordent" : "mordent", attributes))
                    #expect(ornament.timing == .noteOnset)
                    if approach != nil || departure != nil {
                        #expect(ornament.shape == .compoundMordent(isInverted: inverted, isLong: long,
                            approach: approach, departure: departure))
                    } else {
                        let glyph: ScoreOrnamentGlyph = long
                            ? (inverted ? .tremblement : .precompTrillWithMordent)
                            : (inverted ? .invertedMordent : .mordent)
                        #expect(ornament.shape == .glyph(glyph))
                    }
                }
            }
        }
    }
    for inverted in [false, true] {
        for delayed in [false, true] {
            for slash in [false, true] {
                let token = (delayed ? "delayed-" : "") + (inverted ? "inverted-turn" : "turn")
                let ornament = try #require(written(token, ["slash": slash ? "yes" : "no"]))
                #expect(ornament.timing == (delayed ? .delayed : .noteOnset))
                let shape: ScoreWrittenOrnament.Shape = slash
                    ? (inverted ? .invertedSlashedTurn : .glyph(.slashedTurn))
                    : .glyph(inverted ? .invertedTurn : .turn)
                #expect(ornament.shape == shape)
            }
        }
    }
}
