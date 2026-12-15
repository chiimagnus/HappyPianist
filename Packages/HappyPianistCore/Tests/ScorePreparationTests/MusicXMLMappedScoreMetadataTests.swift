import Foundation
import MusicCore
import MusicXML
@testable import ScorePreparation
import Testing
import ZIPFoundation

struct MusicXMLMappedScoreMetadataTests {
    @Test(arguments: [false, true], [false, true])
    func mappedReadsDocumentHeaderAcrossScoreLayoutsAndContainers(timewise: Bool, compressed: Bool) throws {
        let score = try parse(
            header: """
            <work><work-title>  Œuvres &amp; Études  </work-title></work>
            <movement-title>第 1 <![CDATA[乐章 <慢板>]]></movement-title>
            <identification>
              <creator type="composer"> Erik Satie </creator>
              <creator type="lyricist">Not the composer</creator>
              <creator type=" composer ">李 &amp; 王</creator>
              <creator>Unspecified role</creator>
            </identification>
            """,
            timewise: timewise, compressed: compressed,
            partMetadata: "<identification><creator type=\"composer\">Part-only credit</creator></identification>"
        )
        #expect(score.workTitle == "Œuvres & Études")
        #expect(score.movementTitle == "第 1 乐章 <慢板>")
        #expect(score.composers == ["Erik Satie", "李 & 王"])
        #expect(score.notes.count == 1)
        #expect(score.notes.first?.pianoMIDINote == 60)
        #expect(score.wordsEvents.first?.text == "dolce & legato")
    }

