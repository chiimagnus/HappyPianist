import Foundation
import MusicXML
import Testing

@Test(arguments: ["\n", "\r", "\r\n", " ", "\t"])
private func writtenSymbolSDKAcceptsXMLWhitespaceInElementOnlyContent(space: String) throws {
    for body in ["<harmonic>\(space)<natural/>\(space)<touching-pitch/>\(space)</harmonic>",
                 "<arrow>\(space)<arrow-direction>right</arrow-direction>\(space)<arrowhead/>\(space)</arrow>"] {
        let xml = WrittenSymbolFixture.document(WrittenSymbolFixture.note(body) + WrittenSymbolFixture.note(), timewise: false)
        let suffix = space.unicodeScalars.map { String($0.value) }.joined(separator: "-")
        try WrittenSymbolFixture.save(xml, name: "whitespace-\(body.hasPrefix("<harmonic") ? "harmonic" : "arrow")-\(suffix)")
        let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
        #expect(score.notes.first?.performanceNotations.first?.pointContent != nil)
    }
}

@Test(arguments: [false, true])
private func writtenSymbolSDKKeepsCanonicalOtherFactsAndExistingIdentities(timewise: Bool) throws {
    let technical = "<other-technical smufl=\" &#x9;guitarStrumUp&#xA; \"/>"
        + "<other-technical smufl=\"guitarStrumDown\">  analysis  </other-technical>"
    let body = "<technical>\(technical)<fingering>2</fingering></technical>"
        + "<ornaments><mordent/></ornaments>"
        + "<articulations><accent/><other-articulation smufl=\"articAccentAbove\">  keep  </other-articulation><tenuto/></articulations>"
        + "<other-notation type=\" single \" number=\" 16 \" smufl=\"miscEyeglasses\">  source text  </other-notation>"
    let note = WrittenSymbolFixture.note().replacingOccurrences(of: "<technical></technical>", with: body)
    let direction = "<direction><direction-type><other-direction smufl=\"keyboardPedalPed\">  source  </other-direction></direction-type></direction>"
    let xml = WrittenSymbolFixture.document(direction + note + WrittenSymbolFixture.note(), timewise: timewise)
    try WrittenSymbolFixture.save(xml, name: "canonical-other-facts-\(timewise)")
    let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
    let baselineXML = xml.replacingOccurrences(of: technical, with: "")
    let baseline = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(baselineXML.utf8))
    let first = try #require(score.notes.first)
    let old = try #require(baseline.notes.first)
    #expect(first.fingerings.map(\.sourceID) == old.fingerings.map(\.sourceID))
    #expect(first.performanceNotations.filter { $0.rawElementToken != "other-technical" }.map(\.sourceID)
        == old.performanceNotations.map(\.sourceID))
    #expect(first.appearance.articulationAppearances.map(\.sourceID) == old.appearance.articulationAppearances.map(\.sourceID))
    let others = first.performanceNotations.filter { $0.rawElementToken == "other-technical" }
    #expect(others.count == 2 && others[0].sourceID != others[1].sourceID)
    #expect(others.compactMap { $0.pointContent?.runs.first } == [.symbol("guitarStrumUp"), .symbol("guitarStrumDown")])
    #expect(others.last?.pointElement?.text == "  analysis  ")
    let notation = try #require(first.performanceNotations.first { $0.rawElementToken == "other-notation" })
    #expect(notation.role == .single && notation.numberLevel.value == 16)
    #expect(notation.textToken == "  source text  " && notation.pointContent?.runs == [.symbol("miscEyeglasses")])
    let articulation = try #require(first.appearance.articulationAppearances.first { $0.rawElementToken == "other-articulation" })
    #expect(articulation.textToken == "  keep  " && articulation.pointContent?.runs == [.symbol("articAccentAbove")])
    let point = try #require(score.writtenDirections.first?.content.resolvedPoint())
    #expect(point.runs == [.symbol("keyboardPedalPed")] && point.text == "  source  ")
    #expect(score.notes[1].performanceNotations.isEmpty)
    #expect(score.tempoEvents == baseline.tempoEvents && score.pedalEvents == baseline.pedalEvents)
    #expect(score.source?.originalData == Data(xml.utf8))
}

