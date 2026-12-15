import Foundation
@testable import MusicXML
import Testing

private enum SchemaStringVariant: CaseIterable, Sendable {
    case canonical, space, xmlWhitespace, nbsp, emSpace, fullwidthSpace, changedCase
    func value(_ canonical: String) -> String {
        switch self {
        case .canonical: canonical
        case .space: " " + canonical + " "
        case .xmlWhitespace: " \t\r\n" + canonical + "\n\r\t "
        case .nbsp: "\u{00A0}" + canonical + "\u{00A0}"
        case .emSpace: "\u{2003}" + canonical + "\u{2003}"
        case .fullwidthSpace: "\u{3000}" + canonical + "\u{3000}"
        case .changedCase: canonical == canonical.uppercased() ? canonical.lowercased() : canonical.uppercased()
        }
    }
}
private func schemaStringXML(_ value: String) -> String {
    value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\t", with: "&#x9;")
        .replacingOccurrences(of: "\r", with: "&#xD;").replacingOccurrences(of: "\n", with: "&#xA;")
}
private func schemaStringDocument(timewise: Bool, variant: SchemaStringVariant, noteType: String = "eighth", pitchStep: String = "C", accidentalToken: String = "sharp") -> Data {
    func text(_ value: String) -> String { schemaStringXML(variant.value(value)) }
    let body = """
    <attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>\(text("G"))</sign><line>2</line></clef></attributes>
    <direction><direction-type><metronome><beat-unit>\(text("eighth"))</beat-unit><per-minute>120</per-minute></metronome></direction-type></direction>
    <note><pitch><step>\(schemaStringXML(pitchStep))</step><alter>1</alter><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>\(schemaStringXML(noteType))</type>
    <accidental>\(text(accidentalToken))</accidental><time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes><normal-type>\(text("eighth"))</normal-type></time-modification>
    <stem>\(text("up"))</stem><notehead>\(text("diamond"))</notehead><staff>1</staff><beam number="1">\(text("begin"))</beam>
    <notations><fermata>\(text("angled"))</fermata><ornaments><tremolo>\(text("3"))</tremolo><accidental-mark>\(text(accidentalToken))</accidental-mark></ornaments><articulations><breath-mark>\(text("comma"))</breath-mark><caesura>\(text("thick"))</caesura></articulations>
    <tuplet type="start"><tuplet-actual><tuplet-number>\(text("3"))</tuplet-number><tuplet-type>\(text("eighth"))</tuplet-type></tuplet-actual></tuplet></notations></note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>eighth</type><stem>up</stem><staff>1</staff><beam number="1">end</beam></note>
    <barline location="right"><bar-style>\(text("light-heavy"))</bar-style></barline>
    """
    let root = timewise ? "score-timewise" : "score-partwise"
    let headers = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let measures = timewise ? "<measure number=\"1\"><part id=\"P1\">\(body)</part></measure>"
        : "<part id=\"P1\"><measure number=\"1\">\(body)</measure></part>"
    return Data("<\(root) version=\"4.0\">\(headers)\(measures)</\(root)>".utf8)
}

