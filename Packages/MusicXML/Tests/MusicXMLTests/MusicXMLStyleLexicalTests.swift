import Foundation
@testable import MusicXML
import Testing

@Test func writtenColorParsesOnlyMusicXMLRGBAndARGB() {
    let valid: [(String, UInt32)] = [
        ("#000000", 0xFF000000), ("#FFFFFF", 0xFFFFFFFF),
        ("#123ABC", 0xFF123ABC), ("#FF123ABC", 0xFF123ABC),
        ("#00123ABC", 0x00123ABC), ("#01123ABC", 0x01123ABC),
        ("#80123ABC", 0x80123ABC), ("#FE123ABC", 0xFE123ABC),
        (" #123ABC ", 0xFF123ABC)
    ]
    for (source, expected) in valid {
        #expect(MusicXMLStyle(attributes: ["color": source]).color == expected)
    }
    // Exact frozen list has twelve entries, including nil; preserve its bytes.
    for source: String? in [nil, "", "#", "123ABC", "#123", "#12345", "#1234567",
                           "#123456789", "#abcdef", "#ABCDEF\n00", "#G00000", "#１２３ＡＢＣ"] {
        #expect(MusicXMLStyle(attributes: source.map { ["color": $0] } ?? [:]).color == nil)
    }
}

@Test(arguments: ["", " ", "NaN", "inf", "-inf", "1e2", "0x1p2", "1,2", "1.2.3", "--1"])
func wedgeRejectsNonDecimalGeometryTokens(_ token: String) {
    #expect(MusicXMLLineStyle(attributes: ["dash-length": token]).dashLength == nil)
}

@Test(arguments: ["0", "+0", "-0", ".5", "5.", "+2.5", "-3.5", "  12.5  "])
func wedgeAcceptsSchemaDecimalGeometryTokens(_ token: String) {
    let number = Double(token.trimmingCharacters(in: .whitespacesAndNewlines))
    #expect(MusicXMLLineStyle(attributes: ["dash-length": token]).dashLength == number)
}

@Test func writtenPositionsRetainSourceTenthsAndDoNotImposeDisplayLimits() {
    let relative = MusicXMLStyle(attributes: ["relative-x": "-12.5", "relative-y": "+7.5"])
    #expect(relative.position == .init(relativeX: -12.5, relativeY: 7.5))
    let absolute = MusicXMLStyle(attributes: ["default-x": "0", "default-y": "0"])
    #expect(absolute.position == .init(defaultX: 0, defaultY: 0))
    let combined = MusicXMLStyle(attributes: [
        "default-x": "30", "relative-x": "-10", "default-y": "-80", "relative-y": "15"])
    #expect(combined.position == .init(defaultX: 30, defaultY: -80, relativeX: -10, relativeY: 15))
    for value in ["", "nan", "inf", "1e2", "1,2", "1.2.3", "99999999999999999999999"] {
        let style = MusicXMLStyle(attributes: ["default-x": value, "default-y": value])
        let expected: Double? = value == "99999999999999999999999" ? Double(value) : nil
        #expect(style.position.defaultX == expected && style.position.defaultY == expected)
        let partial = MusicXMLStyle(attributes: ["default-x": value, "relative-y": "10"])
        #expect(partial.position.defaultX == expected && partial.position.relativeY == 10)
        #expect(style.declaredFields == [.defaultX, .defaultY])
    }
    for value in ["-2560", "2560"] {
        #expect(MusicXMLStyle(attributes: ["default-x": value]).position.defaultX == Double(value))
    }
    for value in ["-640", "640"] {
        #expect(MusicXMLStyle(attributes: ["default-y": value]).position.defaultY == Double(value))
    }
    // Original Notation rejects these only at its display bounds. The source SDK
    // keeps valid decimal values for independent consumers.
    #expect(MusicXMLStyle(attributes: ["default-x": "2560.1", "relative-y": "640.1"]).position
        == .init(defaultX: 2560.1, relativeY: 640.1))
}

@Test func relativeFontSizesAndInvalidSizesKeepTypedDeclarations() {
    let sizes: [(String, MusicXMLFontSize.Relative)] = [
        ("xx-small", .xxSmall), ("x-small", .xSmall), ("small", .small), ("medium", .medium),
        ("large", .large), ("x-large", .xLarge), ("xx-large", .xxLarge)]
    for (source, expected) in sizes {
        #expect(MusicXMLStyle(attributes: ["font-size": source]).fontSize == .relative(expected))
    }
    let zero = MusicXMLStyle(attributes: ["font-size": "0"])
    #expect(zero.fontSize == .points(0))
    #expect(zero.declaredFields.contains(.fontSize))
    #expect(zero.sourceAttributes.sourceValue(for: "font-size") == "0")
    for size in ["", "-3", "nan", "inf", "invalid"] {
        let style = MusicXMLStyle(attributes: ["font-size": size])
        #expect(style.fontSize == nil)
        #expect(style.declaredFields.contains(.fontSize))
        #expect(style.sourceAttributes.sourceValue(for: "font-size") == size)
    }
}

