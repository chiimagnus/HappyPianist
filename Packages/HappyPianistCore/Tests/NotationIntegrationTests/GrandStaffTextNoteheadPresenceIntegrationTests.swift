import CoreGraphics
import Foundation
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

// P1 reference: 2ec752109dacd86a7e4b4a5386582fa19bf431f0.
// TextNoteheadInk source is byte-identical to the independently reviewed P1 source.
// GrandStaffWrittenTextInk lines 100–120: unknown/empty and center/middle
// use the same measured path, advance, and rotation anchor for a single "F".
// GrandStaffTextNoteheadInk lines 100–105: any raw halign/justify/valign
// declaration selects the measured bounding-box branch, including empty strings.
// The valid center/middle controls therefore supply a P1-equivalent real geometry;
// This test consumes both real implementations without hardcoded measured coordinates.
struct GrandStaffTextNoteheadPresenceIntegrationTests {
    private enum Axis: String, CaseIterable {
        case halign, justify, valign

        var validToken: String { self == .valign ? "middle" : "center" }
        var nativeField: MusicXMLStyle.Field {
            switch self {
            case .halign: .horizontalAlignment
            case .justify: .justification
            case .valign: .verticalAlignment
            }
        }
        var coreField: ScoreWrittenStyle.Field {
            switch self {
            case .halign: .horizontalAlignment
            case .justify: .justification
            case .valign: .verticalAlignment
            }
        }
    }

    private struct Observation {
        let native: MusicXMLNoteheadTextRun
        let run: ScoreNoteheadTextRun
        let shaped: GrandStaffWrittenTextInk
        let head: GrandStaffTextNoteheadInk
        var box: CGRect { head.runs[0].path.cgPath.boundingBoxOfPath }
    }

    @Test func p2BoundaryTextNoteheadPresenceKeepsP1BoundingBoxPlacement() throws {
        // Preserve the original 18 comparisons and append 6 at −37°: 24 total.
        // Omitted and valid controls are measured independently for each axis/rotation.
        for axis in Axis.allCases {
            for rotation in [0, 90, 37, -37] {
                let omitted = try observe(axis, token: nil, rotation: rotation)
                let valid = try observe(axis, token: axis.validToken, rotation: rotation)
                let context = "axis=\(axis.rawValue) rotation=\(rotation)"
                try #require(!omitted.native.style.declaredFields.contains(axis.nativeField), Comment(rawValue: context))
                try #require(!omitted.run.style.declaredFields.contains(axis.coreField), Comment(rawValue: context))
                try #require(valid.native.style.declaredFields.contains(axis.nativeField), Comment(rawValue: context))
                try #require(valid.run.style.declaredFields.contains(axis.coreField), Comment(rawValue: context))
                switch axis {
                case .halign:
                    try #require(valid.native.style.horizontalAlignment == .center && valid.run.style.horizontalAlignment == .center)
                case .justify:
                    try #require(valid.native.style.justification == .center && valid.run.style.justification == .center)
                case .valign:
                    try #require(valid.native.style.verticalAlignment == .middle && valid.run.style.verticalAlignment == .middle)
                }
                // Isolate the notehead consumer from the separately repaired written-text policy.
                try #require(omitted.shaped == valid.shaped, Comment(rawValue: context + " lower shaped path/anchor must match"))
                let shapeBox = omitted.shaped.path.boundingBoxOfPath
                let anchor = omitted.shaped.alignmentPoint
                let center = axis == .valign ? shapeBox.midY : shapeBox.midX
                let pivot = axis == .valign ? anchor.y : anchor.x
                print("P2_TEXT_NOTEHEAD_CONTROL \(context) rotatedBoxCenter=\(center) retainedAnchor=\(pivot) finalMissing=\(omitted.box) finalValid=\(valid.box)")
                // A non-symmetric glyph can remain centered on one projected axis.
                // Record sensitivity without stopping the other axes or behavior checks.
                let relevantAxisSensitive = !close(center, pivot)
                let finalGeometrySensitive = !sameBounds(omitted.box, valid.box)
                print("P2_TEXT_NOTEHEAD_SENSITIVITY \(context) shapeDX=\(shapeBox.midX - anchor.x) shapeDY=\(shapeBox.midY - anchor.y) relevantAxisSensitive=\(relevantAxisSensitive) finalGeometrySensitive=\(finalGeometrySensitive)")
                if rotation == 0 || rotation == 90 {
                    // Axis-aligned rotations should hide this candidate except roundoff.
                    #expect(close(center, pivot), Comment(rawValue: context + " aligned-angle control"))
                    #expect(sameBounds(omitted.box, valid.box), Comment(rawValue: context + " aligned-angle final geometry control"))
                }
                for token in ["unknown", ""] {
                    let actual = try observe(axis, token: token, rotation: rotation)
                    let label = context + " token=" + (token.isEmpty ? "<empty>" : token)
                    try #require(actual.native.style.declaredFields.contains(axis.nativeField), Comment(rawValue: label))
                    try #require(actual.run.style.declaredFields.contains(axis.coreField), Comment(rawValue: label))
                    try #require(actual.native.style.horizontalAlignment == nil && actual.native.style.justification == nil && actual.native.style.verticalAlignment == nil)
                    try #require(actual.run.style.horizontalAlignment == nil && actual.run.style.justification == nil && actual.run.style.verticalAlignment == nil)
                    try #require(actual.shaped == valid.shaped, Comment(rawValue: label + " identical lower path/advance/anchor is a precondition"))
                    #expect(actual.head.body == valid.head.body, Comment(rawValue: label + " same fitted body"))
                    #expect(actual.head.runs[0].argb == valid.head.runs[0].argb)
                    print("P2_TEXT_NOTEHEAD_PRESENCE \(label) dx=\(actual.box.midX - valid.box.midX) dy=\(actual.box.midY - valid.box.midY) actual=\(actual.box) expectedP1=\(valid.box)")
                    #expect(sameBounds(actual.box, valid.box), Comment(rawValue: label + " P1 declared-token placement must equal the valid center/middle control"))
                }
            }
        }
    }

