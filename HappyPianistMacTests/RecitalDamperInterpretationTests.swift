import Foundation
import PianoPerformance
import ScorePerformance
import ScorePreparation
import Testing
@testable import HappyPianistMac

struct RecitalDamperInterpretationTests {
    @Test func linkedFingerAndDamperChoicesChangeTogetherWithoutChangingGates() async throws {
        let fixture = try await fixture(repeated: true, leadIn: 1.375)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let dry = try await fixture.load(title: "Dry")
        let coupled = try await fixture.load(title: "Joint")
        try #require(fixture.bridgeCount == 2)
        let sameSource = dry.prepared.performancePlan
        let other = coupled.prepared.performancePlan
        #expect(other.noteEvents == sameSource.noteEvents)
        #expect(other.controllerEvents == sameSource.controllerEvents && other.controllerEvents.isEmpty)
        #expect(other.tempoEvents == sameSource.tempoEvents && other.annotations == sameSource.annotations)
        #expect(coupled.planHash != dry.planHash && coupled.scoreHash == dry.scoreHash)
        #expect(coupled.duration == dry.duration)
        #expect(!coupled.hasPerformerMotion)
        let dryGates = try #require(sameSource.physicalKeyPlan).strokes.compactMap { $0.performance?.mechanicalGate }
        let coupledGates = try #require(other.physicalKeyPlan).strokes.compactMap { $0.performance?.mechanicalGate }
        #expect(dryGates.count == 8 && dryGates == coupledGates)
        let dryFingers = dry.performance.notes.filter { $0.hand.rawValue == "right" }.map(\.finger)
        let wetFingers = coupled.performance.notes.filter { $0.hand.rawValue == "right" }.map(\.finger)
        #expect(dryFingers == [2, 3, 3, 2, 3, 3])
        #expect(wetFingers == [2, 2, 3, 2, 2, 3])
        let cc = coupled.audioSequence.events.filter {
            if case .controlChange(controller: 64, value: _) = $0.kind { return true }
            return false
        }
        #expect(coupled.audioSequence.events.filter { !cc.contains($0) } == dry.audioSequence.events)
        #expect(dry.performance.pedals.isEmpty)
        try #require(cc.count == 4)
        #expect(cc.map(\.timeSeconds) == coupled.performance.pedals.map(\.time))
        #expect(abs(cc[0].timeSeconds - 1.425) < 0.00001)
        let nextA = try #require(coupled.performance.notes.first { $0.midi == 69 })
        #expect(abs(cc[1].timeSeconds - (nextA.time - 0.055)) < 1e-9)
        #expect(abs(cc[2].timeSeconds - 2.425) < 0.00001)
        #expect(coupled.performance.pedals.map(\.value) == [1, 0, 1, 0])
        // 同一个合法窗口未锁死 CC：替代指法保留第一遍的支持，第二遍自行放弃。
        let alternate = try await fixture.load(title: "Joint alternate")
        #expect(alternate.performance.notes.filter { $0.midi == 67 }.map(\.finger) == [2, 3])
        #expect(alternate.performance.pedals.map(\.time) == Array(cc.prefix(2)).map(\.timeSeconds))
        let alternateGates = try #require(alternate.prepared.performancePlan.physicalKeyPlan).strokes
            .compactMap { $0.performance?.mechanicalGate }
        #expect(alternateGates == dryGates)

        let dryKeys = try RecitalPianoMotion(performance: dry.performance)
        let jointKeys = try RecitalPianoMotion(performance: coupled.performance)
        let samples = [0.0, (cc[0].timeSeconds + cc[1].timeSeconds) / 2,
                       (cc[1].timeSeconds + cc[2].timeSeconds) / 2,
                       (cc[2].timeSeconds + cc[3].timeSeconds) / 2, coupled.duration]
        #expect(samples.map { jointKeys.pedalDepth(at: $0) } == [0, 1, 0, 1, 0])
        #expect(samples.map { dryKeys.pedalDepth(at: $0) } == [0, 0, 0, 0, 0])
        for t in samples.reversed() + samples {
            #expect(jointKeys.keyDepths(at: t) == dryKeys.keyDepths(at: t))
        }
    }

