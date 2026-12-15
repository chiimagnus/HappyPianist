import CryptoKit
import Foundation
import MusicXML
import Testing

private func publicNotationScore(_ body: String) throws -> MusicXMLScore {
    try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data("""
    <score-partwise><part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>\(body)</measure></part></score-partwise>
    """.utf8))
}
private func publicNotationNote(_ content: String, chord: Bool = false, step: String = "C") -> String {
    "<note>\(chord ? "<chord/>" : "")<pitch><step>\(step)</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type><notations>\(content)</notations></note>"
}

@Test(arguments: ["score-part", "score-instrument", "midi-instrument"])
func publicGuardedMetadataNamesKeepTheFrozenUnknownOrnamentFallback(name: String) throws {
    // Byte-for-byte original cases from legacy-supplement/attempt-03.
    let data = Data(("<score-partwise><part id=\"P1\"><measure number=\"1\"><attributes><divisions>1</divisions></attributes>"
        + publicNotationNote("<ornaments><" + name + " id=\"x\">token</" + name + "><turn/></ornaments>")
        + "</measure></part></score-partwise>").utf8)
    let hashes = [
        "score-part": "a786c2eb38ca55d4572b3ba29169bb7464bea801a189eff307b967301f023e37",
        "score-instrument": "e6dabcd2d9ec0cb7ae9c067237f74255366025438d2dcc22165c0361aa53d124",
        "midi-instrument": "b5a3754bb78928bbecb8e0bc50e7d4dc999a9b89c7265f9c6557c102105fd5a9"
    ]
    #expect(SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == hashes[name])
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    #expect(score.partMetadata.isEmpty && score.notes.count == 1 && score.measures.count == 1)
    let note = try #require(score.notes.first)
    #expect(note.sourceID?.description == "P1:1:1:null:null:0")
    #expect(note.writtenPitch == .init(step: "C", octave: 4, alter: 0))
    #expect(note.tick == 0 && note.durationTicks == 3840 && note.hasExplicitDuration && note.isSoundingNote)
    #expect(note.writtenRhythm?.noteType == .quarter && note.writtenRhythm?.duration.units == 1)
    let notations = note.performanceNotations
    #expect(notations.map(\.kind) == [.other, .turn])
    #expect(notations.map(\.rawElementToken) == [name, "turn"])
    #expect(notations.map(\.sourceID?.sourceOrdinal) == [0, 1])
    // Source text preserves the empty element; playback treats it separately.
    #expect(notations.map(\.textToken) == ["token", ""])
    #expect(notations[0].sourceAttributes == .init(["id": "x"]))
    #expect(notations[0].ornament == nil && notations[1].ornament == .turn(isInverted: false, isSlashed: false, isDelayed: false))
    #expect(score.source?.originalData == data)
}

