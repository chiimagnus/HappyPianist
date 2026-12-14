import CryptoKit
import Foundation
import MusicXML
import Synchronization
import Testing

// Public semantic tests: also copied verbatim to the isolated consumer.
private func precisionXML(_ body: String, divisions: String = "1", timewise: Bool = false, prefix: Bool = false) -> Data {
    let header = "<part-list><score-part id=\"FL\"><part-name>Flute</part-name></score-part></part-list>"
    let contents = "<foreign/><attributes><divisions>\(divisions)</divisions></attributes>" + body
    let xml = timewise
        ? "<score-timewise>\(header)<measure number=\"pickup-A\"><part id=\"FL\">\(contents)</part></measure></score-timewise>"
        : "<score-partwise>\(header)<part id=\"FL\"><measure number=\"pickup-A\">\(contents)</measure></part></score-partwise>"
    let final: String
    if prefix {
        final = xml.replacingOccurrences(of: "<([/]?)([A-Za-z][A-Za-z0-9-]*)", with: "<$1m:$2", options: .regularExpression)
            .replacingOccurrences(of: timewise ? "<m:score-timewise>" : "<m:score-partwise>",
                                  with: timewise ? "<m:score-timewise xmlns:m=\"urn:musicxml\">" : "<m:score-partwise xmlns:m=\"urn:musicxml\">")
    } else { final = xml }
    return Data(final.utf8)
}

@Test(arguments: [false, true], [false, true])
func publicExactSourceQuantitiesSurvivePrefixTimewiseAndStructuralVisits(timewise: Bool, prefix: Bool) throws {
    let data = precisionXML("""
    <note attack="1.2500" release="-0.5000" dynamics="82.375"><pitch><step>F</step><alter>+0.3750</alter><octave>9</octave></pitch>
    <duration>0003</duration><voice>solo</voice><type>eighth</type><dot/><dot/>
    <time-modification><actual-notes>05</actual-notes><normal-notes>04</normal-notes><normal-type>quarter</normal-type><normal-dot/></time-modification>
    <staff>3</staff></note><barline><repeat direction="backward"/></barline>
    """, divisions: "0007", timewise: timewise, prefix: prefix)
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    if prefix && !timewise {
        // Frozen legacy boundary: fully prefixed partwise remains unrecognized.
        // The timewise normalization path below retains its existing support.
        #expect(score.notes.isEmpty && score.partMetadata.isEmpty && score.timeDeclarations.isEmpty)
        #expect(score.source?.originalData == data && score.source?.root == .partwise)
        return
    }
    let note = try #require(score.notes.first)
    let rhythm = try #require(note.writtenRhythm)
    #expect(score.source?.originalData == data && score.source?.scoreXMLData == data)
    #expect(score.source?.root == (timewise ? .timewise : .partwise))
    #expect(note.writtenPitch?.step == "F" && note.writtenPitch?.octave == 9 && note.writtenPitch?.alter == 0.375)
    #expect(note.writtenPitch?.alterToken == "+0.3750")
    #expect(rhythm.duration.units == 3 && rhythm.duration.lexicalValue == "0003")
    #expect(rhythm.duration.divisions.unitsPerQuarter == 7 && rhythm.duration.divisions.lexicalValue == "0007")
    #expect(note.durationTicks == 1646)
    #expect(note.attackTicks == 685)
    #expect(note.releaseTicks == -274)
    #expect(note.performance.attack?.quantity.units == 1.25 && note.performance.attack?.quantity.lexicalValue == "1.2500")
    #expect(note.performance.release?.quantity.units == -0.5 && note.performance.release?.quantity.lexicalValue == "-0.5000")
    #expect(note.performance.dynamics?.value == 82.375 && note.performance.dynamics?.lexicalValue == "82.375")
    #expect(rhythm.noteType == .eighth && rhythm.dotCount == 2)
    #expect(rhythm.timeModification?.actualNotes == 5 && rhythm.timeModification?.actualNotesToken == "05")
    #expect(rhythm.timeModification?.normalNotes == 4 && rhythm.timeModification?.normalNotesToken == "04")
    #expect(rhythm.timeModification?.normalType == .quarter && rhythm.timeModification?.normalDotCount == 1)
    #expect(note.voice == nil && note.voiceToken == "solo" && note.staff == 3)
    #expect(note.sourceID == .init(partID: "FL", sourceMeasureIndex: 1, sourceMeasureNumberToken: "pickup-A", staff: 3, voice: nil, sourceOrdinal: 0))
    #expect(note.sourceReference == .init(originalElementPath: [1, 0, 2], partwiseElementPath: [1, 0, 2]))
    #expect(score.timeDeclarations.map(\.kind) == [.divisions, .noteDuration])
    #expect(score.timeDeclarations.last?.integerValue == 3 && score.timeDeclarations.last?.projectedTicks == 1646)
    let repeated = MusicXMLStructureExpander().expandStructureIfPossible(score: score, primaryPartID: "FL")
    #expect(repeated.didExpand && repeated.score.notes.count == 2)
    #expect(repeated.score.notes.map(\.sourceReference) == [note.sourceReference, note.sourceReference])
    #expect(repeated.score.notes.map(\.writtenRhythm) == [rhythm, rhythm])
    #expect(repeated.score.notes.map(\.performance) == [note.performance, note.performance])
}

