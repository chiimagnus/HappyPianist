import Foundation
import MusicCore
import MusicXML
import Testing

@Test(arguments: ["repeat", "dal-segno", "coda"])
func performedAttributeStateFollowsTheOriginalMeasureAtDiscontinuousVisits(route: String) throws {
    let first = """
        <attributes><divisions>4</divisions><key><fifths>2</fifths></key>
        <key number="2"><fifths>-2</fifths></key>
        <time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves>
        <clef number="1"><sign>G</sign><line>2</line></clef>
        <clef number="2"><sign>F</sign><line>4</line></clef>
        <transpose><diatonic>-1</diatonic><chromatic>-2</chromatic></transpose></attributes>
        """
    let changed = """
        <attributes><key><fifths>4</fifths></key>
        <time><beats>2</beats><beat-type>8</beat-type></time>
        <clef number="1"><sign>F</sign><line>4</line></clef>
        <clef number="2"><sign>G</sign><line>2</line></clef>
        <transpose><diatonic>0</diatonic><chromatic>0</chromatic></transpose></attributes>
        """
    let note = """
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>
        <backup><duration>4</duration></backup>
        <note><pitch><step>C</step><octave>3</octave></pitch><duration>4</duration><type>quarter</type><staff>2</staff></note>
        """
    let measures: [String]
    switch route {
    case "repeat":
        measures = [first + note,
            "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + note,
            changed + note + "<barline><repeat direction=\"backward\"/></barline>", note]
    case "dal-segno":
        measures = [first + note, "<barline location=\"left\" segno=\"S\"><segno/></barline>" + note,
            changed + note + "<sound dalsegno=\"S\"/>", note]
    default:
        measures = [first + note + "<sound tocoda=\"C\" time-only=\"1\"/>",
            changed + note, "<barline location=\"left\" coda=\"C\"><coda/></barline>" + note, note]
    }
    let body = measures.enumerated().map { "<measure number=\"\($0.offset + 1)\">\($0.element)</measure>" }.joined()
    let xml = "<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\">\(body)</part></score-partwise>"
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let performed = result.score
    let expected = route == "coda" ? [1, 3, 4] : [1, 2, 3, 2, 3, 4]
    #expect(performed.measures.map(\.sourceMeasureIndex) == expected)
    let sourceTimeline = ScoreAttributeTimeline(timeSignatureEvents: source.timeSignatureEvents,
        keySignatureEvents: source.keySignatureEvents, clefEvents: source.clefEvents)
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: performed.timeSignatureEvents,
        keySignatureEvents: performed.keySignatureEvents, clefEvents: performed.clefEvents)
    for visit in performed.measures {
        let original = try #require(source.measures.first { $0.sourceMeasureID == visit.sourceMeasureID })
        for staff in [1, 2] {
            let originalKey = sourceTimeline.keySignature(atTick: original.startTick, partID: "P1", staffNumber: staff)
            let actualKey = timeline.keySignature(atTick: visit.startTick, partID: "P1", staffNumber: staff)
            #expect(originalKey?.fifths == actualKey?.fifths)
            #expect(sourceTimeline.meter(atTick: original.startTick, partID: "P1", staffNumber: staff)
                == timeline.meter(atTick: visit.startTick, partID: "P1", staffNumber: staff))
            #expect(sourceTimeline.clef(atTick: original.startTick, partID: "P1", staffNumber: staff)?.signToken
                == timeline.clef(atTick: visit.startTick, partID: "P1", staffNumber: staff)?.signToken)
        }
        #expect(sourceTimeline.keySignature(atTick: original.startTick, partID: "P1")?.fifths
            == timeline.keySignature(atTick: visit.startTick, partID: "P1")?.fifths)
        #expect(source.transposeEvents.last { $0.tick <= original.startTick }?.chromatic
            == performed.transposeEvents.last { $0.tick <= visit.startTick }?.chromatic)
    }
    let destination = try #require(performed.measures.first { $0.sourceMeasureIndex == (route == "coda" ? 3 : 2)
        && $0.occurrenceIndex > (route == "coda" ? 0 : 1) })
    #expect(performed.timeSignatureEvents.filter { $0.tick == destination.startTick }.count == 1)
    #expect(performed.clefEvents.filter { $0.tick == destination.startTick }.count == 2)
    #expect(performed.keySignatureEvents.filter { $0.tick == destination.startTick }.count == (route == "coda" ? 1 : 2))
    #expect(source.keySignatureEvents.count == 3 && source.timeSignatureEvents.count == 2 && source.clefEvents.count == 4)
    #expect(performed.notes.count == expected.count * 2)
    #expect(performed.transposeEvents.filter { $0.tick == destination.startTick }.count == 1)
    #expect(source.transposeEvents.count == 2)
}

