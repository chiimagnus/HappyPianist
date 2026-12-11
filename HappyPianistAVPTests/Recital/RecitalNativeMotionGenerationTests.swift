#if DEBUG
import Diagnostics
import Foundation
import Practice
import Testing
@testable import HappyPianistAVP

@Suite(.serialized)
struct RecitalNativeMotionGenerationTests {
    private typealias Generation = RecitalNativeMotionGeneration

    @Test func physicalBoundariesRemainExactAndHandsKeepIndependentTiming() throws {
        let events = try [
            event("left", hand: .left, start: 0.101, strike: 0.133, release: 0.683, end: 0.731),
            event("right", hand: .right, start: 0.219, strike: 0.241, release: 0.941, end: 0.989)
        ]
        let times = try Generation.Engine.sampleTimes(events: events, window: 0...1, maximumInterval: 1.0 / 60)
        #expect(times.first == 0 && times.last == 1)
        #expect(Set(times).count == times.count)
        #expect(zip(times, times.dropFirst()).allSatisfy { $0.0 < $0.1 && $0.1 - $0.0 <= (1.0 / 60) * (1 + 1e-12) })
        for time in events.flatMap({ [$0.start, $0.strike, $0.release, $0.end] }) {
            #expect(times.filter { $0 == time }.count == 1)
        }
        #expect(events[0].start != events[1].start && events[0].end != events[1].end)
    }