    @Test(arguments: [false, true])
    func mappedAbsentAndEmptyMetadataRemainAbsentWithoutChangingMusic(timewise: Bool) throws {
        let plain = try parse(header: "", timewise: timewise)
        let empty = try parse(
            header: """
            <work><work-title> \n </work-title></work>
            <movement-title> \n </movement-title>
            <identification><creator type="composer"> \n </creator><creator type="arranger">A</creator></identification>
            """,
            timewise: timewise
        )
        for score in [plain, empty] {
            #expect(score.workTitle == nil)
            #expect(score.movementTitle == nil)
            #expect(score.composers.isEmpty)
        }
        let plainProjection = try ScoreNotationProjection(sourceScore: plain)
            .associatingPerformance(plan: typedMappingPlan(plain), sourceScore: plain, performedScore: plain)
        let emptyProjection = try ScoreNotationProjection(sourceScore: empty)
            .associatingPerformance(plan: typedMappingPlan(empty), sourceScore: empty, performedScore: empty)
        let plainPaths = [[1, 0, 3], [1, 0, 2, 0, 0], [1, 0, 1], [1, 0, 4]]
        let insertedPaths = [[4, 0, 3], [4, 0, 2, 0, 0], [4, 0, 1], [4, 0, 4]]
        #expect(plainProjection.sourceNotes.map { $0.sourceLocation?.elementPath } == [plainPaths[0]].map(Optional.some))
        #expect(emptyProjection.sourceNotes.map { $0.sourceLocation?.elementPath } == [insertedPaths[0]].map(Optional.some))
        #expect(plainProjection.performedOccurrences.map { $0.sourceLocation?.elementPath } == [plainPaths[0]].map(Optional.some))
        #expect(emptyProjection.performedOccurrences.map { $0.sourceLocation?.elementPath } == [insertedPaths[0]].map(Optional.some))
        #expect(plainProjection.marks.map { $0.sourceLocation?.elementPath } == Array(plainPaths.dropFirst()).map(Optional.some))
        #expect(emptyProjection.marks.map { $0.sourceLocation?.elementPath } == Array(insertedPaths.dropFirst()).map(Optional.some))
        #expect(plainProjection.writtenBarlines.map(\.sourceElementPath) == Array(plainPaths.suffix(2)).map(Optional.some))
        #expect(emptyProjection.writtenBarlines.map(\.sourceElementPath) == Array(insertedPaths.suffix(2)).map(Optional.some))
        func afterHeaderInsertion(_ source: ScoreSourceLocation?) throws -> ScoreSourceLocation {
            let owner = try #require(source)
            let path = try #require(owner.elementPath)
            let index = try #require(plainPaths.firstIndex(of: path))
            return .init(measure: owner.measure, elementPath: insertedPaths[index])
        }
        let expectedNotes = try plainProjection.sourceNotes.map { note in
            ScoreNotationProjection.SourceNote(id: note.id, chordID: note.chordID,
                writtenOnTick: note.writtenOnTick, writtenDurationTicks: note.writtenDurationTicks,
                writtenPitch: note.writtenPitch, unpitched: note.unpitched, writtenRhythm: note.writtenRhythm,
                noteheadToken: note.noteheadToken, appearance: note.appearance, isRest: note.isRest,
                isMeasureRest: note.isMeasureRest, isPrintObjectVisible: note.isPrintObjectVisible,
                staff: note.staff, voice: note.voice, voiceToken: note.voiceToken,
                isGrace: note.isGrace, isCue: note.isCue, graceSlash: note.graceSlash,
                stem: note.stem, beams: note.beams, articulations: note.articulations,
                tuplets: note.tuplets, arpeggiates: note.arpeggiates,
                performanceNotations: note.performanceNotations, fingerings: note.fingerings,
                keySignature: note.keySignature, meter: note.meter, clef: note.clef,
                transpose: note.transpose, octaveShifts: note.octaveShifts,
                sourceLocation: try afterHeaderInsertion(note.sourceLocation))
        }
        let expectedOccurrences = try plainProjection.performedOccurrences.map { occurrence in
            ScoreNotationProjection.PerformedOccurrence(id: occurrence.id,
                sourceNoteID: occurrence.sourceNoteID, performanceEventIDs: occurrence.performanceEventIDs,
                writtenOnTick: occurrence.writtenOnTick, handAssignment: occurrence.handAssignment,
                sourceLocation: try afterHeaderInsertion(occurrence.sourceLocation))
        }
        let expectedMarks = try plainProjection.marks.map { mark in
            var expected = mark
            expected.sourceLocation = try afterHeaderInsertion(mark.sourceLocation)
            return expected
        }
        let expectedBarlines = try plainProjection.writtenBarlines.map { barline in
            ScoreWrittenBarline(measureOccurrenceID: barline.measureOccurrenceID,
                sourceOrdinal: barline.sourceOrdinal, tick: barline.tick, staff: barline.staff,
                location: barline.location, style: barline.style, hasExplicitStyle: barline.hasExplicitStyle,
                color: barline.color, repeatDirection: barline.repeatDirection, repeatWing: barline.repeatWing,
                editorial: barline.editorial,
                sourceElementPath: try afterHeaderInsertion(barline.sourceLocation).elementPath)
        }
        let expectedProjection = ScoreNotationProjection(sourceNotes: expectedNotes,
            performedOccurrences: expectedOccurrences, marks: expectedMarks,
            wedgeEndpoints: plainProjection.wedgeEndpoints, wedgePairing: plainProjection.wedgePairing,
            nonArpeggiatePairing: plainProjection.nonArpeggiatePairing,
            curveSpans: plainProjection.curvePairing.spans,
            invalidCurveEndpoints: plainProjection.curvePairing.invalidEndpoints,
            doubleTremoloSpans: plainProjection.doubleTremoloPairing.spans,
            invalidDoubleTremoloEndpoints: plainProjection.doubleTremoloPairing.invalidEndpoints,
            noteLineSpans: plainProjection.noteLinePairing.spans,
            invalidNoteLineEndpoints: plainProjection.noteLinePairing.invalidEndpoints,
            unresolvedBarlineContinuations: plainProjection.noteLinePairing.unresolvedBarlineContinuations,
            directionLinePairing: plainProjection.directionLinePairing, writtenBarlines: expectedBarlines,
            endingPairing: plainProjection.endingPairing, measureStyleSpans: plainProjection.measureStyleSpans,
            staffLayout: plainProjection.staffLayout, printLayout: plainProjection.printLayout,
            performedBarlineContinuations: plainProjection.noteLinePairing.occurrences.flatMap(\.barlineVisits)
                + plainProjection.noteLinePairing.unpairedBarlineVisits,
            attributeChanges: plainProjection.attributeChanges, fallbacks: plainProjection.fallbacks,
            measureSpans: plainProjection.measureSpans)
        #expect(emptyProjection.sourceNotes == expectedNotes)
        #expect(emptyProjection == expectedProjection)
        #expect(typedMappingPlan(empty) == typedMappingPlan(plain))
        #expect(empty.wordsEvents == plain.wordsEvents)
        #expect(empty.measures.map(MusicXMLCoreMapping.measure) == plain.measures.map(MusicXMLCoreMapping.measure))
    }

