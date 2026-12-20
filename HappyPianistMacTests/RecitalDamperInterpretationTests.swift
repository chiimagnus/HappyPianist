import Foundation
import PianoPerformance
import ScorePerformance
import ScorePreparation
import Testing
@testable import HappyPianistMac

struct RecitalDamperInterpretationTests {
    private let jointMode = PianoDamperInterpretation.jointFingeringV2.rawValue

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
        #expect(fixture.bridgeCount == (["interveningVoice", "words", "damper-pedal"].contains(block) ? 1 : 0))
        let original = try await fixture.load(title: "Dry")
        let joint = try await fixture.load(title: "Joint")
        #expect(joint.audioSequence.events == original.audioSequence.events)
        if ["words", "damper-pedal"].contains(block) {
            // 文字谱标与当前音源同样读为开启的深度都能提供音响接续。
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
        let selected = try #require(joint.performance.notes.first { $0.midi == 67 })
        #expect(fixture.fingersWithoutBridges[selected.id] == 3)
        #expect(selected.finger == 2)
        #expect(dry.audioSequence.events == joint.audioSequence.events)
        #expect(dry.audioSequence.midiData == joint.audioSequence.midiData)
        #expect(dry.performance.pedals.map(\.time) == joint.performance.pedals.map(\.time))
        #expect(dry.performance.pedals.map(\.value) == [1, 0])
        #expect(dry.prepared.performancePlan.controllerEvents == joint.prepared.performancePlan.controllerEvents)
        #expect(dry.performance.notes.map(\.time) == joint.performance.notes.map(\.time))
        #expect(dry.performance.notes.map(\.release) == joint.performance.notes.map(\.release))
    }

