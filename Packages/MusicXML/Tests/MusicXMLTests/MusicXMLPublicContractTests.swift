import Foundation
import MusicXML
import Testing

// This file is also compiled unchanged by the isolated PublicConsumer package.
private func publicContractNote(_ step: String = "C", duration: Int = 1) -> String {
    "<note><pitch><step>\(step)</step><octave>4</octave></pitch><duration>\(duration)</duration><type>quarter</type></note>"
}

private func publicContractScore(_ measures: [String], partID: String = "P1", ticks: Int = 3840) throws -> MusicXMLScore {
    let body = measures.enumerated().map { "<measure number=\"\($0.offset + 1)\">\($0.element)</measure>" }.joined()
    return try MusicXMLParser(ticksPerQuarter: ticks).parse(data: Data("""
    <score-partwise version="4.0"><part-list><score-part id="\(partID)"><part-name>Flute</part-name></score-part></part-list>
    <part id="\(partID)">\(body)</part></score-partwise>
    """.utf8))
}

private func publicContractMeasure(start: Int, end: Int, number: Int = 1, part: String = "FL") -> MusicXMLMeasure {
    .init(partID: part, measureNumber: number, sourceMeasureIndex: number,
          sourceMeasureNumberToken: String(number), occurrenceIndex: 0, startTick: start, endTick: end)
}

@Test func publicTypedConstructionKeepsNilIDFingeringAndCompleteStyle() throws {
    let style = MusicXMLStyle(
        position: .init(defaultX: 1.25, defaultY: -22.5, relativeX: 3.125, relativeY: -4.75),
        color: 0x80112233, placement: .below, fontFamilies: ["Example A", "Example B"],
        fontSize: .points(13.5), fontStyle: .italic, fontWeight: .bold,
        justification: .center, horizontalAlignment: .right, verticalAlignment: .baseline,
        enclosure: .hexagon, letterSpacing: 0.125, lineHeight: 1.375, rotation: -13.75,
        underline: 1, overline: 2, lineThrough: 3, preservesWhitespace: true,
        language: "zh-Hant", textDirection: .rightToLeft, smuflName: "custom-source-symbol",
        symbolSize: .graceCue, sourceAttributes: .init(["placement": "above", "font-size": "999"]),
        declaredFields: Set(MusicXMLStyle.Field.allCases))
    let fingering = MusicXMLFingering(text: "  2-3  ", substitution: .enabled, alternate: .disabled,
                                    hand: .left, appearance: .init(style: style, isPrintObjectVisible: false))
    #expect(fingering.sourceID == nil)
    #expect(fingering.text == "2-3" && fingering.placement == .below)
    #expect(fingering.appearance.style == style && !fingering.appearance.isPrintObjectVisible)
    let duration = MusicXMLIntegerQuantity(units: 3, divisions: .init(unitsPerQuarter: 7))
    #expect(duration.isPresent && duration.lexicalValue == nil)
    let rhythm = MusicXMLRhythm(noteType: .quarter, dotCount: 2,
                               timeModification: .init(actualNotes: 5, normalNotes: 4), duration: duration)
    let note = MusicXMLNoteEvent(partID: "FL", measureNumber: 1, tick: 0, durationTicks: 12,
        hasExplicitDuration: false, writtenPitch: .init(step: "F", octave: 9, alter: 0.375),
        writtenRhythm: rhythm, isRest: false, isChord: false, isGrace: true,
        staff: 1, voice: 1, fingerings: [fingering])
    let score = MusicXMLScore(ticksPerQuarter: 28, notes: [note],
        measures: [publicContractMeasure(start: 0, end: 28)],
        repeatDirectives: [.init(partID: "FL", measureNumber: 1, direction: .backward)])
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: score, primaryPartID: "FL")
    #expect(expanded.didExpand && expanded.approximationReason == nil)
    #expect(expanded.score.source == nil)
    #expect(expanded.score.notes.map(\.fingerings) == [[fingering], [fingering]])
    #expect(expanded.score.notes.allSatisfy { $0.sourceID == nil && !$0.hasExplicitDuration })
    #expect(expanded.score.notes.map(\.writtenRhythm) == [rhythm, rhythm])
    #expect(expanded.score.notes.map(\.writtenPitch) == [note.writtenPitch, note.writtenPitch])
    #expect(expanded.score.notes.map(\.tick) == [0, 28])
}