    private func observe(_ axis: Axis, token: String?, rotation: Int) throws -> Observation {
        let declaration = token.map { " \(axis.rawValue)=\"\($0)\"" } ?? ""
        let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notehead>normal</notehead>
        <notehead-text><display-text font-family="Helvetica" rotation="\(rotation)"\(declaration)>F</display-text></notehead-text>
        </note></measure></part></score-partwise>
        """
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
        try #require(score.notes.count == 1)
        let note = try #require(score.notes.first)
        try #require(note.appearance.noteheadTextRuns.count == 1)
        let native = try #require(note.appearance.noteheadTextRuns.first)
        let appearance = MusicXMLCoreMapping.noteAppearance(note.appearance)
        try #require(appearance.noteheadTextRuns.count == 1)
        let run = try #require(appearance.noteheadTextRuns.first)
        try #require(native.kind == .displayText && run.kind == .displayText && native.text == "F" && run.text == "F")
        try #require(native.style.rotation == Double(rotation) && run.style.rotation == Double(rotation))
        let metrics = GrandStaffEngravingMetrics()
        let shaped = GrandStaffWrittenTextInk.measure(run.text, attributes: run.style, metrics: metrics)
        try #require(!shaped.path.isEmpty)
        let head = try #require(GrandStaffTextNoteheadInk.make(base: .glyph(.noteheadBlack), source: [run],
            metrics: metrics, staffStep: 0, noteSize: .full))
        try #require(!head.body.isEmpty)
        try #require(head.runs.count == 1 && !head.runs[0].path.isEmpty)
        return .init(native: native, run: run, shaped: shaped, head: head)
    }

    // Only scale-relative floating arithmetic roundoff is ignored. No image threshold,
    // golden, fitted coordinate, or observed offset is encoded in this predicate.
    private func close(_ a: CGFloat, _ b: CGFloat) -> Bool {
        guard a.isFinite && b.isFinite else { return false }
        return abs(a - b) <= 128 * CGFloat.ulpOfOne * max(1, max(abs(a), abs(b)))
    }

    private func sameBounds(_ a: CGRect, _ b: CGRect) -> Bool {
        close(a.minX, b.minX) && close(a.maxX, b.maxX)
            && close(a.minY, b.minY) && close(a.maxY, b.maxY)
    }
}
