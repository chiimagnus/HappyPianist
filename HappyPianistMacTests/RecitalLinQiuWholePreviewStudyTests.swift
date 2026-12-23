import Foundation
import PianoPerformance
import RealityKit
import RecitalAssets
import ScorePerformance
import ScorePreparation
import simd
import Testing
@testable import HappyPianistMac

@MainActor
struct RecitalLinQiuWholePreviewStudyTests {
    private typealias Motion = RecitalNativeMotionGeneration
    private typealias Pose = RecitalCompleteMotionDocument.Pose

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LINQIU_WHOLE_PREVIEW_DESTINATION"] != nil))
    func exportThenColdReadTheWholeCharacterPreview() async throws {
        let env = ProcessInfo.processInfo.environment
        let original = URL(fileURLWithPath: try #require(env["HAPPYPIANIST_PERFORMER_MOTION_SCORE"]))
        let plan = URL(fileURLWithPath: try #require(env["HAPPYPIANIST_PERFORMER_MOTION_PLAN"]))
        let out = URL(fileURLWithPath: try #require(env["LINQIU_WHOLE_PREVIEW_DESTINATION"]))
        let loader = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let songID = UUID()
        let scoreName = original.deletingPathExtension().lastPathComponent
        let choices = try await loader.libraryChoices(for: original, songID: songID, title: scoreName)
        let candidate = try #require(choices.first { $0.source?.performanceFile == plan })
        let source = try await loader.load(candidate)
        let stage = try #require(source.stage)
        let request = try Motion.Request(program: source)
        let input = try JSONDecoder().decode(RecitalPerformanceFile.self, from: Data(contentsOf: plan))
        let captureRoute = env["LINQIU_WHOLE_PREVIEW_ROUTE_AUDIT"] == "1"
        let start = ContinuousClock.now
        let engine = try await Motion.Engine.capture(stage: stage)
        let worker = Task.detached {
            func check() throws {
                try Task.checkCancellation()
                if start.duration(to: .now) > .seconds(1200) { throw Motion.Failure.budgetExceeded }
            }
            var route = captureRoute ? try RouteAudit(engine: engine, stage: stage, request: request) : nil
            let observer: ((RecitalEventMotion.RouteObservation) throws -> Void)? = captureRoute ? {
                try route?.record($0)
            } : nil
            let take = try RecitalWholeMotionPreview.author(engine: engine, stage: stage, request: request,
                scoreTitle: scoreName, observeRoute: observer, checkBudget: check)
            try route?.write(authorSHA256: take.export.provenance.sourceMotionSHA256, to: out)
            return take
        }
        let authored = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        let take = authored.export
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let performanceURL = out.appending(path: "\(take.title).hpperformance")
        let sourceURL = out.appending(path: original.lastPathComponent)
        try FileManager.default.copyItem(at: original, to: sourceURL)
        struct Header: Encodable {
            let version = 1
            let title, planJSON: String
            let damperInterpretation: PianoDamperInterpretation?
        }
        let header = try JSONEncoder().encode(Header(title: take.title, planJSON: input.planJSON,
            damperInterpretation: input.damperInterpretation))
        var data = Data(header.dropLast())
        data.append(Data(",\"motion\":".utf8))
        data.append(try take.playbackData())
        data.append(125)
        try data.write(to: performanceURL, options: .withoutOverwriting)
        let reopened = RecitalArchiveLoader(rootURL: nil, preparation: ScorePreparationService())
        let library = try await reopened.libraryChoices(for: sourceURL, songID: songID, title: scoreName)
        let selected = try #require(library.first { $0.source?.performanceFile == performanceURL })
        let playable = try await reopened.load(selected)
        let decoded = try #require(playable.researchMotion)
        #expect(decoded.window == 0...request.duration)
        #expect(decoded.binding.joints.count == stage.configuration.performer.jointCount)
        #expect(playable.planHash == source.planHash)
        #expect(playable.audioSequence.midiData == source.audioSequence.midiData)
        let reopenedRequest = try Motion.Request(program: playable)
        #expect(reopenedRequest.events == request.events)
        #expect(playable.performance.pedals.map { [$0.time, $0.value] } == source.performance.pedals.map { [$0.time, $0.value] })
        if env["LINQIU_WHOLE_PREVIEW_AUDIT"] == "1" {
            let baseline = source.researchMotion
            let audit = Task.detached {
                try await Self.audit(authored, decoded: decoded, baseline: baseline,
                    review: engine.gestureReview(request: request, stage: stage), request: request, to: out)
            }
            try await withTaskCancellationHandler { try await audit.value } onCancel: { audit.cancel() }
        }
        let session = RecitalSession(loader: reopened, initiallyMuted: true)
        await session.select(selected)?.value
        try #require(session.canPlay)
        session.spatialState = .open
        let runtime = try RecitalSpatialRuntime(program: playable, session: session)
        try await runtime.load()
        defer { runtime.stop() }
        let model = try #require(runtime.models.first)
        var positions: [[simd_float4x4]] = []
        for fraction in [0.0, 0.025, 0.25, 0.50, 0.75, 1.0] {
            let t = request.duration * fraction
            try runtime.bind(playable, id: UUID(), at: t)
            positions.append(model.jointTransforms.map(\.matrix))
        }
        #expect(Set(positions.map { String(describing: $0) }).count >= 4)
        try runtime.bind(playable, id: session.spatialProgramID, at: 0)
        session.togglePlayback()
        try await waitForRecitalState {
            runtime.requestFrame()
            return session.isPlaying && runtime.metrics.lastMusicSeconds > 1
        }
        #expect(model.jointTransforms.map(\.matrix) != positions[0])
        await session.close()
        print("LINQIU_PREVIEW_DELIVERY", performanceURL.path, take.frames.count, request.duration,
            "actions",request.events.count,"pedals",playable.performance.pedals.count,
            "elapsed",start.duration(to: .now))
    }

    private struct Geometry: Encodable {
        let contacts: [Motion.ContactMeasurement]
        let maximumCoreNativeDifferenceMeters: Double
        let geometryClear: Bool
        let interHandCrossings: [[Int]]
        let penetratedKeys: [Int]

        init(_ measurement: Motion.Measurement, triangleHands: [Bool]) {
            contacts = measurement.contacts
            maximumCoreNativeDifferenceMeters = measurement.maximumCoreNativeDifferenceMeters
            geometryClear = measurement.passesGeometry
            interHandCrossings = measurement.surface.crossingPairs.filter { pair in
                triangleHands[pair[0]] != triangleHands[pair[1]]
            }
            penetratedKeys = Array(Set(measurement.surface.keyWitnesses.map(\.midi))).sorted()
        }
    }

    private struct AuditSample: Encodable {
        let time: Double
        let bracket: [Double]?
        let authorAndNative: Geometry?
        let beforeDisk: Geometry
        let afterDisk: Geometry?
        let sameNativePoseAfterDisk: Bool
        let sameNativePoseAsBaseline: Bool?
    }

    nonisolated private static func sameNativePose(_ first: Pose, _ second: Pose) -> Bool {
        first.time == second.time && first.morphs == second.morphs && first.joints.count == second.joints.count &&
            zip(first.joints, second.joints).allSatisfy { $0.nativeTransform.matrix == $1.nativeTransform.matrix }
    }

    private struct FitContact: Encodable {
        let distanceMeters: Double
        let projectionInside: Bool
        let normalDot: Double
        let normalY: Double

        var supportsCap: Bool {
            Motion.Measurement.supports(distance: distanceMeters, inside: projectionInside, normalDot: normalDot,
                normalY: normalY)
        }
    }

    private struct RouteAudit {
        typealias Author = RecitalEventMotion

        struct Proposal: Encodable {
            let id: Int
            let parentID: Int?
            let section: Int
            let kind: String
            let start: Double
            let end: Double
            let endpoints: [Endpoint]
            var attempted = false
            var rejection: Rejection?
            var admitted = false
            var retained = false
        }

        struct Endpoint: Encodable {
            let time: Double
            let missingCaps: [String]
            let native: Geometry?
        }

        struct Rejection: Encodable {
            let afterOffset: Int
            let cause: Author.EdgeRejection.RawValue
        }

        struct Snapshot: Hashable {
            let time: Double
            let values: [Double]
        }

        let engine: Motion.Engine
        let review: Motion.Engine.GestureReview
        let request: Motion.Request
        let due: [Double: [Motion.Event]]
        let triangleHands: [Bool]
        var proposals: [Proposal] = []
        var proposalIndex: [Int: Int] = [:]
        var selected: [Int] = []
        var section: Int?
        var endpoints: [Snapshot: Endpoint] = [:]

        init(engine: Motion.Engine, stage: LoadedRecitalStage, request: Motion.Request) throws {
            self.engine = engine
            self.request = request
            review = try engine.gestureReview(request: request, stage: stage)
            let anchors = Set(request.events.flatMap { [$0.start, $0.strike, $0.release] })
            due = Dictionary(uniqueKeysWithValues: anchors.map { time in
                (time, request.events.filter { $0.handDuty(at: time).requiresContact })
            })
            triangleHands = RecitalLinQiuWholePreviewStudyTests.triangleOwners(engine)
        }

        mutating func record(_ observation: Author.RouteObservation) throws {
            try Task.checkCancellation()
            switch observation {
            case let .proposed(proposal):
                if proposal.section != section {
                    endpoints.removeAll(keepingCapacity: true)
                    section = proposal.section
                }
                var checked: [Endpoint] = []
                for pose in proposal.poses.dropFirst() {
                    guard let events = due[pose.time], !events.isEmpty else { continue }
                    let key = Snapshot(time: pose.time, values: pose.values)
                    if let prior = endpoints[key] {
                        checked.append(prior)
                        continue
                    }
                    let depths = request.keyMotion.keyDepths(at: pose.time)
                    let missing = try events.filter { event in
                        guard let pad = engine.pads.first(where: { $0.hand == event.hand && $0.finger == event.finger })
                        else { throw RecitalCompleteMotionError.coverage }
                        let key = try engine.keyboard.posedKey(midi: event.midi, depth: depths[event.midi - 21])
                        return try !RecitalLinQiuWholePreviewStudyTests.contact(
                            engine, pad: pad, values: pose.values, cap: key.cap).supportsCap
                    }.map(\.id)
                    let native = missing.isEmpty
                        ? Geometry(try review.sample(pose, request: request).encodedPoseMeasurement,
                                   triangleHands: triangleHands)
                        : nil
                    let endpoint = Endpoint(time: pose.time, missingCaps: missing, native: native)
                    endpoints[key] = endpoint
                    checked.append(endpoint)
                }
                proposalIndex[proposal.id] = proposals.count
                proposals.append(.init(id: proposal.id, parentID: proposal.parentID, section: proposal.section,
                    kind: proposal.kind.rawValue, start: proposal.poses[0].time, end: proposal.poses.last!.time,
                    endpoints: checked))
            case let .attempted(id):
                proposals[proposalIndex[id]!].attempted = true
            case let .rejected(id, edge, cause):
                proposals[proposalIndex[id]!].rejection = .init(afterOffset: edge, cause: cause.rawValue)
            case let .admitted(id):
                proposals[proposalIndex[id]!].admitted = true
            case let .retained(frontier, reserve):
                for id in frontier + (reserve.map { [$0] } ?? []) {
                    proposals[proposalIndex[id]!].retained = true
                }
            case let .selected(ids):
                selected = ids
            }
        }

        func write(authorSHA256: String, to out: URL) throws {
            struct Report: Encodable {
                let identities: Motion.Identities
                let sourceMotionSHA256: String
                let proposals: [Proposal]
                let selected: [Int]
            }
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let url = out.appending(path: "gesture-route-audit.json")
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            let data = try encoder.encode(Report(identities: request.identities, sourceMotionSHA256: authorSHA256,
                proposals: proposals, selected: selected))
            try data.write(to: url, options: .withoutOverwriting)
            print("LINQIU_ROUTE_AUDIT", url.path, proposals.count, selected.count, RecitalStageResources.digest(data))
        }
    }

    nonisolated private static func triangleOwners(_ engine: Motion.Engine) -> [Bool] {
        var owners = Array(repeating: false, count: engine.triangles.count)
        for (part, skin) in zip(engine.parts, engine.rig.skin.parts) where skin.hand == .left {
            for index in part.triangles { owners[index] = true }
        }
        return owners
    }

    nonisolated private static func contact(_ engine: Motion.Engine, pad: RecitalNativeHandRig.FingerPad,
        values: [Double], cap: PianoContactGeometry.KeyCap
    ) throws -> FitContact {
        let points = try engine.kinematics.pose(values: values, points: pad.material).pointPositions.map {
            let point = engine.rig.modelToContact * SIMD4($0, 1)
            return SIMD3(point.x, point.y, point.z)
        }
        let sample = try PianoHandContactSolver.measureContact(vertices: points, triangles: pad.triangles, cap: cap)
        return .init(distanceMeters: sample.capContact.distanceMeters, projectionInside: sample.projectionInside,
            normalDot: simd_dot(sample.normal, sample.capContact.geometricNormal), normalY: sample.normal.y)
    }

    nonisolated private static func audit(_ authored: RecitalWholeMotionPreview.Take, decoded: RecitalResearchMotion,
        baseline: RecitalResearchMotion?, review: Motion.Engine.GestureReview, request: Motion.Request, to out: URL
    ) async throws {
        let frames = authored.export.frames
        let hash = authored.export.provenance.sourceMotionSHA256
        let baselineHash = baseline?.document.provenance.sourceMotionSHA256
        guard hash == decoded.document.provenance.sourceMotionSHA256, request.identities == decoded.document.identities,
              decoded.window == request.window, frames.map(\.time) == authored.samples.map(\.time),
              try decoded.binding.jointPaths() == review.paths else { throw RecitalCompleteMotionError.identity }
        let matchingBaseline = baseline.flatMap { old in
            old.document.identities == request.identities && old.window == request.window && baselineHash == hash
                ? old : nil
        }
        if let matchingBaseline, try matchingBaseline.binding.jointPaths() != review.paths {
            throw RecitalCompleteMotionError.binding
        }
        var triangleOwners = Array(repeating: false, count: review.engine.triangles.count)
        for (part, skin) in zip(review.engine.parts, review.engine.rig.skin.parts) where skin.hand == .left {
            for index in part.triangles { triangleOwners[index] = true }
        }
        let triangleHands = triangleOwners
        let lanes = min(8, ProcessInfo.processInfo.activeProcessorCount, frames.count)
        let samples = try await withThrowingTaskGroup(of: [AuditSample].self) { group in
            for lane in 0..<lanes {
                group.addTask {
                    var measured: [AuditSample] = []
                    func observe(_ pose: Pose, bracket: [Double]?, authoredSample: Motion.Sample?) throws {
                        try Task.checkCancellation()
                        guard let read = try decoded.pose(at: pose.time), read.morphs == pose.morphs else {
                            throw RecitalCompleteMotionError.shape
                        }
                        let same = sameNativePose(pose, read)
                        let pending = try authoredSample?.encodedPoseMeasurement ??
                            review.engine.playbackMeasurement(pose, paths: review.paths, request: request)
                        let cold = same ? nil : try review.engine.playbackMeasurement(read, paths: review.paths, request: request)
                        guard pending.covers(request.events, at: pose.time), cold?.covers(request.events, at: pose.time) != false
                        else { throw RecitalCompleteMotionError.contact }
                        let old = try matchingBaseline?.pose(at: pose.time)
                        measured.append(.init(time: pose.time, bracket: bracket,
                            authorAndNative: authoredSample.map { .init($0.preconversionMeasurement, triangleHands: triangleHands) },
                            beforeDisk: .init(pending, triangleHands: triangleHands),
                            afterDisk: cold.map { .init($0, triangleHands: triangleHands) },
                            sameNativePoseAfterDisk: same, sameNativePoseAsBaseline: old.map { sameNativePose(read, $0) }))
                    }
                    for index in stride(from: lane, to: frames.count, by: lanes) {
                        let first = frames[index]
                        let author = try review.sample(authored.samples[index], request: request)
                        try observe(first, bracket: nil, authoredSample: author)
                        if index + 1 < frames.count {
                            let second = frames[index + 1]
                            let time = first.time + (second.time - first.time) / 2
                            if first.time < time, time < second.time {
                                let middle = try RecitalPoseSampling.interpolate(first, second, at: time, using: review.validation)
                                try observe(middle, bracket: [first.time, second.time], authoredSample: nil)
                            }
                        }
                    }
                    return measured
                }
            }
            var frames: [AuditSample] = []
            for try await batch in group { frames.append(contentsOf: batch) }
            return frames.sorted { $0.time < $1.time }
        }
        struct Report: Encodable {
            let identities: Motion.Identities
            let sourceMotionSHA256: String
            let baselineSourceMotionSHA256: String?
            let events: [Motion.Event]
            let samples: [AuditSample]
        }
        let report = Report(identities: request.identities, sourceMotionSHA256: hash,
            baselineSourceMotionSHA256: baselineHash, events: request.events, samples: samples)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(report)
        let url = out.appending(path: "motion-layer-audit.json")
        try data.write(to: url, options: .withoutOverwriting)
        print("LINQIU_LAYER_AUDIT", url.path, samples.count, RecitalStageResources.digest(data), hash,
              "baseline", baselineHash ?? "none")
    }
}
