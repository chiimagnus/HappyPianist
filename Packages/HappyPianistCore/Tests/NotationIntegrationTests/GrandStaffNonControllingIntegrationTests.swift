import CryptoKit
import Foundation
import MusicCore
import MusicXML
@testable import PianoNotation
@testable import ScorePreparation
import Testing

private let nonControllingOriginal = ##"""
<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="4.0">
  <part-list>
    <score-part id="R"><part-name>Piano Right</part-name></score-part>
    <score-part id="L"><part-name>Piano Left</part-name></score-part>
  </part-list>
  <part id="R">
    <measure number="1">
      <attributes>
        <divisions>1</divisions>
        <time><beats>1</beats><beat-type>4</beat-type></time>
        <clef><sign>G</sign><line>2</line></clef>
      </attributes>
      <note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
    <measure number="1a" non-controlling="yes">
      <barline location="left"><bar-style color="#FF0000">heavy</bar-style></barline>
      <note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><type>quarter</type></note>
    </measure>
  </part>
  <part id="L">
    <measure number="1">
      <attributes>
        <divisions>1</divisions>
        <time><beats>2</beats><beat-type>4</beat-type></time>
        <clef><sign>F</sign><line>4</line></clef>
      </attributes>
      <note><pitch><step>C</step><octave>3</octave></pitch><duration>2</duration><type>half</type></note>
    </measure>
  </part>