@Test(arguments: ["unchanged", "explicit", "stale-local", "staff-only"])
func attributeRestorationDoesNotDuplicateExplicitOrUnchangedStates(scenario: String) throws {
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let opening = "<attributes><divisions>4</divisions><key><fifths>2</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
    let explicit = scenario == "explicit" ? "<attributes><key><fifths>-1</fifths></key><clef><sign>F</sign><line>4</line></clef></attributes>" : ""
    let change: String
    switch scenario {
    case "explicit": change = "<attributes><key><fifths>4</fifths></key><clef><sign>G</sign><line>2</line></clef></attributes>"
    case "stale-local": change = "<attributes><key number=\"2\"><fifths>-3</fifths></key></attributes>"
    case "staff-only": change = "<attributes><clef><sign>C</sign><line>3</line></clef></attributes>"
    default: change = ""
    }
    let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1">\(opening)\(note)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(explicit)\(note)</measure>
        <measure number="3">\(change)\(note)<barline><repeat direction="backward"/></barline></measure>
        </part></score-partwise>
        """
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let performed = result.score
    let destination = try #require(performed.measures.first { $0.sourceMeasureIndex == 2 && $0.occurrenceIndex > 1 })
    let tick = destination.startTick
    let keys = performed.keySignatureEvents.filter { $0.tick == tick }
    let clefs = performed.clefEvents.filter { $0.tick == tick }
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: performed.timeSignatureEvents,
        keySignatureEvents: performed.keySignatureEvents, clefEvents: performed.clefEvents)
    #expect(keys.count == (scenario == "explicit" || scenario == "stale-local" ? 1 : 0))
    #expect(clefs.count == (scenario == "explicit" || scenario == "staff-only" ? 1 : 0))
    #expect(performed.timeSignatureEvents.filter { $0.tick == tick }.isEmpty)
    for staff in [1, 2] {
        #expect(timeline.keySignature(atTick: tick, partID: "P1", staffNumber: staff)?.fifths == (scenario == "explicit" ? -1 : 2))
    }
    #expect(timeline.clef(atTick: tick, partID: "P1", staffNumber: 1)?.signToken == (scenario == "explicit" ? "F" : "G"))
    #expect(timeline.clef(atTick: tick, partID: "P1", staffNumber: 2)?.signToken == "F")
}

@Test(arguments: ["score-partwise", "score-timewise"])
func hiddenClefAppearanceRemainsWrittenThroughDiscontinuousVisits(format: String) throws {
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let initial = "<attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves><clef><sign>G</sign><line>2</line></clef><clef number=\"2\" print-object=\"no\" id=\"lower-hidden\"><sign>F</sign><line>4</line></clef></attributes>"
    let changed = "<attributes><clef print-object=\"no\" color=\"#00FF00\" relative-y=\"7\" id=\"upper-hidden\"><sign>F</sign><line>4</line><clef-octave-change>3</clef-octave-change></clef></attributes>"
    let measures = [initial + note,
        "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + note,
        changed + note + "<barline><repeat direction=\"backward\"/></barline>", note]
    let partList = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = measures.enumerated().map { index, content in
        format == "score-partwise"
            ? "<measure number=\"\(index + 1)\">\(content)</measure>"
            : "<measure number=\"\(index + 1)\"><part id=\"P1\">\(content)</part></measure>"
    }.joined()
    let rootBody = format == "score-partwise" ? "<part id=\"P1\">\(body)</part>" : body
    let xml = "<\(format) version=\"4.0\">\(partList)\(rootBody)</\(format)>"
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    #expect(result.score.measures.map(\.sourceMeasureIndex) == [1, 2, 3, 2, 3, 4])
    let upper = try #require(source.clefEvents.last?.clef)
    #expect(upper.attributes == ["print-object": "no", "color": "#00FF00",
        "relative-y": "7", "id": "upper-hidden"])
    #expect(upper.signToken == "F" && upper.line == 4 && upper.octaveChange == 3)
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: result.score.timeSignatureEvents,
        keySignatureEvents: result.score.keySignatureEvents, clefEvents: result.score.clefEvents)
    for visit in result.score.measures {
        let current = try #require(timeline.clef(atTick: visit.startTick, partID: "P1", staffNumber: 1))
        let lower = try #require(timeline.clef(atTick: visit.startTick, partID: "P1", staffNumber: 2))
        #expect(current.clef.isPrintObjectVisible == (visit.sourceMeasureIndex < 3))
        #expect(lower.clef.attributes["id"] == "lower-hidden" && !lower.clef.isPrintObjectVisible)
        if visit.sourceMeasureIndex >= 3 { #expect(current.clef == upper) }
    }
}

@Test
func meterAppearancePreservesIndependentAlternateAndRepeatRestoration() throws {
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let primary = """
        <time separator="horizontal" print-object="yes"><beats>3</beats><beat-type>4</beat-type>
        <interchangeable symbol="dotted-note" separator="vertical"><time-relation>equals</time-relation>
        <beats>6</beats><beat-type>8</beat-type></interchangeable></time>
        """
    let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions>\(primary)<staves>2</staves></attributes>\(note)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(note)</measure>
        <measure number="3"><attributes><time print-object="no"><beats>2</beats><beat-type>4</beat-type></time></attributes>\(note)<barline><repeat direction="backward"/></barline></measure>
        <measure number="4"><attributes><time number="1"><senza-misura/></time><time number="2" symbol="common"><senza-misura>X</senza-misura></time></attributes>\(note)</measure>
        </part></score-partwise>
        """
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    let events = source.timeSignatureEvents
    #expect(events.count == 4)
    let meter = try #require(events.first?.meter)
    #expect(meter.components == [.init(beatGroups: [3], beatType: 4)])
    #expect(meter.totalBeats == 3 && meter.primaryBeatType == 4)
    #expect(meter.separatorToken == "horizontal" && meter.printObjectToken == "yes")
    let alternate = try #require(meter.interchangeable)
    #expect(alternate.components == [.init(beatGroups: [6], beatType: 8)])
    #expect(alternate.symbolToken == "dotted-note" && alternate.separatorToken == "vertical")
    #expect(alternate.relationToken == "equals")
    #expect(events[1].meter.printObjectToken == "no" && !events[1].meter.isPrintObjectVisible)
    #expect(events[1].meter.totalBeats == 2 && events[1].meter.interchangeable == nil)
    #expect(events[2].scope.staff == 1 && events[2].meter.isSenzaMisura && events[2].meter.senzaMisuraText == "")
    #expect(events[3].scope.staff == 2 && events[3].meter.isSenzaMisura && events[3].meter.senzaMisuraText == "X")
    #expect(events[3].meter.symbolToken == "common" && events[3].meter.interchangeable == nil)
    let expansion = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expansion.approximationReason == nil)
    #expect(expansion.score.measures.map(\.sourceMeasureIndex) == [1, 2, 3, 2, 3, 4])
    let restored = try #require(expansion.score.measures.first { $0.sourceMeasureIndex == 2 && $0.occurrenceIndex > 1 })
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: expansion.score.timeSignatureEvents,
        keySignatureEvents: [], clefEvents: [])
    #expect(timeline.meter(atTick: restored.startTick, staffNumber: 1) == meter)
    #expect(timeline.meter(atTick: restored.startTick, staffNumber: 2) == meter)
}