// All these value spaces restrict xs:string, so even XML whitespace is data, unlike xs:token.
@Test(arguments: [false, true], SchemaStringVariant.allCases)
private func schemaStringLeavesPreserveTheirActualLexicalValues(timewise: Bool, variant: SchemaStringVariant) throws {
    let data = schemaStringDocument(timewise: timewise, variant: variant)
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    let note = try #require(score.notes.first)
    let valid = variant == .canonical
    #expect(score.notes.count == 2 && score.notes.map(\.durationTicks) == [1920, 1920])
    #expect(note.stem == (valid ? .up : .unsupported(sourceToken: variant.value("up"))))
    #expect(note.beams.first?.value == (valid ? .begin : .unsupported(sourceToken: variant.value("begin"))))
    #expect(note.noteheadToken == variant.value("diamond"))
    #expect(note.appearance.noteheadShape == (valid ? .diamond : nil))
    #expect(note.appearance.accidental.rawToken == variant.value("sharp"))
    #expect(note.appearance.accidental.kind == (valid ? .sharp : nil))
    #expect(note.writtenRhythm?.timeModification?.normalTypeToken == variant.value("eighth"))
    #expect(note.writtenRhythm?.timeModification?.normalType == (valid ? .eighth : nil))
    #expect(note.tuplets.first?.actual?.typeToken == variant.value("eighth"))
    #expect(note.tuplets.first?.actual?.noteType == (valid ? .eighth : nil))
    let tremolo = try #require(note.performanceNotations.first { $0.kind == .tremolo })
    #expect(tremolo.textToken == variant.value("3"))
    #expect(tremolo.playbackTremoloMarks == 3)
    let numberValid = [.canonical, .space, .xmlWhitespace, .changedCase].contains(variant)
    #expect(tremolo.writtenTremoloStrokeCount == (numberValid ? 3 : nil))
    #expect(note.tuplets.first?.actual?.numberToken == variant.value("3"))
    #expect(note.tuplets.first?.actual?.number == (numberValid ? 3 : nil))
    let accidentalMark = try #require(note.performanceNotations.first { $0.kind == .accidentalMark })
    #expect(accidentalMark.textToken == variant.value("sharp"))
    #expect(accidentalMark.accidental?.kind == (valid ? .sharp : nil))
    #expect(accidentalMark.playbackAccidentalAlter == 1)
    let clef = try #require(score.clefEvents.first?.clef)
    #expect(clef.signToken == variant.value("G") && clef.sign == (valid ? .g : nil))
    let fermata = try #require(score.fermataEvents.first?.appearance)
    #expect(fermata.shapeToken == variant.value("angled") && fermata.shape == (valid ? .angled : nil))
    let articulations = note.performanceNotations.compactMap(\.pauseAppearance)
    #expect(articulations.map(\.textToken) == [variant.value("comma"), variant.value("thick")])
    #expect(articulations.map(\.writtenArticulation) == (valid ? [.breathComma, .caesuraThick] : [nil, nil]))
    #expect(score.writtenBarlines.first?.content.style == (valid ? .lightHeavy : .regular))
    #expect(score.writtenBarlines.first?.sourceElement?.children.first?.text == variant.value("light-heavy"))
    #expect((score.writtenDirections.first?.content.resolvedPoint() != nil) == valid)
    #expect(score.source?.originalData == data)
    #expect(score.notes.compactMap(\.sourceID?.sourceOrdinal) == [0, 1])
    #expect(score.notes.compactMap(\.sourceID?.partID) == ["P1", "P1"])
}

@Test(arguments: [false, true], SchemaStringVariant.allCases.filter { $0 != .canonical })
private func schemaStringInvalidNoteTypesUseTheExistingUnsupportedTypeBoundary(timewise: Bool, variant: SchemaStringVariant) throws {
    let data = schemaStringDocument(timewise: timewise, variant: .canonical, noteType: variant.value("eighth"))
    do {
        _ = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
        Issue.record("An xs:string note-type declaration must not be trimmed into eighth")
    } catch let error as MusicXMLParserError {
        #expect(error == .invalidWrittenRhythm(.unsupportedType))
    }
}

@Test
private func schemaStringDirectValuesDistinguishMissingAndEmptyStems() {
    #expect(MusicXMLStem(sourceToken: nil) == .unspecified)
    #expect(MusicXMLStem(sourceToken: "") == .unsupported(sourceToken: ""))
    #expect(MusicXMLBeamValue(sourceToken: "forward  hook") == .unsupported(sourceToken: "forward  hook"))
    #expect(MusicXMLBeamValue(sourceToken: "forward hook") == .forwardHook)
    for raw in [" up ", "\u{00A0}up\u{00A0}", "UP"] {
        #expect(MusicXMLStem(sourceToken: raw) == .unsupported(sourceToken: raw))
    }
}