@Test func noteheadTextTypographyRetainsWhitespaceSizesEnclosuresAndCoordinates() {
    #expect(MusicXMLStyle(attributes: ["letter-spacing": "0.5"]).letterSpacing == 0.5)
    #expect(MusicXMLStyle(attributes: ["font-weight": "bold"]).fontWeight == .bold)
    #expect(MusicXMLStyle(attributes: ["font-size": "18"]).fontSize == .points(18))
    #expect(MusicXMLStyle(attributes: ["xml:space": "preserve"]).preservesWhitespace == true)
    let malformed = MusicXMLStyle(attributes: ["rotation": "nan", "letter-spacing": "inf"])
    #expect(malformed.rotation == nil && malformed.letterSpacing == nil)
    #expect(malformed.declaredFields == [.rotation, .letterSpacing])
    let sizes: [(String, MusicXMLFontSize)] = [
        ("0", .points(0)), ("4.5", .points(4.5)), ("9", .points(9)), ("18", .points(18)),
        ("xx-small", .relative(.xxSmall)), ("x-small", .relative(.xSmall)), ("small", .relative(.small)),
        ("medium", .relative(.medium)), ("large", .relative(.large)), ("x-large", .relative(.xLarge)),
        ("xx-large", .relative(.xxLarge))]
    for (token, expected) in sizes {
        #expect(MusicXMLStyle(attributes: ["font-family": "Bravura", "font-size": token]).fontSize == expected)
    }
    for token in ["-3", "nan", "inf", "not-a-size"] {
        #expect(MusicXMLStyle(attributes: ["font-size": token]).fontSize == nil)
    }
    let shapes = ["rectangle", "square", "oval", "circle", "bracket", "inverted-bracket", "triangle", "diamond",
        "pentagon", "hexagon", "heptagon", "octagon", "nonagon", "decagon", "none"]
    for shape in shapes {
        #expect(MusicXMLStyle(attributes: ["enclosure": shape]).enclosure?.rawValue == shape)
    }
    #expect(MusicXMLStyle(attributes: ["relative-x": "12.5", "relative-y": "-7.5"]).position
        == .init(relativeX: 12.5, relativeY: -7.5))
    #expect(MusicXMLStyle(attributes: ["relative-x": "nan", "relative-y": "inf"]).position == .init())
    for horizontal in ["left", "center", "right"] {
        for vertical in ["top", "middle", "bottom"] {
            let style = MusicXMLStyle(attributes: ["default-x": "7.5", "default-y": "-17.5",
                "relative-x": "2.5", "relative-y": "-2.5", "halign": horizontal, "valign": vertical])
            #expect(style.position == .init(defaultX: 7.5, defaultY: -17.5, relativeX: 2.5, relativeY: -2.5))
            #expect(style.horizontalAlignment?.rawValue == horizontal && style.verticalAlignment?.rawValue == vertical)
        }
    }
}

private func styleScore(_ attributes: [String: String], declaration: String, mixed: Bool = false) throws -> MusicXMLScore {
    let encoded = attributes.sorted { $0.key < $1.key }.map { "\($0.key)=\"\($0.value)\"" }.joined(separator: " ")
    let content: String
    if declaration == "time" {
        content = "<time \(encoded)><beats>3</beats><beat-type>4</beat-type><interchangeable symbol=\"dotted-note\" separator=\"vertical\"><time-relation>parentheses</time-relation><beats>6</beats><beat-type>8</beat-type></interchangeable></time>"
    } else {
        let key = mixed
            ? "<key-step>F</key-step><key-alter>1</key-alter><key-step>B</key-step><key-alter>-1</key-alter><key-step>C</key-step><key-alter>0.5</key-alter>"
            : "<fifths>3</fifths>"
        content = "<key \(encoded)>\(key)</key>"
    }
    let xml = "<score-partwise><part-list><score-part id=\"P1\"><part-name>Instrument</part-name></score-part></part-list><part id=\"P1\"><measure number=\"1\"><attributes><divisions>1</divisions>\(content)</attributes><note><rest/><duration>1</duration></note></measure></part></score-partwise>"
    return try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
}