    @Test func compressedMechanicalIntervalsAndHeldNotesDoNotLoseTheirBoundaries() throws {
        let start = 0.5
        let strike = start.nextUp
        let release = strike.nextUp
        let end = release.nextUp
        let short = try event("compressed", hand: .left, start: start, strike: strike, release: release, end: end)
        let held = try event("held", hand: .right, start: 0.1, strike: 0.12, release: 0.9, end: 0.95)
        let times = try Generation.Engine.sampleTimes(events: [short, held], window: 0...1, maximumInterval: 1.0 / 60)
        for boundary in [start, strike, release, end] { #expect(times.contains(boundary)) }
        #expect(times.contains(held.release))
        #expect(times.contains(held.end))
    }

    @Test func failedMechanicalBoundaryCannotBeBridgedByAFrameIntervalThreshold() throws {
        let event = try event("close-boundaries", hand: .left,
                              start: 0.5, strike: 0.501, release: 0.502, end: 0.503)
        let times = try Generation.Engine.sampleTimes(events: [event], window: 0...1, maximumInterval: 1.0 / 60)
        let positions = Dictionary(uniqueKeysWithValues: times.enumerated().map { ($0.element, $0.offset) })
        #expect(event.release - event.start < 1.0 / 60)
        #expect(Generation.Engine.consecutiveSamples(event.start, event.strike, scheduledPositions: positions))
        // If the strike solve has no candidate, neither interpolation nor export
        // may connect the remaining attack-start and release samples.
        #expect(!Generation.Engine.consecutiveSamples(event.start, event.release, scheduledPositions: positions))
        #expect(!Generation.Engine.consecutiveSamples(event.start, event.start, scheduledPositions: positions))
        #expect(!Generation.Engine.consecutiveSamples(event.strike, event.start, scheduledPositions: positions))
        #expect(!Generation.Engine.consecutiveSamples(event.start, 0.5015, scheduledPositions: positions))
    }

    @Test func outOfWindowEventsDoNotCreateInventedSamples() throws {
        let inside = try event("inside", hand: .left, start: 0.1, strike: 0.12, release: 0.4, end: 0.45)
        let outside = try event("outside", hand: .right, start: 1.1, strike: 1.2, release: 1.5, end: 1.6)
        let a = try Generation.Engine.sampleTimes(events: [inside], window: 0...1, maximumInterval: 1.0 / 60)
        let b = try Generation.Engine.sampleTimes(events: [inside, outside], window: 0...1, maximumInterval: 1.0 / 60)
        #expect(a == b)
    }

    @Test func malformedInputAndUnboundedSampleRequestsAreRejected() throws {
        #expect(throws: Generation.Failure.self) {
            try event("bad", hand: .left, start: 0.2, strike: 0.2, release: 0.4, end: 0.5)
        }
        #expect(throws: Generation.Failure.self) {
            try event("bad", hand: .right, start: 0.1, strike: 0.2, release: 0.4, end: .nan)
        }
        #expect(throws: Generation.Failure.self) {
            try Generation.Engine.sampleTimes(events: [], window: 0...1, maximumInterval: 0)
        }
        #expect(throws: Generation.Failure.self) {
            try Generation.Engine.sampleTimes(events: [], window: 0...1, maximumInterval: 1e-9)
        }
        var budget = Generation.Budget()
        budget.maximumIterations = -1
        #expect(throws: Generation.Failure.self) { try budget.validate() }
    }

    @Test func onlyConvergenceOrAnAcceptedSolverStepCreatesACandidate() {
        #expect(Generation.Engine.candidateEligibility(termination: .residualThresholdsReached, acceptedStepCount: 0) == .converged)
        #expect(Generation.Engine.candidateEligibility(termination: .initialSurfaceNotClear, acceptedStepCount: 0) == .entryRejected)
        #expect(Generation.Engine.candidateEligibility(termination: .iterationLimit, acceptedStepCount: 0) == .noAcceptedUpdate)
        #expect(Generation.Engine.candidateEligibility(termination: .linearSolveFailure(info: 1), acceptedStepCount: 0) == .noAcceptedUpdate)
        #expect(Generation.Engine.candidateEligibility(termination: .iterationLimit, acceptedStepCount: 2) == .acceptedUpdate)
        #expect(Generation.Engine.candidateEligibility(termination: .constraintDeadlineExceeded, acceptedStepCount: 1) == .acceptedUpdate)
    }

    @Test func movingCandidatesCannotHideAnEntryRejectedMiddleSample() throws {
        let samples = try [
            fixtureSample(time: 0, value: 0.1), fixtureSample(time: 0.01, value: 0.2),
            fixtureSample(time: 0.02, value: 0.2, termination: .initialSurfaceNotClear, acceptedStepCount: 0),
            fixtureSample(time: 0.03, value: 0.3), fixtureSample(time: 0.04, value: 0.4)
        ]
        let positions = Dictionary(uniqueKeysWithValues: samples.enumerated().map { ($0.element.time!, $0.offset) })
        let runs = Generation.Engine.candidateRuns(samples, scheduledPositions: positions)
        #expect(runs.map { $0.compactMap(\.time) } == [[0, 0.01], [0.03, 0.04]])
        #expect(samples[2].candidateEligibility == .entryRejected)
        #expect(runs.allSatisfy { $0.first!.pose.joints[0].rotation != $0.last!.pose.joints[0].rotation })
    }

    @Test func cancellationPreservesCompleteSamplesAndAnInterruptedTailCannotInventOne() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rain-checkpoint-\(UUID().uuidString).jsonl")
        let tornURL = url.deletingPathExtension().appendingPathExtension("torn.jsonl")
        defer {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: tornURL)
        }
        let header = checkpointFixtureHeader()
        let a = try fixtureSample(time: 0, value: 0.1)
        let b = try fixtureSample(time: 1, value: 0.2)
        let signal = AsyncStream<Void>.makeStream()
        let ready = signal.continuation
        let task = Task.detached {
            defer { ready.finish() }
            let writer = try Generation.Checkpoint.Writer(url: url)
            defer { try? writer.close() }
            do {
                try writer.append(.header(header))
                for sample in [a, b] {
                    try writer.append(.attempt(.init(time: sample.time, role: "timed-solve-attempt", initialValues: [0])))
                    try writer.append(.sample(sample))
                }
                try writer.append(.attempt(.init(time: 2, role: "timed-solve-attempt", initialValues: b.values)))
                try writer.append(.failure(.init(time: 2, reason: "Synthetic failed attempt for checkpoint I/O testing")))
                try writer.append(.attempt(.init(time: 3, role: "timed-solve-attempt", initialValues: b.values)))
                ready.yield(())
                try await Task.sleep(for: .seconds(60))
                try writer.append(.end(.returned))
            } catch {
                try? writer.append(.end(error is CancellationError ? .cancelled : .failed))
                throw error
            }
        }
        defer { task.cancel() }
        var iterator = signal.stream.makeAsyncIterator()
        let started = await iterator.next()
        try #require(started != nil)
        task.cancel()
        switch await task.result {
        case .success: Issue.record("Cancellation did not reach the checkpoint owner")
        case .failure(let error): #expect(error is CancellationError)
        }
        let recovered = try Generation.Checkpoint.read(url)
        #expect(recovered.summary.completeSampleCount == 2)
        #expect(recovered.summary.timedCandidateCount == 2)
        #expect(recovered.report?.identities.plan == header.report.identities.plan)
        #expect(recovered.report?.parameters.count == 1)
        #expect(recovered.summary.lastRecoverableValues == b.values && recovered.summary.lastRecoverableTime == 1)
        #expect(recovered.summary.failedAttempts.map(\.time) == [2])
        #expect(recovered.summary.unfinishedAttempt?.time == 3)
        #expect(recovered.summary.uncomputedTimes == [4] && recovered.summary.uncomputedSampleRanges == [[4, 4]])
        #expect(recovered.summary.ending == .cancelled)
        #expect(recovered.summary.rejection == nil && recovered.summary.incompleteTrailingBytes == 0)

        // A separate crash fixture omits the completed cancellation footer and
        // interrupts a sample record. Production evidence is never repaired in place.
        let source = try Data(contentsOf: url)
        var torn = Data()
        for line in source.split(separator: 0x0a, omittingEmptySubsequences: false).dropLast(2) {
            torn.append(contentsOf: line); torn.append(0x0a)
        }
        let tail = Data(#"{"index":8,"record":{"sample":{"time":3"#.utf8)
        torn.append(tail)
        try torn.write(to: tornURL, options: .withoutOverwriting)
        let partial = try Generation.Checkpoint.read(tornURL)
        #expect(partial.summary.completeSampleCount == 2 && partial.summary.lastRecoverableValues == b.values)
        #expect(partial.summary.ending == nil && partial.summary.unfinishedAttempt?.time == 3)
        #expect(partial.summary.incompleteTrailingBytes == tail.count && partial.summary.rejection == nil)
    }

    @Test func diagnosticNonfiniteNumbersDoNotRelaxPoseEncoding() throws {
        typealias Number = Generation.SolverDiagnostics.Number
        let numbers: [Number] = [Number(1.25), Number(.nan), Number(.infinity), Number(-.infinity)]
        let data = try JSONEncoder().encode(numbers)
        #expect(try JSONDecoder().decode([Number].self, from: data) == numbers)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.contains("nan") && text.contains("positiveInfinity") && text.contains("negativeInfinity"))
        #expect(throws: EncodingError.self) { try JSONEncoder().encode(Number.finite(.infinity)) }

        struct Envelope: Encodable {
            let diagnostics: [Number]
            let pose: RecitalCompleteMotionDocument.JointTransform
        }
        let invalidPose = RecitalCompleteMotionDocument.JointTransform(position: [.infinity, 0, 0],
            rotation: [0, 0, 0, 1], scale: [1, 1, 1])
        #expect(throws: EncodingError.self) {
            try JSONEncoder().encode(Envelope(diagnostics: numbers, pose: invalidPose))
        }
    }

    @Test func diagnosticTailNeverRelabelsTheLastAcceptedTrialAsAStoppingTrial() throws {
        typealias Diagnostics = Generation.SolverDiagnostics
        // Failed trials of the accepted round remain distinct from later attempts.
        let recorded = [58, 59, 59, 60, 60]
        #expect(Diagnostics.trialIndices(after: 59, in: recorded) == [3, 4])
        // Budget exhaustion or an unrecorded exit cannot invent a trial for a later round.
        #expect(Diagnostics.trialIndices(after: 16, in: [15, 16]) == [])
        #expect(Diagnostics.trialIndices(after: 59, in: [58, 59]) == [])
        #expect(Diagnostics.trialIndices(after: nil, in: [1, 1]) == [0, 1])
        #expect(Diagnostics.trialIndices(after: nil, in: []) == [])

        // Earlier committed checkpoints did not record the Core comparison.
        // Their absence must not become a newly observed empty comparison list.
        let oldData = Data(#"""
        {
          "iteration": 60, "trial": 1, "proposedValues": [], "fractions": [],
          "rejectedCMCDrivers": [], "rejectedMaterialIndices": [], "rejectedMaterialDistances": [],
          "retainedBlocks": [], "accepted": false, "corrections": [], "correctionProposals": [],
          "correctionFailures": [], "surfaceAddedRows": [], "surfaceBlocksBefore": [],
          "surfaceBlocksAfter": [], "surfaceDirections": [], "surfaceRelinearizedMerits": [],
          "correctionPaths": []
        }
        """#.utf8)
        let old = try JSONDecoder().decode(Diagnostics.Trial.self, from: oldData)
        #expect(old.blockAcceptance?.isEmpty == nil)
        var currentObject = try #require(JSONSerialization.jsonObject(with: oldData) as? [String: Any])
        currentObject["blockAcceptance"] = [Any]()
        let currentData = try JSONSerialization.data(withJSONObject: currentObject)
        let current = try JSONDecoder().decode(Diagnostics.Trial.self, from: currentData)
        #expect(current.blockAcceptance?.isEmpty == true)
    }

    /// Explicitly selected research operation. The first run uses zero iterations
    /// unless the coordinator supplies a bounded exploration budget.
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_RAIN_MOTION_MODE"] != nil))
    func actualRainNativeGeneration() async throws {
        let environment = ProcessInfo.processInfo.environment
        let mode = try #require(environment["HAPPYPIANIST_RAIN_MOTION_MODE"])
        try #require(mode == "probe" || mode == "generate")
        let outputRoot = try #require(environment["HAPPYPIANIST_RAIN_MOTION_OUTPUT"])
        let iterationText = environment["HAPPYPIANIST_RAIN_MOTION_ITERATIONS"] ?? "0"
        let iterations = try #require(Int(iterationText))
        var budget = Generation.Budget()
        budget.maximumIterations = iterations
        try budget.validate()

        let root = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let loader = RecitalArchiveLoader(rootURL: root,
            preparation: PracticePreparationService(diagnosticsReporter: InMemoryDiagnosticsReporter()),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL)
        let catalog = try await loader.catalog()
        let references = catalog.filter { $0.manifest == "SeedScores/R1Reference/manifest.json" }
        try #require(references.count == 1)
        let entry = try #require(references.first)
        let program = try await loader.load(entry)
        let stage = try #require(program.stage)
        let through = try Generation.Request.openingEndOccurrence(in: program)
        let request = try Generation.Request(program: program, throughOccurrenceID: through)
        let engine = try await Generation.Engine.capture(stage: stage)
        let directory = URL(fileURLWithPath: outputRoot, isDirectory: true)
            .appendingPathComponent("rain-\(mode)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let explorationBudget = budget
        let checkpointURL = directory.appendingPathComponent("checkpoint.jsonl")
        let task = Task.detached(priority: .userInitiated) {
            let writer = try Generation.Checkpoint.Writer(url: checkpointURL)
            defer { try? writer.close() }
            do {
                let result: Generation.Report
                if mode == "probe" {
                    result = try engine.probe(request: request, budget: explorationBudget, checkpoint: writer.append)
                } else {
                    result = try engine.generate(request: request, stage: stage, budget: explorationBudget, checkpoint: writer.append)
                }
                try writer.append(.end(.returned))
                return result
            } catch {
                try? writer.append(.end(error is CancellationError ? .cancelled : .failed))
                throw error
            }
        }
        let report: Generation.Report
        do {
            report = try await withTaskCancellationHandler {
                try await withThrowingTaskGroup(of: Generation.Report.self) { group in
                    group.addTask { try await task.value }
                    group.addTask {
                        try await Task.sleep(for: .seconds(explorationBudget.maximumSeconds))
                        task.cancel()
                        throw Generation.Failure.budgetExceeded
                    }
                    defer { group.cancelAll() }
                    guard let result = try await group.next() else { throw Generation.Failure.budgetExceeded }
                    return result
                }
            } onCancel: { task.cancel() }
        } catch {
            let failure = ["mode": mode, "error": String(describing: error),
                "plan": request.identities.plan, "performance": request.identities.performance,
                "physicalConfiguration": request.identities.physicalConfiguration,
                "iterationsPerSolve": String(iterations), "ownerBudgetSeconds": String(explorationBudget.maximumSeconds)]
            try encoder.encode(failure).write(to: directory.appendingPathComponent("failure.json"), options: .withoutOverwriting)
            if FileManager.default.fileExists(atPath: checkpointURL.path) {
                let recovered = try Generation.Checkpoint.read(checkpointURL)
                try encoder.encode(recovered.summary).write(
                    to: directory.appendingPathComponent("checkpoint-recovery.json"), options: .withoutOverwriting)
                if let partial = recovered.report {
                    try encoder.encode(partial).write(
                        to: directory.appendingPathComponent("partial-report.json"), options: .withoutOverwriting)
                }
                print("RAIN_NATIVE_CHECKPOINT_RECOVERED", checkpointURL.path,
                      "samples", recovered.summary.completeSampleCount,
                      "uncomputed", recovered.summary.uncomputedTimes.count,
                      "tailBytes", recovered.summary.incompleteTrailingBytes)
            }
            print("RAIN_NATIVE_GENERATION_FAILED", directory.path, String(describing: error))
            throw error
        }
        let reportURL = directory.appendingPathComponent("report.json")
        try encoder.encode(report).write(to: reportURL, options: .withoutOverwriting)
        let recovered = try Generation.Checkpoint.read(checkpointURL)
        try encoder.encode(recovered.summary).write(
            to: directory.appendingPathComponent("checkpoint-recovery.json"), options: .withoutOverwriting)
        #expect(recovered.summary.rejection == nil && recovered.summary.incompleteTrailingBytes == 0)
        #expect(recovered.summary.completeSampleCount == report.samples.count)
        print("RAIN_NATIVE_GENERATION_REPORT", reportURL.path,
              "window", report.requestedWindow, "samples", report.samples.count,
              "failures", report.failures.count, "interpolationSamples", report.interpolationSamples.count)
        if mode == "probe" {
            let bindingProbe = try engine.bindingProbe(report: report, stage: stage)
            let probeURL = directory.appendingPathComponent("binding-round-trip.json")
            try encoder.encode(bindingProbe).write(to: probeURL, options: .withoutOverwriting)
            print("RAIN_NATIVE_BINDING_ROUND_TRIP", probeURL.path,
                  "entries", bindingProbe.entries.count,
                  "rejected", bindingProbe.entries.filter { $0.bindingFailure != nil || $0.failure != nil }.count,
                  "unavailable", bindingProbe.failure ?? "none")
            let diagnostic = try engine.restContractDiagnostic(report: report, stage: stage,
                sourceMotionSHA256: RecitalStageResources.digest(try Data(contentsOf: reportURL)))
            let diagnosticData = try encoder.encode(diagnostic)
            try diagnosticData.write(to: directory.appendingPathComponent("rest-contract-diagnostic.json"),
                                     options: .withoutOverwriting)
            let diagnosticDocument = try JSONDecoder().decode(RecitalResearchMotion.Document.self, from: diagnosticData)
            let diagnosticTrack = try RecitalResearchMotion(document: diagnosticDocument, stage: stage, program: program)
            let middle = (diagnosticTrack.window.lowerBound + diagnosticTrack.window.upperBound) / 2
            let diagnosticPose = try #require(try diagnosticTrack.pose(at: middle))
            try diagnostic.binding.poseValidation().validate(diagnosticPose)
            var missing = try #require(JSONSerialization.jsonObject(with: diagnosticData) as? [String: Any])
            missing.removeValue(forKey: "interpolation")
            let missingData = try JSONSerialization.data(withJSONObject: missing)
            #expect(throws: DecodingError.self) {
                try JSONDecoder().decode(RecitalResearchMotion.Document.self, from: missingData)
            }
            missing["interpolation"] = "linear-local-translation/slerp-local-rotation/linear-morph"
            let legacyData = try JSONSerialization.data(withJSONObject: missing)
            let legacy = try JSONDecoder().decode(RecitalResearchMotion.Document.self, from: legacyData)
            #expect(throws: RecitalCompleteMotionError.identity) {
                try RecitalResearchMotion(document: legacy, stage: stage, program: program)
            }
            print("RAIN_NATIVE_RESEARCH_LOADER_DIAGNOSTIC", "actual-rest-only", "midpoint", middle,
                  "joints", diagnosticPose.joints.count, "notPlayingFrames", diagnostic.frames.count)
        }
        if mode == "generate", stage.assets != nil, stage.nativeImportContract != nil {
            let publication = try engine.publication(report: report, stage: stage, title: "Rain 原生连续短段研究")
            try encoder.encode(publication.rejectedFrames).write(
                to: directory.appendingPathComponent("publication-rejections.json"), options: .withoutOverwriting)
            for (index, clip) in publication.clips.enumerated() {
                let data = try encoder.encode(clip)
                let document = try JSONDecoder().decode(RecitalResearchMotion.Document.self, from: data)
                let track = try RecitalResearchMotion(document: document, stage: stage, program: program)
                let validation = try clip.binding.poseValidation()
                for time in [track.window.lowerBound, (track.window.lowerBound + track.window.upperBound) / 2,
                             track.window.upperBound] {
                    let pose = try #require(try track.pose(at: time))
                    try validation.validate(pose)
                }
                try data.write(to: directory.appendingPathComponent("motion-\(index + 1).json"),
                               options: .withoutOverwriting)
            }
            print("RAIN_NATIVE_RESEARCH_CLIPS", publication.clips.count, "rejectedFrames", publication.rejectedFrames.count)
        }
        // Assertions protect truthful evidence, not musical/physical quality.
        #expect(report.samples.allSatisfy { $0.values.allSatisfy(\.isFinite) })
        #expect(report.samples.filter { $0.role == "untimed-entry-preparation" }.allSatisfy { $0.time == nil })
        if mode == "probe" { #expect(report.kind == "native-endpoint-probe/v1") }
        #expect(report.identities.plan == program.manifest.plan.sha256)
        #expect(report.identities.performance == program.manifest.performance.sha256)
        #expect(report.identities.physicalConfiguration == stage.configuration.physicalIdentity)
    }

    private func checkpointFixtureHeader() -> Generation.Checkpoint.Header {
        let report = Generation.Report(kind: "checkpoint-io-test-not-motion",
            identities: .init(score: "fixture-score", plan: "fixture-plan", performance: "fixture-performance",
                              physicalConfiguration: "fixture-physical"),
            requestedWindow: [0, 4], events: [], budget: .init(),
            parameters: [.init(joint: "fixture", axis: [0, 1, 0], minimumRadians: -1, maximumRadians: 1)],
            materialParts: [], regions: [], samples: [], failures: [], interpolationSamples: [],
            remainingRequirements: ["Synthetic persistence fixture; never a native motion or performance."])
        return .init(report: report, scheduledTimes: [0, 1, 2, 3, 4], initialValues: [0])
    }

    private func fixtureSample(time: Double, value: Double,
                               termination: PianoHandContactSolver.Termination = .iterationLimit,
                               acceptedStepCount: Int = 1) throws -> Generation.Sample {
        let surface = try JSONDecoder().decode(Generation.SurfaceReview.self, from: Data(
            #"{"clear":true,"skinStatus":"persistence-test","crossingPairs":[],"crossingKinds":[],"keyWitnesses":[],"issues":[],"reviewedKeyFaces":0,"depthBoundFacetTests":0}"#.utf8))
        let measurement = Generation.Measurement(maximumCoreNativeDifferenceMeters: 0, lowestCoreVertexY: 1,
            lowestNativeVertexY: 1, highestKeyCapY: 0, contacts: [], surface: surface)
        let eligibility = Generation.Engine.candidateEligibility(termination: termination, acceptedStepCount: acceptedStepCount)
        let joint = RecitalCompleteMotionDocument.JointTransform(position: [0, 0, 0],
            rotation: [0, sin(value / 2), 0, cos(value / 2)], scale: [1, 1, 1])
        return .init(time: time, role: eligibility.hasCandidate ? "timed-candidate" : "timed-diagnostic",
            values: [value], iterations: 1, termination: String(describing: termination),
            acceptedStepCount: acceptedStepCount, candidateEligibility: eligibility, wallSeconds: 0, timings: nil,
            solverDiagnostics: nil, solverContactDistanceMeters: 0, solverPointTargetDistanceMeters: 0,
            pose: .init(jointNames: ["fixture"], joints: [joint]),
            preconversionMeasurement: measurement, encodedPoseMeasurement: measurement)
    }

    private func event(_ id: String, hand: RecitalSkinSurface.Hand,
                       start: Double, strike: Double, release: Double, end: Double) throws -> Generation.Event {
        try .init(id: id, attackEventIDs: [id], midi: hand == .left ? 43 : 60, hand: hand,
                  finger: 1, start: start, strike: strike, release: release, end: end)
    }
}
#endif