@Test(arguments: [false, true])
func publicSourceReferencesRemainStableAcrossLaterElements(timewise: Bool) throws {
    let first = """
    <attributes><divisions>2</divisions><staves>2</staves></attributes>
    <note attack="1" release="-1"><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><type>quarter</type></note>
    <direction><direction-type><words><![CDATA[Later <words>]]></words></direction-type></direction>
    <barline><bar-style>light-heavy</bar-style></barline>
    """
    let last = "<foreign><nested/></foreign><note><rest/><duration>2</duration><type>quarter</type></note>"
    let header = "<part-list><score-part id=\"FL\"><part-name>Flute</part-name></score-part></part-list>"
    let body = timewise
        ? "<measure number=\"1\"><part id=\"FL\">\(first)</part></measure><measure number=\"2\"><part id=\"FL\">\(last)</part></measure>"
        : "<part id=\"FL\"><measure number=\"1\">\(first)</measure><measure number=\"2\">\(last)</measure></part>"
    let root = timewise ? "score-timewise" : "score-partwise"
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data("<\(root)>\(header)\(body)</\(root)>".utf8))
    let firstNote = MusicXMLSourceReference(originalElementPath: [1, 0, 1], partwiseElementPath: [1, 0, 1])
    let lastNote = MusicXMLSourceReference(
        originalElementPath: timewise ? [2, 0, 1] : [1, 1, 1], partwiseElementPath: [1, 1, 1])
    let divisions = MusicXMLSourceReference(originalElementPath: [1, 0, 0, 0], partwiseElementPath: [1, 0, 0, 0])
    let firstDuration = MusicXMLSourceReference(originalElementPath: [1, 0, 1, 1], partwiseElementPath: [1, 0, 1, 1])
    let lastDuration = MusicXMLSourceReference(
        originalElementPath: timewise ? [2, 0, 1, 1] : [1, 1, 1, 1], partwiseElementPath: [1, 1, 1, 1])

    #expect(score.notes.map(\.sourceReference) == [firstNote, lastNote])
    #expect(score.notes.first?.performance.attack?.quantity.sourceReference == firstNote)
    #expect(score.notes.first?.performance.release?.quantity.sourceReference == firstNote)
    #expect(score.notes.map { $0.writtenRhythm?.duration.sourceReference } == [firstDuration, lastDuration])
    #expect(score.notes.allSatisfy { $0.writtenRhythm?.duration.divisions.sourceReference == divisions })
    #expect(score.timeDeclarations.map(\.sourceReference) == [divisions, firstDuration, lastDuration])
    #expect(score.measures.map(\.sourceReference) == [
        MusicXMLSourceReference(originalElementPath: timewise ? [1] : [1, 0], partwiseElementPath: [1, 0]),
        MusicXMLSourceReference(originalElementPath: timewise ? [2] : [1, 1], partwiseElementPath: [1, 1])
    ])
    #expect(score.writtenAttributes.map(\.sourceReference) == [
        MusicXMLSourceReference(originalElementPath: [1, 0, 0, 1], partwiseElementPath: [1, 0, 0, 1])
    ])
    #expect(score.writtenDirections.map(\.sourceReference) == [
        MusicXMLSourceReference(originalElementPath: [1, 0, 2, 0, 0], partwiseElementPath: [1, 0, 2, 0, 0])
    ])
    #expect(score.wordsEvents.first?.text == "Later <words>")
    #expect(score.writtenBarlines.map(\.sourceReference) == [
        MusicXMLSourceReference(originalElementPath: [1, 0, 3], partwiseElementPath: [1, 0, 3])
    ])
}