@Test
func meterWrittenAttributesRemainOriginalAcrossStaffScopeAndRepeatRestoration() throws {
    let attributes = [
        "number": "2", "id": "meter-style-original", "font-family": "Menlo",
        "font-size": "12", "font-style": "italic", "font-weight": "bold",
        "color": "#80FF0000", "default-x": "3.5", "default-y": "-10",
        "relative-x": "5", "relative-y": "7", "halign": "right", "valign": "top"
    ]
    let serialized = attributes.sorted { $0.key < $1.key }.map { "\($0.key)=\"\($0.value)\"" }.joined(separator: " ")
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let xml = """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
        <measure number="1"><attributes><divisions>4</divisions><time><beats>4</beats><beat-type>4</beat-type></time><time \(serialized)><beats>3</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>\(note)</measure>
        <measure number="2"><barline location="left"><repeat direction="forward"/></barline>\(note)</measure>
        <measure number="3"><attributes><time><beats>2</beats><beat-type>4</beat-type></time></attributes>\(note)<barline><repeat direction="backward"/></barline></measure>
        <measure number="4"><attributes><time number="1" id="free-meter" font-weight="bold"><senza-misura>libero</senza-misura></time></attributes>\(note)</measure>
        </part></score-partwise>
        """
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    #expect(source.timeSignatureEvents.count == 4)
    let original = try #require(source.timeSignatureEvents.first { $0.scope.staff == 2 })
    #expect(original.meter.attributes == attributes)
    #expect(original.meter.totalBeats == 3)
    #expect(source.timeSignatureEvents.last?.meter.attributes == ["number": "1", "id": "free-meter", "font-weight": "bold"])
    #expect(source.timeSignatureEvents.last?.meter.senzaMisuraText == "libero")
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(expanded.approximationReason == nil)
    let visit = try #require(expanded.score.measures.first { $0.sourceMeasureIndex == 2 && $0.occurrenceIndex > 1 })
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: expanded.score.timeSignatureEvents,
        keySignatureEvents: [], clefEvents: [])
    #expect(timeline.meter(atTick: visit.startTick, staffNumber: 1)?.totalBeats == 4)
    #expect(timeline.meter(atTick: visit.startTick, staffNumber: 2) == original.meter)
    #expect(source.timeSignatureEvents[1].meter.attributes == attributes)
}

