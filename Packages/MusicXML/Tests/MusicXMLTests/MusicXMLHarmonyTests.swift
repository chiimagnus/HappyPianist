import Foundation
import MusicXML
import Testing

private enum HarmonySDKFixture {
    static let kinds = "major minor augmented diminished dominant major-seventh minor-seventh diminished-seventh augmented-seventh half-diminished major-minor major-sixth minor-sixth dominant-ninth major-ninth minor-ninth dominant-11th major-11th minor-11th dominant-13th major-13th minor-13th suspended-second suspended-fourth Neapolitan Italian French German pedal power Tristan other none".split(separator: " ").map(String.init)
    static func document(_ measures: [String], timewise: Bool) -> String {
        let root = timewise ? "score-timewise" : "score-partwise"
        let body = measures.enumerated().map { index, value in
            "<measure number=\"\(index + 1)\">\(timewise ? "<part id=\"P1\">\(value)</part>" : value)</measure>"
        }.joined()
        return "<\(root) version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list>\(timewise ? body : "<part id=\"P1\">\(body)</part>")</\(root)>"
    }
    static func attributes(_ divisions: Int = 1, beats: Int = 4) -> String {
        "<attributes><divisions>\(divisions)</divisions><key><fifths>2</fifths><mode>major</mode></key><time><beats>\(beats)</beats><beat-type>4</beat-type></time><staves>2</staves><clef number=\"1\"><sign>G</sign><line>2</line></clef><clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>"
    }
    static func note(_ duration: Int = 1, staff: Int = 2, voice: Int = 9, grace: Bool = false, chord: Bool = false,
                     rest: Bool = false, cue: Bool = false) -> String {
        "<note>\(grace ? "<grace/>" : cue ? "<cue/>" : "")\(chord ? "<chord/>" : "")\(rest ? "<rest/>" : "<pitch><step>D</step><octave>3</octave></pitch>")\(grace ? "" : "<duration>\(duration)</duration>")<voice>\(voice)</voice><type>quarter</type><staff>\(staff)</staff></note>"
    }
    static func figure(_ content: String = "<figure-number>6</figure-number>", attributes: String = "", duration: String = "") -> String {
        "<figured-bass \(attributes)><figure>\(content)</figure>\(duration.isEmpty ? "" : "<duration>\(duration)</duration>")</figured-bass>"
    }
    static func parse(_ xml: String, name: String) throws -> MusicXMLScore {
        if let path = ProcessInfo.processInfo.environment["HAPPYPIANIST_HARMONY_SDK_EVIDENCE"] {
            let directory = URL(fileURLWithPath: path)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(xml.utf8).write(to: directory.appendingPathComponent(name + ".musicxml"))
        }
        return try MusicXMLParser(ticksPerQuarter: 480).parse(data: Data(xml.utf8))
    }
    static func harmony(_ value: MusicXMLHarmonicNotation) throws -> MusicXMLHarmony {
        guard case let .harmony(harmony) = value.content else { throw FixtureError.unexpectedContent }
        return harmony
    }
    enum FixtureError: Error { case unexpectedContent }
}

@Test(arguments: [false, true])
private func harmonySDKParsesEverySchemaKindWithOriginalIdentity(timewise: Bool) throws {
    let body = HarmonySDKFixture.kinds.enumerated().map { index, kind in
        "<harmony id=\"h\(index)\"><root><root-step>D</root-step></root><kind>\(kind)</kind><staff>2</staff></harmony>"
    }.joined()
    let xml = HarmonySDKFixture.document([HarmonySDKFixture.attributes() + body + HarmonySDKFixture.note(4)], timewise: timewise)
    let score = try HarmonySDKFixture.parse(xml, name: "all-kinds-\(timewise)")
    #expect(Set(MusicXMLHarmony.Kind.allCases.map(\.rawValue)) == Set(HarmonySDKFixture.kinds))
    #expect(score.harmonicNotations.count == 33 && score.writtenDirections.isEmpty)
    for (index, item) in score.harmonicNotations.enumerated() {
        let value = try HarmonySDKFixture.harmony(item)
        #expect(value.chords.count == 1 && value.chords[0].kind?.rawValue == HarmonySDKFixture.kinds[index])
        #expect(item.sourceOrdinal == index && item.sourceMeasureID.sourceMeasureIndex == 1)
        #expect(item.staff == 2 && item.offsetTicks == 0 && item.anchorNoteID == nil)
        #expect(item.sourceElement?.attributes["id"] == "h\(index)" && item.sourceReference != nil)
        #expect(item.sourceElement?.children.first { $0.name == "kind" }?.text == HarmonySDKFixture.kinds[index])
    }
    #expect(score.notes.count == 1 && score.notes[0].durationTicks == 1920)
    #expect(score.source?.originalData == Data(xml.utf8))
}

