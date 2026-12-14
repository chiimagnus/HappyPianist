import Foundation
import MusicXML
import Testing

struct MusicXMLLineTypeContextTests {
    @Test(arguments: [false, true])
    func directionLineTypesUseSchemaTokensAndExplicitContinuationPresence(timewise: Bool) throws {
        for family in ["bracket", "dashes", "pedal", "octave-shift"] {
            for item in lineTypeCases {
                let start = family == "octave-shift" ? "down" : "start"
                let score = try parseLineTypeContext([
                    "<attributes><divisions>1</divisions></attributes>"
                        + lineTypeDirection(family, role: start, token: "solid") + lineTypeNote(),
                    lineTypeDirection(family, role: "continue", token: item.token) + lineTypeNote(),
                    lineTypeDirection(family, role: "stop", token: nil) + lineTypeNote()
                ], timewise: timewise)
                let endpoints = score.directionLineEndpoints
                try #require(endpoints.count == 3)
                #expect(endpoints.map(\.role) == [.start, .continuation, .stop])
                #expect(endpoints[0].content.style.lineType == .solid)
                checkLineTypeStyle(endpoints[1].content.style, token: item.token, expected: item.expected)
                #expect(endpoints[2].content.style.lineType == nil)
                #expect(!endpoints[2].content.style.declaredFields.contains(.lineType))
                let pairing = MusicXMLDirectionLinePairing(
                    source: endpoints, performed: endpoints, measures: score.measures)
                #expect(pairing.unresolvedSourceEndpoints.isEmpty)
                let span = try #require(pairing.performedSpans.first)
                #expect(pairing.performedSpans.count == 1 && span.endpoints == endpoints)
                #expect(span.endpoints[1].content.style == endpoints[1].content.style)
            }
        }
    }

    @Test(arguments: [false, true])
    func staffLineTypesUseSchemaTokensAcrossSourceStateChanges(timewise: Bool) throws {
        for item in lineTypeCases {
            let first = lineTypeAttributes("solid")
            let next = lineTypeAttributes(item.token)
            let score = try parseLineTypeContext([
                """
                <attributes><divisions>1</divisions><staves>2</staves>
                <staff-details number="1"><line-detail line="1" \(first)/></staff-details></attributes>
                \(lineTypeNote())
                """,
                """
                <attributes><staff-details number="1"><line-detail line="1" \(next)/></staff-details></attributes>
                \(lineTypeNote())
                """
            ], timewise: timewise)
            let timeline = try MusicXMLStaffLayoutTimeline(
                measures: score.measures, attributes: score.writtenAttributes, notes: score.notes)
            let firstLine = try #require(timeline.definition(
                measure: score.measures[0].sourceMeasureID, offset: 0, staff: 1).lineStyles[1])
            let secondLine = try #require(timeline.definition(
                measure: score.measures[1].sourceMeasureID, offset: 0, staff: 1).lineStyles[1])
            #expect(firstLine.appearance.lineType == .solid)
            checkLineTypeStyle(secondLine.appearance, token: item.token, expected: item.expected)
            #expect(secondLine.isVisible)
            let declarations = score.writtenAttributes.compactMap { declaration -> MusicXMLStaffDetails? in
                if case let .staffDetails(details) = declaration.content { return details }
                return nil
            }
            try #require(declarations.count == 2)
            #expect(declarations[1].changes == [.line(number: 1, appearance: secondLine)])
        }
    }

    @Test(arguments: [false, true])
    func barlineContinuationKeepsTypedLineTypeAndSourceAssociation(timewise: Bool) throws {
        for item in lineTypeCases {
            let score = try parseLineTypeContext([
                "<attributes><divisions>1</divisions></attributes>"
                    + lineTypeNote("<ornaments><wavy-line type=\"start\" number=\"1\" line-type=\"solid\"/></ornaments>")
                    + "<barline location=\"right\"><wavy-line type=\"continue\" number=\"1\" \(lineTypeAttributes(item.token))/></barline>",
                lineTypeNote(),
                lineTypeNote("<ornaments><wavy-line type=\"stop\" number=\"1\"/></ornaments>")
            ], timewise: timewise)
            let boundaries = score.writtenBarlines.flatMap(\.lineContinuations)
            let boundary = try #require(boundaries.first)
            #expect(boundaries.count == 1 && boundary.isValid)
            checkLineTypeStyle(boundary.content.style, token: item.token, expected: item.expected)
            let pairing = MusicXMLNoteLinePairing(notes: score.notes, sourceBarlineContinuations: boundaries)
            #expect(pairing.invalidEndpoints.isEmpty && pairing.unresolvedBarlineContinuations.isEmpty)
            let span = try #require(pairing.spans.first)
            #expect(pairing.spans.count == 1 && span.kind == .wavyLine)
            #expect(span.barlineContinuations == boundaries)
            #expect(span.endpoints.first?.notation.line.lineType == .solid)
            #expect(span.endpoints.last?.notation.line.lineType == nil)
        }
    }

    @Test(arguments: [false, true])
    func wedgeAndCurveLineTypesUseTheSameSchemaTokens(timewise: Bool) throws {
        for item in lineTypeCases {
            let attrs = lineTypeAttributes(item.token)
            let score = try parseLineTypeContext([
                "<attributes><divisions>1</divisions></attributes>"
                    + "<direction><direction-type><wedge type=\"crescendo\" number=\"1\" \(attrs)/></direction-type></direction>"
                    + lineTypeNote("<tied type=\"start\" number=\"1\" \(attrs)/><slur type=\"start\" number=\"1\" \(attrs)/>"),
                "<direction><direction-type><wedge type=\"stop\" number=\"1\"/></direction-type></direction>"
                    + lineTypeNote("<tied type=\"stop\" number=\"1\"/><slur type=\"stop\" number=\"1\"/>")
            ], timewise: timewise)
            let wedge = try #require(score.wedgeEvents.first)
            let note = try #require(score.notes.first)
            let tie = try #require(note.ties.first { $0.sourceElement == .notation })
            let slur = try #require(note.slurs.first)
            #expect(score.wedgeEvents.count == 2 && wedge.kind == .crescendoStart)
            checkLineTypeStyle(wedge.appearance.line, token: item.token, expected: item.expected)
            checkLineTypeStyle(tie.appearance.line, token: item.token, expected: item.expected)
            checkLineTypeStyle(slur.appearance.line, token: item.token, expected: item.expected)
            #expect(tie.sourceAttributes.sourceValue(for: "line-type") == item.token)
            #expect(slur.sourceAttributes.sourceValue(for: "line-type") == item.token)
        }
    }

    @Test(arguments: [false, true])
    func noteAttachedLinesGateOnTheNormalizedSchemaValue(timewise: Bool) throws {
        for kind in ["glissando", "slide", "wavy-line"] {
            for item in lineTypeCases {
                let element = "<\(kind) type=\"start\" number=\"1\" \(lineTypeAttributes(item.token))/>"
                let notation = kind == "wavy-line" ? "<ornaments>\(element)</ornaments>" : element
                let score = try parseLineTypeContext([
                    "<attributes><divisions>1</divisions></attributes>" + lineTypeNote(notation)
                ], timewise: timewise)
                let value = try #require(score.notes.first?.performanceNotations.first)
                #expect(value.noteLineKind?.rawValue == kind)
                #expect(value.hasSupportedNoteLineAppearance == (item.token == nil || item.expected != nil))
                #expect(value.sourceAttributes.sourceValue(for: "line-type") == item.token)
                // line-type derives from xs:token in every context. The gate rejects an
                // explicit invalid value after XML whitespace collapse, while retaining its source.
                checkLineTypeStyle(value.line, token: item.token, expected: item.expected)
            }
        }
    }
}