@Test
func keyDeclarationPreservesSourceAttributesAndOnlyReplaysExplicitCancellation() throws {
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let attributes = ["number": "2", "id": "hidden-key", "print-object": "no",
        "font-family": "Menlo", "font-size": "12", "font-weight": "bold", "font-style": "italic",
        "color": "#80FF0000", "default-x": "3", "default-y": "-5", "relative-x": "7", "relative-y": "1"]
    let serialized = attributes.sorted { $0.key < $1.key }.map { "\($0.key)=\"\($0.value)\"" }.joined(separator: " ")
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
    <measure number="1"><attributes><divisions>4</divisions><key><fifths>2</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>\(note)</measure>
    <measure number="2"><attributes><key \(serialized)><cancel location="right">2</cancel><fifths>-3</fifths><mode>dorian</mode><key-octave number="1" cancel="no">3</key-octave><key-octave number="2" cancel="yes">4</key-octave></key></attributes>\(note)</measure>
    <measure number="3"><barline location="left"><repeat direction="forward"/></barline>\(note)</measure>
    <measure number="4"><attributes><key><cancel location="before-barline">-3</cancel><fifths>4</fifths><key-octave number="1">5</key-octave><key-octave number="3" cancel="yes">2</key-octave></key></attributes>\(note)<barline><repeat direction="backward"/></barline></measure>
    <measure number="5">\(note)</measure>
    </part></score-partwise>
    """
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    let written = try #require(source.keySignatureEvents.first { $0.scope.staff == 2 })
    #expect(written.signature.attributes == attributes)
    #expect(written.signature.modeToken == "dorian")
    #expect(written.signature.fifths == -3)
    #expect(!written.signature.isPrintObjectVisible)
    #expect(written.signature.octaves == [.init(number: 1, octave: 3, cancelToken: "no")])
    #expect(written.cancellation == .init(fifths: 2, locationToken: "right",
        octaves: [.init(number: 2, octave: 4, cancelToken: "yes")]))
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let visits = result.score.measures.filter { $0.sourceMeasureIndex == 3 }
    #expect(visits.count == 2)
    let reentry = try #require(visits.last)
    let restored = try #require(result.score.keySignatureEvents.first { $0.tick == reentry.startTick && $0.scope.staff == 2 })
    #expect(restored.signature == written.signature)
    #expect(restored.cancellation == nil)
    let explicitVisits = result.score.measures.filter { $0.sourceMeasureIndex == 4 }
    #expect(explicitVisits.count == 2)
    for visit in explicitVisits {
        let declaration = try #require(result.score.keySignatureEvents.first { $0.tick == visit.startTick && $0.scope.staff == nil })
        #expect(declaration.signature.octaves == [.init(number: 1, octave: 5)])
        #expect(declaration.cancellation == .init(fifths: -3, locationToken: "before-barline",
            octaves: [.init(number: 3, octave: 2, cancelToken: "yes")]))
    }
    #expect(source.keySignatureEvents.first { $0.scope.staff == 2 } == written)
}

@Test(arguments: [-7, 7])
func keyOctavesRetainOrderAndLegalBoundariesWithoutLeakingBetweenDeclarations(fifths: Int) throws {
    let octaves = (0...9).map {
        "<key-octave number=\"\($0 % 7 + 1)\">\($0)</key-octave>"
    }.joined()
    let invalid = """
        <key-octave number="0">4</key-octave><key-octave>5</key-octave>
        <key-octave number="1">-1</key-octave><key-octave number="2">10</key-octave>
        <key-octave number="bad">4</key-octave><key-octave number="3">invalid</key-octave>
        """
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>"
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
    <measure number="1"><attributes><divisions>4</divisions><key><fifths>\(fifths)</fifths>\(octaves)\(invalid)</key><time><beats>1</beats><beat-type>4</beat-type></time></attributes>\(note)</measure>
    <measure number="2"><attributes><key><cancel>\(fifths)</cancel><fifths>0</fifths><key-octave number="7" cancel="yes">0</key-octave></key></attributes>\(note)</measure>
    <measure number="3"><attributes><key><fifths>2</fifths></key></attributes>\(note)</measure>
    </part></score-partwise>
    """
    let score = try MusicXMLParser().parse(data: Data(xml.utf8))
    #expect(score.keySignatureEvents.count == 3)
    #expect(score.keySignatureEvents[0].signature.octaves == (0...9).map {
        ScoreKeyOctave(number: $0 % 7 + 1, octave: $0)
    })
    #expect(score.keySignatureEvents[0].cancellation == nil)
    #expect(score.keySignatureEvents[1].signature.octaves.isEmpty)
    #expect(score.keySignatureEvents[1].cancellation?.octaves == [.init(number: 7, octave: 0, cancelToken: "yes")])
    #expect(score.keySignatureEvents[2].signature.octaves.isEmpty)
    #expect(score.keySignatureEvents[2].cancellation == nil)
}