@Test(arguments: SchemaStringVariant.allCases)
private func schemaStringAttributeAndRestLeavesKeepSourceTypes(variant: SchemaStringVariant) throws {
    func text(_ value: String) -> String { schemaStringXML(variant.value(value)) }
    let mode = variant.value("dorian  custom")
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1"><measure number="1">
    <attributes><divisions>4</divisions><key number="1"><fifths>0</fifths><mode>\(schemaStringXML(mode))</mode></key>
    <key number="2"><key-step>\(text("G"))</key-step><key-alter>1</key-alter><key-accidental>\(text("sharp"))</key-accidental></key>
    <time><beats>1</beats><beat-type>4</beat-type><interchangeable><time-relation>\(text("equals"))</time-relation><beats>2</beats><beat-type>8</beat-type></interchangeable></time><staves>2</staves></attributes>
    <note><rest><display-step>\(text("B"))</display-step><display-octave>\(text("4"))</display-octave></rest><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
    </measure></part></score-partwise>
    """
    let data = Data(xml.utf8)
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    let valid = variant == .canonical
    #expect(score.keySignatureEvents.first?.signature.modeToken == mode)
    #expect(score.keySignatureEvents.count == (valid ? 2 : 1))
    #expect(score.timeSignatureEvents.first?.meter.interchangeable?.relationToken == variant.value("equals"))
    let position = try #require(score.notes.first?.appearance.restDisplayPosition)
    #expect(position.stepToken == variant.value("B") && position.octaveToken == variant.value("4"))
    #expect(position.step == (valid ? "B" : nil))
    let numberValid = [.canonical, .space, .xmlWhitespace, .changedCase].contains(variant)
    #expect(position.octave == (numberValid ? 4 : nil))
    #expect(score.source?.originalData == data)
}

@Test(arguments: [false, true], SchemaStringVariant.allCases)
private func schemaStringPitchKeepsRawStepAndStrictWrittenType(timewise: Bool, variant: SchemaStringVariant) throws {
    let raw = variant.value("C")
    let data = schemaStringDocument(timewise: timewise, variant: .canonical, pitchStep: raw)
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    let pitch = try #require(score.notes.first?.writtenPitch)
    #expect(pitch.step == raw)
    #expect(pitch.typedStep == (variant == .canonical ? .c : nil))
    #expect(pitch.playbackStep == (variant == .changedCase ? nil : .c))
    #expect(pitch.octave == 4 && pitch.alter == 1)
    #expect(score.notes.compactMap(\.sourceID?.sourceOrdinal) == [0, 1])
    #expect(score.notes.map(\.durationTicks) == [1920, 1920])
    #expect(score.source?.originalData == data)
}

@Test(arguments: ["flat-flat", "double-flat"])
private func schemaStringAccidentalAliasesStayOnlyInPlayback(raw: String) throws {
    // The frozen XSD enumerates flat-flat; double-flat is only a historical playback alias.
    let data = schemaStringDocument(timewise: false, variant: .canonical, accidentalToken: raw)
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    let note = try #require(score.notes.first)
    let mark = try #require(note.performanceNotations.first { $0.kind == .accidentalMark })
    let written: MusicXMLAccidentalKind? = raw == "flat-flat" ? .doubleFlat : nil
    #expect(note.appearance.accidental.kind == written && note.appearance.accidental.rawToken == raw)
    #expect(mark.accidental?.kind == written && mark.textToken == raw)
    #expect(mark.playbackAccidentalAlter == -2)
    #expect(score.source?.originalData == data)
}

@Test(arguments: [false, true])
private func schemaLexicalDirectionOffsetRetainsRawText(timewise: Bool) throws {
    let raw = " \t\r\n2\n\r\t "
    let original = schemaStringDocument(timewise: timewise, variant: .canonical)
    let xml = String(decoding: original, as: UTF8.self)
        .replacingOccurrences(of: "</direction-type></direction>",
            with: "</direction-type><offset>" + schemaStringXML(raw) + "</offset></direction>")
    let data = Data(xml.utf8)
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    let direction = try #require(score.writtenDirections.first)
    #expect(direction.offsetToken == raw)
    #expect(direction.tick == 1920)
    #expect(score.source?.originalData == data)
}
