@testable import MusicXML
import Foundation
import Testing

@Test func writtenArticulationShapesAreIndependentOfPlacementAndVisibility() {
    let signs: [(String, String?, String?, MusicXMLWrittenArticulation)] = [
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
        ("caesura", nil, "curved", .caesuraCurved), ("caesura", nil, "single", .caesuraSingle),
        ("scoop", nil, nil, .scoop), ("plop", nil, nil, .plop),
        ("doit", nil, nil, .doit), ("falloff", nil, nil, .falloff)
    ]
    #expect(Set(signs.map { $0.3 }) == Set(MusicXMLWrittenArticulation.allCases))
    for (name, type, value, expected) in signs {
        for placement in [nil, "above", "below"] as [String?] {
            for visible in [true, false] {
                var attributes = ["color": "#123456", "default-x": "4"]
                attributes["type"] = type
                attributes["placement"] = placement
                let sign = MusicXMLArticulationAppearance(rawElementToken: name, attributes: attributes,
                    textToken: value, isPrintObjectVisible: visible)
                #expect(sign.writtenArticulation == expected)
                #expect(sign.style.sourceAttributes == .init(attributes))
                #expect(sign.isPrintObjectVisible == visible)
                #expect(sign.style.placement?.rawValue == placement)
            }
        }
    }
    #expect(MusicXMLArticulationAppearance(rawElementToken: "strong-accent").writtenArticulation == .strongAccentUp)
    for sign in [
        MusicXMLArticulationAppearance(rawElementToken: "other-articulation"),
        .init(rawElementToken: "strong-accent", attributes: ["type": "sideways"]),
        .init(rawElementToken: "staccato", attributes: ["placement": "left"]),
        .init(rawElementToken: "breath-mark", textToken: "future"),
        .init(rawElementToken: "caesura", textToken: "future")
    ] {
        #expect(sign.writtenArticulation == nil)
    }
}

@Test(arguments: [MusicXMLWrittenArticulation.scoop, .plop, .doit, .falloff])
func pitchGesturesKeepTypedLineDeclarationsAndRejectInvalidTokens(kind: MusicXMLWrittenArticulation) throws {
    for shape in MusicXMLPitchGestureAppearance.Shape.allCases {
        for length in MusicXMLPitchGestureAppearance.Length.allCases {
            for type: MusicXMLLineType in [.solid, .dashed, .dotted, .wavy] {
                let attributes = ["line-shape": shape.rawValue, "line-length": length.rawValue,
                    "line-type": type.rawValue, "dash-length": "5.5", "space-length": "3.25",
                    "color": "#123456", "relative-x": "-10"]
                let mark = MusicXMLArticulationAppearance(rawElementToken: kind.rawValue, attributes: attributes)
                let gesture = try #require(mark.pitchGesture)
                #expect(mark.writtenArticulation == kind)
                #expect(gesture.shape == shape && gesture.length == length && gesture.lineType == type)
                #expect(gesture.dashLength == 5.5 && gesture.spaceLength == 3.25)
                #expect(mark.style.sourceAttributes == .init(attributes))
            }
        }
    }
    let defaults = try #require(MusicXMLArticulationAppearance(rawElementToken: kind.rawValue).pitchGesture)
    #expect(defaults.shape == nil && defaults.length == nil && defaults.lineType == nil)
    #expect(defaults != MusicXMLPitchGestureAppearance(shape: .curved, length: .medium, lineType: .solid))
    let invalid = ["line-shape": ["", "zigzag", "Straight", "\u{00A0}straight\u{00A0}"],
        "line-length": ["", "infinite", "LONG", "\u{00A0}long\u{00A0}"], "line-type": ["", "double", "Wavy", "\u{00A0}dashed\u{00A0}"],
        "placement": ["\u{00A0}above\u{00A0}"],
        "dash-length": ["", "NaN", "Infinity", "1e3", "\u{00A0}5\u{00A0}"], "space-length": ["", "NaN", "Infinity", "1e3", "\u{00A0}3\u{00A0}"]]
    for (key, values) in invalid {
        for value in values {
            let mark = MusicXMLArticulationAppearance(rawElementToken: kind.rawValue, attributes: [key: value])
            #expect(mark.writtenArticulation == nil && mark.pitchGesture == nil)
            #expect(mark.rawElementToken == kind.rawValue && mark.style.sourceAttributes == .init([key: value]))
        }
    }
}

@Test(arguments: ["scoop", "plop", "doit", "falloff"])
func pitchGestureTokenWhitespaceIsCanonicalizedWithoutLosingSource(name: String) throws {
    func parsed(_ padding: String) throws -> MusicXMLArticulationAppearance {
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
        <notations><articulations><\(name) line-shape="\(padding)straight\(padding)" line-length="\(padding)long\(padding)"
        line-type="\(padding)dashed\(padding)" placement="\(padding)above\(padding)"/></articulations></notations>
        </note></measure></part></score-partwise>
        """
        let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
        return try #require(score.notes.first?.appearance.articulationAppearances.first)
    }
    let canonical = try parsed("")
    for padding in [" ", "&#x9;", "&#xA;", "&#xD;"] {
        let value = try parsed(padding)
        #expect(value.writtenArticulation == canonical.writtenArticulation)
        #expect(value.pitchGesture == canonical.pitchGesture)
        #expect(value.style.placement == .above)
        #expect(value.style.sourceAttributes != canonical.style.sourceAttributes)
    }
}
