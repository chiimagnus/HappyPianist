import Foundation

/// Byte-preserving, self-contained versions of the original audit studies.
enum ConditionalTechnicalFixtures {
    struct Study {
        let name: String
        let premise: String
        let octave: String
        let technical: String
        let canonical: String
        let baselineNotation: String
    }
    static let studies: [Study] = [
        .init(name: "fingernails", premise: "Original inside-piano study: pluck the written C4 string with a fingernail. The sign is engraving only; no new playback technique is inferred.", octave: "4", technical: "<fingernails color=\"#FF0000\" placement=\"above\"/>", canonical: "<other-technical color=\"#FF0000\" placement=\"above\" smufl=\"pluckedWithFingernails\"/>", baselineNotation: ""),
        .init(name: "snap-pizzicato", premise: "Original inside-piano study: the circular snap sign requests a string snap on the written C4. It is not a thumb-position sign and does not specify generated motion.", octave: "4", technical: "<snap-pizzicato color=\"#FF0000\" placement=\"above\"/>", canonical: "<other-technical color=\"#FF0000\" placement=\"above\" smufl=\"pluckedSnapPizzicatoAbove\"/>", baselineNotation: ""),
        .init(name: "string", premise: "Original inside-piano string map: count full-length strings down from the highest pitch; 1 identifies the highest C8 string, never keyboard finger 1.", octave: "8", technical: "<string color=\"#FF0000\" placement=\"above\">1</string>", canonical: "<other-technical color=\"#FF0000\" placement=\"above\" smufl=\"guitarString1\"/>", baselineNotation: ""),
        .init(name: "stopped-default", premise: "Original piano string cue legend: the plus, circle, and half-closed circle are authored manual string-damping signs. They do not introduce MIDI pedal, timbre, or body-motion events.", octave: "4", technical: "<stopped color=\"#FF0000\" placement=\"above\"/>", canonical: "<other-technical color=\"#FF0000\" placement=\"above\" smufl=\"brassMuteClosed\"/>", baselineNotation: ""),
        .init(name: "stopped-canonical", premise: "Original piano string cue legend: the plus, circle, and half-closed circle are authored manual string-damping signs. They do not introduce MIDI pedal, timbre, or body-motion events.", octave: "4", technical: "<stopped color=\"#FF0000\" placement=\"above\" smufl=\"guitarClosePedal\"/>", canonical: "<other-technical color=\"#FF0000\" placement=\"above\" smufl=\"guitarClosePedal\"/>", baselineNotation: ""),
        .init(name: "open-default", premise: "Original piano string cue legend: the plus, circle, and half-closed circle are authored manual string-damping signs. They do not introduce MIDI pedal, timbre, or body-motion events.", octave: "4", technical: "<open color=\"#FF0000\" placement=\"above\"/>", canonical: "<other-technical color=\"#FF0000\" placement=\"above\" smufl=\"brassMuteOpen\"/>", baselineNotation: ""),
        .init(name: "open-canonical", premise: "Original piano string cue legend: the plus, circle, and half-closed circle are authored manual string-damping signs. They do not introduce MIDI pedal, timbre, or body-motion events.", octave: "4", technical: "<open color=\"#FF0000\" placement=\"above\" smufl=\"guitarOpenPedal\"/>", canonical: "<other-technical color=\"#FF0000\" placement=\"above\" smufl=\"guitarOpenPedal\"/>", baselineNotation: ""),
        .init(name: "half-muted-default", premise: "Original piano string cue legend: the plus, circle, and half-closed circle are authored manual string-damping signs. They do not introduce MIDI pedal, timbre, or body-motion events.", octave: "4", technical: "<half-muted color=\"#FF0000\" placement=\"above\"/>", canonical: "<other-technical color=\"#FF0000\" placement=\"above\" smufl=\"brassMuteHalfClosed\"/>", baselineNotation: ""),
        .init(name: "half-muted-canonical", premise: "Original piano string cue legend: the plus, circle, and half-closed circle are authored manual string-damping signs. They do not introduce MIDI pedal, timbre, or body-motion events.", octave: "4", technical: "<half-muted color=\"#FF0000\" placement=\"above\" smufl=\"guitarHalfOpenPedal\"/>", canonical: "<other-technical color=\"#FF0000\" placement=\"above\" smufl=\"guitarHalfOpenPedal\"/>", baselineNotation: ""),
        .init(name: "open-string", premise: "Original inside-piano study: let the full C4 string ring open without touching a harmonic node; print the zero-shaped open-string sign. The zero is neither a keyboard finger nor a key number.", octave: "4", technical: "<open-string color=\"#FF0000\" placement=\"above\"/>", canonical: "<other-technical color=\"#FF0000\" placement=\"above\" smufl=\"fingering0\"/>", baselineNotation: "<notations><technical></technical></notations>"),
    ]
    static let template = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><@@ROOT@@ version=\"4.0\"><work><work-title>Original piano notation audit study</work-title></work><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>@@OPEN@@<attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>1</staves><clef><sign>G</sign><line>2</line></clef><staff-details><staff-lines>5</staff-lines></staff-details></attributes><direction><direction-type><words>@@PREMISE@@</words></direction-type></direction><note color=\"#0000FF\"><pitch><step>C</step><octave>@@OCTAVE@@</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff>@@NOTATIONS@@</note><note><rest/><duration>1</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>@@CLOSE@@</@@ROOT@@>"

    static func original(_ name: String, timewise: Bool, variant: String) -> String {
        let study = studies.first { $0.name == name }!
        let declaration = variant == "baseline" ? study.baselineNotation
            : "<notations><technical>" + (variant == "actual" ? study.technical : study.canonical) + "</technical></notations>"
        return template.replacingOccurrences(of: "@@ROOT@@", with: timewise ? "score-timewise" : "score-partwise")
            .replacingOccurrences(of: "@@OPEN@@", with: timewise ? "<measure number=\"1\"><part id=\"P1\">" : "<part id=\"P1\"><measure number=\"1\">")
            .replacingOccurrences(of: "@@CLOSE@@", with: timewise ? "</part></measure>" : "</measure></part>")
            .replacingOccurrences(of: "@@PREMISE@@", with: study.premise)
            .replacingOccurrences(of: "@@OCTAVE@@", with: study.octave)
            .replacingOccurrences(of: "@@NOTATIONS@@", with: declaration)
    }
}