@Test func publicCurrentTypedValuesOverrideTheSameRetainedSource() throws {
    let source = try publicContractScore([
        "<attributes><divisions>1</divisions><key><fifths>1</fifths></key><time><beats>1</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>"
        + publicContractNote() + "<barline><repeat direction=\"backward\"/></barline>"
    ])
    let originalNote = try #require(source.notes.first)
    var changed = source
    let newPitch = MusicXMLPitch(step: "D", octave: -2, alter: -0.125)
    changed.notes = [.init(sourceID: originalNote.sourceID, partID: "P1", measureNumber: 1, tick: 0,
        durationTicks: 123, hasExplicitDuration: false, writtenPitch: newPitch,
        writtenRhythm: originalNote.writtenRhythm, sourceReference: originalNote.sourceReference,
        isRest: false, isChord: false, staff: nil, voice: nil)]
    let meter = MusicXMLMeter(components: [.init(beatGroups: [2, 3], beatType: 8)])
    let key = MusicXMLKeySignature(content: .nonTraditional([.init(step: "F", alter: 0.5)]))
    let clef = MusicXMLClef(sign: .c, line: 3)
    changed.timeSignatureEvents = [.init(tick: 0, meter: meter, scope: .init(partID: "P1"))]
    changed.keySignatureEvents = [.init(tick: 0, signature: key, scope: .init(partID: "P1"))]
    changed.clefEvents = [.init(tick: 0, clef: clef, scope: .init(partID: "P1"))]
    #expect(changed.source == source.source && changed != source)
    #expect(changed.timeSignature(atTick: 0, partID: "P1")?.meter == meter)
    #expect(changed.keySignature(atTick: 0, partID: "P1")?.signature == key)
    #expect(changed.clef(atTick: 0, partID: "P1", staffNumber: 1)?.clef == clef)
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: changed)
    #expect(expanded.didExpand && expanded.score.source == source.source)
    #expect(expanded.score.notes.map(\.writtenPitch) == [newPitch, newPitch])
    #expect(expanded.score.notes.map(\.durationTicks) == [123, 123])
    #expect(expanded.score.notes.allSatisfy { !$0.hasExplicitDuration })
    #expect(expanded.score.notes.map(\.sourceID) == [originalNote.sourceID, originalNote.sourceID])
    #expect(expanded.score.notes.map(\.performedOccurrenceIndex) == [0, 1])
    #expect(expanded.score.timeSignature(atTick: 3840)?.meter == meter)
    #expect(expanded.score.keySignature(atTick: 3840)?.signature == key)
    #expect(expanded.score.clef(atTick: 3840, staffNumber: 1)?.clef == clef)
    #expect(changed.filtering(toPartIDs: ["P1"]) == changed)
    let empty = changed.filtering(toPartIDs: [])
    #expect(empty.notes.isEmpty && empty.timeSignatureEvents.isEmpty && empty.keySignatureEvents.isEmpty)
    #expect(empty.source == source.source && source.notes.first?.durationTicks == 3840)
    var withoutStructure = changed
    withoutStructure.repeatDirectives = []
    #expect(MusicXMLStructureExpander().expandStructureIfPossible(score: withoutStructure).score == withoutStructure)
}