@Test(arguments: ["dominant", " dominant ", "Dominant", "\u{00A0}dominant\u{00A0}"])
private func harmonySDKKeepsStringTokensStrictAndTokenAttributesCollapsed(kind: String) throws {
    let xml = HarmonySDKFixture.document([HarmonySDKFixture.attributes() + """
    <harmony arrangement=" &#x9;horizontal&#xA; " type=" explicit " print-object=" yes ">
    <root><root-step text=" &#x9;Re&#xD;&#xA; ">D</root-step><root-alter location=" left " print-object=" no "> 1 </root-alter></root>
    <kind use-symbols=" yes " text="">\(kind)</kind><staff>2</staff></harmony>
    """ + HarmonySDKFixture.note(4)], timewise: false)
    let score = try HarmonySDKFixture.parse(xml, name: kind == "dominant" ? "lexical-valid" : "invalid-kind-\(kind.unicodeScalars.map { String($0.value) }.joined(separator: "-"))")
    let declaration = try #require(score.harmonicNotations.first)
    let value = try HarmonySDKFixture.harmony(declaration)
    let chord = try #require(value.chords.first)
    #expect(value.arrangement == .horizontal && value.analysisType == .explicit)
    #expect(declaration.isPrintObjectVisible == true && !declaration.hasUnsupportedVisibility)
    #expect(chord.kind == (kind == "dominant" ? .dominant : nil))
    #expect(chord.hasUnsupportedDeclaration == (kind != "dominant"))
    #expect(chord.kindText == "" && chord.useSymbols == true)
    guard case let .root(pitch) = chord.base else { Issue.record("root lost"); return }
    #expect(pitch.step == .d && pitch.text == "Re")
    #expect(pitch.alteration?.location == .left && pitch.alteration?.isPrintObjectVisible == false)
    #expect(declaration.sourceElement?.attributes["arrangement"] == " \thorizontal\n ")
    #expect(declaration.sourceElement?.children.first { $0.name == "kind" }?.text == kind)
}