@Test
func mixedKeyDeclarationsRetainOrderGlyphOverridesOctavesAndExplicitEmptyReset() throws {
    let tokens = ScoreAccidentalKind.allCases.filter { $0 != .unsupported }.map(\.rawValue) + ["other"]
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type></note>"
    let variants = tokens.enumerated().map { index, token in
        let smufl = token == "other" ? " smufl=\"accidentalQuarterToneSharpStein\"" : ""
        return """
        <measure number="\(index + 2)"><attributes><key><key-step>B</key-step><key-alter>-1</key-alter>
        <key-accidental>\(token == "other" ? "flat" : token)</key-accidental><key-step>C</key-step><key-alter>0.5</key-alter>
        <key-accidental\(smufl)>\(token)</key-accidental><key-step>F</key-step><key-alter>2</key-alter>
        <key-octave number="2">6</key-octave></key></attributes>\(note)</measure>
        """
    }.joined()
    let xml = """
    <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list><part id="P1">
    <measure number="1"><attributes><divisions>4</divisions><key><fifths>3</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time></attributes>\(note)</measure>
    \(variants)
    <measure number="\(tokens.count + 2)"><attributes><key print-object="no"/></attributes>\(note)</measure>
    <measure number="\(tokens.count + 3)"><attributes><key><fifths>-2</fifths></key></attributes>\(note)</measure>
    </part></score-partwise>
    """
    let score = try MusicXMLParser().parse(data: Data(xml.utf8))
    #expect(score.keySignatureEvents.count == tokens.count + 3)
    for (token, event) in zip(tokens, score.keySignatureEvents.dropFirst()) {
        #expect(event.fifths == nil)
        #expect(event.signature.content == .nonTraditional([
            .init(step: "B", alter: -1, accidentalToken: token == "other" ? "flat" : token),
            .init(step: "C", alter: 0.5, accidentalToken: token,
                smuflName: token == "other" ? "accidentalQuarterToneSharpStein" : nil),
            .init(step: "F", alter: 2)
        ]))
        #expect(event.signature.octaves == [.init(number: 2, octave: 6)])
        #expect(event.cancellation == nil)
    }
    let empty = try #require(score.keySignatureEvents.dropLast().last)
    #expect(empty.signature.content == .nonTraditional([]))
    #expect(!empty.signature.isPrintObjectVisible && empty.signature.octaves.isEmpty)
    #expect(score.keySignatureEvents.last?.signature == .init(fifths: -2))
}

