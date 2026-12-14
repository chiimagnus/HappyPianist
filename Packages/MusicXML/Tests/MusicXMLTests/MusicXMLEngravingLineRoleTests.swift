import Foundation
import MusicXML
import Testing

struct MusicXMLEngravingLineRoleTests {
    @Test(arguments: [false, true])
    func parsedLineWidthsUseAllOriginalEngravingRoles(timewise: Bool) throws {
        let roles: [(String, MusicXMLEngravingDefaults.LineRole)] = [
            ("staff", .staff), ("stem", .stem), ("wedge", .wedge), ("beam", .beam),
            ("leger", .ledger), ("light barline", .lightBarline), ("heavy barline", .heavyBarline),
            ("bracket", .bracket), ("enclosure", .enclosure), ("ending", .ending),
            ("extend", .lyricExtension), ("tuplet bracket", .tupletBracket),
            ("tie middle", .tieMiddle), ("tie tip", .tieTip),
            ("slur middle", .slurMiddle), ("slur tip", .slurTip),
            ("octave shift", .octaveShift), ("dashes", .dashes), ("pedal", .pedal)
        ]
        let declarations = roles.enumerated().map { index, item in
            "<line-width type=\"\(item.0)\">\(index + 1).125</line-width>"
        }.joined()
        let score = try parseLineWidths(declarations, timewise: timewise)
        let widths = score.layoutDefaults.engraving.lineWidths
        #expect(widths.count == roles.count)
        for (index, item) in roles.enumerated() {
            #expect(widths[item.1] == Double(index + 1) + 0.125, Comment(rawValue: item.0))
        }
        #expect(score.resolvedPrintLayout(primaryPartID: "P1").defaults.engraving.lineWidths == widths)
        #expect(score.filtering(toPartIDs: ["P1"]).layoutDefaults.engraving.lineWidths == widths)
    }

    @Test(arguments: [false, true])
    func unrecognizedLineRolesKeepTheirExactSourceNames(timewise: Bool) throws {
        let unknown = ["lyric extension", "EXTEND", "\u{00A0}extend\u{00A0}", "ledger", "future-line"]
        // line-width-type is an open xs:token: legal XML padding aliases extend;
        // NBSP and case differences remain distinct names.
        let declarations = "<line-width type=\"extend\">9</line-width><line-width type=\" extend \">1.5</line-width>"
            + unknown.enumerated().map { index, token in
                "<line-width type=\"\(token)\">\(index + 2).25</line-width>"
            }.joined()
        let score = try parseLineWidths(declarations, timewise: timewise)
        let widths = score.layoutDefaults.engraving.lineWidths
        #expect(widths[.lyricExtension] == 1.5)
        #expect(widths.count == unknown.count + 1)
        for (index, token) in unknown.enumerated() {
            #expect(widths[.other(token)] == Double(index + 2) + 0.25, Comment(rawValue: token))
        }
        let appearance = try #require(score.sourceDefaults?.children.first { $0.name == "appearance" })
        #expect(appearance.children.compactMap { $0.attributes["type"] } == ["extend", " extend "] + unknown)
    }

    @Test(arguments: [false, true])
    func duplicateLineWidthsKeepTheLastValidSourcePrecision(timewise: Bool) throws {
        let declarations = """
        <line-width type="extend">1.5</line-width>
        <line-width type="extend">bad</line-width>
        <line-width type="extend">0</line-width>
        <line-width type="extend">-2</line-width>
        <line-width type="extend">0.12345678901234567</line-width>
        <line-width type="extend">NaN</line-width>
        <line-width type="extend">inf</line-width>
        <line-width type="future-line">2.5</line-width>
        <line-width type="future-line">0.625</line-width>
        <line-width type="future-line">bad</line-width>
        <line-width>9</line-width>
        <line-width type="">9</line-width>
        """
        let score = try parseLineWidths(declarations, timewise: timewise)
        let widths = score.layoutDefaults.engraving.lineWidths
        #expect(widths.count == 2)
        let extensionWidth = try #require(widths[.lyricExtension])
        #expect(extensionWidth.bitPattern == Double(0.12345678901234567).bitPattern)
        #expect(widths[.other("future-line")]?.bitPattern == Double(0.625).bitPattern)
        let appearance = try #require(score.sourceDefaults?.children.first { $0.name == "appearance" })
        #expect(appearance.children.map(\.text) == [
            "1.5", "bad", "0", "-2", "0.12345678901234567", "NaN", "inf",
            "2.5", "0.625", "bad", "9", "9"
        ])
    }
}

private func parseLineWidths(_ declarations: String, timewise: Bool) throws -> MusicXMLScore {
    let root = timewise ? "score-timewise" : "score-partwise"
    let content = """
    <attributes><divisions>1</divisions></attributes>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
    """
    let body = timewise
        ? "<measure number=\"1\"><part id=\"P1\">\(content)</part></measure>"
        : "<part id=\"P1\"><measure number=\"1\">\(content)</measure></part>"
    let xml = """
    <\(root) version="4.0">
    <defaults><appearance>\(declarations)</appearance></defaults>
    <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    \(body)
    </\(root)>
    """
    return try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
}
