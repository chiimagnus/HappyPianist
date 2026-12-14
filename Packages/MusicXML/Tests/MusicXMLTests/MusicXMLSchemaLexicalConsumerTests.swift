@testable import MusicXML
import Testing

private let schemaConsumerPadding = [" ", "\t", "\r", "\n", " \t\r\n "]

@Test(arguments: schemaConsumerPadding)
func schemaLexicalStylesCollapseXMLWhitespace(padding: String) {
    func token(_ value: String) -> String { padding + value + padding }
    let attributes = [
        "placement": token("above"), "font-family": " \tTimes\r\nNew \t Roman , \tserif ",
        "font-size": token("large"), "font-style": token("italic"), "font-weight": token("bold"),
        "justify": token("center"), "halign": token("right"), "valign": token("baseline"),
        "enclosure": token("inverted-bracket"), "xml:space": token("preserve"), "xml:lang": token("en-US"),
        "dir": token("rtl"), "smufl": token("keyboardPedalPed"), "size": token("cue"),
        "color": token("#80AABBCC"), "line-type": token("dashed"), "orientation": token("under")
    ]
    let style = MusicXMLStyle(attributes: attributes)
    #expect(style.placement == .above)
    #expect(style.fontFamilies == ["Times New Roman", "serif"])
    #expect(style.fontSize == .relative(.large))
    #expect(style.fontStyle == .italic && style.fontWeight == .bold)
    #expect(style.justification == .center && style.horizontalAlignment == .right && style.verticalAlignment == .baseline)
    #expect(style.enclosure == .invertedBracket)
    #expect(style.preservesWhitespace == true && style.language == "en-US")
    #expect(style.textDirection == .rightToLeft && style.smuflName == "keyboardPedalPed")
    #expect(style.symbolSize == .cue && style.color == 0x80AABBCC)
    for (name, raw) in attributes { #expect(style.sourceAttributes.sourceValue(for: name) == raw) }
    #expect(style.declaredFields.isSuperset(of: [.placement, .fontFamilies, .fontSize, .fontStyle, .fontWeight, .enclosure, .preservesWhitespace]))
    let line = MusicXMLLineStyle(attributes: attributes)
    #expect(line.lineType == .dashed && line.style.placement == .above)
    #expect(MusicXMLCurveStyle(attributes: attributes).isOver == false)
}

@Test(arguments: ["\u{00A0}", "\u{2003}", "\u{3000}"])
func schemaLexicalUnicodeWhitespaceDoesNotBecomeXMLWhitespace(padding: String) {
    let style = MusicXMLStyle(attributes: [
        "placement": padding + "above" + padding, "font-size": padding + "large" + padding,
        "font-style": padding + "italic" + padding, "font-weight": padding + "bold" + padding,
        "color": padding + "#AABBCC" + padding, "xml:space": padding + "preserve" + padding,
        "font-family": padding + "Serif" + padding
    ])
    #expect(style.placement == nil && style.fontSize == nil && style.fontStyle == nil && style.fontWeight == nil)
    #expect(style.color == nil && style.preservesWhitespace == nil)
    // font-family is an open xs:token, so non-XML whitespace is retained as data.
    #expect(style.fontFamilies == [padding + "Serif" + padding])
    #expect(MusicXMLLineStyle(attributes: ["line-type": padding + "dashed" + padding]).lineType == nil)
    #expect(MusicXMLCurveStyle(attributes: ["orientation": padding + "under" + padding]).isOver == nil)
    #expect(MusicXMLNumberLevel(padding + "2" + padding).value == nil)
    #expect(MusicXMLLexical.yesNo(padding + "yes" + padding) == nil)
}

@Test func schemaLexicalAbsentInvalidAndCaseSensitiveTokensStayDistinct() {
    #expect(MusicXMLLexical.xmlToken(nil) == nil)
    #expect(MusicXMLLexical.xmlToken(" \t\r\n ") == "")
    #expect(MusicXMLLexical.xmlToken(" a\t \r\nb ") == "a b")
    #expect(MusicXMLLexical.xmlToken("a\u{00A0}b") == "a\u{00A0}b")
    for token in ["", " \t\r\n ", "YES", "Yes", "true", "1", "ye s"] {
        #expect(MusicXMLLexical.yesNo(token) == nil)
    }
    for padding in schemaConsumerPadding {
        #expect(MusicXMLLexical.yesNo(padding + "yes" + padding) == true)
        #expect(MusicXMLLexical.yesNo(padding + "no" + padding) == false)
    }
    let absent = MusicXMLStyle(attributes: [:])
    let invalid = MusicXMLStyle(attributes: ["placement": "", "font-style": "ITALIC", "xml:space": "unknown"])
    #expect(absent.placement == nil && invalid.placement == nil)
    #expect(!absent.declaredFields.contains(.placement) && invalid.declaredFields.contains(.placement))
    #expect(invalid.fontStyle == nil && invalid.preservesWhitespace == nil)
    let omitted = MusicXMLNumberLevel(nil), bad = MusicXMLNumberLevel(" \t ")
    #expect(omitted.effective(default: 1) == 1 && !omitted.isPresent)
    #expect(bad.effective(default: 1) == nil && bad.isPresent && !bad.isValid)
}

@Test(arguments: schemaConsumerPadding)
func schemaLexicalNoteAndEditorialBooleansUseTypedValues(padding: String) {
    func token(_ value: String) -> String { padding + value + padding }
    let annotation = MusicXMLEditorial.Annotation(text: "  retain\tthis  ", attributes: [
        "type": token("start"), "reference": token("yes"), "parentheses": token("yes"),
        "bracket": token("no"), "size": token("cue")
    ])
    #expect(annotation.range == .start && annotation.reference == true)
    #expect(annotation.parentheses == true && annotation.bracket == false && annotation.size == .cue)
    #expect(annotation.text == "  retain\tthis  ")
    #expect(annotation.sourceAttributes.sourceValue(for: "reference") == token("yes"))
    let accidental = MusicXMLAccidental(token: "sharp", attributes: [
        "parentheses": token("yes"), "bracket": token("yes"),
        "cautionary": token("no"), "editorial": token("yes")
    ])
    #expect(accidental.parentheses && accidental.bracket)
    #expect(accidental.cautionary == false && accidental.editorial == true)
    let appearance = MusicXMLNoteAppearance(
        noteheadAttributes: ["filled": token("yes"), "parentheses": token("yes")],
        noteTypeSizeToken: token("cue"),
        noteAttributes: ["print-dot": token("no"), "print-lyric": token("no"),
                         "print-leger": token("no"), "print-spacing": token("no")])
    #expect(appearance.noteTypeSize == .cue && appearance.filled == true && appearance.noteheadParenthesized)
    #expect(appearance.printDots == false && appearance.printLyrics == false && appearance.printLedgerLines == false)
    #expect(!appearance.reservesInvisibleSpacing)
    let mark = MusicXMLPerformanceNotation(sourceID: nil, kind: .accidentalMark, rawElementToken: "accidental-mark",
        typeToken: nil, numberToken: nil, placementToken: token("above"), textToken: "flat",
        attributes: ["parentheses": token("yes"), "bracket": token("no"), "size": token("cue")],
        accidentalMarkAttachment: .note)
    #expect(mark.writtenAccidentalMark?.parenthesized == true && mark.writtenAccidentalMark?.bracketed == false)
    #expect(mark.writtenAccidentalMark?.style.placement == .above && mark.writtenAccidentalMark?.size == .cue)
    let fermata = MusicXMLFermataAppearance(shapeToken: "angled", attributes: ["type": token("inverted")])
    #expect(fermata.orientation == .inverted && fermata.shape == .angled)
}

@Test(arguments: schemaConsumerPadding)
func schemaLexicalDirectionLineAndPointTokensAgree(padding: String) {
    func token(_ value: String) -> String { padding + value + padding }
    let pedal = MusicXMLDirectionContent(element: .init(name: "pedal", attributes: [
        "type": token("sostenuto"), "line": token("yes"), "sign": token("yes"),
        "abbreviated": token("yes"), "line-type": token("dashed"), "number": token("2"),
        "line-end": token("up")
    ]), directionAttributes: ["placement": token("below")])
    #expect(pedal.line?.role == .start && pedal.line?.pedalAction == .sostenuto)
    #expect(pedal.line?.line == .yes && pedal.line?.style.lineType == .dashed)
    #expect(pedal.line?.number == 2 && pedal.line?.lineEnd == .up && pedal.placement == .below)
    #expect(pedal.resolvedPoint()?.runs == [.symbol("keyboardPedalS")])
    let hidden = MusicXMLDirectionContent(element: .init(name: "metronome",
        attributes: ["print-object": token("no"), "parentheses": token("yes")],
        children: [.init(name: "beat-unit", attributes: [:], text: "quarter"), .init(name: "per-minute", attributes: [:], text: "80")]), directionAttributes: [:])
    #expect(!hidden.isVisible && hidden.resolvedPoint() == nil)
    let octave = MusicXMLDirectionContent(element: .init(name: "octave-shift",
        attributes: ["type": token("down"), "size": token("15")]), directionAttributes: [:])
    #expect(octave.line?.octaveDirection == .down && octave.line?.octaveSize == 15)
    #expect(octave.resolvedPoint()?.runs == [.octaveShift(size: 15, direction: .down, continuation: false)])
    let segno = MusicXMLDirectionContent(element: .init(name: "segno",
        attributes: ["smufl": token("segno")]), directionAttributes: [:])
    #expect(segno.resolvedPoint()?.runs == [.symbol("segno")])
}

@Test(arguments: schemaConsumerPadding)
func schemaLexicalAssociatedNotationTokensKeepTypedAndPlaybackBoundaries(padding: String) {
    func token(_ value: String) -> String { padding + value + padding }
    let line = MusicXMLPerformanceNotation(sourceID: nil, kind: .glissando, rawElementToken: "glissando",
        typeToken: token("start"), numberToken: token("2"), placementToken: token("below"), textToken: nil,
        attributes: ["line-type": token("dotted")])
    #expect(line.role == .start && line.numberLevel.value == 2 && line.placement == .below)
    #expect(line.line.lineType == .dotted && line.hasSupportedNoteLineAppearance)
    #expect(line.playbackRole == .start && line.playbackMatchingNumber == "2" && line.playbackPlacement == .below)
    let legacy = MusicXMLPerformanceNotation(sourceID: nil, kind: .glissando, rawElementToken: "glissando",
        typeToken: " START ", numberToken: " Group-A ", placementToken: " BELOW ", textToken: nil, attributes: [:])
    #expect(legacy.role == nil && legacy.playbackRole == .start)
    #expect(legacy.playbackMatchingNumber == "group-a" && legacy.playbackPlacement == .below)
    let tuplet = MusicXMLTuplet(sourceID: nil, typeToken: token("start"), numberToken: token("2"),
        bracketToken: token("yes"), placementToken: token("above"), showNumberToken: token("both"),
        showTypeToken: token("actual"), lineShapeToken: token("curved"))
    #expect(tuplet.role == .start && tuplet.numberLevel.value == 2 && tuplet.bracket == true && tuplet.placement == .above)
    #expect(tuplet.showNumber == .both && tuplet.showType == .actual && tuplet.lineShape == .curved)
    let beam = MusicXMLBeam(numberToken: token("2"), value: .begin,
        repeaterToken: token("yes"), fanToken: token("accel"))
    #expect(beam.level == 2 && beam.repeater == true && beam.fan == .accel && !beam.hasUnsupportedFan)
    #expect(beam.numberToken == token("2"))
    let arpeggiate = MusicXMLArpeggiate(attributes: ["direction": token("down"), "number": token("2")])
    #expect(arpeggiate.direction == .down && arpeggiate.normalizedNumberToken == "2")
    #expect(MusicXMLArpeggiate(attributes: ["direction": "DOWN"]).direction == nil)
}

@Test(arguments: schemaConsumerPadding)
func schemaLexicalLayoutAndBoundaryTokensReachExistingConsumers(padding: String) {
    func token(_ value: String) -> String { padding + value + padding }
    let name = MusicXMLNameDisplay(element: .init(name: "part-name-display", attributes: ["print-object": token("no")],
        children: [.init(name: "display-text", attributes: [:], text: "  Piano\t  ")]), isDisplayContainer: true)
    #expect(!name.isVisible && name.runs.first?.text == "  Piano\t  ")
    let lyric = MusicXMLWrittenLyric.Component(element: "extend", text: "", attributes: ["type": token("continue")])
    #expect(lyric.kind == .extend(.continuation))
    let measure = MusicXMLMeasureLayout(attributes: ["implicit": token("yes"), "text": "  A \t  1  "])
    #expect(measure.isImplicit && measure.label == "A 1")
    let style = MusicXMLMeasureStyle(element: .init(name: "measure-style", attributes: [:], children: [
        .init(name: "slash", attributes: ["type": token("start"), "use-stems": token("yes"), "use-dots": token("yes")])
    ]))
    #expect(style.kind == .slash(useStems: true, useDots: true, rhythm: nil))
    let bar = MusicXMLBarlineContent(element: .init(name: "barline", attributes: ["location": token("left")], children: [
        .init(name: "repeat", attributes: ["direction": token("forward"), "winged": token("double-curved")]),
        .init(name: "ending", attributes: ["type": token("start"), "number": token("1"), "print-object": token("no")])
    ]))
    #expect(bar.location == .left && bar.repeatDirection == .forward && bar.repeatWing == .doubleCurved)
    if case let .ending(ending) = bar.elements[1].content {
        #expect(ending.role == .start && ending.numbers == ["1"] && !ending.isPrinted)
    } else { Issue.record("Expected typed ending") }
    let defaults = MusicXMLLayoutDefaults(element: .init(name: "defaults", attributes: [:], children: [
        .init(name: "appearance", attributes: [:], children: [
            .init(name: "line-width", attributes: ["type": " light\t \nbarline "], text: "1.5"),
            .init(name: "note-size", attributes: ["type": token("cue")], text: "75"),
            .init(name: "glyph", attributes: ["type": token("quarter-rest")], text: token("restQuarter"))
        ]),
        .init(name: "page-layout", attributes: [:], children: [
            .init(name: "page-margins", attributes: ["type": token("even")],
                children: [.init(name: "left-margin", attributes: [:], text: "24")])
        ])
    ]))
    #expect(defaults.engraving.lineWidths[.lightBarline] == 1.5 && defaults.engraving.noteSizes[.cue] == 75)
    #expect(defaults.engraving.glyphs[.quarterRest] == "restQuarter")
    #expect(defaults.page.margins[.even]?.left == 24)
}

@Test(arguments: schemaConsumerPadding)
func schemaLexicalAttributesAndStaffDeclarationsRemainTyped(padding: String) {
    func token(_ value: String) -> String { padding + value + padding }
    let meter = MusicXMLMeter(components: [.init(beatGroups: [4], beatType: 4)], symbolToken: token("common"),
        isSenzaMisura: false, approximation: nil, separatorToken: token("horizontal"), printObjectToken: token("no"))
    #expect(meter.symbol == .common && meter.separator == .horizontal && !meter.isPrintObjectVisible)
    let key = MusicXMLKeySignature(fifths: 0, attributes: ["print-object": token("no")])
    #expect(!key.isPrintObjectVisible)
    let clef = MusicXMLClef(signToken: "G", line: 2, octaveChange: nil, numberToken: token("2"),
        attributes: ["additional": token("yes"), "after-barline": token("yes"), "print-object": token("no")])
    #expect(clef.staffNumber == 2 && clef.isAdditional && clef.isAfterBarline && !clef.isPrintObjectVisible)
    let staff = MusicXMLStaffDetails(element: .init(name: "staff-details",
        attributes: ["number": token("2"), "print-object": token("no"), "print-spacing": token("yes")],
        children: [.init(name: "line-detail", attributes: ["line": token("1"), "line-type": token("dashed"), "print-object": token("no")])]))
    #expect(staff.staffNumber == 2 && staff.isVisible == false && staff.reservesSpace == true)
    if case let .line(number, appearance) = staff.changes.first {
        #expect(number == 1 && appearance.appearance.lineType == .dashed && !appearance.isVisible)
    } else { Issue.record("Expected typed staff line") }
}