@Test func publicFingeringKeepsDeclaredIdentityAndResolvedPlacementSeparate() throws {
    // above-below is case-sensitive xs:token; only XML whitespace collapses.
    let cases: [(String?, MusicXMLPlacement?, MusicXMLPlacement?)] = [
        (nil, nil, nil), ("", .unsupported(""), nil), (" ", .unsupported(""), nil),
        ("above", .above, .above), ("below", .below, .below),
        ("Above", .unsupported("Above"), nil), ("Below", .unsupported("Below"), nil),
        ("ABOVE", .unsupported("ABOVE"), nil), ("BELOW", .unsupported("BELOW"), nil),
        (" below ", .below, .below), (" unknown ", .unsupported("unknown"), nil),
        ("\u{00A0}below\u{00A0}", .unsupported("\u{00A0}below\u{00A0}"), nil)
    ]
    for (token, expected, resolved) in cases {
        let attr = token.map { "placement=\"\($0)\"" } ?? ""
        let parsed = try publicNotationScore(publicNotationNote("<technical><fingering \(attr) default-y=\"12.5\" color=\"#80112233\" font-size=\"13.5\" font-weight=\"bold\">2</fingering></technical>"))
        let fingering = try #require(parsed.notes.first?.fingerings.first)
        #expect(fingering.placement == expected && fingering.placementToken == expected?.rawValue)
        #expect(fingering.appearance.resolvedPlacement == resolved)
        #expect(fingering.appearance.style.sourceAttributes.sourceValue(for: "placement") == token)
        #expect(fingering.appearance.style.position.defaultY == 12.5)
        #expect(fingering.appearance.style.color == 0x80112233)
        #expect(fingering.appearance.style.fontSize == .points(13.5) && fingering.appearance.style.fontWeight == .bold)
        let programmatic = MusicXMLFingering(text: "2", appearance: fingering.appearance)
        #expect(programmatic.sourceID == nil && programmatic.appearance == fingering.appearance)
        #expect(programmatic.placement == expected && programmatic.appearance.resolvedPlacement == resolved)
    }
    let upper = MusicXMLFingering(text: "2", appearance: .init(style: .init(placement: .unsupported("BELOW"))))
    let lower = MusicXMLFingering(text: "2", appearance: .init(style: .init(placement: .below)))
    #expect(upper != lower && Set([upper, lower]).count == 2)
    #expect(upper.appearance.resolvedPlacement == nil && lower.appearance.resolvedPlacement == .below)
}

@Test func publicEmptyHiddenAndReferenceFingeringsKeepOriginalOrdinals() throws {
    let source = try publicNotationScore("""
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
    <notations><technical><fingering>2</fingering><fingering> </fingering></technical></notations>
    <notations print-object="no"><technical><fingering color="#FF0000">3</fingering></technical></notations>
    <notations><level reference="yes">reference</level><technical><fingering>4</fingering></technical></notations></note>
    """)
    let note = try #require(source.notes.first)
    #expect(note.fingerings.map(\.text) == ["2", "3", "4"])
    #expect(note.fingerings.map(\.sourceID?.sourceOrdinal) == [0, 2, 3])
    #expect(note.fingerings.map(\.appearance.isPrintObjectVisible) == [true, false, true])
    #expect(note.appearance.notationEditorial[3]?.isReference == true)
    #expect(note.fingerings[1].appearance.style.color == 0xffff0000)
    var repeatedInput = source
    repeatedInput.repeatDirectives = [.init(partID: "P1", measureNumber: 1, direction: .backward)]
    let repeated = MusicXMLStructureExpander().expandStructureIfPossible(score: repeatedInput)
    #expect(repeated.didExpand && repeated.score.notes.map(\.fingerings) == [note.fingerings, note.fingerings])
}

@Test func publicFermataPlacementDoesNotRewriteItsLocalOrientationOrEditorialFact() throws {
    let roots: [String?] = [nil, "above", "below", " below ", "BELOW", "", "unknown"]
    let locals: [String?] = [nil, "upright", "inverted", " inverted ", "UPRIGHT", "", "unknown"]
    let expectedLocal: [MusicXMLFermataAppearance.Orientation?] = [.upright, .upright, .inverted, .inverted, nil, nil, nil]
    let fallback: [MusicXMLPlacement?] = [nil, .above, .below, .below, nil, nil, nil]
    for (index, local) in locals.enumerated() {
        let localAttr = local.map { " type=\"\($0)\"" } ?? ""
        let parsed = try publicNotationScore(publicNotationNote("<fermata\(localAttr) color=\"#112233\">square</fermata>"))
        let original = try #require(parsed.fermataEvents.first)
        let appearance = try #require(original.appearance)
        #expect(appearance.orientation == expectedLocal[index] && appearance.hasExplicitOrientation == (local != nil))
        for (rootIndex, root) in roots.enumerated() {
            for attached in [false, true] {
                for reference in [false, true] {
                    let editorial = reference ? MusicXMLEditorial(level: .init(text: "ref", reference: true)) : nil
                    let event = MusicXMLFermataEvent(tick: 0, scope: .init(partID: "P1"),
                        source: attached ? .noteNotations : .directionType,
                        placementToken: root, sourceNoteID: attached ? original.sourceNoteID : nil,
                        appearance: appearance, editorial: editorial)
                    let expected: MusicXMLPlacement?
                    if index == 0 && !attached && (rootIndex == 2 || rootIndex == 3) { expected = .below }
                    else if let orientation = expectedLocal[index] { expected = orientation == .upright ? .above : .below }
                    else { expected = fallback[rootIndex] }
                    #expect(event.resolvedPlacement == expected)
                    #expect(event.appearance == appearance && event.appearance?.shape == .square)
                    #expect(event.appearance?.style.color == 0xff112233)
                    #expect(event.editorial?.isReference == (reference ? true : nil))
                }
            }
        }
    }
}