@Test func meterSourceStylesKeepTheOriginalSizeColorTypographyAndInvalidCoordinateTable() throws {
    let sizes: [(String, MusicXMLFontSize?)] = [
        ("xx-small", .relative(.xxSmall)), ("x-small", .relative(.xSmall)), ("small", .relative(.small)),
        ("medium", .relative(.medium)), ("large", .relative(.large)), ("x-large", .relative(.xLarge)),
        ("xx-large", .relative(.xxLarge)), ("9", .points(9)), ("18", .points(18)), ("4.5", .points(4.5)),
        ("0", .points(0)), ("-3", nil), ("NaN", nil), ("unknown", nil)]
    for (token, expected) in sizes {
        let score = try styleScore(["font-size": token], declaration: "time")
        let meter = try #require(score.timeSignatureEvents.first?.meter)
        #expect(meter.style.fontSize == expected)
        #expect(meter.components == [.init(beatGroups: [3], beatType: 4)])
        #expect(meter.interchangeable?.components == [.init(beatGroups: [6], beatType: 8)])
    }
    let colors: [String: UInt32] = ["#FF0000": 0xffff0000, "#800000FF": 0x800000ff, "#00FF0000": 0x00ff0000]
    for color in ["#FF0000", "#800000FF", "#00FF0000", "invalid"] {
        #expect(try styleScore(["color": color], declaration: "time").timeSignatureEvents.first?.meter.style.color == colors[color])
    }
    #expect(try styleScore(["font-family": "Menlo"], declaration: "time").timeSignatureEvents.first?.meter.style.fontFamilies == ["Menlo"])
    #expect(try styleScore(["font-style": "italic"], declaration: "time").timeSignatureEvents.first?.meter.style.fontStyle == .italic)
    #expect(try styleScore(["font-weight": "bold"], declaration: "time").timeSignatureEvents.first?.meter.style.fontWeight == .bold)
    let invalid = try styleScore(["default-x": "nan", "relative-x": "invalid",
        "default-y": "inf", "relative-y": "1000000", "halign": "unknown", "valign": "unknown"], declaration: "time")
    let style = try #require(invalid.timeSignatureEvents.first?.meter.style)
    #expect(style.position == .init(relativeY: 1_000_000))
    #expect(style.horizontalAlignment == nil && style.verticalAlignment == nil)
    #expect(style.declaredFields.isSuperset(of: [.defaultX, .defaultY, .relativeX, .relativeY, .horizontalAlignment, .verticalAlignment]))
}

@Test(arguments: [false, true])
func keySourceStylesKeepTheOriginalSizeAndColorTable(mixed: Bool) throws {
    let sizes: [(String?, MusicXMLFontSize?)] = [
        (nil, nil), ("4.5", .points(4.5)), ("18", .points(18)),
        ("xx-small", .relative(.xxSmall)), ("x-small", .relative(.xSmall)), ("small", .relative(.small)),
        ("medium", .relative(.medium)), ("large", .relative(.large)), ("x-large", .relative(.xLarge)),
        ("xx-large", .relative(.xxLarge)), ("-1", nil), ("0", .points(0)), ("NaN", nil), ("invalid", nil)]
    for staff in [1, 2] {
        for (token, expected) in sizes {
            var attrs = ["number": String(staff), "color": "#800000FF"]
            attrs["font-size"] = token
            let event = try #require(styleScore(attrs, declaration: "key", mixed: mixed).keySignatureEvents.first)
            #expect(event.signature.style.fontSize == expected)
            #expect(event.signature.style.color == 0x800000ff)
            #expect(event.scope.staff == staff)
            #expect(event.signature.fifths == (mixed ? nil : 3))
            #expect(event.signature.alterations.count == (mixed ? 3 : 0))
        }
        for color in ["#FF0000", "#800000FF", "#00FF0000", "invalid"] {
            let expected: UInt32? = ["#FF0000": 0xffff0000, "#800000FF": 0x800000ff, "#00FF0000": 0x00ff0000][color]
            #expect(try styleScore(["number": String(staff), "color": color], declaration: "key", mixed: mixed).keySignatureEvents.first?.signature.style.color == expected)
        }
    }
}

