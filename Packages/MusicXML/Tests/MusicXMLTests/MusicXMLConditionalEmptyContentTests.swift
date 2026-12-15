import Foundation
import MusicXML
import Testing

@Test(arguments: ["eyeglasses", "staff-divide", "natural", "artificial", "base-pitch", "touching-pitch", "sounding-pitch", "arrowhead"],
      ["", " ", "&#x9;", "&#xA;", "&#xD;", "&#xA0;"])
private func conditionalEmptyContentKeepsActualXMLText(name: String, text: String) throws {
    let child = "<\(name)\(name == "staff-divide" ? " type=\"down\"" : "")>\(text)</\(name)>"
    let direction = name == "eyeglasses" || name == "staff-divide"
    let technical = name == "arrowhead"
        ? "<arrow><arrow-direction>right</arrow-direction>\(child)</arrow>"
        : "<harmonic>\(child)</harmonic>"
    let body = (direction ? "<direction><direction-type>\(child)</direction-type></direction>" : "")
        + "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>"
        + (direction ? "" : "<notations><technical>\(technical)</technical></notations>") + "</note>"
    let xml = "<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
        + "<part id=\"P1\"><measure number=\"1\"><attributes><divisions>1</divisions></attributes>\(body)</measure></part></score-partwise>"
    if let folder = ProcessInfo.processInfo.environment["MUSICXML_TECHNICAL_EVIDENCE"] {
        let url = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let suffix = text.isEmpty ? "empty" : text == " " ? "space" : text.replacingOccurrences(of: "&#x", with: "").replacingOccurrences(of: ";", with: "")
        try Data(xml.utf8).write(to: url.appendingPathComponent("\(name)-\(suffix).musicxml"))
    }
    let score = try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
    let content = direction ? score.writtenDirections.first?.content.resolvedPoint() : score.notes.first?.performanceNotations.first?.pointContent
    #expect((content != nil) == text.isEmpty)
    #expect(score.source?.originalData == Data(xml.utf8))
    #expect(score.notes.count == 1 && score.notes[0].durationTicks == 480)
}