@Test func publicParsedNoteLineAndBarlineKeepDistinctUnsupportedPlacementsAndPresence() throws {
    let tokens: [String?] = [nil, "", "unknown-A", "unknown-B", " below ", "BELOW", "below"]
    for token in tokens {
        let attr = token.map { "placement=\"\($0)\"" } ?? ""
        let score = try publicNotationScore(
            publicNotationNote("<glissando type=\"start\" \(attr) default-y=\"bad\" relative-y=\"NaN\"/>")
            + publicNotationNote("<glissando type=\"stop\"/>", step: "D")
            + "<barline><wavy-line type=\"continue\" \(attr) default-y=\"bad\" relative-y=\"NaN\"/></barline>")
        let line = try #require(score.notes.first?.performanceNotations.first)
        let normalized = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        let expectedNote = normalized.map { MusicXMLPlacement(rawValue: $0) ?? .unsupported($0) }
        #expect(line.placement == expectedNote)
        #expect(line.sourceAttributes.sourceValue(for: "placement") == token)
        #expect(line.line.style.position.defaultY == nil && line.line.style.position.relativeY == nil)
        #expect(line.line.style.declaredFields.isSuperset(of: [.defaultY, .relativeY]))
        let bar = try #require(score.writtenBarlines.first)
        let continuation = try #require(bar.lineContinuations.first)
        let expectedBar = expectedNote // The same above-below XSD type applies at the barline.
        #expect(continuation.content.style.style.placement == expectedBar)
        #expect(continuation.content.style.style.declaredFields.isSuperset(of: [.defaultY, .relativeY]))
    }
    #expect(MusicXMLPlacement.unsupported("unknown-A") != .unsupported("unknown-B"))
}

