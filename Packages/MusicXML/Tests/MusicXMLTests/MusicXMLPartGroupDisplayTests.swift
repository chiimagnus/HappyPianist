import Foundation
import MusicXML
import Testing

private func groupSDKDocument(_ boundaries: [String], timewise: Bool) -> String {
    let ids = ["A", "B", "C"]
    let list = ids.enumerated().map { index, id in
        boundaries[index] + "<score-part id=\"\(id)\"><part-name>Piano \(id)</part-name></score-part>"
    }.joined() + boundaries[3]
    func content(_ measure: Int) -> String {
        let attributes = measure == 0 ? "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>" : ""
        let repeatStart = measure == 0 ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : ""
        let repeatStop = measure == 1 ? "<barline location=\"right\"><repeat direction=\"backward\"/></barline>" : ""
        return attributes + repeatStart + "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note>" + repeatStop
    }
    let body: String
    if timewise {
        body = (0..<2).map { measure in
            "<measure number=\"\(measure + 1)\">" + ids.map { "<part id=\"\($0)\">\(content(measure))</part>" }.joined() + "</measure>"
        }.joined()
    } else {
        body = ids.map { id in
            "<part id=\"\(id)\">" + (0..<2).map { "<measure number=\"\($0 + 1)\">\(content($0))</measure>" }.joined() + "</part>"
        }.joined()
    }
    let root = timewise ? "score-timewise" : "score-partwise"
    return "<\(root) version=\"4.0\"><part-list>\(list)</part-list>\(body)</\(root)>"
}

private func groupSDKParse(_ xml: String, name: String, valid: Bool = true) throws -> MusicXMLScore {
    if let root = ProcessInfo.processInfo.environment["MUSICXML_GROUP_EVIDENCE_DIR"] {
        let directory = URL(fileURLWithPath: root)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(xml.utf8).write(to: directory.appendingPathComponent(name + ".musicxml"))
        try JSONSerialization.data(withJSONObject: ["valid": valid], options: [.sortedKeys])
            .write(to: directory.appendingPathComponent(name + ".schema.json"))
    }
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
    #expect(score.source?.originalData == Data(xml.utf8))
    return score
}

@Test(arguments: ["legacy", "runs", "empty", "hidden", "visible"], [false, true])
private func partGroupSDKNameDisplaysOverrideLegacyFormatting(kind: String, timewise: Bool) throws {
    let name = "<group-name color=\"#0000FF\" font-weight=\"bold\"> Original &amp; name </group-name>"
    let abbreviation = "<group-abbreviation color=\"#0000FF\"> Old </group-abbreviation>"
    func display(_ element: String) -> String {
        switch kind {
        case "legacy": return ""
        case "empty": return "<\(element)/>"
        case "hidden": return "<\(element) print-object=\"no\"><display-text>Hidden</display-text></\(element)>"
        case "visible": return "<\(element) print-object=\"yes\"><display-text>Visible</display-text></\(element)>"
        default: return "<\(element)><display-text xml:space=\"preserve\" font-family=\"Times New Roman\" font-style=\"italic\" font-size=\"18\" color=\"#FF0000\"> A &amp; B </display-text><accidental-text color=\"#AA0000\">flat</accidental-text></\(element)>"
        }
    }
    let children = name + display("group-name-display") + abbreviation + display("group-abbreviation-display") + "<group-symbol>bracket</group-symbol><group-time/>"
    let xml = groupSDKDocument(["<part-group type=\"start\" number=\"names\">\(children)</part-group>", "", "", "<part-group type=\"stop\" number=\"names\"/>"], timewise: timewise)
    let score = try groupSDKParse(xml, name: "names-\(kind)-\(timewise)")
    let group = try #require(score.partGroups.first)
    let full = try #require(group.start.name)
    let short = try #require(group.start.abbreviation)
    #expect(group.memberPartIDs == ["A", "B", "C"])
    #expect(group.start.hasGroupTime)
    #expect(group.start.sourceReference != nil && group.stop.sourceReference != nil)
    switch kind {
    case "legacy":
        #expect(full.runs.map(\.text) == [" Original & name "])
        #expect(short.runs.map(\.text) == [" Old "])
        #expect(full.runs.first?.style.fontWeight == .bold)
    case "empty": #expect(full.isVisible && short.isVisible && full.runs.isEmpty && short.runs.isEmpty)
    case "hidden": #expect(!full.isVisible && !short.isVisible && full.runs.map(\.text) == ["Hidden"])
    case "visible": #expect(full.isVisible && short.isVisible && full.runs.map(\.text) == ["Visible"])
    default:
        #expect(full.runs == short.runs)
        #expect(full.runs.map(\.text) == [" A & B ", "flat"])
        #expect(full.runs[0].style.color == 0xFFFF0000 && full.runs[0].style.fontStyle == .italic)
        #expect(full.runs[0].style.fontFamilies == ["Times New Roman"])
        #expect(full.runs[0].style.fontSize == .points(18))
        #expect(full.runs[1].kind == .accidentalText && full.runs[1].accidental?.kind == .flat)
    }
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: score, primaryPartID: "A", includedPartIDs: ["A", "B", "C"])
    #expect(expanded.approximationReason == nil)
    #expect(expanded.score.notes.count == 12)
    #expect(expanded.score.partGroupDeclarations == score.partGroupDeclarations)
    #expect(expanded.score.partGroups == score.partGroups)
    let selected = score.filtering(toPartIDs: ["B"])
    #expect(selected.partGroups == score.partGroups)
    #expect(selected.partGroupDeclarations == score.partGroupDeclarations)
    #expect(selected.notes.allSatisfy { $0.partID == "B" })
}

