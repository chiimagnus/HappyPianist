import Foundation
import MusicCore
import MusicXML
import Testing

/// A reference level describes a written original, not a second active
/// performance instruction. Keep the original source visible independently.
private enum EditorialControl: String, CaseIterable, Sendable {
    case attributes, note, notations, directions, barlines, metadata

    func source(reference: String?, timewise: Bool) -> String {
        func editorial(_ label: String) -> String {
            let attribute = reference.map { " reference=\"\($0)\"" } ?? ""
            return "<footnote color=\"#224466\" xml:lang=\"en\">Source \(label)</footnote><level\(attribute) parentheses=\"yes\" size=\"cue\">Original \(label)</level>"
        }
        func note(_ pitch: String, staff: Int = 1, content: String = "", annotation: String = "", lyric: String = "") -> String {
            """
            <note><pitch><step>\(pitch)</step><octave>4</octave></pitch><duration>4</duration>\(content)<voice>1</voice><type>quarter</type><staff>\(staff)</staff>\(annotation)\(lyric)</note>
            """
        }
        let opening = """
        <attributes><divisions>4</divisions><key><fifths>0</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
        """
        let middle: String
        var first = opening + note("C")
        var groupStart = ""
        var groupStop = ""
        switch self {
        case .attributes:
            middle = """
            <attributes>\(editorial("attributes"))<key><fifths>3</fifths></key><time><beats>2</beats><beat-type>8</beat-type></time><clef number="1"><sign>C</sign><line>3</line></clef><transpose><diatonic>1</diatonic><chromatic>2</chromatic></transpose></attributes>\(note("D"))
            """
        case .note:
            middle = note("D", content: editorial("note"))
        case .notations:
            middle = note("D", annotation: "<notations>\(editorial("notations"))<fermata/><articulations><accent/></articulations></notations>")
        case .directions:
            middle = """
            <direction placement="above"><direction-type><metronome><beat-unit>quarter</beat-unit><per-minute>180</per-minute></metronome></direction-type>\(editorial("tempo"))<staff>1</staff><sound tempo="180"/></direction>
            <direction placement="below"><direction-type><dynamics><ff/></dynamics></direction-type>\(editorial("dynamic"))<staff>1</staff></direction>
            <direction placement="below"><direction-type><pedal type="start"/></direction-type>\(editorial("pedal"))<staff>1</staff></direction>
            <direction placement="above"><direction-type><octave-shift type="down" size="8"/></direction-type>\(editorial("octave"))<staff>1</staff></direction>
            <direction placement="below"><direction-type><wedge type="crescendo"/></direction-type>\(editorial("wedge"))<staff>1</staff></direction>
            \(note("D"))
            <direction placement="below"><direction-type><wedge type="stop"/></direction-type>\(editorial("wedge-end"))<staff>1</staff></direction>
            <direction placement="below"><direction-type><pedal type="stop"/></direction-type>\(editorial("pedal-end"))<staff>1</staff></direction>
            <direction placement="above"><direction-type><octave-shift type="stop" size="8"/></direction-type>\(editorial("octave-end"))<staff>1</staff></direction>
            """
        case .barlines:
            first = opening + "<barline location=\"left\">\(editorial("repeat-start"))<repeat direction=\"forward\"/></barline>" + note("C")
            middle = note("D") + "<barline location=\"right\">\(editorial("repeat-end"))<repeat direction=\"backward\"/></barline>"
        case .metadata:
            groupStart = "<part-group type=\"start\" number=\"1\"><group-name>Piano group</group-name>\(editorial("group-start"))</part-group>"
            groupStop = "<part-group type=\"stop\" number=\"1\">\(editorial("group-stop"))</part-group>"
            middle = """
            <harmony><root><root-step>C</root-step></root><kind>major</kind>\(editorial("harmony"))<staff>1</staff></harmony>
            <figured-bass><figure><figure-number>6</figure-number>\(editorial("figure"))</figure>\(editorial("figured-bass"))</figured-bass>
            \(note("D", lyric: "<lyric><text>do</text>\(editorial("lyric"))</lyric>"))
            <backup><duration>4</duration>\(editorial("backup"))</backup>
            <forward><duration>4</duration>\(editorial("forward"))<voice>2</voice><staff>2</staff></forward>
            """
        }
        let measures = [first, middle, note("E")].enumerated().map { index, body in
            "<measure number=\"\(index + 1)\">" + (timewise ? "<part id=\"P1\">\(body)</part>" : body) + "</measure>"
        }.joined()
        let root = timewise ? "score-timewise" : "score-partwise"
        let body = timewise ? measures : "<part id=\"P1\">\(measures)</part>"
        return "<\(root) version=\"4.0\"><part-list>\(groupStart)<score-part id=\"P1\"><part-name>Piano</part-name></score-part>\(groupStop)</part-list>\(body)</\(root)>"
    }
}