@Test func publicGraceDurationPresenceIsIndependentOfQuantizedDuration() throws {
    let cases: [(String?, Int?, Bool, Bool)] = [(nil, nil, false, false), ("", nil, true, false),
        ("bad", nil, true, false), ("1", 1, true, true), ("0", 0, true, true), ("-1", -1, true, false)]
    for (token, units, presence, explicit) in cases {
        let duration = token.map { "<duration>\($0)</duration>" } ?? ""
        let score = try MusicXMLParser(ticksPerQuarter: 1).parse(data: precisionXML("""
        <note><grace slash="yes" steal-time-previous="12.75" steal-time-following="7.125" make-time="0.125"/>
        <pitch><step>C</step><octave>4</octave></pitch>\(duration)<type>16th</type></note>
        """, divisions: "1000000"))
        let note = try #require(score.notes.first)
        #expect(note.isGrace && note.durationTicks == 0)
        #expect(note.hasExplicitDuration == explicit, "duration token: \\(token ?? \"<absent>\")")
        #expect(note.writtenRhythm?.duration.units == units && note.writtenRhythm?.duration.lexicalValue == token)
        #expect(note.writtenRhythm?.duration.isPresent == presence)
        #expect(note.performance.grace?.slash == true)
        #expect(note.performance.grace?.stealTimePrevious?.value == 12.75)
        #expect(note.performance.grace?.stealTimeFollowing?.value == 7.125)
        #expect(note.performance.grace?.makeTime?.quantity.units == 0.125)
        #expect(note.performance.grace?.makeTime?.quantity.lexicalValue == "0.125")
        #expect(note.performance.grace?.makeTime?.ticks == 0)
    }
    let q = MusicXMLDecimalQuantity(units: 0, divisions: .init(unitsPerQuarter: 1))
    #expect(q.isPresent && q.lexicalValue == nil)
    let rhythm = MusicXMLRhythm(noteType: .quarter, dotCount: 0,
        duration: .init(units: 1, divisions: .init(unitsPerQuarter: 1)))
    let note = MusicXMLNoteEvent(partID: "FL", measureNumber: 1, tick: 0, durationTicks: 1,
        writtenRhythm: rhythm, isRest: false, isChord: false, staff: nil, voice: nil)
    #expect(note.hasExplicitDuration && note.writtenRhythm?.duration.isPresent == true)
}

@Test func publicEveryRecognizedNoteKeepsTieTimeOnlyPresenceAndStableSourceOrdinal() throws {
    let bodies = [
        "<rest/><duration>1</duration>",
        "<unpitched><display-step>C</display-step><display-octave>4</display-octave></unpitched><duration>1</duration>",
        "<pitch><step>H</step><octave>99</octave></pitch><duration>1</duration>",
        "<grace/><pitch><step>D</step><octave>4</octave></pitch>",
        "<pitch><step>F</step><alter>0.125</alter><octave>-4</octave></pitch><duration>1</duration>"
    ]
    for token: String? in [nil, "", " ", "1,2", "unknown"] {
        let attr = token.map { " time-only=\"\($0)\"" } ?? ""
        let notes = bodies.map { "<note>\($0)<type>quarter</type><tie type=\"start\"\(attr)/><notations><tied type=\"start\"\(attr)/></notations></note>" }.joined(separator: "<foreign/>")
        let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: precisionXML(notes))
        #expect(score.notes.count == 5)
        #expect(score.notes.compactMap(\.sourceID?.sourceOrdinal) == Array(0..<5))
        #expect(score.notes[0].isRest && score.notes[1].writtenPitch == nil && score.notes[3].isGrace)
        #expect(score.notes[2].writtenPitch?.step == "H" && score.notes[4].writtenPitch?.alter == 0.125)
        for note in score.notes {
            #expect(note.ties.map(\.timeOnly) == [token, token])
            #expect(note.ties.allSatisfy { $0.hasTimeOnly == (token != nil) })
            #expect(note.ties.map(\.sourceElement) == [.sound, .notation])
            #expect(note.ties.map(\.isPrintObjectVisible) == [false, true])
            #expect(note.ties.map(\.sourceID?.sourceOrdinal) == [0, 1])
        }
        #expect(score.filtering(toPartIDs: []).notes.isEmpty)
        #expect(score.filtering(toPartIDs: ["FL"]).notes == score.notes)
    }
}