@Test(arguments: ["score-partwise", "score-timewise"])
func additionalClefsFollowWrittenVisitsWithoutInheritedRestoration(format: String) throws {
    let note = "<note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>quarter</type><staff>1</staff></note>"
    let initial = """
        <attributes><divisions>4</divisions><time><beats>1</beats><beat-type>4</beat-type></time>
        <clef><sign>G</sign><line>2</line></clef>
        <clef additional="yes" id="initial-cue"><sign>C</sign><line>5</line></clef></attributes>
        """
    let changed = """
        <attributes><clef additional="yes" size="cue" id="upper-cue"><sign>G</sign><line>1</line></clef>
        <clef additional="no"><sign>F</sign><line>4</line></clef>
        <clef additional="yes" size="large" print-object="no" id="hidden-cue"><sign>C</sign><line>2</line></clef></attributes>
        """
    let measures = [initial + note,
        "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + note,
        changed + note + "<barline><repeat direction=\"backward\"/></barline>", note]
    let partList = "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>"
    let body = measures.enumerated().map { index, content in
        format == "score-partwise"
            ? "<measure number=\"\(index + 1)\">\(content)</measure>"
            : "<measure number=\"\(index + 1)\"><part id=\"P1\">\(content)</part></measure>"
    }.joined()
    let rootBody = format == "score-partwise" ? "<part id=\"P1\">\(body)</part>" : body
    let xml = "<\(format) version=\"4.0\">\(partList)\(rootBody)</\(format)>"
    let source = try MusicXMLParser().parse(data: Data(xml.utf8))
    #expect(source.clefEvents.filter { $0.clef.isAdditional }.compactMap { $0.clef.attributes["id"] }
        == ["initial-cue", "upper-cue", "hidden-cue"])
    let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
    #expect(result.approximationReason == nil)
    let performed = result.score
    #expect(performed.measures.map(\.sourceMeasureIndex) == [1, 2, 3, 2, 3, 4])
    let timeline = ScoreAttributeTimeline(timeSignatureEvents: performed.timeSignatureEvents,
        keySignatureEvents: performed.keySignatureEvents, clefEvents: performed.clefEvents)
    for visit in performed.measures {
        let current = try #require(timeline.clef(atTick: visit.startTick, partID: "P1", staffNumber: 1))
        #expect(current.signToken == (visit.sourceMeasureIndex >= 3 ? "F" : "G"))
        let local = performed.clefEvents.filter { $0.tick == visit.startTick && $0.clef.isAdditional }
        let ids = local.compactMap { $0.clef.attributes["id"] }
        let expected = visit.sourceMeasureIndex == 1 ? ["initial-cue"]
            : visit.sourceMeasureIndex == 3 ? ["upper-cue", "hidden-cue"] : []
        #expect(ids == expected)
        for event in local {
            #expect(source.clefEvents.contains { $0.clef == event.clef && $0.scope == event.scope })
        }
    }
}
