import Testing
@testable import MusicXML

@Test func rawNoteLinePlacementRetainsExactUnsupportedTokensOnlyInItsOwnContext() {
    // above-below derives from xs:token; unsupported values retain their normalized spelling.
    let cases: [(String?, MusicXMLPlacement?)] = [
        (nil, nil), ("", .unsupported("")), ("unknown-A", .unsupported("unknown-A")),
        ("unknown-B", .unsupported("unknown-B")), (" below ", .below),
        ("BELOW", .unsupported("BELOW")), ("below", .below),
        ("\u{00A0}below\u{00A0}", .unsupported("\u{00A0}below\u{00A0}"))
    ]
    for kind in [MusicXMLNoteLineKind.glissando, .slide, .wavyLine] {
        for (token, expected) in cases {
            var attributes = ["type": "start", "default-y": "invalid", "relative-y": "NaN"]
            attributes["placement"] = token
            let value = MusicXMLPerformanceNotation(sourceID: nil, kind: kind == .glissando ? .glissando : .other,
                rawElementToken: kind.rawValue, typeToken: "start", numberToken: nil,
                placementToken: token, textToken: nil, attributes: attributes)
            #expect(value.placement == expected && value.line.style.placement == expected)
            #expect(value.line.style.declaredFields.isSuperset(of: [.defaultY, .relativeY]))
            #expect(value.line.style.position.defaultY == nil && value.line.style.position.relativeY == nil)
            #expect(value.sourceAttributes == .init(attributes))
        }
    }
    for (token, expected) in cases {
        let strict = MusicXMLStyle(attributes: token.map { ["placement": $0] } ?? [:])
        #expect(strict.placement == (expected == .below ? .below : nil))
    }
}