@Test(arguments: ["nested", "overlap", "reuse", "ambiguous", "orphan"], [false, true])
private func partGroupSDKOpenNumbersKeepStructuralIdentity(kind: String, timewise: Bool) throws {
    func start(_ number: String) -> String { "<part-group type=\"start\" number=\"\(number)\"><group-name>\(number)</group-name><group-symbol>bracket</group-symbol></part-group>" }
    func stop(_ number: String) -> String { "<part-group type=\"stop\" number=\"\(number)\"/>" }
    let boundaries: [String]
    let expected: [[String]]
    switch kind {
    case "nested":
        boundaries = [start("outer"), start("inner"), "", stop("inner") + stop("outer")]
        expected = [["A", "B", "C"], ["B", "C"]]
    case "overlap":
        boundaries = [start("left"), start("right"), stop("left"), stop("right")]
        expected = [["A", "B"], ["B", "C"]]
    case "reuse":
        boundaries = [start("reused"), stop("reused") + start("reused"), "", stop("reused")]
        expected = [["A"], ["B", "C"]]
    case "ambiguous":
        boundaries = [start("same"), start("same"), "", stop("same")]
        expected = []
    default:
        boundaries = [stop("missing"), start("unclosed"), "", ""]
        expected = []
    }
    let score = try groupSDKParse(groupSDKDocument(boundaries, timewise: timewise), name: "structure-\(kind)-\(timewise)")
    #expect(score.partGroups.map(\.memberPartIDs) == expected)
    #expect(Set(score.partGroups.map { $0.start.sourceOrdinal }).count == score.partGroups.count)
    #expect(score.partGroupDeclarations.map(\.sourceOrdinal) == Array(0..<score.partGroupDeclarations.count))
    #expect(score.partGroupDeclarations.allSatisfy { $0.sourceReference != nil })
    #expect(score.filtering(toPartIDs: ["B"]).partGroups == score.partGroups)
}

@Test(arguments: ["default", "open-token", "whitespace", "empty"], [false, true])
private func partGroupSDKNumberIsAnOpenToken(kind: String, timewise: Bool) throws {
    let raw: String, expected: String
    switch kind {
    case "default": raw = ""; expected = "1"
    case "open-token": raw = " number=\"large group 1000000000000000000000000000\""; expected = "large group 1000000000000000000000000000"
    case "whitespace": raw = " number=\"  large&#x9; group&#xA;  \""; expected = "large group"
    default: raw = " number=\"\""; expected = ""
    }
    let stop = kind == "default" ? "" : " number=\"\(expected)\""
    let xml = groupSDKDocument(["<part-group type=\"start\"\(raw)><group-time/></part-group>", "", "", "<part-group type=\"stop\"\(stop)/>"], timewise: timewise)
    let score = try groupSDKParse(xml, name: "token-\(kind)-\(timewise)")
    #expect(score.partGroups.first?.start.number == expected)
    #expect(score.partGroups.first?.memberPartIDs == ["A", "B", "C"])
}

@Test(arguments: ["empty", "whitespace", "attribute", "text", "child"], [false, true])
private func partGroupSDKTimeRequiresAnEmptyElement(kind: String, timewise: Bool) throws {
    let element: String
    switch kind {
    case "empty": element = "<group-time/>"
    case "whitespace": element = "<group-time> \n\t </group-time>"
    case "attribute": element = "<group-time print-object=\"no\"/>"
    case "text": element = "<group-time>yes</group-time>"
    default: element = "<group-time><other/></group-time>"
    }
    let valid = kind == "empty"
    let xml = groupSDKDocument(["<part-group type=\"start\">\(element)</part-group>", "", "", "<part-group type=\"stop\"/>"], timewise: timewise)
    let score = try groupSDKParse(xml, name: "time-\(kind)-\(timewise)", valid: valid)
    let group = try #require(score.partGroups.first)
    #expect(group.start.hasGroupTime == valid)
    #expect(group.start.element.children.map(\.name) == ["group-time"])
}

@Test(arguments: [false, true])
private func partGroupSDKStopChildrenRemainSourceFactsOnly(timewise: Bool) throws {
    let stop = "<part-group type=\"stop\"><group-name>Ignored</group-name><group-abbreviation>Ignore</group-abbreviation><group-symbol>brace</group-symbol><group-time/></part-group>"
    let score = try groupSDKParse(groupSDKDocument(["<part-group type=\"start\"/>", "", "", stop], timewise: timewise), name: "stop-\(timewise)")
    let group = try #require(score.partGroups.first)
    #expect(group.start.name == nil && group.start.abbreviation == nil && !group.start.hasGroupTime)
    #expect(group.stop.name == nil && group.stop.abbreviation == nil && !group.stop.hasGroupTime)
    #expect(group.stop.symbol == nil && group.stop.barline == nil)
    #expect(group.stop.element.children.map(\.name) == ["group-name", "group-abbreviation", "group-symbol", "group-time"])
}