@Test func malformedWedgeAppearanceRetainsRawStringsAndTypedValidity() {
    for value in ["-1", "NaN", "1e308", "9999999999999999999999999999999999999999999999999999"] {
        let appearance = MusicXMLWedgeAppearance(placementToken: nil, spreadToken: value)
        #expect(appearance.line.style.sourceAttributes.sourceValue(for: "spread") == value)
        #expect(appearance.spread == (value == "NaN" || value == "1e308" ? nil : Double(value)))
    }
    for invalid in ["", "broken", "DASHED", "solid dashed"] {
        #expect(MusicXMLLineStyle(attributes: ["line-type": invalid]).lineType == nil)
    }
    for invalid in ["", "#GGGGGG", "#+12345", "#1234567", "#123", "#abcdef"] {
        #expect(MusicXMLStyle(attributes: ["color": invalid]).color == nil)
    }
    for invalid in ["", "-1", "0", "NaN", "1e308", "0x1p2", String(repeating: "9", count: 310)] {
        let line = MusicXMLLineStyle(attributes: ["dash-length": invalid, "space-length": invalid])
        let value: Double? = invalid == "-1" ? -1 : invalid == "0" ? 0 : nil
        #expect(line.dashLength == value && line.spaceLength == value)
    }
    let trimmed = MusicXMLLineStyle(attributes: ["line-type": "  dashed  ", "dash-length": " 6.5 ", "space-length": " 4.5 "])
    #expect(trimmed.lineType == .dashed && trimmed.dashLength == 6.5 && trimmed.spaceLength == 4.5)
    #expect(MusicXMLStyle(attributes: ["color": "#00FF0000"]).color == 0x00ff0000)
    #expect(MusicXMLStyle(attributes: ["color": " #FFFF0000 "]).color == 0xffff0000)
    #expect(MusicXMLStyle(attributes: ["color": "#40FF0000"]).color == 0x40ff0000)
}

@Test func repeatWingSourceTokensHaveOneTypedDefault() {
    func bar(_ direction: MusicXMLBarlineContent.RepeatDirection?, _ wing: String?) -> MusicXMLWrittenBarline {
        var attrs: [String: String] = [:]
        attrs["direction"] = direction?.rawValue
        attrs["winged"] = wing
        return .init(measureOccurrenceID: .init(sourceMeasureID: .init(partID: "P1", sourceMeasureIndex: 1), occurrenceIndex: 0),
            sourceOrdinal: 0, tick: 100,
            element: .init(name: "barline", attributes: ["location": "right"],
                children: [.init(name: "repeat", attributes: attrs)]))
    }
    for direction in [MusicXMLBarlineContent.RepeatDirection.forward, .backward] {
        for wing in MusicXMLBarlineContent.RepeatWing.allCases {
            let fact = bar(direction, wing.rawValue)
            #expect(fact.content.repeatWing == wing)
            #expect(fact.sourceElement?.children.first?.attributes["winged"] == wing.rawValue)
        }
    }
    #expect(bar(.forward, nil).content.repeatWing == .none)
    #expect(bar(.forward, "unknown").content.repeatWing == .none)
    #expect(bar(nil, "curved").content.repeatWing == .none)
}

@Test func endingSourceOrphansAndEmptyLabelsStayExplicit() {
    func ending(_ type: String, _ number: String) -> MusicXMLEndingEndpoint {
        .init(measureOccurrenceID: .init(sourceMeasureID: .init(partID: "P1", sourceMeasureIndex: 0), occurrenceIndex: 0),
            barlineOrdinal: type == "start" ? 0 : 1, elementOrdinal: 0, tick: type == "start" ? 0 : 400,
            content: .init(element: .init(name: "ending", attributes: ["type": type, "number": number])))
    }
    let start = ending("start", "1")
    let orphan = MusicXMLEndingPairing(source: [start])
    #expect(orphan.sourceSpans.isEmpty && orphan.unresolvedSourceEndpoints == [start])
    let blank = MusicXMLEndingPairing(source: [ending("start", " "), ending("discontinue", "")])
    #expect(blank.sourceSpans.count == 1)
    // The source number remains distinct while its xs:token value collapses to empty.
    #expect(blank.sourceSpans.first?.start.content.label == "" && blank.sourceSpans.first?.end.content.label == "")
    #expect(blank.sourceSpans.first?.start.content.style.sourceAttributes.sourceValue(for: "number") == " ")
}

@Test func fermataShapeAndOrientationKeepTheCompleteWrittenVocabulary() {
    let shapes: [(String, MusicXMLFermataAppearance.Shape)] = [
        ("", .normal), ("normal", .normal), ("angled", .angled), ("square", .square),
        ("double-angled", .doubleAngled), ("double-square", .doubleSquare), ("double-dot", .doubleDot),
        ("half-curve", .halfCurve), ("curlew", .curlew)]
    for (token, expected) in shapes {
        for orientation in [MusicXMLFermataAppearance.Orientation.upright, .inverted] {
            let fact = MusicXMLFermataAppearance(shapeToken: token, attributes: ["type": orientation.rawValue])
            #expect(fact.isRenderable && fact.shape == expected)
            #expect(fact.orientation == orientation)
        }
    }
    #expect(MusicXMLFermataAppearance(shapeToken: "future").isRenderable == false)
    #expect(MusicXMLFermataAppearance(shapeToken: "normal", attributes: ["type": "INVERTED"]).isRenderable == false)
    #expect(MusicXMLFermataAppearance(shapeToken: "").orientation == .upright)
}