    @Test(arguments: [false, true], [false, true])
    func mappedRootDetectionHandlesLongHeadersAndDeclaredEncoding(timewise: Bool, compressed: Bool) throws {
        for prefix in ["", "x", "xx"] {
            let title = prefix + String(repeating: "练", count: 1000)
            let score = try parse(
                header: "<work><work-title>\(title)</work-title></work>",
                timewise: timewise, compressed: compressed
            )
            #expect(score.workTitle == title)
            #expect(score.notes.first?.pianoMIDINote == 60)
        }
        for encoding in [String.Encoding.utf8, .utf16] {
            let score = try parse(
                header: "<work><work-title>前奏曲</work-title></work>",
                timewise: timewise, compressed: compressed,
                prolog: "<!-- <score-partwise/><score-timewise/>" + String(repeating: "x", count: 2100) + "-->",
                encoding: encoding
            )
            #expect(score.workTitle == "前奏曲")
            #expect(score.notes.first?.pianoMIDINote == 60)
            #expect(score.wordsEvents.first?.text == "dolce & legato")
        }
    }
    private func parse(
        header: String,
        timewise: Bool = false,
        compressed: Bool = false,
        partMetadata: String = "",
        prolog: String = "",
        encoding: String.Encoding = .utf8
    ) throws -> MusicXMLScore {
        let contents = """
        <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
        <barline location="left"><repeat direction="forward"/></barline>
        <direction><direction-type><words><![CDATA[dolce & legato]]></words></direction-type></direction>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        <barline location="right"><repeat direction="backward" times="2"/></barline>
        """
        let body = timewise
            ? "<measure number=\"1\"><part id=\"P1\">\(contents)</part></measure>"
            : "<part id=\"P1\"><measure number=\"1\">\(contents)</measure></part>"
        let root = timewise ? "score-timewise" : "score-partwise"
        let xml = """
        <?xml version="1.0" encoding="\(encoding == .utf16 ? "UTF-16" : "UTF-8")"?>
        \(prolog)<\(root) version="4.0">\(header)
        <part-list><score-part id="P1">\(partMetadata)<part-name>Piano</part-name></score-part></part-list>
        \(body)</\(root)>
        """
        let data = try #require(xml.data(using: encoding))
        guard compressed else { return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data) }
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "MusicXMLScoreMetadataTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory.appending(path: "META-INF"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let container = "<container><rootfiles><rootfile full-path=\"score.xml\"/></rootfiles></container>"
        try Data(container.utf8).write(to: directory.appending(path: "META-INF/container.xml"))
        try data.write(to: directory.appending(path: "score.xml"))
        let url = directory.appending(path: "header.mxl")
        let archive = try Archive(url: url, accessMode: .create)
        try archive.addEntry(with: "META-INF/container.xml", relativeTo: directory, compressionMethod: .deflate)
        try archive.addEntry(with: "score.xml", relativeTo: directory, compressionMethod: .deflate)
        return try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(fileURL: url)
    }
}