@Test func publicWrittenAndPlaybackCurveRolesKeepTheirSeparateLexicalContracts() throws {
    for token: String? in [nil, "", " ", "start", " stop ", "START", "Continue", "let-ring", "unknown"] {
        for number: String? in [nil, "", " ", "01", " 16 ", "0", "17", "group-A"] {
            let typeAttr = token.map { "type=\"\($0)\"" } ?? ""
            let numberAttr = number.map { "number=\"\($0)\"" } ?? ""
            let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: precisionXML("""
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
            <notations><tied \(typeAttr) \(numberAttr)/><slur \(typeAttr) \(numberAttr)/></notations></note>
            """))
            let note = try #require(score.notes.first)
            let tie = try #require(note.ties.first)
            let slur = try #require(note.slurs.first)
            let trimmed = token?.trimmingCharacters(in: .whitespacesAndNewlines)
            let expected = trimmed.flatMap(MusicXMLCurveRole.init(rawValue:))
            let expectedPlayback = trimmed.flatMap { MusicXMLPlaybackCurveRole(rawValue: $0.lowercased()) }
            let n = number?.trimmingCharacters(in: .whitespacesAndNewlines)
            let matching = (n?.isEmpty == false ? n : nil) ?? "1"
            #expect(tie.role == expected && slur.role == expected)
            #expect(tie.playbackRole == expectedPlayback && slur.playbackRole == expectedPlayback)
            #expect(tie.matchingNumber == matching && slur.matchingNumber == matching)
            #expect(tie.numberLevel.rawValue == number && slur.numberLevel.rawValue == number)
            #expect(tie.numberLevel.isPresent == (number != nil))
        }
    }
}

@Test func publicQuantizationRetainsTheThreeEstablishedOperationOrders() throws {
    let data = precisionXML("<note attack=\"1\" release=\"-1\"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>", divisions: "2")
    let score = try MusicXMLParser(ticksPerQuarter: 1).parse(data: data)
    #expect(score.notes.first?.durationTicks == 1)
    #expect(score.notes.first?.attackTicks == 0 && score.notes.first?.releaseTicks == 0)
    let offset = MusicXMLDirectionOffsetResolver(ticksPerQuarter: 1)
    #expect(offset.offsetTicks(rawDivisions: 1, divisions: 2) == 1)
    #expect(offset.offsetTicks(rawDivisions: -1, divisions: 2) == -1)
    #expect(offset.offsetTicks(rawDivisions: .infinity, divisions: 1) == nil)
    #expect(offset.absoluteTick(directionStartTick: Int.max, offsetTicks: 1) == Int.max)
    #expect(offset.absoluteTick(directionStartTick: Int.min, offsetTicks: -1) == 0)
}