@Test func publicThreeTraversalModesComposeAgainstCurrentTypedVisits() throws {
    let source = try publicContractScore([
        "<attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes><barline location=\"left\"><repeat direction=\"forward\"/></barline>" + publicContractNote("C"),
        publicContractNote("D") + "<barline><repeat direction=\"backward\" after-jump=\"no\"/></barline>",
        publicContractNote("E") + "<sound dacapo=\"yes\"/>",
        publicContractNote("F") + "<sound fine=\"yes\"/>"
    ])
    let expander = MusicXMLStructureExpander()
    let full = expander.expandStructureIfPossible(score: source)
    let repeats = expander.expandRepeatAndEndingIfPossible(score: source)
    let jumps = expander.expandSoundJumpsIfPossible(score: source)
    #expect(full.didExpand && jumps.didExpand)
    #expect(full.score.notes.compactMap(\.writtenPitch?.step) == ["C", "D", "C", "D", "E", "C", "D", "E", "F"])
    #expect(repeats.notes.compactMap(\.writtenPitch?.step) == ["C", "D", "C", "D", "E", "F"])
    #expect(jumps.score.notes.compactMap(\.writtenPitch?.step) == ["C", "D", "E", "C", "D", "E", "F"])
    let composed = expander.expandSoundJumpsIfPossible(score: repeats)
    #expect(composed.score.notes.compactMap(\.writtenPitch?.step) == ["C", "D", "C", "D", "E", "C", "D", "C", "D", "E", "F"])
    #expect(composed.score.source == source.source)
    for current in [full.score, jumps.score, composed.score] {
        let twice = expander.expandStructureIfPossible(score: current)
        #expect(!twice.didExpand && twice.approximationReason == nil)
        #expect(twice.score == current)
        #expect(Set(current.notes.compactMap(\.performedID)).count == current.notes.count)
    }
    #expect(expander.expandRepeatAndEndingIfPossible(score: repeats) == repeats)
}

@Test(arguments: ["invalid-repeat-ending", "output-measure-limit", "interior-navigation", "conflicting-navigation",
                  "unresolved-navigation-target", "invalid-navigation-direction", "unsupported-fine-duration", "jump-limit"])
func publicTraversalFallbackPreservesTheEntireTypedScore(reason: String) throws {
    let attrs = "<attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>"
    var bars = [attrs + "<sound segno=\"S\"/>" + publicContractNote(), publicContractNote("D") + "<sound dalsegno=\"S\"/>", publicContractNote("E")]
    var outputLimit = 10000
    var jumpLimit = 64
    switch reason {
    case "invalid-repeat-ending":
        bars = [attrs + publicContractNote() + "<barline><repeat direction=\"backward\"/><repeat direction=\"backward\"/></barline>"]
    case "output-measure-limit": outputLimit = 1
    case "interior-navigation":
        bars[0] = attrs + publicContractNote() + "<sound forward-repeat=\"yes\"/><forward><duration>1</duration></forward>"
    case "conflicting-navigation":
        bars[1] = "<sound segno=\"T\"/>" + publicContractNote("D") + "<sound dacapo=\"yes\" dalsegno=\"T\"/>"
    case "unresolved-navigation-target": bars[0] = attrs + publicContractNote()
    case "invalid-navigation-direction":
        bars[0] = attrs + "<sound dalsegno=\"S\"/>" + publicContractNote()
        bars[1] = "<sound segno=\"S\"/>" + publicContractNote("D")
    case "unsupported-fine-duration": bars[2] += "<sound fine=\"2\"/>"
    case "jump-limit": jumpLimit = 0
    default: break
    }
    let source = try publicContractScore(bars)
    let result = MusicXMLStructureExpander(maxOutputMeasures: outputLimit, maxJumps: jumpLimit).expandStructureIfPossible(score: source)
    #expect(result.approximationReason == "structure-expansion-" + reason)
    #expect(!result.didExpand && result.score == source)
}