@Test(arguments: [false, true])
private func harmonySDKRetainsCompoundAnalysesAndEveryDegreeFact(timewise: Bool) throws {
    let xml = HarmonySDKFixture.document([HarmonySDKFixture.attributes() + """
    <harmony arrangement="diagonal" type="alternate" color="#FF0000" default-x="15" relative-y="-5">
    <root><root-step text="Ré">D</root-step><root-alter>0.5</root-alter></root>
    <kind text="dom" use-symbols="yes" stack-degrees="yes" parentheses-degrees="yes" bracket-degrees="yes">dominant</kind>
    <inversion text="first">1</inversion><bass arrangement="vertical"><bass-step>A</bass-step><bass-alter print-object="no">-1</bass-alter></bass>
    <degree print-object="no"><degree-value symbol="major" text="ninth">9</degree-value><degree-alter plus-minus="yes">1</degree-alter><degree-type text="added">add</degree-type></degree>
    <degree><degree-value>5</degree-value><degree-alter>-1</degree-alter><degree-type>alter</degree-type></degree>
    <degree><degree-value>3</degree-value><degree-alter>0</degree-alter><degree-type>subtract</degree-type></degree>
    <numeral><numeral-root text="♭III">3</numeral-root><numeral-alter location="left">-1</numeral-alter><numeral-key print-object="yes"><numeral-fifths>2</numeral-fifths><numeral-mode>minor</numeral-mode></numeral-key></numeral><kind>major</kind>
    <function>  V / ii  </function><kind>minor</kind>
    <offset>1</offset><staff>2</staff>
    </harmony>
    """ + HarmonySDKFixture.note(4)], timewise: timewise)
    let score = try HarmonySDKFixture.parse(xml, name: "compound-\(timewise)")
    let item = try #require(score.harmonicNotations.first)
    let value = try HarmonySDKFixture.harmony(item)
    #expect(value.chords.count == 3 && value.arrangement == .diagonal && value.analysisType == .alternate)
    let chord = value.chords[0]
    #expect(chord.kindText == "dom" && chord.inversion?.value == 1 && chord.inversion?.text == "first")
    #expect(chord.bass?.arrangement == .vertical && chord.bass?.pitch.alteration?.isPrintObjectVisible == false)
    #expect(chord.degrees.map(\.type) == [.add, .alter, .subtract])
    #expect(chord.degrees[0].valueText == "ninth" && chord.degrees[0].symbol == .major)
    #expect(chord.degrees[0].plusMinus == true && chord.degrees[0].typeText == "added" && chord.degrees[0].isPrintObjectVisible == false)
    guard case let .numeral(numeral) = value.chords[1].base else { Issue.record("numeral lost"); return }
    #expect(numeral.value == 3 && numeral.text == "♭III" && numeral.key?.fifths == 2 && numeral.key?.mode == .minor)
    guard case let .function(function) = value.chords[2].base else { Issue.record("function lost"); return }
    #expect(function.text == "  V / ii  ")
    let visit = try #require(score.resolvedHarmonicNotations().first)
    #expect(visit.tick == 0 && visit.musicalOriginTick == 0) // default-x wins over appearance offset.
    #expect(visit.effectiveKeySignature?.fifths == 2)
}

@Test(arguments: ["note", "rest", "cue"], [false, true])
private func figuredBassSDKAttachesBySourceOrderSkippingGraceAndChord(owner: String, timewise: Bool) throws {
    let figures = HarmonySDKFixture.figure("<prefix>sharp</prefix><figure-number>6</figure-number><suffix>slash</suffix>")
    let xml = HarmonySDKFixture.document([HarmonySDKFixture.attributes()
        + HarmonySDKFixture.note()
        + figures + HarmonySDKFixture.note(grace: true) + HarmonySDKFixture.note(chord: true)
        + HarmonySDKFixture.note(rest: owner == "rest", cue: owner == "cue")], timewise: timewise)
    let score = try HarmonySDKFixture.parse(xml, name: "owner-\(owner)-\(timewise)")
    let item = try #require(score.harmonicNotations.first)
    let target = try #require(score.notes.last)
    #expect(item.anchorNoteID == target.sourceID && target.sourceID?.sourceOrdinal == 3)
    let visit = try #require(score.resolvedHarmonicNotations().first)
    #expect(visit.anchorNoteID == target.performedID && visit.scope.staff == 2 && visit.scope.voice == 9)
    #expect(visit.tick == target.tick && visit.issue == nil)
    guard case let .figuredBass(value) = item.content else { Issue.record("figures lost"); return }
    #expect(value.figures[0].prefix?.sourceText == "sharp" && value.figures[0].number?.text == "6")
    #expect(value.figures[0].suffix?.kind == .overstrike(.slash))
}

@Test(arguments: [false, true])
private func figuredBassSDKDurationOnlyMovesFigurePositionsAcrossDivisions(timewise: Bool) throws {
    for divisions in [2, 3] {
        let halfBeat = divisions == 2 ? "1" : "1.5"
        let a = HarmonySDKFixture.figure(duration: halfBeat)
        let b = HarmonySDKFixture.figure("<figure-number>5</figure-number>", duration: halfBeat)
        let xml = HarmonySDKFixture.document([HarmonySDKFixture.attributes(divisions)
            + a + b + HarmonySDKFixture.note(divisions) + HarmonySDKFixture.note(divisions)], timewise: timewise)
        let score = try HarmonySDKFixture.parse(xml, name: "duration-\(divisions)-\(timewise)")
        let visits = score.resolvedHarmonicNotations()
        #expect(visits.map(\.tick) == [0, 240] && visits.map(\.durationTicks) == [240, 240])
        #expect(score.notes.map(\.tick) == [0, 480] && score.notes.map(\.durationTicks) == [480, 480])
        #expect(Set(score.harmonicNotations.compactMap(\.anchorNoteID)).count == 1)
        #expect(score.harmonicNotations.map(\.anchorOffsetTicks) == [0, 240])
    }
}