@Test
private func writtenSymbolSDKPreservesCanonicalOtherRolesAndRejectsInvalidValues() throws {
    let cases: [(String, Bool)] = [
        ("<other-notation type=\"start\" number=\"1\" smufl=\"keyboardPedalPed\"/>", true),
        ("<other-notation type=\"stop\" number=\"16\" smufl=\"keyboardPedalUp\"/>", true),
        ("<other-notation type=\"single\" smufl=\"keyboardPedalPed\" print-object=\" no \"/>", true),
        ("<other-notation type=\"START\" smufl=\"keyboardPedalPed\"/>", false),
        ("<other-notation type=\"continue\" smufl=\"keyboardPedalPed\"/>", false),
        ("<other-notation smufl=\"keyboardPedalPed\"/>", false),
        ("<other-notation type=\"single\" number=\"17\" smufl=\"keyboardPedalPed\"/>", false),
        ("<other-notation type=\"single\" print-object=\"NO\" smufl=\"keyboardPedalPed\"/>", false),
        ("<other-notation type=\"single\" smufl=\"\"/>", false),
        ("<other-notation type=\"single\">keyboardPedalPed</other-notation>", false)
    ]
    for (index, item) in cases.enumerated() {
        let xml = WrittenSymbolFixture.document(WrittenSymbolFixture.note().replacingOccurrences(
            of: "<technical></technical>", with: item.0) + WrittenSymbolFixture.note(), timewise: false)
        try WrittenSymbolFixture.save(xml, name: "canonical-other-role-\(index)")
        let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
        let notation = try #require(score.notes.first?.performanceNotations.first)
        #expect((notation.pointContent != nil) == item.1)
        #expect(notation.pointElement != nil && score.source?.originalData == Data(xml.utf8))
        if index == 2 { #expect(!notation.isPrintObjectVisible) }
    }
    let names = ["", " \t ", "ArticAccentAbove", "articulationAccentAbove", "\u{00A0}articAccentAbove"]
    for (index, name) in names.enumerated() {
        let body = "<articulations><other-articulation smufl=\"\(name)\"/></articulations>"
        let xml = WrittenSymbolFixture.document(WrittenSymbolFixture.note().replacingOccurrences(
            of: "<technical></technical>", with: body) + WrittenSymbolFixture.note(), timewise: true)
        try WrittenSymbolFixture.save(xml, name: "canonical-other-name-\(index)")
        let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
        let value = try #require(score.notes.first?.appearance.articulationAppearances.first)
        // NMTOKEN excludes NBSP; valid names remain independent of font availability.
        if index < 2 || index == 4 { #expect(value.pointContent == nil) }
        else { #expect(value.pointContent?.runs == [.symbol(name)]) }
        #expect(value.sourceID != nil && value.rawElementToken == "other-articulation")
        #expect(score.source?.originalData == Data(xml.utf8))
    }
}

private enum WrittenSymbolFixture {
    static func document(_ body: String, timewise: Bool) -> String {
        let root = timewise ? "score-timewise" : "score-partwise"
        let contents = """
        <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time>
        <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef>
        <clef number="2"><sign>F</sign><line>4</line></clef></attributes>\(body)
        """
        let part = timewise
            ? "<measure number=\"1\"><part id=\"P1\">\(contents)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(contents)</measure></part>"
        return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(part)</\(root)>"
    }
    static func note(_ technical: String = "") -> String {
        """
        <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration>
        <voice>1</voice><type>quarter</type><staff>1</staff>
        <notations><technical>\(technical)</technical></notations></note>
        """
    }
    static func save(_ xml: String, name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["MUSICXML_SYMBOL_EVIDENCE_DIR"] else { return }
        let url = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data(xml.utf8).write(to: url.appendingPathComponent(name + ".musicxml"))
    }
}

@Test(arguments: [false, true])
private func writtenSymbolSDKResolvesEachDirectionFamily(timewise: Bool) throws {
    let elements = [
        "<eyeglasses/>",
        "<principal-voice type=\"start\" symbol=\"Hauptstimme\">  analysis only  </principal-voice>",
        "<principal-voice type=\"start\" symbol=\"Nebenstimme\"/>",
        "<principal-voice type=\"start\" symbol=\"plain\"/>",
        "<principal-voice type=\"stop\" symbol=\"plain\"/>",
        "<staff-divide type=\"down\"/>", "<staff-divide type=\"up\"/>", "<staff-divide type=\"up-down\"/>"
    ]
    let direction = "<direction>" + elements.map { "<direction-type>\($0)</direction-type>" }.joined()
        + "<staff>1</staff></direction>"
    let xml = WrittenSymbolFixture.document(direction + WrittenSymbolFixture.note() + WrittenSymbolFixture.note(), timewise: timewise)
    try WrittenSymbolFixture.save(xml, name: "directions-\(timewise)")
    let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
    #expect(score.writtenDirections.count == elements.count)
    for declaration in score.writtenDirections {
        let point = try #require(declaration.content.resolvedPoint())
        #expect(point.kind == .symbol && point.horizontalOrigin == .measureBoundary)
        #expect(!point.runs.isEmpty)
    }
    #expect(score.tempoEvents.isEmpty && score.dynamicEvents.isEmpty && score.pedalEvents.isEmpty)
}

@Test(arguments: [false, true])
private func writtenSymbolSDKCapturesTechnicalSubtrees(timewise: Bool) throws {
    let technical = """
    <harmonic><natural/><touching-pitch/></harmonic>
    <arrow placement="above"><arrow-direction>southeast</arrow-direction><arrow-style>single</arrow-style></arrow>
    """
    let xml = WrittenSymbolFixture.document(WrittenSymbolFixture.note(technical) + WrittenSymbolFixture.note(), timewise: timewise)
    try WrittenSymbolFixture.save(xml, name: "technical-\(timewise)")
    let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
    let note = try #require(score.notes.first)
    #expect(note.performanceNotations.map(\.rawElementToken) == ["harmonic", "arrow"])
    #expect(note.performanceNotations.compactMap { $0.sourceID?.sourceOrdinal } == [0, 1])
    #expect(note.tick == 0 && note.durationTicks == 480)
    #expect(score.notes[1].performanceNotations.isEmpty)
}

@Test(arguments: [false, true])
private func writtenSymbolSDKKeepsEveryHarmonicPitchRole(timewise: Bool) throws {
    for kind in ["", "natural", "artificial"] {
        for pitch in ["", "base-pitch", "touching-pitch", "sounding-pitch"] {
            let children = [kind, pitch].filter { !$0.isEmpty }.map { "<\($0)/>" }.joined()
            let xml = WrittenSymbolFixture.document(WrittenSymbolFixture.note(
                "<harmonic print-object=\" no \" placement=\" below \" default-x=\"12\" color=\"#FF0000\">\(children)</harmonic>")
                + WrittenSymbolFixture.note(), timewise: timewise)
            try WrittenSymbolFixture.save(xml, name: "harmonic-\(kind)-\(pitch)-\(timewise)")
            let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
            let declaration = try #require(score.notes.first?.performanceNotations.first)
            guard case let .harmonic(value)? = declaration.pointContent?.runs.first else {
                Issue.record("A valid harmonic must retain its typed kind and pitch role"); continue
            }
            #expect(value.kind?.rawValue == (kind.isEmpty ? nil : kind))
            #expect(value.pitch?.rawValue == (pitch.isEmpty ? nil : pitch))
            #expect(declaration.pointElement?.children.map(\.name) == [kind, pitch].filter { !$0.isEmpty })
            #expect(!declaration.isPrintObjectVisible && declaration.placement == .below)
            #expect(declaration.line.style.position.defaultX == 12 && declaration.line.style.color == 0xFFFF0000)
            #expect(score.notes.first?.writtenPitch?.step == "C")
        }
    }
}

@Test
private func writtenSymbolSDKPreservesAllArrowValues() throws {
    for direction in MusicXMLTechnicalArrow.Direction.allCases {
        for style in MusicXMLTechnicalArrow.Style.allCases {
            for headOnly in [false, true] {
                let content = "<arrow-direction>\(direction.rawValue)</arrow-direction><arrow-style>\(style.rawValue)</arrow-style>"
                    + (headOnly ? "<arrowhead/>" : "")
                let xml = WrittenSymbolFixture.document(WrittenSymbolFixture.note("<arrow>\(content)</arrow>")
                    + WrittenSymbolFixture.note(), timewise: false)
                try WrittenSymbolFixture.save(xml, name: "arrow-\(direction.rawValue.replacingOccurrences(of: " ", with: "-"))-\(style.rawValue)-\(headOnly)")
                let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
                let declaration = try #require(score.notes.first?.performanceNotations.first)
                #expect(declaration.kind == .arrow && declaration.pointContent?.horizontalOrigin == .musicalPosition)
                #expect(declaration.pointContent?.runs == [.technicalArrow(.init(
                    shape: .linear(direction: direction, style: style, headOnly: headOnly)))])
            }
        }
    }
    for rotation in ["clockwise", "anticlockwise"] {
        let xml = WrittenSymbolFixture.document(WrittenSymbolFixture.note(
            "<arrow smufl=\"  guitarStrumUp  \"><circular-arrow>\(rotation)</circular-arrow></arrow>")
            + WrittenSymbolFixture.note(), timewise: true)
        try WrittenSymbolFixture.save(xml, name: "circular-\(rotation)")
        let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
        guard case let .technicalArrow(value)? = score.notes.first?.performanceNotations.first?.pointContent?.runs.first else {
            Issue.record("A circular arrow must survive its source grammar"); continue
        }
        #expect(value.shape == .circular(rotation == "clockwise" ? .clockwise : .anticlockwise))
        #expect(value.smuflName == "guitarStrumUp")
    }
}