@Test(arguments: EditorialControl.allCases, [false, true])
private func editorialReferenceDoesNotBecomeActiveMusic(control: EditorialControl, timewise: Bool) throws {
    let parser = MusicXMLParser()
    let normal = try parser.parse(data: Data(control.source(reference: "no", timewise: timewise).utf8))
    let omitted = try parser.parse(data: Data(control.source(reference: nil, timewise: timewise).utf8))
    let reference = try parser.parse(data: Data(control.source(reference: "yes", timewise: timewise).utf8))
    #expect(normal.notes.map(\.isSoundingNote) == omitted.notes.map(\.isSoundingNote))
    #expect(reference.notes.count == 3)
    #expect(reference.notes.map(\.writtenPitch) == normal.notes.map(\.writtenPitch))
    #expect(reference.notes.map(\.tick) == normal.notes.map(\.tick))
    #expect(reference.notes.map(\.sourceID) == normal.notes.map(\.sourceID))
    let ownerCounts: [EditorialControl: Int] = [.attributes: 1, .note: 1, .notations: 1, .directions: 8, .barlines: 2, .metadata: 8]
    #expect(reference.editorialRecords.count == ownerCounts[control])
    #expect(reference.editorialRecords.allSatisfy { $0.editorial.isReference })
    #expect(normal.editorialRecords.allSatisfy { !$0.editorial.isReference })
    #expect(omitted.editorialRecords.allSatisfy { !$0.editorial.isReference })
    #expect(reference.editorialRecords.allSatisfy {
        $0.editorial.footnote?.attributes["color"] == "#224466" &&
        $0.editorial.footnote?.attributes["xml:lang"] == "en" &&
        $0.editorial.level?.attributes["size"] == "cue"
    })
    #expect(Set(reference.editorialRecords.map(\.childIndices)).count == reference.editorialRecords.count)
    #expect(reference.filtering(toPartIDs: ["P1"]).editorialRecords == reference.editorialRecords)
    #expect(reference.filtering(toPartIDs: []).editorialRecords.allSatisfy { $0.sourceMeasureID == nil })
    switch control {
    case .attributes:
        let ordinary = ScoreAttributeTimeline(timeSignatureEvents: normal.timeSignatureEvents,
            keySignatureEvents: normal.keySignatureEvents, clefEvents: normal.clefEvents)
        let writtenReference = ScoreAttributeTimeline(timeSignatureEvents: reference.timeSignatureEvents,
            keySignatureEvents: reference.keySignatureEvents, clefEvents: reference.clefEvents)
        let tick = try #require(reference.notes.last?.tick)
        #expect(ordinary.keySignature(atTick: tick, partID: "P1", staffNumber: 1)?.fifths == 3)
        #expect(writtenReference.keySignature(atTick: tick, partID: "P1", staffNumber: 1)?.fifths == 0)
        #expect(writtenReference.clef(atTick: tick, partID: "P1", staffNumber: 1)?.signToken == "G")
        #expect(writtenReference.meter(atTick: tick, partID: "P1", staffNumber: 1)
            == writtenReference.meter(atTick: 0, partID: "P1", staffNumber: 1))
        #expect(reference.transposeEvents.isEmpty)
        let written = try #require(reference.referenceAttributes.first)
        #expect(reference.referenceAttributes.count == 1)
        #expect(written.keys.first?.fifths == 3 && written.clefs.first?.signToken == "C")
        #expect(written.meters.first?.beats == 2 && written.transposes.first?.chromatic == 2)
        #expect(written.sourceMeasureID.sourceMeasureIndex == 2)
    case .note:
        #expect(normal.notes.allSatisfy { $0.isSoundingNote })
        #expect(reference.notes.map(\.isSoundingNote) == [true, false, true])
        #expect(reference.notes[1].appearance.editorial?.level?.text == "Original note")
        #expect(reference.notes[1].appearance.noteheadParenthesized)
        #expect(reference.notes[1].appearance.effectiveSize(isGrace: false, isCue: false) == .cue)
        #expect(!reference.notes[1].isCue)
    case .notations:
        #expect(!normal.fermataEvents.isEmpty)
        #expect(reference.fermataEvents.isEmpty)
        #expect(reference.notes[1].articulations.isEmpty)
        #expect(reference.writtenFermataEvents.count == 1)
        #expect(reference.notes[1].appearance.articulationAppearances.count == 1)
    case .directions:
        #expect(!normal.tempoEvents.isEmpty && !normal.dynamicEvents.isEmpty && !normal.pedalEvents.isEmpty)
        #expect(reference.tempoEvents.isEmpty)
        #expect(reference.dynamicEvents.isEmpty)
        #expect(reference.pedalEvents.isEmpty)
        #expect(reference.octaveShiftEvents.isEmpty)
        #expect(reference.wedgeEvents.isEmpty && reference.writtenWedgeEvents.count == 2)
        #expect(reference.soundDirectives.isEmpty)
        #expect(reference.writtenDirections.map { $0.element.name } == normal.writtenDirections.map { $0.element.name })
    case .barlines:
        let ordinary = MusicXMLStructureExpander().expandStructureIfPossible(score: normal)
        let writtenReference = MusicXMLStructureExpander().expandStructureIfPossible(score: reference)
        #expect(ordinary.score.measures.map(\.sourceMeasureIndex) == [1, 2, 1, 2, 3])
        #expect(writtenReference.score.measures.map(\.sourceMeasureIndex) == [1, 2, 3])
        #expect(reference.writtenBarlines.count == 2)
        #expect(reference.writtenBarlines.allSatisfy { barline in
            barline.element.children.contains { $0.name == "level" && $0.attributes["reference"] == "yes" }
        })
    case .metadata:
        #expect(reference.notes.allSatisfy { $0.isSoundingNote })
        #expect(reference.notes.map(\.durationTicks) == normal.notes.map(\.durationTicks))
        #expect(reference.notes[1].appearance.lyrics.count == 1)
    }
}