@Test(arguments: [false, true])
private func figuredBassSDKResolvesCrossMeasureOrMissingOwnerWithoutInventingOne(timewise: Bool) throws {
    let xml = HarmonySDKFixture.document([
        HarmonySDKFixture.attributes(beats: 1) + "<barline location=\"left\"><repeat direction=\"forward\"/></barline>"
            + HarmonySDKFixture.note() + HarmonySDKFixture.figure()
            + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>",
        HarmonySDKFixture.note(grace: true) + HarmonySDKFixture.note()
            + HarmonySDKFixture.figure("<figure-number>4</figure-number>")
    ], timewise: timewise)
    let score = try HarmonySDKFixture.parse(xml, name: "cross-measure-\(timewise)")
    #expect(score.harmonicNotations[0].anchorNoteID?.sourceMeasureIndex == 2)
    #expect(score.harmonicNotations[1].attachmentIssue == .missingFollowingNote)
    #expect(score.resolvedHarmonicNotations()[0].issue == nil)
    #expect(score.resolvedHarmonicNotations()[0].anchorNoteID == score.notes.last?.performedID)
    let expansion = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
    #expect(expansion.approximationReason == nil && expansion.didExpand)
    let visits = expansion.score.resolvedHarmonicNotations()
    #expect(visits.count == 3)
    #expect(visits[0].issue == .unavailableNoteOccurrence && visits[0].anchorNoteID == nil)
    #expect(visits[1].issue == nil && visits[1].anchorNoteID?.sourceID.sourceMeasureIndex == 2)
    #expect(visits[2].issue == .missingFollowingNote)
}

@Test(arguments: [false, true])
private func figuredBassSDKPairsExtensionsByVisitRowAndEditorialState(timewise: Bool) throws {
    func stack(_ role: String, reference: Bool = false) -> String {
        "<figured-bass><figure><figure-number>6</figure-number><extend type=\"\(role)\"/><level reference=\"\(reference ? "yes" : "no")\">A</level></figure><figure><figure-number>4</figure-number><extend type=\"\(role)\"/></figure></figured-bass>"
    }
    let xml = HarmonySDKFixture.document([
        HarmonySDKFixture.attributes(beats: 1) + "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" + stack("start") + HarmonySDKFixture.note(),
        stack("continue") + HarmonySDKFixture.note(),
        stack("stop") + HarmonySDKFixture.note() + "<barline location=\"right\"><repeat direction=\"backward\"/></barline>"
    ], timewise: timewise)
    let score = try HarmonySDKFixture.parse(xml, name: "extensions-repeat-\(timewise)")
    let expanded = MusicXMLStructureExpander().expandStructureIfPossible(score: score)
    #expect(expanded.approximationReason == nil)
    let visits = expanded.score.resolvedHarmonicNotations()
    #expect(visits.count == 6 && visits.map { $0.extensionSpans.count } == [2, 2, 0, 2, 2, 0])
    #expect(visits.allSatisfy { $0.unresolvedExtensionIndices.isEmpty })
    for (a, b) in [(0, 1), (1, 2), (3, 4), (4, 5)] {
        #expect(visits[a].extensionSpans.map(\.figureIndex) == [0, 1])
        #expect(visits[a].extensionSpans.allSatisfy { $0.end?.measure == visits[b].measure.occurrenceID && $0.endTick == visits[b].tick })
    }
    let mismatch = HarmonySDKFixture.document([HarmonySDKFixture.attributes(beats: 2) + stack("start")
        + HarmonySDKFixture.note() + stack("stop", reference: true) + HarmonySDKFixture.note()], timewise: timewise)
    let isolated = try HarmonySDKFixture.parse(mismatch, name: "extensions-editorial-\(timewise)").resolvedHarmonicNotations()
    #expect(isolated[0].extensionSpans.map(\.figureIndex) == [1])
    #expect(isolated[0].unresolvedExtensionIndices == [0] && isolated[1].unresolvedExtensionIndices == [0])
}