@Test
private func writtenSymbolSDKRejectsMalformedTechnicalStructuresWithoutErasingThem() throws {
    let malformed = [
        "<harmonic><natural/><artificial/></harmonic>",
        "<harmonic><base-pitch/><natural/></harmonic>",
        "<harmonic><touching-pitch/><sounding-pitch/></harmonic>",
        "<harmonic print-object=\"NO\"><natural/></harmonic>",
        "<harmonic>bad<natural/></harmonic>",
        "<harmonic><natural unexpected=\"x\"/></harmonic>",
        "<arrow/>", "<arrow><arrowhead/></arrow>",
        "<arrow><arrow-direction> up </arrow-direction></arrow>",
        "<arrow><arrow-direction>UP</arrow-direction></arrow>",
        "<arrow><arrow-direction>up</arrow-direction><arrow-style>single </arrow-style></arrow>",
        "<arrow><arrow-direction>up</arrow-direction><arrowhead>bad</arrowhead></arrow>",
        "<arrow><circular-arrow>clockwise</circular-arrow><arrowhead/></arrow>",
        "<arrow><circular-arrow>Clockwise</circular-arrow></arrow>",
        "<arrow><arrow-style>single</arrow-style><arrow-direction>up</arrow-direction></arrow>"
    ]
    for (index, element) in malformed.enumerated() {
        let xml = WrittenSymbolFixture.document(WrittenSymbolFixture.note(element) + WrittenSymbolFixture.note(), timewise: false)
        try WrittenSymbolFixture.save(xml, name: "invalid-technical-\(index)")
        let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
        let value = try #require(score.notes.first?.performanceNotations.first)
        #expect(value.pointContent == nil && value.pointElement != nil)
        #expect(score.source?.originalData == Data(xml.utf8))
        #expect(score.notes.first?.durationTicks == 480)
    }
}

