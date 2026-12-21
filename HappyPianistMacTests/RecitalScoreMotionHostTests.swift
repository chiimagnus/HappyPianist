import Foundation
import RealityKit
import ScorePreparation
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalScoreMotionHostTests {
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
        var program = try await loader.prepareNativeMotionProgram(for: reference)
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
            let frames = try samples.map { sample -> RecitalCompleteMotionDocument.Pose in
                let native = try review.sample(sample, request: request).pose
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
            return try Motion.ResearchExport(title: "Bare score preparation proof", identities: request.identities,
                provenance: .init(sourceMotionSHA256: RecitalStageResources.digest(authored),
                    method: "Native author and native edge review on the initial musical window",
                    morphs: "Source native weights",
                    limitations: ["Preparation transport only; does not contain a complete stroke."]),
                maximumFrameInterval: interval.nextUp, binding: binding, frames: frames).playbackData()
        }
        let bytes = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        let document = try JSONDecoder().decode(RecitalResearchMotion.Document.self, from: bytes)
        let preview = try RecitalResearchMotion(document: document, stage: stage, program: program)
        #expect(preview.window.lowerBound == 0)
        #expect(preview.window.upperBound <= end)
        program.researchMotion = preview

        let session = RecitalSession(loader: loader)
        let runtime = try RecitalSpatialRuntime(program: program, session: session)
        try await runtime.load()
        defer { runtime.stop() }
        let model = try #require(runtime.models.first)
        try runtime.bind(program, id: UUID(), at: 0)
        let first = model.jointTransforms.map(\.matrix)
        try runtime.bind(program, id: UUID(), at: preview.window.upperBound)
        try #require(model.jointTransforms.map(\.matrix) != first)
        let spec = try #require(stage.geometry.keys.first { $0.midi == note.midi })
        let key = try #require(runtime.root.findEntity(named: spec.node))
        let restingKey = key.transform.matrix
        try runtime.bind(program, id: UUID(), at: note.time)
        #expect(key.transform.matrix != restingKey)
        try runtime.bind(program, id: UUID(), at: note.releaseEnd)
        #expect(key.transform.matrix == restingKey)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["bare.musicxml"])
        #expect(try Data(contentsOf: score) == input)
        print("SCORE_NATIVE_PREFIX \(preview.window) elapsed \(generation.duration(to: .now))")
    }
}
