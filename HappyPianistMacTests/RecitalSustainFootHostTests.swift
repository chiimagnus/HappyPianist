import Foundation
import RealityKit
import ScorePreparation
import simd
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalSustainFootHostTests {
    @Test func bundledSustainFootUsesTheScorePedalAndDoesNotMoveTheOtherChannels() async throws {
        try await assertSustainFoot(session: RecitalSession(), independentlyBound: false)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_FOOT_ONLY_CONFIGURATION"] != nil))
    func sustainFootPlaysWithoutHandCalibration() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["HAPPYPIANIST_FOOT_ONLY_CONFIGURATION"])
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService(),
            stageConfigurationURL: URL(fileURLWithPath: path))
        try await assertSustainFoot(session: RecitalSession(loader: loader), independentlyBound: true)
    }

    private func assertSustainFoot(session: RecitalSession, independentlyBound: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PerformerSustain-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let score = directory.appending(path: "Sustain.musicxml")
        try Data("""
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions><time><beats>3</beats><beat-type>4</beat-type></time></attributes>
        <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        <direction><direction-type><pedal type="start"/></direction-type></direction>
        <note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        <direction><direction-type><pedal type="stop"/></direction-type></direction>
        <note><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
        </measure></part></score-partwise>
        """.utf8).write(to: score)
        let choices = try await session.loader.libraryChoices(for: score, songID: UUID(), title: "Sustain")
        let program = try await session.loader.load(try #require(choices.first))
        let stage = try #require(program.stage)
        let calibration = try #require(stage.sustainFoot)
        if independentlyBound {
            #expect(stage.rigURL == nil)
            await #expect(throws: RecitalNativeMotionGeneration.Failure.input("Missing native anatomical calibration")) {
                _ = try await RecitalNativeMotionGeneration.Engine.capture(stage: stage)
            }
        }
        let motion = try RecitalPianoMotion(performance: program.performance)
        let on = try #require(program.performance.pedals.first { $0.value > 0 })
        let off = try #require(program.performance.pedals.first { $0.time > on.time && $0.value == 0 })
        let runtime = try await session.acquireStage(owner: UUID())
        defer { runtime.stop() }
        let model = try #require(runtime.models.first)
        let footIndices = try calibration.joints.map { path in
            try #require(model.jointNames.firstIndex(of: path))
        }
        let otherIndices = model.jointNames.indices.filter { !footIndices.contains($0) }
        let pedal = try #require(runtime.root.findEntity(named: stage.geometry.sustain.node))
        let initialFoot = footIndices.map { model.jointTransforms[$0].matrix }
        let initialOther = otherIndices.map { model.jointTransforms[$0].matrix }
        let initialPedal = pedal.transform.matrix

        let middle = on.time - 0.005
        let down = on.time + 0.04
        let depths = program.performance.pedals.map { "time=\($0.time) value=\($0.value)" }.joined(separator: ", ")
        #expect((0.45...0.55).contains(motion.pedalDepth(at: middle)), "score events: \(depths)")
        #expect(motion.pedalDepth(at: down) == 1)
        try runtime.bind(program, id: UUID(), at: middle)
        let midFoot = footIndices.map { model.jointTransforms[$0].matrix }
        let midPedal = pedal.transform.matrix
        #expect(midFoot != initialFoot && midPedal != initialPedal)
        try runtime.bind(program, id: UUID(), at: down)
        #expect(footIndices.map { model.jointTransforms[$0].matrix } != midFoot)
        #expect(pedal.transform.matrix != midPedal)
        #expect(otherIndices.map { model.jointTransforms[$0].matrix } == initialOther)
        try runtime.bind(program, id: UUID(), at: off.time + 0.04)
        #expect(footIndices.map { model.jointTransforms[$0].matrix } == initialFoot)
        #expect(pedal.transform.matrix == initialPedal)
        try runtime.bind(program, id: UUID(), at: down)
        runtime.clearProgram()
        #expect(footIndices.map { model.jointTransforms[$0].matrix } == initialFoot)
        #expect(pedal.transform.matrix == initialPedal)
    }
}
