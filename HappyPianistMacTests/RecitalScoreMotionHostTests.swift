import Foundation
import RealityKit
import ScorePreparation
import ScorePerformance
import Testing
import simd
@testable import HappyPianistMac

@MainActor
struct RecitalScoreMotionHostTests {
    @Test func repeatedKeysKeepTheAuditionClockWhenMotionIsPrepared() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let score = folder.appending(path: "repeated-key.musicxml")
        let input = repeatedKeySource(partName: "Piano", midiProgram: 1)
        try input.write(to: score)

        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let entries = try await loader.libraryChoices(for: score, songID: UUID(), title: "Repeated key")
        try #require(entries.count == 1)
        let entry = try #require(entries.first)
        let reference = try await loader.load(entry)
        let program = try await loader.prepareNativeMotionProgram(for: reference)
        try #require(reference.performance.notes.count == 2 && program.performance.notes.count == 2)
        #expect(reference.performance.notes.allSatisfy { $0.finger == nil })
        #expect(program.performance.notes.allSatisfy { $0.finger != nil })
        #expect(reference.audioSequence.midiData == program.audioSequence.midiData)
        let first = reference.performance.notes[0], repeatNote = reference.performance.notes[1]
        #expect(first.midi == repeatNote.midi)
        #expect(repeatNote.time - first.time == 0.5)
        #expect(abs(repeatNote.time - first.release - 0.08) < 0.001)
        #expect(program.performance.notes[0].releaseEnd <= program.performance.notes[1].attackStart)
        #expect(reference.performance.pedals.isEmpty && program.performance.pedals.isEmpty)
        #expect(try Data(contentsOf: score) == input)
    }

    @Test func aFluteKeepsItsGenericRepeatTimingForAudition() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let score = folder.appending(path: "flute.musicxml")
        try repeatedKeySource(partName: "Flute", midiProgram: 74).write(to: score)

        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let entries = try await loader.libraryChoices(for: score, songID: UUID(), title: "Flute")
        let reference = try await loader.load(try #require(entries.first))
        try #require(reference.prepared.scoreContext.logicalInstrument.classification == .other)
        try #require(reference.performance.notes.count == 2)
        #expect(reference.preparationOptions == .referencePlayback)
        #expect(reference.performance.notes[0].release == reference.performance.notes[1].time)
    }

    private func repeatedKeySource(partName: String, midiProgram: Int) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>\(partName)</part-name>
          <score-instrument id="I1"><instrument-name>\(partName)</instrument-name></score-instrument>
          <midi-instrument id="I1"><midi-channel>1</midi-channel><midi-program>\(midiProgram)</midi-program></midi-instrument>
        </score-part></part-list>
          <part id="P1"><measure number="1">
            <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
            <direction><sound tempo="120"/></direction>
            <note><pitch><step>F</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type></note>
            <note><pitch><step>F</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type></note>
          </measure></part>
        </score-partwise>
        """.utf8)
    }

    @Test func anOverlappingKeyRemainsAudibleWithoutAPlayableOwnershipPlan() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let score = folder.appending(path: "overlapping-key.musicxml")
        try Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
          <part id="P1"><measure number="1">
            <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
            <note><pitch><step>F</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>half</type></note>
            <backup><duration>2</duration></backup>
            <note><rest/><duration>1</duration><voice>2</voice><type>quarter</type></note>
            <note><pitch><step>F</step><octave>5</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type></note>
          </measure></part>
        </score-partwise>
        """.utf8).write(to: score)

        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let entries = try await loader.libraryChoices(for: score, songID: UUID(), title: "Overlapping key")
        let reference = try await loader.load(try #require(entries.first))
        #expect(reference.audioSequence.events.contains {
            if case .noteOn(midi: 77, velocity: _) = $0.kind { return true }
            return false
        })
        #expect(reference.performance.notes.contains { $0.midi == 77 })
        #expect(reference.prepared.performancePlan.physicalKeyPlan == nil)
        do {
            _ = try await loader.prepareNativeMotionProgram(for: reference)
            Issue.record("An unsupported overlapping key unexpectedly acquired physical ownership")
        } catch ScorePreparationError.unexpected(let stage, let reason) {
            #expect(stage == "physicalKeyPlan")
            #expect(reason.contains("physical-key-overlapping-logical-owners-unsupported"))
        }
    }

    @Test(arguments: ["Piano", "Flute"])
    func aSharedKeyboardAttackKeepsEveryWrittenOwner(instrument: String) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let score = folder.appending(path: "shared-key.musicxml")
        let midiProgram = instrument == "Piano" ? 1 : 74
        try Data("""
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>\(instrument)</part-name>
          <score-instrument id="I1"><instrument-name>\(instrument)</instrument-name></score-instrument>
          <midi-instrument id="I1"><midi-channel>1</midi-channel><midi-program>\(midiProgram)</midi-program></midi-instrument>
        </score-part></part-list>
          <part id="P1"><measure number="1">
            <attributes><divisions>2</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
            <direction><sound tempo="120" damper-pedal="yes"/></direction>
            <note dynamics="40"><pitch><step>C</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
            <note dynamics="80"><chord/><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>2</voice><type>eighth</type><staff>2</staff></note>
            <note><pitch><step>D</step><octave>4</octave></pitch><duration>2</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
            <direction><sound damper-pedal="no"/></direction>
            <note><rest/><duration>4</duration><voice>1</voice><type>half</type><staff>1</staff></note>
          </measure></part>
        </score-partwise>
        """.utf8).write(to: score)

        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let entries = try await loader.libraryChoices(for: score, songID: UUID(), title: "Shared key")
        let reference = try await loader.load(try #require(entries.first))
        let plan = reference.prepared.performancePlan
        let voices = plan.noteEvents.filter { $0.midiNote == 60 }.sorted { $0.performedOffTick < $1.performedOffTick }
        try #require(voices.count == 2 && voices[0].performedOffTick < voices[1].performedOffTick)
        let velocity = try #require(voices.map(\.velocity).max())
        try #require(Set(voices.map(\.velocity)).count == 2)
        let attacks = reference.audioSequence.events.compactMap { event -> UInt8? in
            if case let .noteOn(midi: 60, velocity: value) = event.kind { return value }
            return nil
        }
        if instrument == "Flute" {
            #expect(reference.preparationOptions == .referencePlayback)
            #expect(attacks.count == 2)
            return
        }
        #expect(attacks == [velocity])
        #expect(reference.performance.notes.filter { $0.midi == 60 }.count == 1)
        #expect(reference.performance.pedals.map(\.value) == [1, 0])
        #expect(Set(voices.map(\.id)).isSubset(of: reference.notationOverlay(at: 1.1).activeEventIDs))
        #expect(reference.notationOverlay(at: 1.4).activeEventIDs == [voices[1].id])
        #expect(reference.notationOverlay(at: 1.55).activeEventIDs.isDisjoint(with: voices.map(\.id)))

        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        for tick in [voices[0].performedOnTick + 1, voices[0].performedOffTick + 1] {
            let seek = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both, transportStartTick: tick)
            #expect(seek.events.filter {
                $0.tick == tick && $0.kind == .noteOn(midi: 60, velocity: velocity)
            }.count == 1)
            #expect(seek.events.filter {
                if case .noteOn(midi: 60, velocity: _) = $0.kind { return true }
                return false
            }.count == 1)
        }

        let sustainedTick = voices[1].performedOffTick + 1
        let sustained = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both,
                                                        transportStartTick: sustainedTick)
        #expect(sustained.events.filter { $0.kind == .noteOff(midi: 60) }.map(\.tick) == [sustainedTick + 1])
        let scheduled = ScorePerformanceTimeSchedule(timeline: sustained,
            tickToSeconds: { tempo.timeSeconds(atTick: $0) }, startTick: sustainedTick)
        let resumed = PianoKeyContactTimeline(plan: plan, timeline: sustained, schedule: scheduled)
        #expect(!resumed.contacts.contains { $0.midiNote == 60 })

        let authored = try await loader.prepareNativeMotionProgram(for: reference)
        #expect(authored.audioSequence.midiData == reference.audioSequence.midiData)
        let attack = try #require(reference.performance.notes.first { $0.midi == 60 })
        #expect(Set(attack.attackEventIDs) == Set(voices.map { $0.id.description }))
    }

    @Test func preparesAndPlaysAScoreWithoutAnActionArchive() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let score = folder.appending(path: "bare.musicxml")
        let input = Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
          <part id="P1"><measure number="1">
            <attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
            <direction><sound tempo="120"/></direction>
            <note><pitch><step>F</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><type>half</type><notations><technical><fingering>3</fingering></technical></notations></note>
          </measure></part>
        </score-partwise>
        """.utf8)
        try input.write(to: score)

        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let entries = try await loader.libraryChoices(for: score, songID: UUID(), title: "Bare score")
        try #require(entries.count == 1)
        let entry = try #require(entries.first)
        let reference = try await loader.load(entry)
        #expect(entry.source?.performanceFile == nil)
        #expect(!reference.hasPerformerMotion)
        let program = try await loader.prepareNativeMotionProgram(for: reference)
        let stage = try #require(program.stage)
        let note = try #require(program.performance.notes.first)
        let referenceNote = try #require(reference.performance.notes.first)
        #expect(note.finger == 3)
        #expect(note.time == referenceNote.time && note.release == referenceNote.release)
        #expect(program.audioSequence.midiData == reference.audioSequence.midiData)
        let generation = ContinuousClock.now
        typealias Motion = RecitalNativeMotionGeneration
        let engine = try await Motion.Engine.capture(stage: stage)
        let source = try Motion.Request(program: program)
        // One bounded entrance window proves pose transport, not the first strike.
        let end = 0.24
        try #require(end < note.attackStart)
        let request = try Motion.Request(restricting: source, to: 0...end)
        print("SCORE_NATIVE_PLAN midiBytes \(program.audioSequence.midiData.count) attack \(note.attackStart) strike \(note.time) capture \(generation.duration(to: .now))")
        let assets = try #require(stage.assets)
        let binding = try RecitalCompleteMotionDocument.Binding.make(assets: assets)
        let worker = Task.detached {
            let deadline = ContinuousClock.now + .seconds(20)
            func check() throws {
                try Task.checkCancellation()
                guard ContinuousClock.now < deadline else { throw Motion.Failure.budgetExceeded }
            }
            let review = try engine.gestureReview(request: request, stage: stage)
            let score = try RecitalEventMotion.gestureScore(review.hands, request: request, geometry: stage.geometry,
                keyboard: engine.keyboard, duration: request.duration, checkBudget: check)
            let count = score.clock.prefix(while: { $0 <= end }).count
            let clock = Array(score.clock.prefix(count))
            let goals = score.goals.map { Array($0.prefix(count)) }
            let samples = try RecitalEventMotion.author(review.hands, goals, clock, repeating: score.repeating,
                evidence: { try review.rejection($0, $1, request: request) }, checkBudget: check)
            let observed = try samples.map { try review.sample($0, request: request) }
            let index = try #require(samples.indices.dropLast().first { samples[$0].values != samples[$0 + 1].values })
            let first = observed[index], second = observed[index + 1]
            let certified = try review.certify(samples[index], samples[index + 1], request: request).get()
            let edge = certified.motion
            let lower = edge.first.time, upper = edge.last.time
            #expect(certified.midpoint.time == (lower + upper) / 2)
            #expect(certified.midpoint.verified(for: request.events))
            let readback = try review.midpoint(first, second, request: request)
            #expect(readback.measurement?.surface.clear == certified.midpoint.measurement?.surface.clear)
            #expect(try review.rejection(samples[index], samples[index], request: request) == .rate)
            #expect(throws: RecitalCompleteMotionError.coverage) { try edge.pose(at: lower.nextDown) }
            #expect(throws: RecitalCompleteMotionError.coverage) { try edge.pose(at: upper.nextUp) }
            #expect(try edge.pose(at: lower).joints.map(\.matrix) == edge.first.joints.map(\.matrix))
            #expect(try edge.pose(at: upper).joints.map(\.matrix) == edge.last.joints.map(\.matrix))
            let early = try edge.pose(at: lower + (upper - lower) * 0.125)
            let late = try edge.pose(at: lower + (upper - lower) * 0.875)
            #expect(early.joints.map(\.matrix) != late.joints.map(\.matrix))
            for pose in [early, late] {
                let native = try engine.playbackMeasurement(pose, paths: review.paths, request: request)
                #expect(native.covers(request.events, at: pose.time))
                #expect(native.surface.clear)
            }
            let frames = try zip(samples, observed).map { sample, measurement -> RecitalCompleteMotionDocument.Pose in
                let native = measurement.pose
                let named = Dictionary(uniqueKeysWithValues: zip(native.jointNames, native.joints))
                return .init(time: sample.time, joints: try review.paths.map {
                    guard let joint = named[$0] else { throw Motion.Failure.missingBinding }
                    return joint
                }, morphs: review.morphs)
            }
            let interval = zip(frames, frames.dropFirst()).map { $1.time - $0.time }.max() ?? 0
            guard interval > 0 else { throw Motion.Failure.unsupportedPose }
            struct AuthoredPrefix: Encodable { let times: [Double]; let values: [[Double]] }
            let authored = try JSONEncoder().encode(AuthoredPrefix(times: samples.map(\.time), values: samples.map(\.values)))
            let output = try Motion.ResearchExport(title: "Bare score preparation proof", identities: request.identities,
                provenance: .init(sourceMotionSHA256: RecitalStageResources.digest(authored),
                    method: "Native author and native edge review on the initial musical window",
                    morphs: "Source native weights",
                    limitations: ["Preparation transport only; does not contain a complete stroke."]),
                maximumFrameInterval: interval.nextUp, binding: binding, frames: frames)
            return (output, [early, late])
        }
        let (motion, posesOnEdge) = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        try #require(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["bare.musicxml"])
        let destination = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: destination) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let planJSON = String(decoding: try encoder.encode(program.prepared.performancePlan), as: UTF8.self)
        let (cold, reopened) = try await coldReadNativeMotion(motion, replacing: program, scoreAt: score,
            planJSON: planJSON, into: destination, stageURL: RecitalStageResources.bundledConfigurationURL, after: 0)
        let preview = try #require(reopened.researchMotion)
        for probe in posesOnEdge {
            let decoded = try #require(try preview.pose(at: probe.time))
            #expect(decoded.time == probe.time)
            try #require(decoded.joints.count == probe.joints.count)
            for (expected, actual) in zip(probe.joints, decoded.joints) {
                for column in 0..<4 {
                    #expect(simd_length(expected.nativeTransform.matrix[column] - actual.nativeTransform.matrix[column]) < 0.00001)
                }
            }
        }
        #expect(preview.window.lowerBound == 0)
        #expect(preview.window.upperBound <= end)
        let session = RecitalSession(loader: cold)
        let runtime = try RecitalSpatialRuntime(program: reopened, session: session)
        try await runtime.load()
        defer { runtime.stop() }
        let model = try #require(runtime.models.first)
        try runtime.bind(reopened, id: UUID(), at: 0)
        let first = model.jointTransforms.map(\.matrix)
        try runtime.bind(reopened, id: UUID(), at: preview.window.upperBound)
        #expect(model.jointTransforms.map(\.matrix) != first)
        let spec = try #require(stage.geometry.keys.first { $0.midi == note.midi })
        let key = try #require(runtime.root.findEntity(named: spec.node))
        let restingKey = key.transform.matrix
        try runtime.bind(reopened, id: UUID(), at: note.time)
        #expect(key.transform.matrix != restingKey)
        try runtime.bind(reopened, id: UUID(), at: note.releaseEnd)
        #expect(key.transform.matrix == restingKey)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["bare.musicxml"])
        #expect(try Data(contentsOf: score) == input)
        print("SCORE_NATIVE_PREFIX \(preview.window) elapsed \(generation.duration(to: .now))")
    }
}

/// Reopen the reviewed motion by the same library contract used by the app. The caller
/// establishes what was actually generated; this helper only proves the file round trip.
@MainActor
func coldReadNativeMotion(
    _ take: RecitalNativeMotionGeneration.ResearchExport, replacing source: LoadedRecital,
    scoreAt scoreURL: URL, planJSON: String, into directory: URL, stageURL: URL?, after time: Double
) async throws -> (RecitalArchiveLoader, LoadedRecital) {
    typealias Motion = RecitalNativeMotionGeneration
    struct Header: Encodable { let version = 1; let title, planJSON: String }
    try #require(source.planHash == RecitalStageResources.digest(Data(planJSON.utf8)))
    let target = directory.appending(path: "Native motion.hpperformance")
    let score = directory.appending(path: "Score").appendingPathExtension(scoreURL.pathExtension)
    try FileManager.default.copyItem(at: scoreURL, to: score)
    // Append the original reviewed timestamps and rotations without re-encoding them.
    var bytes = Data(try JSONEncoder().encode(Header(title: "Native motion", planJSON: planJSON)).dropLast())
    bytes.append(Data(",\"motion\":".utf8))
    bytes.append(try take.playbackData())
    bytes.append(Data("}".utf8))
    try bytes.write(to: target, options: .withoutOverwriting)

    let cold = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService(),
                                    stageConfigurationURL: stageURL)
    let songID = try #require(source.entry.source?.songID)
    let versions = try await cold.libraryChoices(for: score, songID: songID, title: source.entry.title)
    let version = try #require(versions.first { $0.source?.performanceFile == target })
    let program = try await cold.load(version)
    let clip = try #require(program.researchMotion)
    #expect(program.scoreHash == source.scoreHash)
    #expect(program.planHash == source.planHash)
    #expect(program.audioSequence.midiData == source.audioSequence.midiData)
    let requested = try Motion.Request(program: source)
    let reopened = try Motion.Request(program: program)
    #expect(reopened.events == requested.events)
    let times = try #require(clip.document.rotationFrames?.map(\.time) ?? clip.document.frames?.map(\.time))
    try #require(times == take.frames.map(\.time))
    let pair = try #require(zip(take.frames, take.frames.dropFirst()).first { $0.0.time <= time && time < $0.1.time })
    let middle = (pair.0.time + pair.1.time) / 2
    let keyTimes = [middle] + requested.events.prefix(2).flatMap { [$0.start, $0.strike, $0.release, $0.end] }
    #expect(keyTimes.allSatisfy { reopened.pianoMotion.keyDepths(at: $0) == requested.pianoMotion.keyDepths(at: $0) })
    let decoded = try #require(try clip.pose(at: middle))
    let original = try RecitalPoseSampling.interpolate(pair.0, pair.1, at: middle, using: take.binding.poseValidation())
    #expect(decoded.joints.map { $0.nativeTransform.matrix } == original.joints.map { $0.nativeTransform.matrix })
    return (cold, program)
}