</score-partwise>
"""## + "\n"

@MainActor
@Test
func writtenNonControllingBoundaryKeepsItsOwnStaffAndSharedEnd() async throws {
    try PianoNotationFont.register()
    let digest = SHA256.hash(data: Data(nonControllingOriginal.utf8))
        .map { String(format: "%02x", $0) }.joined()
    #expect(digest == "cb0118a93d04f48271d43cb4367479c3ef45628dd368ee7a5f46c9c96ba4b06b")

    // Both variants use real read/filter/.written/hand-router/project and
    // the existing native Canvas/paper helpers. Only written semantics differ.
    let actual = try await PartGroupSnapshot(xml: nonControllingOriginal,
        name: "noncontrolling-partwise", selectedPartIDs: ["R", "L"], expectedMembers: [])
    let control = try await PartGroupSnapshot(
        xml: nonControllingOriginal.replacingOccurrences(of: #" non-controlling="yes""#, with: ""),
        name: "noncontrolling-partwise-omitted", selectedPartIDs: ["R", "L"], expectedMembers: [])
    actual.compareSound(control)
    #expect(actual.value.measureSpans == control.value.measureSpans)
    #expect(actual.value.notationProjection.measureSpans == control.value.notationProjection.measureSpans)

    let source = actual.value.scoreContext.sourceScore
    let projection = actual.value.notationProjection
    let layout = actual.presentation.notationLayout
    let q = ScoreTimebase.ticksPerQuarter
    let right = source.measures.filter { $0.partID == "R" }
    let left = source.measures.filter { $0.partID == "L" }
    #expect(Set(actual.value.scoreContext.logicalInstrument.memberPartIDs) == ["R", "L"])
    #expect(right.map(\.sourceMeasureNumberToken) == ["1", "1a"])
    #expect(left.map(\.sourceMeasureNumberToken) == ["1"])
    #expect(right.map(\.sourceMeasureIndex) == [1, 2] && left.map(\.sourceMeasureIndex) == [1])
    #expect(right.map(\.occurrenceIndex) == [0, 1] && left.map(\.occurrenceIndex) == [0])
    #expect(right.map(\.startTick) == [0, q] && right.map(\.endTick) == [q, 2 * q])
    #expect(left.map(\.startTick) == [0] && left.map(\.endTick) == [2 * q])
    #expect(source.notes.filter { $0.partID == "R" }.map(\.tick) == [0, q])
    #expect(source.notes.filter { $0.partID == "L" }.map(\.tick) == [0])
    #expect(actual.value.performancePlan.noteEvents.count == 3)

    let rightLast = try #require(right.last)
    let leftLast = try #require(left.last)
    #expect(source.sourceMeasureAttributes[rightLast.sourceMeasureID]?
        .sourceValue(for: "non-controlling") == "yes")
    let upperStaffs = projection.staffLayout.staffNumbers(inPart: "R")
    let lowerStaffs = projection.staffLayout.staffNumbers(inPart: "L")
    try #require(upperStaffs.count == 1 && lowerStaffs.count == 1)
    let upperStaff = try #require(upperStaffs.first)
    let lowerStaff = try #require(lowerStaffs.first)
    let written = try #require(projection.writtenBarlines.first {
        $0.measureOccurrenceID == MusicXMLCoreMapping.measure(rightLast).occurrenceID
            && $0.location == .left && $0.style == .heavy && $0.color == 0xFFFF0000
    })
    let writtenSource = written.sourceLocation

    // Preserve diagnostics before failing a semantic assertion.
    if let evidence = try PartGroupOriginals.evidenceDirectory() {
        let record: [String: Any] = [
            "inputSHA256": digest,
            "writtenBoundarySource": String(describing: writtenSource),
            "notes": layout.items.map {
                ["id": $0.id, "tick": $0.tick, "x": $0.xPosition,
                 "source": String(describing: $0.sourceLocation)] as [String: Any]
            },
            "barlines": layout.barlines.map { boundary in
                ["id": boundary.id, "tick": boundary.tick, "x": boundary.xPosition,
                 "visible": boundary.appearance.isVisible,
                 "staffs": boundary.staffAnchors.map(\.staff),
                 "sources": boundary.staffAnchors.map { String(describing: $0.sourceLocation) }] as [String: Any]
            },
            "scrollRed": actual.scroll.red, "paperRed": actual.paperRed,
            "scrollSHA256": actual.scroll.hash, "paperSHA256": actual.paperHash
        ]
        try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys])
            .write(to: evidence.appendingPathComponent("noncontrolling-partwise-boundaries.json"))
    }

    let middle = layout.barlines.filter { $0.tick == written.tick }
    let red = try #require(middle.first {
        $0.appearance.layers.contains { $0.argb == 0xFFFF0000 }
    })
    #expect(red.staffAnchors.map(\.staff) == [upperStaff])
    #expect(red.staffAnchors.contains { $0.sourceLocation == writtenSource })
    #expect(!middle.contains {
        $0.appearance.isVisible && $0.staffAnchors.contains { $0.staff == lowerStaff }
    })

    let rightItems = layout.items.filter {
        $0.sourceLocation?.measure.sourceMeasureID.partID == "R"
    }.sorted { $0.tick < $1.tick }
    try #require(rightItems.count == 2)
    #expect(rightItems[0].xPosition < red.xPosition && red.xPosition < rightItems[1].xPosition)

    let upperEnd = try #require(layout.barlines.first { boundary in
        boundary.tick == rightLast.endTick && boundary.staffAnchors.contains {
            $0.staff == upperStaff && $0.sourceLocation?.measure == MusicXMLCoreMapping.measure(rightLast).occurrenceID
        }
    })
    let lowerEnd = try #require(layout.barlines.first { boundary in
        boundary.tick == leftLast.endTick && boundary.staffAnchors.contains {
            $0.staff == lowerStaff && $0.sourceLocation?.measure == MusicXMLCoreMapping.measure(leftLast).occurrenceID
        }
    })
    #expect(abs(upperEnd.xPosition - lowerEnd.xPosition) < 1e-12)
    #expect(red.xPosition < lowerEnd.xPosition)
    #expect(rightItems[1].xPosition < upperEnd.xPosition)
    #expect(actual.scroll.red > 0 && actual.paperRed > 0)
    print("NONCONTROLLING_BOUNDARY|middle=\(red.xPosition)|upperEnd=\(upperEnd.xPosition)|lowerEnd=\(lowerEnd.xPosition)|scrollRed=\(actual.scroll.red)|paperRed=\(actual.paperRed)")
}