@Test
private func figuredBassSDKRetainsInvalidDeclarationsAndRecoversAtNextOwner() throws {
    let invalid = HarmonySDKFixture.figure(duration: "bad")
    let xml = HarmonySDKFixture.document([HarmonySDKFixture.attributes()
        + invalid + HarmonySDKFixture.figure() + HarmonySDKFixture.note()
        + HarmonySDKFixture.figure("<figure-number>5</figure-number><extend/>") + HarmonySDKFixture.note()
        + HarmonySDKFixture.figure("<figure-number>4</figure-number><extend type=\"START\"/>") + HarmonySDKFixture.note()
    ], timewise: false)
    let score = try HarmonySDKFixture.parse(xml, name: "invalid-duration-extend")
    let visits = score.resolvedHarmonicNotations()
    #expect(visits.map(\.issue) == [.invalidDuration, .invalidDuration, nil, nil])
    #expect(visits[2].extensionSpans.count == 1 && visits[2].extensionSpans[0].end == nil)
    #expect(visits[2].extensionSpans[0].endTick == 960)
    #expect(visits[3].extensionSpans.isEmpty && visits[3].unresolvedExtensionIndices == [0])
    #expect(score.notes.map(\.tick) == [0, 480, 960])
    #expect(score.harmonicNotations[0].sourceElement?.children.last?.text == "bad")
}

@Test
private func figuredBassSDKPreservesTextAndInvalidBooleanInsteadOfCoercing() throws {
    let xml = HarmonySDKFixture.document([HarmonySDKFixture.attributes() + """
    <figured-bass parentheses="YES" print-object=" yes "><figure><prefix>  literal  </prefix><figure-number>  6  </figure-number><suffix>  / </suffix><extend type=" &#x9;start&#xA; "/><footnote>source</footnote><level size="cue" bracket="yes">editor</level></figure></figured-bass>
    """ + HarmonySDKFixture.note()], timewise: false)
    let score = try HarmonySDKFixture.parse(xml, name: "invalid-figure-booleans")
    let item = try #require(score.harmonicNotations.first)
    guard case let .figuredBass(figures) = item.content else { Issue.record("figures lost"); return }
    #expect(item.isPrintObjectVisible == nil && item.hasUnsupportedVisibility)
    #expect(figures.parentheses == nil && figures.hasUnsupportedDeclaration)
    #expect(figures.figures[0].prefix?.kind == .text("  literal\u{00A0} "))
    #expect(figures.figures[0].number?.text == "  6\u{00A0} ")
    #expect(figures.figures[0].suffix?.kind == .text("  / "))
    #expect(figures.figures[0].extensionLine?.role == .start)
    #expect(figures.figures[0].editorial?.footnote?.text == "source")
    #expect(figures.figures[0].editorial?.size == .cue && figures.figures[0].editorial?.bracket == true)
}