@Test
private func writtenSymbolSDKSeparatesStringTokensAnalysisAndNoSymbol() throws {
    let elements = [
        "<principal-voice type=\" start \" symbol=\"none\">  keep&#xA;analysis  </principal-voice>",
        "<principal-voice type=\"start\" symbol=\" Hauptstimme \"/>",
        "<principal-voice type=\"stop\" symbol=\"Hauptstimme\"/>",
        "<staff-divide type=\" &#x9;up-down&#xA; \"/>",
        "<staff-divide type=\"UP\"/>"
    ]
    let direction = "<direction>" + elements.map { "<direction-type>\($0)</direction-type>" }.joined() + "</direction>"
    let xml = WrittenSymbolFixture.document(direction + WrittenSymbolFixture.note() + WrittenSymbolFixture.note(), timewise: false)
    try WrittenSymbolFixture.save(xml, name: "string-token-boundaries")
    let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
    let points = score.writtenDirections.map { $0.content.resolvedPoint() }
    guard case let .principalVoice(value)? = points[0]?.runs.first else {
        Issue.record("Analysis-only principal voice must retain its value"); return
    }
    #expect(value.role == .start && value.symbol == .none && value.analysis == "  keep\nanalysis  ")
    #expect(points[0]?.text == "")
    #expect(points[1] == nil && points[2] == nil && points[4] == nil)
    #expect(points[3]?.runs == [.staffDivide(.upDown)])
    #expect(score.source?.originalData == Data(xml.utf8))
}