@Test func publicNumericLimitsProduceTypedFailuresAndNeverPartialDocuments() throws {
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>"
    for ticks in [0, -1, Int.min] {
        #expect(throws: MusicXMLParserError.invalidTicksPerQuarter(ticks)) {
            try MusicXMLParser(ticksPerQuarter: ticks).parse(data: precisionXML(note))
        }
    }
    let extremeResolution = try MusicXMLParser(ticksPerQuarter: Int.max).parse(data: precisionXML(note, divisions: String(Int.max)))
    #expect(extremeResolution.notes.first?.durationTicks == 1)
    #expect(extremeResolution.ticksPerQuarter == Int.max)
    let invalidDurations = [
        note.replacingOccurrences(of: "<duration>1</duration>", with: "<duration>\(Int.max)</duration>"),
        note + note.replacingOccurrences(of: "<duration>1</duration>", with: "<duration>4611686018427387904</duration>")
            + note.replacingOccurrences(of: "<duration>1</duration>", with: "<duration>4611686018427387904</duration>")
    ]
    for body in invalidDurations {
        #expect(throws: MusicXMLParserError.invalidWrittenRhythm(.invalidDuration)) {
            try MusicXMLParser(ticksPerQuarter: 1).parse(data: precisionXML(body))
        }
    }
    #expect(throws: MusicXMLParserError.invalidWrittenRhythm(.invalidDuration)) {
        try MusicXMLParser(ticksPerQuarter: Int.max).parse(data: precisionXML(note))
    }
    let negative = note + "<backup><duration>\(Int.min)</duration></backup>"
    let unchangedCursor = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: precisionXML(negative))
    let backup = try #require(unchangedCursor.timeDeclarations.last)
    #expect(backup.kind == .backup && backup.integerValue == Int.min)
    #expect(backup.tickBefore == 3840 && backup.tickAfter == 3840 && backup.projectedTicks == nil)
    #expect(unchangedCursor.notes.count == 1 && unchangedCursor.measures.last?.endTick == 3840)
}

private enum PublicInputOutcome: Equatable, Sendable {
    case success, cancelled, missing, nonregular, tooLarge, wrappedNonregular, wrappedTooLarge, invalidArchive
    case unexpected(String)
}

private func publicInputOutcome(_ action: () throws -> Void) -> PublicInputOutcome {
    do { try action(); return .success }
    catch is CancellationError { return .cancelled }
    catch let error as MusicXMLImportSafetyRejection {
        switch error {
        case .sourceIsNotRegularFile: return .nonregular
        case .sourceFileTooLarge: return .tooLarge
        default: return .unexpected(String(describing: error))
        }
    }
    catch let error as MXLReaderError {
        switch error {
        case .invalidArchive: return .invalidArchive
        case .rejectedBySafetyPolicy(.sourceIsNotRegularFile): return .wrappedNonregular
        case .rejectedBySafetyPolicy(.sourceFileTooLarge): return .wrappedTooLarge
        default: return .unexpected(String(describing: error))
        }
    }
    catch {
        let value = error as NSError
        if value.domain == NSCocoaErrorDomain && value.code == CocoaError.fileReadNoSuchFile.rawValue { return .missing }
        return .unexpected(String(reflecting: error))
    }
}

@Test(arguments: [false, true], ["parserFile", "mxlReader", "candidate"])
func publicFileValidationAndCancellationRespectEachEntryBoundary(cancelled: Bool, entry: String) async throws {
    // Exact frozen invalid-archive.mxl bytes from legacy-guard-01.
    let invalidArchive = Data("not a ZIP archive".utf8)
    #expect(SHA256.hash(data: invalidArchive).map { String(format: "%02x", $0) }.joined() == "6b73de250c0513b43e61962e67def702c95e0d337fcdef59d3e6c2c672e3ea2b")
    let base = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: ".input-boundary-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: base) }
    let validXML = base.appending(path: "regular.musicxml")
    try precisionXML("<note><rest/><duration>1</duration><type>quarter</type></note>").write(to: validXML)
    let badArchive = base.appending(path: "invalid-archive.mxl")
    try invalidArchive.write(to: badArchive)
    let directory = base.appending(path: "directory.mxl")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let link = base.appending(path: "symlink.mxl")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: badArchive)
    for scenario in ["missing", "directory", "symlink", "raw-limit", "invalid-archive", "regular-xml"] {
        let url: URL = switch scenario {
        case "missing": base.appending(path: "missing.mxl")
        case "directory": directory
        case "symlink": link
        case "regular-xml": validXML
        default: badArchive
        }
        let policy = MusicXMLImportSafetyPolicy(maximumRawFileBytes: scenario == "raw-limit" ? 1 : 1024 * 1024)
        let actual = await Task {
            if cancelled { withUnsafeCurrentTask { $0?.cancel() } }
            return publicInputOutcome {
                switch entry {
                case "parserFile": _ = try MusicXMLParser(ticksPerQuarter: 3840, safetyPolicy: policy).parse(fileURL: url)
                case "mxlReader": _ = try MXLReader(safetyPolicy: policy).read(from: url)
                default: try validateMusicXMLImportCandidate(at: url, safetyPolicy: policy)
                }
            }
        }.value
        let expected: PublicInputOutcome
        switch scenario {
        case "missing": expected = .missing
        case "directory", "symlink": expected = entry == "candidate" ? .nonregular : .wrappedNonregular
        case "raw-limit": expected = entry == "candidate" ? .tooLarge : .wrappedTooLarge
        case "regular-xml":
            expected = entry == "candidate" ? .success : cancelled ? .cancelled : entry == "parserFile" ? .success : .invalidArchive
        default: expected = cancelled ? .cancelled : .invalidArchive
        }
        #expect(actual == expected, "entry: \\(entry), scenario: \\(scenario), cancelled: \\(cancelled)")
    }
}