@Test func publicTraversalDetectsBothPositionOverflowKindsWithoutPartialResult() {
    for bounds in [(Int.min, Int.max), (0, Int.max / 2 + 1)] {
        let source = MusicXMLScore(ticksPerQuarter: 1, workTitle: "preserved",
            measures: [publicContractMeasure(start: bounds.0, end: bounds.1)],
            repeatDirectives: [.init(partID: "FL", measureNumber: 1, direction: .backward)])
        let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source, primaryPartID: "FL")
        #expect(!result.didExpand && result.approximationReason == "structure-expansion-invalid-measure-position")
        #expect(result.score == source)
    }
}

@Test func publicReferenceAttributeVisitsUseCurrentOffsetsAndFailAsAWhole() throws {
    let id = MusicXMLMeasureID(partID: "FL", sourceMeasureIndex: 1, sourceNumberToken: "1")
    let editorial = MusicXMLEditorial(level: .init(text: "reference", reference: true))
    for (start, offset, expected) in [(20, -5, 15), (-20, -5, -25), (Int.max - 1, 1, Int.max), (Int.min + 1, -1, Int.min)] {
        let source = MusicXMLScore(ticksPerQuarter: 1,
            measures: [publicContractMeasure(start: start, end: start)],
            referenceAttributes: [.init(sourceMeasureID: id, sourceOrdinal: 2, offsetTicks: offset, editorial: editorial)])
        let visits = try source.referenceAttributeVisits()
        #expect(visits.map(\.tick) == [expected])
        #expect(visits.first?.group == source.referenceAttributes.first)
    }
    for (start, offset) in [(Int.max, 1), (Int.min, -1)] {
        let source = MusicXMLScore(ticksPerQuarter: 1,
            measures: [publicContractMeasure(start: start, end: start)],
            referenceAttributes: [.init(sourceMeasureID: id, sourceOrdinal: 2, offsetTicks: 0, editorial: editorial),
                                  .init(sourceMeasureID: id, sourceOrdinal: 3, offsetTicks: offset, editorial: editorial)])
        #expect(throws: MusicXMLPositionError.integerOverflow) { try source.referenceAttributeVisits() }
    }
}

@Test func publicTypedAttributeQueriesHonorStaffScopeAndCurrentArrayOrder() {
    let wide = MusicXMLMeter(components: [.init(beatGroups: [4], beatType: 4)])
    let local = MusicXMLMeter(components: [.init(beatGroups: [7], beatType: 8)])
    let replacement = MusicXMLMeter(components: [.init(beatGroups: [3], beatType: 2)])
    var score = MusicXMLScore(ticksPerQuarter: 1, timeSignatureEvents: [
        .init(tick: 0, meter: local, scope: .init(partID: "FL", staff: 2)),
        .init(tick: 0, meter: wide, scope: .init(partID: "FL")),
        .init(tick: 5, meter: replacement, scope: .init(partID: "FL", staff: 2))])
    #expect(score.timeSignature(atTick: -100, partID: "FL")?.meter == wide)
    #expect(score.timeSignature(atTick: 0, partID: "FL", staffNumber: 2)?.meter == local)
    #expect(score.timeSignature(atTick: 6, partID: "FL", staffNumber: 2)?.meter == replacement)
    #expect(score.timeSignature(atTick: 6, partID: "FL", staffNumber: 1)?.meter == wide)
    #expect(score.timeSignature(atTick: 6, partID: "VC") == nil)
    score.timeSignatureEvents.removeLast()
    #expect(score.timeSignature(atTick: 6, partID: "FL", staffNumber: 2)?.meter == local)
    let persistent = MusicXMLClef(sign: .g, line: 2)
    let extra = MusicXMLClef(sign: .f, line: 4, isAdditional: true)
    let current = MusicXMLClef(sign: .c, line: 3)
    score.clefEvents = [.init(tick: 0, clef: persistent, scope: .init(partID: "FL")),
                       .init(tick: 0, clef: current, scope: .init(partID: "FL")),
                       .init(tick: 10, clef: extra, scope: .init(partID: "FL"))]
    #expect(score.clef(atTick: 100, partID: "FL", staffNumber: 1)?.clef == current)
    score.clefEvents.swapAt(0, 1)
    #expect(score.clef(atTick: 100, partID: "FL", staffNumber: 1)?.clef == persistent)
}

