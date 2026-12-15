import Foundation
import CryptoKit
import MusicCore
import MusicXML
import PianoPerformance
import ScorePerformance
@testable import ScorePreparation
import Testing

@Suite struct MusicXMLPianoInstrumentSelectionTests {
    struct IndependentPianoCase: Sendable, CustomStringConvertible {
        let name: String
        let partNames: [String]
        let initialStaves: [Int]
        var secondStaffNotes = false
        var empty = false
        var laterStaves: Int? = nil
        var omitStaves = false
        var emptyUpper = false
        var description: String { name }

        static let all: [Self] = [
            .init(name: "primo-secondo-grand-staves", partNames: ["Piano Primo", "Piano Secondo"],
                  initialStaves: [2, 2], secondStaffNotes: true),
            .init(name: "primo-secondo-silent-lower-staves", partNames: ["Piano Primo", "Piano Secondo"],
                  initialStaves: [2, 2]),
            .init(name: "same-name-silent-lower-staves", partNames: ["Piano", "Piano"], initialStaves: [2, 2]),
            .init(name: "primo-secondo-empty-parts", partNames: ["Piano Primo", "Piano Secondo"],
                  initialStaves: [2, 2], empty: true),
            .init(name: "same-name-empty-parts", partNames: ["Piano", "Piano"], initialStaves: [2, 2], empty: true),
            .init(name: "same-name-later-second-staff", partNames: ["Piano", "Piano"],
                  initialStaves: [1, 1], laterStaves: 2),
            .init(name: "primo-secondo-single-staves", partNames: ["Piano Primo", "Piano Secondo"], initialStaves: [1, 1]),
            .init(name: "distinct-numbered-single-staves", partNames: ["Piano 1", "Piano 2"], initialStaves: [1, 1]),
        ]
    }

