import Testing
@testable import MusicXML

@Test func rawNoteLinePlacementRetainsExactUnsupportedTokensOnlyInItsOwnContext() {
    let tokens: [String?] = [nil, "", "unknown-A", "unknown-B", " below ", "BELOW", "below"]
    for kind in [MusicXMLNoteLineKind.glissando, .slide, .wavyLine] {
        for token in tokens {
            var attributes = ["type": "start", "default-y": "invalid", "relative-y": "NaN"]
            attributes["placement"] = token
            let value = MusicXMLPerformanceNotation(sourceID: nil, kind: kind == .glissando ? .glissando : .other,
                rawElementToken: kind.rawValue, typeToken: "start", numberToken: nil,
                placementToken: token, textToken: nil, attributes: attributes)
            let expected = token.map { MusicXMLPlacement(rawValue: $0) ?? .unsupported($0) }
            #expect(value.placement == expected && value.line.style.placement == expected)
            #expect(value.line.style.declaredFields.isSuperset(of: [.defaultY, .relativeY]))
            #expect(value.line.style.position.defaultY == nil && value.line.style.position.relativeY == nil)
            #expect(value.sourceAttributes == .init(attributes))
        }
    }
    for token in tokens {
        let strict = MusicXMLStyle(attributes: token.map { ["placement": $0] } ?? [:])
        #expect(strict.placement == token.flatMap(MusicXMLPlacement.init(rawValue:)))
    }
}