@Test(arguments: [false, true])
func publicDataCancellationPrecedesItsNewRawByteLimit(cancelled: Bool) async throws {
    // Exact 659-byte frozen control.musicxml; the recorded guard limit is 658.
    let data = Data(#"<?xml version="1.0" encoding="UTF-8"?><score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name><score-instrument id="P1-I1"><instrument-name>Piano</instrument-name></score-instrument><midi-instrument id="P1-I1"><midi-channel>1</midi-channel><midi-program>1</midi-program></midi-instrument></score-part></part-list><part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note></measure></part></score-partwise>"#.utf8)
    #expect(data.count == 659)
    #expect(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == "4ff128d002a1c3a0b5cfd5e981d6f13254ebf293d1f30003b17c0fc7c55360b8")
    for limit in [658, 659] {
        let actual = await Task {
            if cancelled { withUnsafeCurrentTask { $0?.cancel() } }
            return publicInputOutcome {
                _ = try MusicXMLParser(ticksPerQuarter: 3840, safetyPolicy: .init(maximumRawFileBytes: Int64(limit))).parse(data: data)
            }
        }.value
        #expect(actual == (cancelled ? .cancelled : limit == 658 ? .tooLarge : .success))
    }
}

@Test func publicCancellationSafetyAndMalformedInputAreObservableErrors() async throws {
    let note = "<note><rest/><duration>1</duration><type>quarter</type></note>"
    let data = precisionXML(note)
    #expect(throws: CancellationError.self) { try MusicXMLParser(ticksPerQuarter: 3840, isCancelled: { true }).parse(data: data) }
    let counter = Mutex(0)
    let parser = MusicXMLParser(ticksPerQuarter: 3840, isCancelled: {
        counter.withLock { count in count += 1; return count >= 12 }
    })
    #expect(throws: CancellationError.self) { try parser.parse(data: precisionXML(String(repeating: note, count: 1000))) }
    #expect(counter.withLock { $0 } >= 12)
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        do { _ = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data); return false }
        catch is CancellationError { return true }
        catch { return false }
    }
    #expect(await task.value)
    #expect(throws: MusicXMLImportSafetyRejection.sourceFileTooLarge) {
        try MusicXMLParser(ticksPerQuarter: 3840, safetyPolicy: .init(maximumRawFileBytes: 1)).parse(data: data)
    }
    #expect(throws: MusicXMLParserError.self) { try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data("<score-partwise><".utf8)) }
    #expect(throws: MusicXMLParserError.invalidWrittenRhythm(.missingDuration)) {
        try MusicXMLParser(ticksPerQuarter: 3840).parse(data: precisionXML(note.replacingOccurrences(of: "<duration>1</duration>", with: "")))
    }
}

@Test(arguments: [false, true])
func publicMidDocumentCancellationPrecedesMalformedTail(timewise: Bool) throws {
    let note = "<note><rest/><duration>1</duration><type>quarter</type></note>"
    var data = precisionXML(String(repeating: note, count: 100), timewise: timewise)
    data.append(contentsOf: "<".utf8)
    // A malformed tail prevents timewise replay, so cancellation must be
    // observed while the original document is still being buffered.
    if timewise {
        #expect(throws: MusicXMLTimewiseConverterError.invalidXML) {
            try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
        }
    } else {
        #expect(throws: MusicXMLParserError.self) {
            try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
        }
    }
    let counter = Mutex(0)
    let parser = MusicXMLParser(ticksPerQuarter: 3840, isCancelled: {
        counter.withLock { count in count += 1; return count >= 64 }
    })
    #expect(throws: CancellationError.self) { try parser.parse(data: data) }
}