    @Test(arguments: ["score-partwise", "score-timewise"], IndependentPianoCase.all)
    func instrumentSelectionKeepsIndependentPianosAmbiguous(root: String, fixture: IndependentPianoCase) async throws {
        let data = independentPianos(root: root, fixture: fixture)
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
        let notes = score.notes
        let attributes = score.writtenAttributes
        let metadata = score.partMetadata
        let classifier = MusicXMLPianoInstrumentClassifier()
        let writtenInstruments = classifier.classifyWritten(in: score)
        let performanceInstruments = classifier.classify(in: score)
        let selector = MusicXMLScorePartSelector()
        let writtenSelection = selector.selectWritten(from: score, instruments: writtenInstruments)
        let performanceSelection = selector.select(from: score, instruments: performanceInstruments)
        let service = ScorePreparationService()
        let writtenOutcome = await preparationOutcome {
            _ = try await service.prepareWritten(songID: UUID(), parsedScore: score)
        }
        let performanceOutcome = await preparationOutcome {
            _ = try await service.preparePerformanceSource(songID: UUID(), parsedScore: score, options: .referencePlayback)
        }
        try saveSelectionEvidence(name: "\(fixture.name)-\(root)", data: data, observation: [
            "writtenInstruments": writtenInstruments.map { ["id": $0.id, "members": $0.memberPartIDs,
                "roles": $0.grandStaffPartAssignments.map { "\($0.partID):\($0.role)" }] },
            "performanceInstruments": performanceInstruments.map { ["id": $0.id, "members": $0.memberPartIDs,
                "roles": $0.grandStaffPartAssignments.map { "\($0.partID):\($0.role)" }] },
            "writtenSelection": String(describing: writtenSelection),
            "performanceSelection": String(describing: performanceSelection),
            "writtenPreparation": writtenOutcome, "performancePreparation": performanceOutcome,
            "noteIDs": notes.map { String(describing: $0.sourceID) },
            "sourceStaffs": notes.map { $0.staff as Any? ?? NSNull() },
            "sourceInstrumentIDs": metadata.flatMap(\.scoreInstruments).map(\.id),
            "declaredStaves": attributes.compactMap { attribute -> [String: Any]? in
                guard case let .staves(count) = attribute.content else { return nil }
                return ["part": attribute.sourceMeasureID.partID, "count": count as Any? ?? NSNull()]
            },
        ])
        for instruments in [writtenInstruments, performanceInstruments] {
            #expect(instruments.map(\.id) == ["piano:P1", "piano:P2"])
            #expect(instruments.map(\.memberPartIDs) == [["P1"], ["P2"]])
            #expect(instruments.allSatisfy { $0.grandStaffPartAssignments.isEmpty })
        }
        #expect(writtenSelection == .ambiguous(.init(candidateInstrumentIDs: ["piano:P1", "piano:P2"],
                                               reason: "multiple-explicit-piano-instruments")))
        #expect(writtenOutcome.contains("musicXMLPartSelection"))
        #expect(writtenOutcome.contains("multiple-explicit-piano-instruments"))
        if fixture.empty {
            #expect(performanceSelection == .unavailable)
            #expect(performanceOutcome == String(describing: ScorePreparationError.noPlayableNotes))
        } else {
            #expect(performanceSelection == .ambiguous(.init(candidateInstrumentIDs: ["piano:P1", "piano:P2"],
                                                       reason: "multiple-explicit-piano-instruments")))
            #expect(performanceOutcome.contains("musicXMLPartSelection"))
            #expect(performanceOutcome.contains("multiple-explicit-piano-instruments"))
        }
        #expect(score.source?.originalData == data)
        #expect(score.notes == notes)
        #expect(score.writtenAttributes == attributes)
        #expect(score.partMetadata == metadata)
        #expect(metadata.flatMap(\.scoreInstruments).map(\.id) == ["P1-I", "P2-I"])
        #expect(Set(notes.compactMap(\.sourceID)).count == notes.count)
    }

    @Test(arguments: ["score-partwise", "score-timewise"], [
        IndependentPianoCase(name: "hands-named-grand-staves", partNames: ["Piano RH", "Piano LH"],
                             initialStaves: [2, 2], secondStaffNotes: true),
        IndependentPianoCase(name: "one-grand-staff", partNames: ["Piano RH", "Piano LH"], initialStaves: [2, 1]),
        IndependentPianoCase(name: "hands-named-later-second-staff", partNames: ["Piano RH", "Piano LH"],
                             initialStaves: [1, 1], laterStaves: 2),
        IndependentPianoCase(name: "hands-explicit-single-staves", partNames: ["Piano RH", "Piano LH"], initialStaves: [1, 1]),
        IndependentPianoCase(name: "clefs-explicit-single-staves", partNames: ["Piano", "Piano"], initialStaves: [1, 1]),
        IndependentPianoCase(name: "clefs-implicit-single-staves", partNames: ["Piano", "Piano"], initialStaves: [1, 1], omitStaves: true),
        IndependentPianoCase(name: "hands-empty-upper", partNames: ["Piano RH", "Piano LH"], initialStaves: [1, 1], emptyUpper: true),
    ])
    func instrumentSelectionPreservesExplicitHandsAndSingleStaffClefs(root: String, fixture: IndependentPianoCase) async throws {
        try await assertSplitSource(data: independentPianos(root: root, fixture: fixture),
                                    name: "control-\(fixture.name)-\(root)", exportXML: true)
    }

    @Test(arguments: ["score-partwise", "score-timewise"])
    func instrumentSelectionRecoversAfterExplicitPartSelection(root: String) async throws {
        let data = independentPianos(root: root, fixture: IndependentPianoCase.all[0])
        let raw = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
        for part in ["P1", "P2"] {
            let selected = raw.filtering(toPartIDs: [part])
            let service = ScorePreparationService()
            let songID = UUID(uuidString: "F04903D6-CB71-4BE5-B0EF-38A809369463")!
            let written = try await service.prepareWritten(songID: songID, parsedScore: selected)
            let input = try await service.preparePerformanceSource(songID: songID, parsedScore: selected, options: .written)
            let facts = try input.preparePerformance(handAssignments: [:])
            let expected = raw.notes.filter { $0.partID == part }
            #expect(input.logicalInstrument.memberPartIDs == [part])
            #expect(input.logicalInstrument.grandStaffPartAssignments.isEmpty)
            #expect(written.logicalInstrument == input.logicalInstrument)
            #expect(input.sourceScore.notes == expected)
            #expect(written.sourceScore.notes == expected)
            #expect(selected.source?.originalData == data)
            #expect(written.notationProjection.sourceNotes.map(\.id) == expected.compactMap(\.sourceID).map(MusicXMLCoreMapping.noteID))
            #expect(Set(written.notationProjection.sourceNotes.map(\.staff)) == [1, 2])
            #expect(facts.performancePlan.noteEvents.map(\.midiNote).sorted() == expected.compactMap(\.pianoMIDINote).sorted())
            try saveSelectionEvidence(name: "recovered-\(part)-\(root)", data: nil, observation: [
                "sourceSHA256": selectionSHA(data), "selectedPart": part,
                "instrument": input.logicalInstrument.id, "sourceIDs": expected.map { String(describing: $0.sourceID) },
                "pitches": facts.performancePlan.noteEvents.map(\.midiNote).sorted(),
                "staffs": written.notationProjection.sourceNotes.map(\.staff),
            ])
        }
    }

    @Test(arguments: ["generated"] + (ProcessInfo.processInfo.environment["HAPPYPIANIST_UNDER_PRESSURE_SOURCE"] == nil ? [] : ["under-pressure"]))
    func instrumentSelectionPreservesSplitSourceAndPerformance(reference: String) async throws {
        if reference == "generated" {
            let fixture = IndependentPianoCase(name: "clefs-repeat", partNames: ["Piano", "Piano"], initialStaves: [1, 1])
            let data = independentPianos(root: "score-partwise", fixture: fixture)
            let repeated = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "</measure>",
                with: "<barline location=\"right\"><repeat direction=\"backward\"/></barline></measure>")
            try await assertSplitSource(data: Data(repeated.utf8), name: "control-generated-repeat", exportXML: true)
        } else {
            let path = try #require(ProcessInfo.processInfo.environment["HAPPYPIANIST_UNDER_PRESSURE_SOURCE"])
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            #expect(selectionSHA(data) == "e610f8eab451d943d218ae890ad82724da786aa9090df143ed522f7b43998839")
            try await assertSplitSource(data: data, name: "control-under-pressure", exportXML: false)
        }
    }

    private func assertSplitSource(data: Data, name: String, exportXML: Bool) async throws {
        let score = try MusicXMLParser(ticksPerQuarter: ScoreTimebase.ticksPerQuarter).parse(data: data)
        let classifier = MusicXMLPianoInstrumentClassifier()
        let instruments = classifier.classify(in: score)
        let instrument = try #require(instruments.first)
        #expect(instruments.count == 1)
        #expect(instrument.memberPartIDs == score.partMetadata.map(\.partID).sorted())
        #expect(instrument.grandStaffPartAssignments.count == 2)
        #expect(classifier.classifyWritten(in: score) == instruments)
        let service = ScorePreparationService()
        let songID = UUID(uuidString: "E338C9AD-EBC7-4BA8-88B4-448C8CFB8141")!
        let written = try await service.prepareWritten(songID: songID, parsedScore: score)
        let input = try await service.preparePerformanceSource(songID: songID, parsedScore: score, options: .referencePlayback)
        let routing = PianoHandRouter().assignments(for: ScoreHandRoutingInput(musicXMLScore: score, instruments: instruments))
        let facts = try input.preparePerformance(handAssignments: routing)
        let performed = try facts.project(performancePlan: facts.performancePlan)
        #expect(written.sourceScore.notes == score.notes)
        #expect(input.sourceScore.notes == score.notes)
        #expect(input.sourceScore.writtenAttributes == score.writtenAttributes)
        #expect(input.sourceScore.partMetadata == score.partMetadata)
        #expect(input.logicalInstrument == instrument)
        #expect(written.logicalInstrument == instrument)
        #expect(written.sourceScore.source?.originalData == data)
        #expect(input.sourceScore.source?.originalData == data)
        #expect(performed.writtenNotationProjection.sourceNotes == written.notationProjection.sourceNotes)
        #expect(!facts.performancePlan.noteEvents.isEmpty)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let planData = try encoder.encode(facts.performancePlan)
        let sourceFacts = score.notes.map {
            "\(String(describing: $0.sourceID))|\($0.partID)|\(String(describing: $0.staff))|\(String(describing: $0.voice))|\($0.tick)|\($0.durationTicks)|\(String(describing: $0.pianoMIDINote))"
        }.joined(separator: "\n")
        let handFacts = routing.keys.sorted { $0.description < $1.description }.map {
            "\($0.description)|\(routing[$0]!.hand)|\(routing[$0]!.provenance)"
        }.joined(separator: "\n")
        try saveSelectionEvidence(name: name, data: exportXML ? data : nil, observation: [
            "sourceSHA256": selectionSHA(data), "sourceNotes": score.notes.count, "sourceMeasures": score.measures.count,
            "sourceFactsSHA256": selectionSHA(Data(sourceFacts.utf8)),
            "logicalInstrument": instrument.id,
            "roles": instrument.grandStaffPartAssignments.map { "\($0.partID):\($0.role)" },
            "routingCount": routing.count, "routingSHA256": selectionSHA(Data(handFacts.utf8)),
            "performanceEvents": facts.performancePlan.noteEvents.count,
            "performancePlanSHA256": selectionSHA(planData),
            "writtenSourceIDs": written.notationProjection.sourceNotes.count,
            "performedOccurrences": performed.notationProjection.performedOccurrences.count,
            "completeProjectionEqual": performed.writtenNotationProjection == written.notationProjection,
            "writtenGroupOrder": written.notationProjection.staffLayout.groupSpans.map { String(describing: $0.identity) },
            "performedGroupOrder": performed.writtenNotationProjection.staffLayout.groupSpans.map { String(describing: $0.identity) },
        ])
    }

    private func preparationOutcome(_ operation: () async throws -> Void) async -> String {
        do {
            try await operation()
            return "selected"
        } catch {
            return String(describing: error)
        }
    }

    private func independentPianos(root: String, fixture: IndependentPianoCase) -> Data {
        func scorePart(_ index: Int) -> String {
            let part = "P\(index + 1)"
            return """
            <score-part id="\(part)"><part-name>\(fixture.partNames[index])</part-name>
            <score-instrument id="\(part)-I"><instrument-name>Piano</instrument-name><instrument-sound>keyboard.piano</instrument-sound><solo/></score-instrument>
            <midi-instrument id="\(part)-I"><midi-channel>\(index + 1)</midi-channel><midi-program>1</midi-program></midi-instrument></score-part>
            """
        }
        func note(_ index: Int, staff: Int) -> String {
            let step = index == 0 ? "C" : "E"
            let octave = staff == 1 ? 5 : 3
            return """
            <note><pitch><step>\(step)</step><octave>\(octave)</octave></pitch><duration>1</duration>
            <instrument id="P\(index + 1)-I"/><type>quarter</type><staff>\(staff)</staff></note>
            """
        }
        func content(_ index: Int, measure: Int) -> String {
            var result = ""
            if measure == 1 {
                let sign = index == 0 ? "G" : "F"
                let line = index == 0 ? 2 : 4
                let secondClef = fixture.secondStaffNotes ? "<clef number=\"2\"><sign>F</sign><line>4</line></clef>" : ""
                let staves = fixture.omitStaves ? "" : "<staves>\(fixture.initialStaves[index])</staves>"
                result = """
                <attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time>
                \(staves)<clef number="1"><sign>\(sign)</sign><line>\(line)</line></clef>\(secondClef)</attributes>
                """
            } else if let count = fixture.laterStaves {
                result = "<attributes><staves>\(count)</staves></attributes>"
            }
            if fixture.empty || (fixture.emptyUpper && index == 0) {
                result += "<forward><duration>1</duration></forward>"
            } else {
                result += note(index, staff: 1)
                if fixture.secondStaffNotes {
                    result += "<backup><duration>1</duration></backup>" + note(index, staff: 2)
                }
            }
            return result
        }
        let measures = fixture.laterStaves == nil ? 1 : 2
        let body: String
        if root == "score-partwise" {
            body = (0..<2).map { part in
                "<part id=\"P\(part + 1)\">" + (1...measures).map {
                    "<measure number=\"\($0)\">\(content(part, measure: $0))</measure>"
                }.joined() + "</part>"
            }.joined()
        } else {
            body = (1...measures).map { measure in
                "<measure number=\"\(measure)\">" + (0..<2).map {
                    "<part id=\"P\($0 + 1)\">\(content($0, measure: measure))</part>"
                }.joined() + "</measure>"
            }.joined()
        }
        return Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <\(root) version="4.0"><part-list>\(scorePart(0))\(scorePart(1))</part-list>\(body)</\(root)>
        """.utf8)
    }
}

private func selectionSHA(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

private func saveSelectionEvidence(name: String, data: Data?, observation: [String: Any]) throws {
    guard let path = ProcessInfo.processInfo.environment["HAPPYPIANIST_INSTRUMENT_SELECTION_EVIDENCE"] else { return }
    let directory = URL(fileURLWithPath: path, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    if let data { try data.write(to: directory.appendingPathComponent(name + ".musicxml")) }
    try JSONSerialization.data(withJSONObject: observation, options: [.prettyPrinted, .sortedKeys])
        .write(to: directory.appendingPathComponent(name + ".json"))
}