    @Test(arguments: [UInt8(63), 64, 76, 126, 127])
    func authoredDamperUsesTheSameThresholdAsPlaybackWithoutQuantizingTheScore(_ depth: UInt8) async throws {
        let fixture = try await fixture(authoredEdges: [.init(0, depth), .init(56, 0)])
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let reference = try await fixture.load(title: "Dry")
        let joint = try await fixture.load(title: "Joint")
        #expect(fixture.bridgeCount == (depth >= 64 ? 1 : 0))
        let g = try #require(joint.performance.notes.first { $0.midi == 67 })
        #expect(fixture.fingersWithoutBridges[g.id] == 3)
        #expect(g.finger == (depth >= 64 ? 2 : 3))
        try expectUnchangedMusic(reference, joint, authored: [depth, 0])

        let raw = joint.audioSequence.events.compactMap { event -> UInt8? in
            guard case let .controlChange(controller: 64, value: value) = event.kind else { return nil }
            return value
        }
        #expect(raw == [depth, 0])
        let expectedBinary: UInt8 = depth >= 64 ? 127 : 0
        if depth != expectedBinary {
            #expect(joint.audioSequence.outputApproximations == [.init(controllerNumber: 64,
                sourceValue: depth, renderedValue: expectedBinary)])
        } else {
            #expect(joint.audioSequence.outputApproximations.isEmpty)
        }
    }

    @Test(arguments: [
        WrittenPedalCase("different open depths", [.init(0, 64), .init(20, 76), .init(25, 122), .init(56, 0)], true),
        WrittenPedalCase("below threshold interrupts", [.init(0, 127), .init(20, 63), .init(21, 127), .init(56, 0)], false),
        WrittenPedalCase("same-tick up then down", [.init(0, 127), .init(20, 0), .init(20, 127), .init(56, 0)], false),
        WrittenPedalCase("opens at note-off", [.init(13, 64), .init(56, 0)], false),
        WrittenPedalCase("closes at next note-on", [.init(0, 64), .init(0, 0, atNextAttack: true)], false),
        WrittenPedalCase("closes one score tick after", [.init(0, 64), .init(31, 0)], true),
        WrittenPedalCase("author leaves pedal down", [.init(0, 64)], true),
    ])
    func authoredDamperMustStayOnThroughBothNotes(_ item: WrittenPedalCase) async throws {
        let fixture = try await fixture(authoredEdges: item.edges)
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let reference = try await fixture.load(title: "Dry")
        let joint = try await fixture.load(title: "Joint")
        #expect((fixture.bridgeCount == 1) == item.supported, Comment(rawValue: item.name))
        try expectUnchangedMusic(reference, joint, authored: item.edges.map(\.value))

        let e = try #require(joint.prepared.performancePlan.noteEvents.first { $0.midiNote == 64 })
        let g = try #require(joint.prepared.performancePlan.noteEvents.first { $0.midiNote == 67 })
        let cc = joint.prepared.performancePlan.controllerEvents
        switch item.name {
        case "opens at note-off": #expect(cc.first?.tick == e.performedOffTick)
        case "closes at next note-on": #expect(cc.last?.tick == g.performedOnTick)
        case "closes one score tick after": #expect(cc.last?.tick == g.performedOnTick + 1)
        case "same-tick up then down":
            try #require(cc.count == 4)
            #expect(cc[1].tick == cc[2].tick)
        default: break
        }
    }

    private func expectUnchangedMusic(_ reference: LoadedRecital, _ joint: LoadedRecital, authored: [UInt8]) throws {
        let a = reference.prepared.performancePlan
        let b = joint.prepared.performancePlan
        #expect(a.noteEvents == b.noteEvents && a.tempoEvents == b.tempoEvents)
        #expect(a.controllerEvents == b.controllerEvents && b.controllerEvents.map(\.value) == authored)
        let before = try #require(a.physicalKeyPlan).strokes
        let after = try #require(b.physicalKeyPlan).strokes
        #expect(before.map(\.owners) == after.map(\.owners))
        #expect(before.map(\.velocity) == after.map(\.velocity))
        #expect(before.map(\.performance?.mechanicalGate) == after.map(\.performance?.mechanicalGate))
        #expect(reference.audioSequence.events == joint.audioSequence.events)
        #expect(reference.audioSequence.midiData == joint.audioSequence.midiData)
    }

    struct WrittenPedalCase: Sendable {
        let name: String
        let edges: [WrittenPedalEdge]
        let supported: Bool
        init(_ name: String, _ edges: [WrittenPedalEdge], _ supported: Bool) {
            self.name = name
            self.edges = edges
            self.supported = supported
        }
    }

    struct WrittenPedalEdge: Sendable {
        let offset: Int
        let value: UInt8
        let atNextAttack: Bool
        init(_ offset: Int, _ value: UInt8, atNextAttack: Bool = false) {
            self.offset = offset
            self.value = value
            self.atNextAttack = atNextAttack
        }
        var xml: String {
            let percentage = String(format: "%.9f", locale: Locale(identifier: "en_US_POSIX"),
                                    Double(value) * 100 / 127)
            let timing = atNextAttack ? "" : "<offset sound=\"yes\">\(offset)</offset>"
            return """
            <direction>\(timing)<sound damper-pedal="\(percentage)"/></direction>
            """
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_CC64_FREEZE_FIXTURES"] != nil),
          arguments: [UInt8(63), 64, 127])
    @MainActor func oldV2MustMatchCurrentAuthoredCoverageBeforeColdPlayback(_ depth: UInt8) async throws {
        let root = try #require(ProcessInfo.processInfo.environment["HAPPYPIANIST_CC64_FREEZE_FIXTURES"])
        let directory = URL(fileURLWithPath: root).appending(path: String(depth))
        let score = directory.appending(path: "score.musicxml")
        let original = try Data(contentsOf: score)
        let beforeFile = directory.appending(path: "Before.hpperformance")
        let afterFile = directory.appending(path: "After.hpperformance")
        let beforeBytes = try Data(contentsOf: beforeFile)
        let before = try JSONDecoder().decode(RecitalPerformanceFile.self, from: beforeBytes)
        let after = try JSONDecoder().decode(RecitalPerformanceFile.self, from: Data(contentsOf: afterFile))
        func select(_ title: String) async throws -> (program: LoadedRecital?, canPlay: Bool, error: String?) {
            let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
            let options = try await loader.libraryChoices(for: score, songID: UUID(), title: "Score")
            let entry = try #require(options.first { $0.title == title })
            let session = RecitalSession(loader: loader, initiallyMuted: true)
            await session.select(entry)?.value
            let result = (session.program, session.canPlay, session.errorMessage)
            await session.retire()
            return result
        }
        let newSelection = try await select("After")
        let refreshed = try #require(newSelection.program, Comment(rawValue: newSelection.error ?? "演奏没有准备好"))
        #expect(newSelection.canPlay && newSelection.error == nil)
        #expect(refreshed.prepared.performancePlan.controllerEvents.map(\.value) == [depth, 0])
        let oldSelection = try await select("Before")
        if depth == 64 {
            #expect(before.planJSON != after.planJSON)
            #expect(oldSelection.program == nil && !oldSelection.canPlay)
            #expect(oldSelection.error == RecitalArchiveError.inconsistentPerformance.localizedDescription)
            let legacy = try JSONDecoder().decode(ScorePerformancePlan.self, from: Data(before.planJSON.utf8))
            let current = refreshed.prepared.performancePlan
            #expect(legacy.noteEvents == current.noteEvents && legacy.controllerEvents == current.controllerEvents)
            #expect(legacy.physicalKeyPlan?.strokes.map(\.performance?.mechanicalGate) ==
                current.physicalKeyPlan?.strokes.map(\.performance?.mechanicalGate))
            #expect(legacy.physicalKeyPlan?.strokes.first { $0.midiNote == 67 }?.performance?.finger == 3)
            #expect(current.physicalKeyPlan?.strokes.first { $0.midiNote == 67 }?.performance?.finger == 2)
        } else {
            #expect(before.planJSON == after.planJSON)
            let stillValid = try #require(oldSelection.program, Comment(rawValue: oldSelection.error ?? "演奏没有准备好"))
            #expect(oldSelection.canPlay && oldSelection.error == nil)
            #expect(stillValid.prepared.performancePlan == refreshed.prepared.performancePlan)
            #expect(stillValid.audioSequence.midiData == refreshed.audioSequence.midiData)
        }
        #expect(try Data(contentsOf: score) == original)
        #expect(try Data(contentsOf: beforeFile) == beforeBytes)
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
        try fixture.write(title: "Forged", version: 2, mode: jointMode,
                          bytes: JSONSerialization.data(withJSONObject: forged))
        try fixture.write(title: "Unknown", version: 2, mode: "unreviewed", bytes: fixture.joint)
        try fixture.write(title: "Old linked mode", version: 2, mode: "joint-fingering-pedal-v1", bytes: fixture.joint)
        try fixture.write(title: "Wrong format", version: 1, mode: jointMode, bytes: fixture.joint)
        try fixture.write(title: "Wrong algorithm", version: 2, mode: jointMode, bytes: fixture.dry)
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
        try fixture.write(title: "Unbound choice", version: 2, mode: jointMode,
                          bytes: JSONSerialization.data(withJSONObject: rerouted))
        let choices = try await fixture.choices()
        #expect(!choices.contains { ["Unknown", "Old linked mode", "Wrong format", "Wrong algorithm", "Missing mode"]
            .contains($0.title) })
        for name in ["Forged", "Unbound choice"] {
            await #expect(throws: RecitalArchiveError.inconsistentPerformance) { _ = try await fixture.load(title: name) }
        }
    }

    @Test @MainActor func linkedFolderCanUseEitherHandOrBothForTheSameAuthorizedWindow() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "hp-shared-window-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let scoreURL = folder.appending(path: "Two voices.musicxml")
        let score = """
        <score-partwise version="4.0"><movement-title>Two voices</movement-title>
        <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1">
          <attributes><divisions>50</divisions><key><fifths>0</fifths></key><time><beats>2</beats><beat-type>4</beat-type></time><staves>2</staves>
            <clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
          <direction><sound tempo="120"/></direction>
          <note><pitch><step>C</step><octave>3</octave></pitch><duration>20</duration><voice>3</voice><type>quarter</type>
            <staff>2</staff><notations><technical><fingering>5</fingering></technical></notations></note>
          <backup><duration>20</duration></backup><forward><duration>2</duration></forward>
          <note release="-17"><pitch><step>E</step><octave>4</octave></pitch><duration>27</duration><voice>2</voice><type>eighth</type>
            <staff>2</staff><notations><technical><fingering>2</fingering></technical></notations></note>
          <note><pitch><step>G</step><octave>4</octave></pitch><duration>17</duration><voice>2</voice><type>eighth</type><staff>2</staff></note>
          <backup><duration>46</duration></backup><forward><duration>3</duration></forward>
          <note release="-16"><pitch><step>E</step><octave>5</octave></pitch><duration>26</duration><voice>1</voice><type>quarter</type>
            <staff>1</staff><notations><technical><fingering>2</fingering></technical></notations></note>
          <note><pitch><step>G</step><octave>5</octave></pitch><duration>17</duration><voice>1</voice><type>eighth</type><staff>1</staff></note>
          <forward><duration>9</duration></forward>
          <note><pitch><step>A</step><octave>5</octave></pitch><duration>25</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
        </measure></part></score-partwise>
        """
        try Data(score.utf8).write(to: scoreURL)

        let defaultsSuite = "happy-pianist-shared-damper-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: defaultsSuite))
        defer { defaults.removePersistentDomain(forName: defaultsSuite) }
        let bookmark = try folder.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: nil, relativeTo: nil)
        var stale = false
        let scoped = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                             relativeTo: nil, bookmarkDataIsStale: &stale)
        let library = SongLibraryViewModel(defaults: defaults)
        await library.connect(to: scoped)
        let song = try #require(library.entries.first, Comment(rawValue: library.errorMessage ?? "没有曲谱"))
        let service = ScorePreparationService()
        let source = try await service.preparePerformanceSource(songID: song.id, from: scoreURL, options: .r1ReferencePlayback)
        let facts = try source.preparePerformance(handAssignments: PianoHandRouter().assignments(for: source.handRoutingInput))
        let stage = try #require(RecitalStageResources.bundledConfigurationURL)
        let assets = try RecitalStageResources.resolve(configurationURL: stage, allowResearchMotions: false)
        let layout = try PianoFingeringKeyboardLayout.fromPianoGeometry(assets.geometryBytes)
        let bridges = facts.fingerDamperBridges(keyCenters: layout.centersByMIDI)
        #expect(bridges.count == 2)
        #expect(Set(bridges.values.map(\.window)).count == 1)

        var found = Set<Int>()
        for index in 0..<32 where found.count < 4 {
            let config = PianoPerformancePlanningConfiguration(keyboardSHA256: assets.configuration.piano.geometry.sha256,
                search: .init(maximumCandidates: 32), candidateIndex: index).couplingFingeringAndDamper()
            let request = try PianoPerformancePlanningRequest(configuration: config, keyboardGeometryBytes: assets.geometryBytes)
            let plan: ScorePerformancePlan
            do {
                plan = try PianoPerformancePlanPreparation.prepare(facts.performancePlan, request: request,
                    writtenVoices: facts.writtenPlanningVoices, damperBridges: bridges)
            } catch PianoPerformancePlanningFailure.unavailableCandidate {
                break
            }
            let strokes = try #require(plan.physicalKeyPlan).strokes
            func usesSameFinger(_ first: Int, _ second: Int) -> Bool {
                guard let a = strokes.first(where: { $0.midiNote == first }),
                      let b = strokes.first(where: { $0.midiNote == second })
                else { return false }
                return a.handAssignment.hand == b.handAssignment.hand && a.performance?.finger == b.performance?.finger
            }
            let mask = (usesSameFinger(64, 67) ? 1 : 0) + (usesSameFinger(76, 79) ? 2 : 0)
            guard found.insert(mask).inserted else { continue }
            let bytes = try JSONEncoder().encode(plan)
            let version = ["version": 2, "title": "Shared \(mask)",
                "damperInterpretation": jointMode, "planJSON": String(decoding: bytes, as: UTF8.self)] as [String: Any]
            try JSONSerialization.data(withJSONObject: version)
                .write(to: folder.appending(path: "Shared \(mask).hpperformance"))
        }
        try #require(found == [0, 1, 2, 3])

        let reopened = SongLibraryViewModel(defaults: defaults)
        await reopened.loadLibrary()
        let linked = try await reopened.resolve(songID: song.id).get()
        func load(_ mask: Int) async throws -> LoadedRecital {
            let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
            let choices = try await loader.libraryChoices(for: linked.scoreURL, songID: song.id,
                title: "Score", folderURL: linked.folderURL)
            return try await loader.load(try #require(choices.first { $0.title == "Shared \(mask)" }))
        }

        let dry = try await load(0)
        let left = try await load(1)
        let right = try await load(2)
        let both = try await load(3)
        #expect(left.audioSequence.midiData == right.audioSequence.midiData)
        #expect(left.audioSequence.midiData == both.audioSequence.midiData)
        #expect(dry.audioSequence.midiData != both.audioSequence.midiData)
        #expect(dry.performance.pedals.isEmpty)
        #expect(both.performance.pedals.map(\.value) == [1, 0])
        let twoGates = try #require(both.prepared.performancePlan.physicalKeyPlan).strokes
            .filter { $0.midiNote == 67 || $0.midiNote == 79 }
        try #require(twoGates.count == 2)
        #expect(twoGates[0].performance?.mechanicalGate.attackStart == twoGates[1].performance?.mechanicalGate.attackStart)
        for item in [left, right, both] {
            #expect(item.prepared.performancePlan.noteEvents == dry.prepared.performancePlan.noteEvents)
            #expect(item.prepared.performancePlan.controllerEvents.isEmpty)
            #expect(item.audioSequence.events.filter {
                if case .controlChange = $0.kind { return false }; return true
            } == dry.audioSequence.events)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_JOINT_WHOLE_FIXTURES"] != nil),
          arguments: ["K2", "Schumann"])
    @MainActor func pairedWholeScoresPreserveTheirKeysAndAuthoredSound(_ name: String) async throws {
        let path = try #require(ProcessInfo.processInfo.environment["HAPPYPIANIST_JOINT_WHOLE_FIXTURES"])
        let folder = URL(fileURLWithPath: path).appending(path: name)
        let score = folder.appending(path: name == "K2" ? "score.musicxml" : "score.mxl")
        let originalBytes = try Data(contentsOf: score)
        let contents = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        let referenceLoader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let id = UUID()
        let referenceOptions = try await referenceLoader.libraryChoices(for: score, songID: id, title: "Score")
        let reference = try await referenceLoader.load(try #require(referenceOptions.first { $0.title == "Reference" }))
        let jointLoader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let jointOptions = try await jointLoader.libraryChoices(for: score, songID: id, title: "Score")
        let session = RecitalSession(loader: jointLoader, initiallyMuted: true)
        await session.select(try #require(jointOptions.first { $0.title == "Joint" }))?.value
        let joint = try #require(session.program, Comment(rawValue: session.errorMessage ?? "演奏没有准备好"))
        #expect(session.canPlay && !session.isPlaying && session.positionSeconds == 0)

        let baselinePlan = reference.prepared.performancePlan
        let jointPlan = joint.prepared.performancePlan
        #expect(baselinePlan.sourceScoreIdentity == jointPlan.sourceScoreIdentity)
        #expect(baselinePlan.noteEvents == jointPlan.noteEvents && baselinePlan.tempoEvents == jointPlan.tempoEvents)
        #expect(baselinePlan.controllerEvents == jointPlan.controllerEvents)
        #expect(jointPlan.controllerEvents.count == (name == "K2" ? 0 : 62))
        let before = try #require(baselinePlan.physicalKeyPlan).strokes
        let after = try #require(jointPlan.physicalKeyPlan).strokes
        try #require(before.count == after.count && after.count == (name == "K2" ? 176 : 438))
        let beforeKeys = try RecitalPianoMotion(performance: reference.performance)
        let afterKeys = try RecitalPianoMotion(performance: joint.performance)
        for (a, b) in zip(before, after) {
            try #require(a.id == b.id && a.onTick == b.onTick && a.physicalReleaseTick == b.physicalReleaseTick
                && a.fingerings == b.fingerings && a.velocity == b.velocity && a.owners == b.owners)
            let gate = try #require(b.performance?.mechanicalGate)
            try #require(a.performance?.mechanicalGate == gate)
            for time in [gate.attackStart, gate.noteOn, gate.noteOff, gate.releaseEnd] {
                try #require(beforeKeys.keyDepths(at: time) == afterKeys.keyDepths(at: time))
                try #require(beforeKeys.pedalDepth(at: time) == afterKeys.pedalDepth(at: time))
            }
        }
        #expect(reference.audioSequence.midiData == joint.audioSequence.midiData)
        let audioA = RecitalAudioPlayer()
        let audioB = RecitalAudioPlayer()
        let a = try await audioA.prepare(midiData: reference.audioSequence.midiData, minimumDuration: reference.duration)
        let b = try await audioB.prepare(midiData: joint.audioSequence.midiData, minimumDuration: joint.duration)
        let fileA = try #require(await audioA.preparedRender)
        let fileB = try #require(await audioB.preparedRender)
        #expect(fileA.url != fileB.url && a.sampleRate == 48_000 && b.sampleRate == 48_000)
        #expect(a.frameCount == b.frameCount && b.duration == session.durationSeconds)
        #expect(try Data(contentsOf: fileA.url) == Data(contentsOf: fileB.url))
        await audioA.close()
        await audioB.close()
        await session.retire()
        #expect(try Data(contentsOf: score) == originalBytes)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == contents)
        print("JOINT_WHOLE \(name): \(after.count) attacks, \(jointPlan.controllerEvents.count) authored controls, \(b.frameCount) native frames; immutable score and keys")
    }

    private struct Fixture {
        let directory: URL
        let scoreURL: URL
        let song: UUID
        let dry: Data
        let joint: Data
        let bridgeCount: Int
        let fingersWithoutBridges: [String: Int]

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

    private func fixture(repeated: Bool = false, leadIn: Double = 1, block: String? = nil,
                         authoredEdges: [WrittenPedalEdge]? = nil) async throws -> Fixture {
        let folder = FileManager.default.temporaryDirectory.appending(path: "hp-joint-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            let scoreURL = folder.appending(path: "Broken chords.musicxml")
            let blockPedal = switch block {
            case "words": "<direction><direction-type><words>Ped.</words></direction-type></direction>"
            case "damper-pedal": "<direction><sound damper-pedal=\"60\"/></direction>"
            case "authorFull": "<direction><sound damper-pedal=\"yes\"/></direction>"
            case let name? where ["sostenuto-pedal", "soft-pedal"].contains(name):
                "<direction><sound \(name)=\"yes\"/></direction>"
            default: ""
            }
            let pedal = authoredEdges?.filter { !$0.atNextAttack }.map(\.xml).joined(separator: "\n") ?? blockPedal
            let atNextAttack = authoredEdges?.filter(\.atNextAttack).map(\.xml).joined(separator: "\n") ?? ""
            let authored = authoredEdges == nil && !pedal.isEmpty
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
                \(atNextAttack)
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
            let jointConfiguration = configuration.couplingFingeringAndDamper()
            let noBridges = try JSONDecoder().decode(ScorePerformancePlan.self, from: bytes(jointConfiguration, [:]))
            let unconditioned = try #require(noBridges.physicalKeyPlan).strokes
            let fingers = Dictionary(uniqueKeysWithValues: unconditioned.compactMap { stroke in
                stroke.performance.map { (stroke.id.description, $0.finger) }
            })
            let fixture = try Fixture(directory: folder, scoreURL: scoreURL, song: song,
                dry: bytes(configuration, [:]), joint: bytes(jointConfiguration, bridges),
                bridgeCount: bridges.count, fingersWithoutBridges: fingers)
            try fixture.write(title: "Dry", version: 1, mode: nil, bytes: fixture.dry)
            try fixture.write(title: "Joint", version: 2, mode: jointMode, bytes: fixture.joint)
            if repeated {
                let alternate = PianoPerformancePlanningConfiguration(
                    keyboardSHA256: configuration.keyboardSHA256, leadInSeconds: leadIn, candidateIndex: 1)
                    .couplingFingeringAndDamper()
                try fixture.write(title: "Joint alternate", version: 2, mode: jointMode,
                                  bytes: bytes(alternate, bridges))
            }
            return fixture
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}
