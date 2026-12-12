@testable import MusicXML
import Testing

@Test func extendedWrittenOrnamentsDoNotInferUnsupportedSourceShapes() {
    func ornament(_ token: String, _ attributes: [String: String] = [:]) -> MusicXMLOrnament? {
        MusicXMLPerformanceNotation(sourceID: nil, kind: .other, rawElementToken: token,
            typeToken: nil, numberToken: nil, placementToken: nil, textToken: nil,
            attributes: attributes).ornament
    }
    #expect(ornament("mordent", ["long": "yes"]) == .mordent(isInverted: false, isLong: true, approach: nil, departure: nil))
    #expect(ornament("inverted-mordent", ["long": "yes"]) == .mordent(isInverted: true, isLong: true, approach: nil, departure: nil))
    #expect(ornament("mordent", ["long": "no"]) == .mordent(isInverted: false, isLong: false, approach: nil, departure: nil))
    #expect(ornament("inverted-mordent") == .mordent(isInverted: true, isLong: false, approach: nil, departure: nil))
    #expect(ornament("shake") == .shake)
    #expect(ornament("haydn") == .haydn)
    #expect(ornament("schleifer") == .schleifer)
    #expect(ornament("other-ornament", ["smufl": "ornamentPrecompTrillLowerSuffix"]) == .other(smuflName: "ornamentPrecompTrillLowerSuffix"))
    #expect(ornament("other-ornament", ["smufl": "ornamentShake3"]) == .other(smuflName: "ornamentShake3"))
    #expect(ornament("mordent", ["long": "invalid"]) == nil)
    #expect(ornament("mordent", ["approach": "above"]) == .mordent(isInverted: false, isLong: false, approach: .above, departure: nil))
    #expect(ornament("inverted-mordent", ["long": "yes", "departure": "below"]) == .mordent(isInverted: true, isLong: true, approach: nil, departure: .below))
    // The format preserves the requested name. Core owns catalog validity and ink.
    #expect(ornament("other-ornament", ["smufl": "accidentalSharp"]) == .other(smuflName: "accidentalSharp"))
    #expect(ornament("other-ornament", ["smufl": "ornamentUnknown"]) == .other(smuflName: "ornamentUnknown"))
    #expect(ornament("other-ornament") == nil)
    #expect(ornament("mordent", ["approach": "invalid"]) == nil)
    #expect(ornament("inverted-mordent", ["departure": "invalid"]) == nil)
    #expect(ornament("delayed-turn", ["slash": "invalid"]) == nil)
}

@Test func everyCompoundMordentAndTurnModifierHasExplicitWrittenSemantics() throws {
    let directions: [MusicXMLPlacement?] = [nil, .above, .below]
    func written(_ token: String, _ attributes: [String: String]) -> MusicXMLOrnament? {
        MusicXMLPerformanceNotation(sourceID: nil, kind: .other, rawElementToken: token,
            typeToken: nil, numberToken: nil, placementToken: nil, textToken: nil,
            attributes: attributes).ornament
    }
    for inverted in [false, true] {
        for long in [false, true] {
            for approach in directions {
                for departure in directions {
                    var attributes = ["long": long ? "yes" : "no"]
                    attributes["approach"] = approach?.rawValue
                    attributes["departure"] = departure?.rawValue
                    let ornament = try #require(written(inverted ? "inverted-mordent" : "mordent", attributes))
                    #expect(ornament == .mordent(isInverted: inverted, isLong: long,
                        approach: approach, departure: departure))
                }
            }
        }
    }
    for inverted in [false, true] {
        for delayed in [false, true] {
            for slash in [false, true] {
                let token = (delayed ? "delayed-" : "") + (inverted ? "inverted-turn" : "turn")
                let ornament = try #require(written(token, ["slash": slash ? "yes" : "no"]))
                #expect(ornament == .turn(isInverted: inverted, isSlashed: slash, isDelayed: delayed))
            }
        }
    }
}
