import MusicCore
import Testing

@Test func writtenArticulationShapesAreIndependentOfPlacementAndVisibility() {
    let signs: [(String, String?, String?, ScoreWrittenArticulation)] = [
        ("accent", nil, nil, .accent), ("strong-accent", "up", nil, .strongAccentUp),
        ("strong-accent", "down", nil, .strongAccentDown), ("staccato", nil, nil, .staccato),
        ("tenuto", nil, nil, .tenuto), ("detached-legato", nil, nil, .detachedLegato),
        ("staccatissimo", nil, nil, .staccatissimo), ("spiccato", nil, nil, .spiccato),
        ("stress", nil, nil, .stress), ("unstress", nil, nil, .unstress),
        ("soft-accent", nil, nil, .softAccent), ("breath-mark", nil, nil, .breathComma),
        ("breath-mark", nil, "comma", .breathComma), ("breath-mark", nil, "tick", .breathTick),
        ("breath-mark", nil, "upbow", .breathUpbow), ("breath-mark", nil, "salzedo", .breathSalzedo),
        ("caesura", nil, nil, .caesuraNormal), ("caesura", nil, "normal", .caesuraNormal),
        ("caesura", nil, "thick", .caesuraThick), ("caesura", nil, "short", .caesuraShort),
        ("caesura", nil, "curved", .caesuraCurved), ("caesura", nil, "single", .caesuraSingle)
    ]
    #expect(Set(signs.map { $0.3 }) == Set(ScoreWrittenArticulation.allCases))
    for (name, type, value, expected) in signs {
        for placement in [nil, "above", "below"] as [String?] {
            for visible in [true, false] {
                var attributes = ["color": "#123456", "default-x": "4"]
                attributes["type"] = type
                attributes["placement"] = placement
                let sign = ScoreArticulationAppearance(rawElementToken: name, attributes: attributes,
                    textToken: value, isPrintObjectVisible: visible)
                #expect(sign.writtenArticulation == expected)
                #expect(sign.attributes == attributes)
                #expect(sign.isPrintObjectVisible == visible)
                #expect(sign.placementToken == placement)
            }
        }
    }
    #expect(ScoreArticulationAppearance(rawElementToken: "strong-accent").writtenArticulation == .strongAccentUp)
    for sign in [
        ScoreArticulationAppearance(rawElementToken: "scoop"),
        .init(rawElementToken: "strong-accent", attributes: ["type": "sideways"]),
        .init(rawElementToken: "staccato", attributes: ["placement": "left"]),
        .init(rawElementToken: "breath-mark", textToken: "future"),
        .init(rawElementToken: "caesura", textToken: "future")
    ] {
        #expect(sign.writtenArticulation == nil)
    }
    for articulation in ScoreArticulation.allCases {
        #expect(ScoreArticulationAppearance(articulation: articulation).writtenArticulation != nil)
    }
}