@Test func publicEqualTickOrderingAndPartSelectionUseCurrentInputOrder() {
    let notes: [MusicXMLNoteEvent] = [
        .init(partID: "VC", measureNumber: 1, tick: 0, durationTicks: 100,
              writtenPitch: .init(step: "G", octave: 9, alter: 0.125), isRest: false, isChord: false, staff: 1, voice: 1),
        .init(partID: "FL", measureNumber: 1, tick: 0, durationTicks: 100,
              writtenPitch: .init(step: "C", octave: -4, alter: -0.375), isRest: false, isChord: false, staff: 1, voice: 1)]
    let source = MusicXMLScore(ticksPerQuarter: 100, notes: notes,
        measures: [publicContractMeasure(start: 0, end: 100, part: "FL"),
                   publicContractMeasure(start: 0, end: 100, part: "VC")],
        repeatDirectives: [.init(partID: "FL", measureNumber: 1, direction: .backward)])
    let expander = MusicXMLStructureExpander()
    let primary = expander.expandStructureIfPossible(score: source, primaryPartID: "FL")
    #expect(primary.score.notes.map(\.partID) == ["FL", "FL"])
    let both = expander.expandStructureIfPossible(score: source, primaryPartID: "FL", includedPartIDs: ["FL", "VC"])
    #expect(both.didExpand && both.score.notes.map(\.partID) == ["VC", "FL", "VC", "FL"])
    #expect(both.score.notes.map(\.writtenPitch) == notes.map(\.writtenPitch) + notes.map(\.writtenPitch))
    let cello = expander.expandStructureIfPossible(score: source, primaryPartID: "FL", includedPartIDs: ["VC"])
    #expect(cello.didExpand && cello.score.notes.map(\.partID) == ["VC", "VC"])
    #expect(cello.score.measures.map(\.partID) == ["VC", "VC"])
    var reversed = source
    reversed.notes.reverse()
    let other = expander.expandStructureIfPossible(score: reversed, primaryPartID: "FL", includedPartIDs: ["FL", "VC"])
    #expect(other.score.notes.map(\.partID) == ["FL", "VC", "FL", "VC"])
}

@Test func publicNonpositiveMeasureSpansKeepTheEstablishedZeroLengthRule() {
    for bounds in [(0, 0), (20, -20)] {
        let source = MusicXMLScore(ticksPerQuarter: 1, workTitle: "retained",
            measures: [publicContractMeasure(start: bounds.0, end: bounds.1)],
            repeatDirectives: [.init(partID: "FL", measureNumber: 1, direction: .backward)])
        let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source, primaryPartID: "FL")
        #expect(result.didExpand && result.approximationReason == nil)
        #expect(result.score.measures.map(\.startTick) == [0, 0])
        #expect(result.score.measures.map(\.endTick) == [0, 0])
        #expect(result.score.workTitle == "retained")
    }
}

@Test func publicStyleDeclarationPresenceSurvivesTypedMutationAndEquality() {
    let omitted = MusicXMLStyle()
    var reset = MusicXMLStyle(declaredFields: [.color, .defaultY, .fontStyle])
    #expect(reset != omitted && reset.color == nil && reset.position.defaultY == nil)
    reset.color = 0xff112233
    #expect(reset.declaredFields.contains(.color))
    reset.color = nil
    #expect(reset.declaredFields.contains(.color) && reset != omitted)
    var programmatic = MusicXMLStyle()
    programmatic.position.relativeY = -3.5
    #expect(programmatic.declaredFields == [.relativeY])
    #expect(programmatic == MusicXMLStyle(position: .init(relativeY: -3.5)))
    var provenanceOnly = programmatic
    provenanceOnly.sourceAttributes = .init(["relative-y": "999"])
    #expect(provenanceOnly.position.relativeY == -3.5 && provenanceOnly != programmatic)
}
