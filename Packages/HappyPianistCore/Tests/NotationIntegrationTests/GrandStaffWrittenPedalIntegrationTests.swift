import Foundation
import MusicCore
import ScorePerformance
import MusicXML
@testable import ScorePreparation
import Testing

@Test
func writtenSostenutoSurvivesIntoIndependentPerformanceControllerEvents() throws {
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
    <part id="P1"><measure number="1"><attributes><divisions>4</divisions><time><beats>3</beats><beat-type>4</beat-type></time></attributes>
    <direction><direction-type><pedal type="start" number="1" line="yes" sign="no"/></direction-type></direction>
    <direction><direction-type><pedal type="sostenuto" number="2" line="yes" sign="yes"/></direction-type></direction>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
    <direction><direction-type><pedal type="change" number="02" line="yes"/></direction-type></direction>
    <note><pitch><step>E</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
    <direction><direction-type><pedal type="stop" number="2" line="yes"/></direction-type></direction>
    <direction><direction-type><pedal type="stop" number="1" line="yes"/></direction-type></direction>
    <note><pitch><step>G</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>
    </measure></part></score-partwise>
    """
    let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: Data(xml.utf8))
    let plan = makeTestScorePerformancePlan(from: score)
    let q = ScoreTimebase.ticksPerQuarter
    let damper = plan.controllerEvents.filter { $0.controllerNumber == 64 }
    let sostenuto = plan.controllerEvents.filter { $0.controllerNumber == 66 }
    #expect(damper.map(\.tick) == [0, 2*q])
    #expect(damper.map(\.value) == [127, 0])
    #expect(sostenuto.map(\.tick) == [0, q, q, 2*q])
    #expect(sostenuto.map(\.value) == [127, 0, 127, 0])
    #expect(sostenuto.map(\.sourceDirectionID) == score.pedalEvents.filter { $0.controller == .sostenuto }.map { $0.sourceID.map(MusicXMLCoreMapping.directionID) })
}