private let lineTypeCases: [(token: String?, expected: MusicXMLLineType?)] = [
    (nil, nil), ("", nil),
    ("solid", .solid), ("dashed", .dashed), ("dotted", .dotted), ("wavy", .wavy),
    (" solid ", .solid), (" dashed ", .dashed), (" dotted ", .dotted), (" wavy ", .wavy),
    (" \t\r\ndashed\n\r\t ", .dashed),
    ("\u{00A0}dashed\u{00A0}", nil), ("\u{3000}wavy\u{3000}", nil),
    ("DASHED", nil), ("unknown", nil)
]

private func checkLineTypeStyle(_ style: MusicXMLLineStyle, token: String?, expected: MusicXMLLineType?) {
    #expect(style.lineType == expected)
    #expect(style.style.sourceAttributes.sourceValue(for: "line-type") == token)
    let fields: Set<MusicXMLLineStyle.Field> = token == nil
        ? [.dashLength, .spaceLength] : [.lineType, .dashLength, .spaceLength]
    #expect(style.declaredFields == fields)
    #expect(style.dashLength == 6.25 && style.spaceLength == 4.75)
    #expect(style.style.position.defaultX == 1.25 && style.style.color == 0x80112233)
    #expect(style.style.declaredFields.contains(.defaultX) && style.style.declaredFields.contains(.color))
}

private func lineTypeAttributes(_ token: String?) -> String {
    let line = token.map { raw in
        let encoded = raw.replacingOccurrences(of: "\t", with: "&#x9;")
            .replacingOccurrences(of: "\r", with: "&#xD;")
            .replacingOccurrences(of: "\n", with: "&#xA;")
        return "line-type=\"\(encoded)\" "
    } ?? ""
    return line + "dash-length=\"6.25\" space-length=\"4.75\" default-x=\"1.25\" color=\"#80112233\""
}

private func lineTypeDirection(_ family: String, role: String, token: String?) -> String {
    "<direction><direction-type><\(family) type=\"\(role)\" number=\"1\" size=\"8\" line=\"yes\" "
        + lineTypeAttributes(token) + "/></direction-type></direction>"
}

private func lineTypeNote(_ notations: String = "") -> String {
    let written = notations.isEmpty ? "" : "<notations>\(notations)</notations>"
    return "<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type>"
        + written + "</note>"
}

private func parseLineTypeContext(_ measures: [String], timewise: Bool) throws -> MusicXMLScore {
    let partList = "<part-list><score-part id=\"P1\"><part-name>Instrument</part-name></score-part></part-list>"
    let body: String
    if timewise {
        body = measures.enumerated().map {
            "<measure number=\"\($0.offset + 1)\"><part id=\"P1\">\($0.element)</part></measure>"
        }.joined()
    } else {
        body = "<part id=\"P1\">" + measures.enumerated().map {
            "<measure number=\"\($0.offset + 1)\">\($0.element)</measure>"
        }.joined() + "</part>"
    }
    let root = timewise ? "score-timewise" : "score-partwise"
    let data = Data("<\(root) version=\"4.0\">\(partList)\(body)</\(root)>".utf8)
    let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: data)
    #expect(score.source?.originalData == data)
    return score
}