    @Test(arguments: ["damper-pedal", "sostenuto-pedal", "soft-pedal", "words", "writtenRest", "interveningVoice", "overlap", "foreignHarmony", "hastyTransfer", "priorDetached"])
    func scoreAuthorityAndUnclearConnectionsStayOutOfPrediction(_ block: String) async throws {
        let fixture = try await fixture(block: block)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        #expect(fixture.bridgeCount == (["interveningVoice", "words"].contains(block) ? 1 : 0))
        let original = try await fixture.load(title: "Dry")
        let joint = try await fixture.load(title: "Joint")
        #expect(joint.audioSequence.events == original.audioSequence.events)
        if block == "words" {
            // The source resolver has converted an explicit Ped. marking to full CC64.
            #expect(joint.performance.notes.first { $0.midi == 67 }?.finger == 2)
        } else {
            #expect(joint.performance.notes.map(\.finger) == original.performance.notes.map(\.finger))
        }
        #expect(joint.prepared.performancePlan.controllerEvents == original.prepared.performancePlan.controllerEvents)
        if block == "damper-pedal" {
            let half = try #require(original.prepared.performancePlan.controllerEvents.first { $0.controllerNumber == 64 })
            #expect((64..<127).contains(half.value))
            #expect(joint.audioSequence.outputApproximations.contains {
                $0.controllerNumber == 64 && $0.sourceValue == half.value && $0.renderedValue == 127
            })
        }
    }

    @Test func writtenFullPedalChangesFingerChoiceButNeverTheMusicOrItsPedal() async throws {
        let fixture = try await fixture(block: "authorFull")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let dry = try await fixture.load(title: "Dry")
        let joint = try await fixture.load(title: "Joint")
        #expect(fixture.bridgeCount == 1)
        #expect(dry.performance.notes.first { $0.midi == 67 }?.finger == 3)
        #expect(joint.performance.notes.first { $0.midi == 67 }?.finger == 2)
        #expect(dry.audioSequence.events == joint.audioSequence.events)
        #expect(dry.audioSequence.midiData == joint.audioSequence.midiData)
        #expect(dry.performance.pedals.map(\.time) == joint.performance.pedals.map(\.time))
        #expect(dry.performance.pedals.map(\.value) == [1, 0])
        #expect(dry.prepared.performancePlan.controllerEvents == joint.prepared.performancePlan.controllerEvents)
        #expect(dry.performance.notes.map(\.time) == joint.performance.notes.map(\.time))
        #expect(dry.performance.notes.map(\.release) == joint.performance.notes.map(\.release))
    }

    @Test func actualSecondHandDoesNotBlockTheOtherHandsPedalConnection() async throws {
        let fixture = try await fixture(block: "leftIntervening")
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let original = try await fixture.load(title: "Dry")
        let joint = try await fixture.load(title: "Joint")
        #expect(fixture.bridgeCount == 1)
        #expect(joint.performance.notes.first { $0.midi == 67 }?.finger == 2)
        #expect(joint.performance.pedals.map(\.value) == [1, 0])
        let g = try #require(joint.performance.notes.first { $0.midi == 67 })
        let c = try #require(joint.performance.notes.first { $0.midi == 60 })
        #expect(c.time == g.time && c.hand != g.hand)
        let cc = joint.audioSequence.events.filter {
            if case .controlChange(controller: 64, value: _) = $0.kind { return true }
            return false
        }
        #expect(joint.audioSequence.events.filter { !cc.contains($0) } == original.audioSequence.events)
    }

    @Test func optionalSourceIsNotPermissionToReplaceFrozenControllersOrRelabelAnyFingerPlan() async throws {
        let fixture = try await fixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        var forged = try #require(JSONSerialization.jsonObject(with: fixture.joint) as? [String: Any])
        forged["controllerEvents"] = [
            ["performedOccurrenceIndex": 0, "tick": 0, "controllerNumber": 64,
             "value": 127, "outputCapabilityRequirement": "continuousControlChange"],
        ]
        try fixture.write(title: "Forged", version: 2, mode: "joint-fingering-pedal-v1",
                          bytes: JSONSerialization.data(withJSONObject: forged))
        try fixture.write(title: "Unknown", version: 2, mode: "unreviewed", bytes: fixture.joint)
        try fixture.write(title: "Wrong format", version: 1, mode: "joint-fingering-pedal-v1", bytes: fixture.joint)
        try fixture.write(title: "Wrong algorithm", version: 2, mode: "joint-fingering-pedal-v1", bytes: fixture.dry)
        try fixture.write(title: "Missing mode", version: 1, mode: nil, bytes: fixture.joint)
        var rerouted = try #require(JSONSerialization.jsonObject(with: fixture.joint) as? [String: Any])
        var physical = try #require(rerouted["physicalKeyPlan"] as? [String: Any])
        var strokes = try #require(physical["strokes"] as? [[String: Any]])
        let g = try #require(strokes.firstIndex { ($0["midiNote"] as? Int) == 67 })
        var decision = try #require(strokes[g]["performance"] as? [String: Any])
        #expect(decision["finger"] as? Int == 2)
        decision["finger"] = 3
        strokes[g]["performance"] = decision
        physical["strokes"] = strokes
        rerouted["physicalKeyPlan"] = physical
        try fixture.write(title: "Unbound choice", version: 2, mode: "joint-fingering-pedal-v1",
                          bytes: JSONSerialization.data(withJSONObject: rerouted))
        let choices = try await fixture.choices()
        #expect(!choices.contains { ["Unknown", "Wrong format"].contains($0.title) })
        for name in ["Forged", "Wrong algorithm", "Missing mode",
                     "Unbound choice"] {
            await #expect(throws: RecitalArchiveError.inconsistentPerformance) { _ = try await fixture.load(title: name) }
        }
    }

    private struct Fixture {
        let directory: URL
        let scoreURL: URL
        let song: UUID
        let dry: Data
        let joint: Data
        let bridgeCount: Int

        func choices(loader: RecitalArchiveLoader? = nil) async throws -> [RecitalCatalog.Entry] {
            let current = loader ?? RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
            return try await current.libraryChoices(for: scoreURL, songID: song, title: "Original score")
        }

        func load(title: String) async throws -> LoadedRecital {
            let cold = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
            let chosen = try #require(try await choices(loader: cold).first { $0.title == title })
            return try await cold.load(chosen)
        }

        func write(title: String, version: Int, mode: String?, bytes: Data) throws {
            var value: [String: Any] = ["version": version, "title": title, "planJSON": String(decoding: bytes, as: UTF8.self)]
            if let mode { value["damperInterpretation"] = mode }
            try JSONSerialization.data(withJSONObject: value).write(to: directory.appending(path: title + ".hpperformance"))
        }
    }

    private func fixture(repeated: Bool = false, leadIn: Double = 1, block: String? = nil) async throws -> Fixture {
        let folder = FileManager.default.temporaryDirectory.appending(path: "hp-joint-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            let scoreURL = folder.appending(path: "Broken chords.musicxml")
            let pedal = switch block {
            case "words": "<direction><direction-type><words>Ped.</words></direction-type></direction>"
            case "damper-pedal": "<direction><sound damper-pedal=\"60\"/></direction>"
            case "authorFull": "<direction><sound damper-pedal=\"yes\"/></direction>"
            case let name? where ["sostenuto-pedal", "soft-pedal"].contains(name):
                "<direction><sound \(name)=\"yes\"/></direction>"
            default: ""
            }
            let authored = !pedal.isEmpty
            let writtenRest = block == "writtenRest"
            let grid = block == "leftIntervening"
            let eRelease = grid ? -14 : writtenRest || block == "overlap" ? 0 : block == "hastyTransfer" ? -9 : -18
            let priorDetached = block == "priorDetached" ? """
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>50</duration><voice>2</voice><type>quarter</type><staff>2</staff>
              <notations><articulations><staccato/></articulations><technical><fingering>1</fingering></technical></notations></note>
            <backup><duration>50</duration></backup><forward><duration>10</duration></forward>
            """ : ""
            let interleaving = block == "interveningVoice" ? """
            <backup><duration>80</duration></backup>
            <note><pitch><step>C</step><octave>5</octave></pitch><duration>10</duration><voice>3</voice><type>eighth</type>
              <staff>1</staff><notations><technical><fingering>5</fingering></technical></notations></note>
            <forward><duration>70</duration></forward>
            """ : block == "leftIntervening" ? """
            <backup><duration>55</duration></backup>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>6</duration><voice>2</voice><type>eighth</type>
              <staff>2</staff><notations><technical><fingering>1</fingering></technical></notations></note>
            <forward><duration>49</duration></forward>
            """ : ""
            let authoredLift = block == "authorFull" ?
                "<direction><offset sound=\"yes\">-5</offset><sound damper-pedal=\"no\"/></direction>" : ""
            let score = """
            <score-partwise version="4.0">
              <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
              <part id="P1"><measure number="1">
                <attributes><divisions>\(grid ? 40 : 50)</divisions><key><fifths>0</fifths></key><time><beats>2</beats><beat-type>4</beat-type></time>
                  <staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef>
                </attributes>
                \(repeated ? "<barline location=\"left\"><repeat direction=\"forward\"/></barline>" : "")
                <direction><sound tempo="120"/></direction>
                \(pedal)
                \(priorDetached)
                <note><pitch><step>C</step><octave>3</octave></pitch><duration>\(grid ? 18 : 23)</duration><voice>2</voice><type>eighth</type><staff>2</staff>
                  <notations><technical><fingering>5</fingering></technical></notations></note>
                <backup><duration>\(grid ? 18 : 23)</duration></backup><forward><duration>\(grid ? 6 : 8)</duration></forward>
                <note release="\(eRelease)">
                  <pitch><step>E</step>\(block == "foreignHarmony" ? "<alter>1</alter>" : "")<octave>4</octave></pitch>
                  <duration>\(grid ? 19 : writtenRest ? 5 : 23)</duration><voice>1</voice><type>eighth</type><staff>1</staff>
                  <notations><technical><fingering>2</fingering></technical></notations></note>
                \(writtenRest ? "<note><rest/><duration>18</duration><voice>1</voice><type>eighth</type><staff>1</staff></note>" : "")
                <note release="\(grid ? -8 : block == "hastyTransfer" ? -19 : -10)"><pitch><step>G</step><octave>4</octave></pitch><duration>\(grid ? 24 : 30)</duration><voice>1</voice><type>eighth</type><staff>1</staff></note>
                \(authoredLift)
                <note><pitch><step>A</step><octave>4</octave></pitch><duration>\(grid ? 18 : 22)</duration><voice>1</voice><type>eighth</type><staff>1</staff>
                  <notations><technical><fingering>3</fingering></technical></notations></note>
                \(authored && authoredLift.isEmpty ? "<direction><sound damper-pedal=\"no\"/></direction>" : "")
                <forward><duration>\(grid ? 13 : block == "priorDetached" ? 7 : 17)</duration></forward>
                \(interleaving)
                \(repeated ? "<barline location=\"right\"><repeat direction=\"backward\" times=\"2\"/></barline>" : "")
              </measure></part>
            </score-partwise>
            """
            try Data(score.utf8).write(to: scoreURL)
            let stage = try #require(RecitalStageResources.bundledConfigurationURL)
            let assets = try RecitalStageResources.resolve(configurationURL: stage, allowResearchMotions: false)
            let service = ScorePreparationService()
            let song = UUID()
            let source = try await service.preparePerformanceSource(songID: song, from: scoreURL, options: .r1ReferencePlayback)
            let hand = PianoHandRouter().assignments(for: source.handRoutingInput)
            let facts = try source.preparePerformance(handAssignments: hand)
            let configuration = PianoPerformancePlanningConfiguration(
                keyboardSHA256: assets.configuration.piano.geometry.sha256, leadInSeconds: leadIn)
            let layout = try PianoFingeringKeyboardLayout.fromPianoGeometry(assets.geometryBytes)
            let bridges = facts.fingerDamperBridges(keyCenters: layout.centersByMIDI)
            func bytes(_ config: PianoPerformancePlanningConfiguration,
                       _ links: [String: PianoFingerDamperBridge]) throws -> Data {
                let request = try PianoPerformancePlanningRequest(configuration: config,
                                                                   keyboardGeometryBytes: assets.geometryBytes)
                let plan = try PianoPerformancePlanPreparation.prepare(facts.performancePlan, request: request,
                    writtenVoices: facts.writtenPlanningVoices, damperBridges: links)
                return try JSONEncoder().encode(plan)
            }
            let fixture = try Fixture(directory: folder, scoreURL: scoreURL, song: song,
                dry: bytes(configuration, [:]), joint: bytes(configuration.couplingFingeringAndDamper(), bridges),
                bridgeCount: bridges.count)
            try fixture.write(title: "Dry", version: 1, mode: nil, bytes: fixture.dry)
            try fixture.write(title: "Joint", version: 2, mode: "joint-fingering-pedal-v1", bytes: fixture.joint)
            if repeated {
                let alternate = PianoPerformancePlanningConfiguration(
                    keyboardSHA256: configuration.keyboardSHA256, leadInSeconds: leadIn, candidateIndex: 1)
                    .couplingFingeringAndDamper()
                try fixture.write(title: "Joint alternate", version: 2, mode: "joint-fingering-pedal-v1",
                                  bytes: bytes(alternate, bridges))
            }
            return fixture
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}