@Test(arguments: [
    "<root><root-step>d</root-step></root><kind>dominant</kind>",
    "<numeral><numeral-root>8</numeral-root></numeral><kind>major</kind>",
    "<root><root-step>D</root-step></root><kind>major</kind><inversion>-1</inversion>",
    "<root><root-step>D</root-step></root><kind>major</kind><bass><bass-step>H</bass-step></bass>",
    "<root><root-step>D</root-step></root><kind>major</kind><degree><degree-value>9</degree-value><degree-alter>1e2</degree-alter><degree-type>add</degree-type></degree>",
    "<numeral><numeral-root>3</numeral-root><numeral-key><numeral-fifths>2</numeral-fifths><numeral-mode> MAJOR </numeral-mode></numeral-key></numeral><kind>major</kind>",
    "<root><root-step>D</root-step><root-alter>unknown</root-alter></root><kind>major</kind>"
])
private func harmonySDKUnsupportedNestedDeclarationsRemainExplicit(children: String) throws {
    let xml = HarmonySDKFixture.document([HarmonySDKFixture.attributes()
        + "<harmony>\(children)</harmony>" + HarmonySDKFixture.note()], timewise: false)
    let score = try HarmonySDKFixture.parse(xml, name: "invalid-nested-\(children.utf8.reduce(UInt64(0)) { ($0 &* 31) &+ UInt64($1) })")
    let declaration = try #require(score.harmonicNotations.first)
    let harmony = try HarmonySDKFixture.harmony(declaration)
    #expect(harmony.hasUnsupportedDeclaration && harmony.chords[0].hasUnsupportedDeclaration)
    #expect(declaration.sourceElement != nil && score.source?.originalData == Data(xml.utf8))
}

@Test(arguments: ["absent", "yes", "no", "xml-whitespace", "uppercase", "nbsp", "empty"])
private func figuredBassSDKKeepsPrintSpacingDeclarationAndLexicalState(input: String) throws {
    let token: String? = switch input {
    case "absent": nil
    case "xml-whitespace": " &#x9;yes&#xD;&#xA; "
    case "uppercase": "YES"
    case "nbsp": "\u{00A0}yes\u{00A0}"
    case "empty": ""
    default: input
    }
    let expected: Bool? = switch input {
    case "yes", "xml-whitespace": true
    case "no": false
    default: nil
    }
    let unsupported = ["uppercase", "nbsp", "empty"].contains(input)
    let xml = HarmonySDKFixture.document([HarmonySDKFixture.attributes()
        + HarmonySDKFixture.figure(attributes: "print-object=\"no\"" + (token.map { " print-spacing=\"\($0)\"" } ?? ""))
        + HarmonySDKFixture.note()], timewise: false)
    let score = try HarmonySDKFixture.parse(xml, name: (unsupported ? "invalid-" : "") + "print-spacing-" + input)
    let declaration = try #require(score.harmonicNotations.first)
    guard case let .figuredBass(value) = declaration.content else { Issue.record("figures lost"); return }
    #expect(value.isPrintSpacingPreserved == expected && value.hasUnsupportedPrintSpacing == unsupported)
    #expect(value.hasUnsupportedDeclaration == unsupported && declaration.isPrintObjectVisible == false)
    #expect(declaration.sourceElement?.attributes["print-spacing"] == (input == "xml-whitespace" ? " \tyes\r\n " : token))
    #expect(score.notes.count == 1 && score.notes[0].tick == 0 && score.notes[0].durationTicks == 480)
}

@Test(arguments: ["absent", "2", " +002 ", "0", "-1", "\u{00A0}2\u{00A0}"])
private func harmonySDKStaffDeclarationKeepsAbsenceSeparateFromInvalid(token: String) throws {
    let invalid = ["0", "-1", "\u{00A0}2\u{00A0}"].contains(token)
    let staff = token == "absent" ? "" : "<staff>\(token)</staff>"
    let xml = HarmonySDKFixture.document([HarmonySDKFixture.attributes()
        + "<harmony><root><root-step>D</root-step></root><kind>dominant</kind>\(staff)</harmony>"
        + HarmonySDKFixture.note()], timewise: false)
    let score = try HarmonySDKFixture.parse(xml, name: (invalid ? "invalid-" : "") + "staff-" + token.unicodeScalars.map { String($0.value) }.joined(separator: "-"))
    let declaration = try #require(score.harmonicNotations.first)
    let visit = try #require(score.resolvedHarmonicNotations().first)
    #expect(declaration.staff == (invalid || token == "absent" ? nil : 2))
    #expect((declaration.attachmentIssue != nil) == invalid)
    #expect(visit.issue == declaration.attachmentIssue)
    #expect(declaration.sourceElement?.children.first { $0.name == "staff" }?.text == (token == "absent" ? nil : token))
    #expect(declaration.sourceReference != nil && score.notes.count == 1)
}