@Test func publicTupletDefaultsAndUnsupportedDeclarationsAreAvailableWithoutRawParsing() throws {
    let tokens: [String?] = [nil, "", " actual ", "both", "none", "ACTUAL", "unknown"]
    for token in tokens {
        let attrs = token.map { "show-number=\"\($0)\" show-type=\"\($0)\" line-shape=\"\($0)\"" } ?? ""
        let parsed = try publicNotationScore(publicNotationNote("<tuplet type=\"start\" \(attrs)/>"))
        let tuplet = try #require(parsed.notes.first?.tuplets.first)
        let normalized = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        let display = normalized.flatMap(MusicXMLTupletDisplayMode.init(rawValue:))
        #expect(tuplet.showNumber == display && tuplet.showType == display)
        // An omitted declaration defaults to actual; an unsupported explicit one stays hidden.
        #expect(tuplet.showNumberToken == token && tuplet.showTypeToken == token && tuplet.lineShapeToken == token)
        #expect(tuplet.resolvedShowNumber == (display ?? (token == nil ? .actual : .none)))
        #expect(tuplet.resolvedShowType == (display ?? .none))
        #expect(tuplet.resolvedLineShape == .straight)
        if token != nil {
            #expect(tuplet.unsupportedDisplayTokens.count == (display == nil ? 3 : 1))
        } else { #expect(tuplet.unsupportedDisplayTokens.isEmpty) }
    }
    let typed = MusicXMLTuplet(role: .start, showNumber: .both, showType: .actual, lineShape: .curved,
        actual: .init(number: 7, noteType: .eighth, dotCount: 2), normal: .init(number: 4, noteType: .quarter))
    #expect(typed.resolvedShowNumber == .both && typed.resolvedShowType == .actual && typed.resolvedLineShape == .curved)
    #expect(typed.actual?.number == 7 && typed.actual?.dotCount == 2 && typed.normal?.noteType == .quarter)
}

@Test func publicDirectionLineAndPedalPointDefaultsRemainSeparate() throws {
    let tokens: [String?] = [nil, "yes", "no", "", "unknown", "YES", " yes "]
    for role in ["start", "continue", "stop", "change"] {
        for token in tokens {
            let attr = token.map { "line=\"\($0)\"" } ?? ""
            let parsed = try publicNotationScore("<direction><direction-type><pedal type=\"\(role)\" \(attr)/></direction-type></direction>"
                + publicNotationNote(""))
            let content = try #require(parsed.writtenDirections.first?.content)
            let line = try #require(content.line)
            let validYes = token == "yes" || token == " yes " // yes-no derives from xs:token.
            let expected: Bool? = validYes ? true : token == "no" ? false
                : token == nil ? (role == "start" ? false : nil) : role != "start"
            #expect(line.printsLine == expected)
            for inherited in [false, true] {
                let point = content.resolvedPoint(pedalLine: inherited)
                let hasLine = validYes || (token == nil && inherited)
                let expectedPoint = role != "continue" && !hasLine
                #expect((point != nil) == expectedPoint)
            }
        }
    }
    for token in tokens {
        let attr = token.map { "sign=\"\($0)\"" } ?? ""
        let content = try #require(publicNotationScore("<direction><direction-type><pedal type=\"start\" line=\"yes\" \(attr)/></direction-type></direction>" + publicNotationNote("")).writtenDirections.first?.content)
        #expect((content.resolvedPoint() != nil) == (token == "yes" || token == " yes "))
    }
}

@Test func publicOrnamentPlaybackUsesTypedDeclarationsAndKeepsFullUnsupportedCounts() throws {
    let alteredStyle = MusicXMLStyle(placement: .below, sourceAttributes: .init(["placement": "above", "type": "stop", "number": "99"]))
    let typed = MusicXMLPerformanceNotation(kind: .glissando, role: .start, numberLevel: .init(value: 2, rawValue: "stale"),
        playbackMatchingNumber: "programmatic-A", line: .init(style: alteredStyle))
    #expect(typed.playbackRole == .start && typed.playbackMatchingNumber == "programmatic-A" && typed.playbackPlacement == .below)
    for (token, expected) in [("natural", 0), ("sharp", 1), ("flat", -1), ("double-sharp", 2), ("sharp-sharp", 2), ("flat-flat", -2), ("double-flat", -2)] {
        for spelling in [token, token.uppercased(), " " + token.uppercased() + " "] {
            let score = try publicNotationScore(publicNotationNote("<ornaments><trill-mark/><accidental-mark>\(spelling)</accidental-mark></ornaments>"))
            #expect(score.notes.first?.performanceNotations.last?.playbackAccidentalAlter == expected)
        }
    }
    for value in [Int.min, -1, 0, 1, 8, 9, Int.max] {
        let score = try publicNotationScore(publicNotationNote("<ornaments><tremolo type=\"start\">\(value)</tremolo></ornaments>")
            + publicNotationNote("<ornaments><tremolo type=\"stop\">1</tremolo></ornaments>", step: "D"))
        let start = try #require(score.notes.first?.performanceNotations.first)
        #expect(start.playbackTremoloMarks == value && start.tremolo?.strokes == value)
        #expect(start.writtenTremoloStrokeCount == ((0...8).contains(value) ? value : nil))
        let pairs = MusicXMLDoubleTremoloPairing(notes: score.notes)
        #expect(pairs.spans.isEmpty == (value != 1))
    }
    let group = try publicNotationScore(publicNotationNote("<glissando type=\" START \" number=\" Group-A \" placement=\" BELOW \"/>"))
    let line = try #require(group.notes.first?.performanceNotations.first)
    #expect(line.role == nil && line.playbackRole == .start)
    #expect(line.playbackMatchingNumber == "group-a" && line.playbackPlacement == .below)
}

@Test func publicChordAssociationUsesActualDocumentOrderWithoutProductChordIDs() throws {
    let score = try publicNotationScore(
        publicNotationNote("<ornaments><tremolo type=\"start\">2</tremolo></ornaments>")
        + publicNotationNote("", chord: true, step: "E")
        + publicNotationNote("<ornaments><tremolo type=\"stop\">2</tremolo></ornaments>", step: "D"))
    let ids = try score.notes.map { try #require($0.sourceID) }
    let association = MusicXMLChordAssociation(notes: score.notes)
    #expect(association.sourceIndices == [0, 1, 2])
    #expect(association.chordIDs == [ids[0]: ids[0], ids[1]: ids[0], ids[2]: ids[2]])
    let pairs = MusicXMLDoubleTremoloPairing(notes: score.notes)
    #expect(pairs.spans.count == 1 && pairs.invalidEndpoints.isEmpty)
    #expect(pairs.spans.first?.startChordID == ids[0] && pairs.spans.first?.stopChordID == ids[2])
    var current = score
    current.notes = [score.notes[2], score.notes[0], score.notes[1]]
    #expect(current.source == score.source && current != score)
    #expect(MusicXMLChordAssociation(notes: current.notes).chordIDs[ids[1]] == ids[0])
}

@Test(arguments: [false, true])
func publicCombinedNoteAssociationsPreserveIndependentResults(repeated: Bool) throws {
    var source = try publicNotationScore("""
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
    <beam number="1">begin</beam><notations><tied type="start"/><slur type="start" number="1"/>
    <non-arpeggiate type="bottom" number="1"/><glissando type="start" number="1"/>
    <ornaments><tremolo type="start">2</tremolo></ornaments></notations></note>
    <note><chord/><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
    <notations><non-arpeggiate type="top" number="1"/></notations></note>
    <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
    <beam number="1">end</beam><notations><tied type="stop"/><slur type="stop" number="1"/>
    <glissando type="stop" number="1"/><ornaments><tremolo type="stop">2</tremolo></ornaments></notations></note>
    <note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type>
    <notations><ornaments><wavy-line type="stop" number="2"/></ornaments></notations></note>
    <barline><wavy-line type="continue" number="2"/></barline>
    """)
    if repeated {
        source.repeatDirectives = [.init(partID: "P1", measureNumber: 1, direction: .backward)]
        let result = MusicXMLStructureExpander().expandStructureIfPossible(score: source)
        #expect(result.didExpand)
        source = result.score
    }
    let boundaries = source.writtenBarlines.flatMap(\.lineContinuations)
    let combined = MusicXMLNoteAssociations(notes: source.notes, sourceBarlineContinuations: boundaries)
    #expect(combined.chords == MusicXMLChordAssociation(notes: source.notes))
    #expect(combined.beams == MusicXMLBeamAssociation(notes: source.notes))
    #expect(combined.curves == MusicXMLCurvePairing(notes: source.notes))
    #expect(combined.doubleTremolos == MusicXMLDoubleTremoloPairing(notes: source.notes))
    #expect(combined.noteLines == MusicXMLNoteLinePairing(notes: source.notes, sourceBarlineContinuations: boundaries))
    #expect(combined.nonArpeggiates == MusicXMLNonArpeggiatePairing(notes: source.notes))
    #expect(combined.chords.sourceIndices.count == 4)
    #expect(!combined.beams.membersByNoteID.isEmpty)
    #expect(!combined.curves.spans.isEmpty)
    #expect(!combined.doubleTremolos.spans.isEmpty)
    #expect(!combined.noteLines.spans.isEmpty)
    #expect(!combined.noteLines.invalidEndpoints.isEmpty)
    #expect(!combined.noteLines.unresolvedBarlineContinuations.isEmpty)
    #expect(!combined.nonArpeggiates.spans.isEmpty)
}