private func editorialRangeFixture(timewise: Bool) -> String {
    func note(_ step: String, _ level: String = "") -> String {
        "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>1</duration>\(level)<voice>1</voice><type>quarter</type></note>"
    }
    let start = "<level type=\"start\" reference=\"yes\" parentheses=\"yes\">A</level>"
    let second = "<level type=\"start\" bracket=\"yes\">B</level>"
    let stop = "<level type=\"stop\">A</level>"
    let end = "<level type=\"stop\">B</level>"
    let m1 = "<attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time></attributes>" + note("C", start) + note("D", second) + note("E")
    let m2 = note("F", stop) + note("G") + note("A", end)
    let m3 = note("B")
    let parts = [("P1", [m1, m2, m3]), ("P2", [note("C") + note("D") + note("E"), note("F") + note("G") + note("A"), note("B")])]
    let body: String
    if timewise {
        body = (0..<3).map { i in
            "<measure number=\"\(i+1)\">" + parts.map { "<part id=\"\($0.0)\">\($0.1[i])</part>" }.joined() + "</measure>"
        }.joined()
    } else {
        body = parts.map { part in
            "<part id=\"\(part.0)\">" + part.1.enumerated().map { i, measure in "<measure number=\"\(i+1)\">\(measure)</measure>" }.joined() + "</part>"
        }.joined()
    }
    let root = timewise ? "score-timewise" : "score-partwise"
    return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part><score-part id=\"P2\"><part-name>Piano 2</part-name></score-part></part-list>\(body)</\(root)>"
}

@Test(arguments: [false, true])
private func editorialLevelRangesAreScopedAndPreserveTheirEndpoints(timewise: Bool) throws {
    let score = try MusicXMLParser().parse(data: Data(editorialRangeFixture(timewise: timewise).utf8))
    let upper = score.notes.filter { $0.partID == "P1" }
    let lower = score.notes.filter { $0.partID == "P2" }
    #expect(upper.count == 7 && lower.count == 7)
    #expect(upper.map(\.isSoundingNote) == [false, false, false, false, true, true, true])
    #expect(lower.allSatisfy { $0.isSoundingNote && $0.appearance.editorial == nil })
    #expect(upper.map { $0.appearance.noteheadParenthesized } == [true, true, true, true, false, false, false])
    #expect(upper.map { $0.appearance.noteheadBracketed } == [false, true, true, true, true, true, false])
    #expect(upper.map { $0.appearance.editorial?.level?.attributes["type"] } == ["start", "start", nil, "stop", nil, "stop", nil])
    #expect(upper[3].appearance.editorial?.inheritedLevels.map(\.text) == ["A", "B"])
    #expect(score.editorialRecords.count == 6)
    #expect(score.filtering(toPartIDs: ["P2"]).editorialRecords.isEmpty)
}
