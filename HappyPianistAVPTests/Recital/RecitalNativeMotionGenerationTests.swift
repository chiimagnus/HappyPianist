#if DEBUG
import Foundation
import MusicCore
import PianoPerformance
import ScorePerformance
import ScorePreparation
import RecitalAssets
import RealityKit
import Testing
import simd
@testable import HappyPianistAVP

@Suite(.serialized)
struct RecitalNativeMotionGenerationTests {
    private typealias Generation = RecitalNativeMotionGeneration

    @Test(arguments: [RecitalSkinSurface.Hand.left, .right])
    func closedRearmKeepsSameKeyFingerButNotAnOccupiedOrRelocatingFinger(hand: RecitalSkinSurface.Hand) throws {
        func stroke(_ id: String, key: Int = 70, handOverride: RecitalSkinSurface.Hand? = nil,
                    finger: Int = 2, start: Double, end: Double) throws -> Generation.Event {
            try .init(id: id, attackEventIDs: [id], midi: key, hand: handOverride ?? hand, finger: finger,
                      start: start, strike: start + 0.035, release: end - 0.045, end: end)
        }
        let old = try stroke("old", start: 1, end: 1.25)
        let second = try stroke("again", start: old.end, end: 1.5)
        try RecitalEventMotion.validateFingerTransfers([old, second])
        let handOther: RecitalSkinSurface.Hand = hand == .left ? .right : .left
        let otherHand = try stroke("other-hand", key: 63, handOverride: handOther, start: 1.11, end: 1.31)
        let otherFinger = try stroke("other-finger", key: 72, finger: 4, start: 1.13, end: 1.4)
        try RecitalEventMotion.validateFingerTransfers([old, otherHand, otherFinger, second])

        let notReleased = try stroke("overlap", start: old.end.nextDown, end: 1.5)
        #expect(throws: Generation.Failure.input("Overlapping mechanical gates at overlap")) {
            try RecitalEventMotion.validateFingerTransfers([old, notReleased])
        }
        let anotherKey = try stroke("different-key", key: 71, start: old.end, end: 1.5)
        #expect(throws: Generation.Failure.input("No time for a different-key finger transfer at different-key")) {
            try RecitalEventMotion.validateFingerTransfers([old, anotherKey])
        }
        let positiveTime = try stroke("positive-time", key: 71, start: old.end.nextUp, end: 1.5)
        try RecitalEventMotion.validateFingerTransfers([old, positiveTime])
        let occupied = try stroke("busy-finger", key: 69, finger: 4, start: old.end, end: 1.5)
        #expect(throws: Generation.Failure.input("Overlapping mechanical gates at busy-finger")) {
            try RecitalEventMotion.validateFingerTransfers([old, otherFinger, occupied])
        }
    }

    @Test(arguments: [RecitalSkinSurface.Hand.left, .right])
    func preparationUsesOnlyTheTimeAfterTheSameDigitFinishesReleasing(hand: RecitalSkinSurface.Hand) throws {
        func stroke(_ id: String, _ midi: Int, _ side: RecitalSkinSurface.Hand,
                    _ finger: Int, _ start: Double, _ end: Double) throws -> Generation.Event {
            try .init(id: id, attackEventIDs: [id], midi: midi, hand: side, finger: finger,
                      start: start, strike: start + 0.035, release: end - 0.045, end: end)
        }
        let opposite: RecitalSkinSurface.Hand = hand == .left ? .right : .left
        let held = try stroke("still-held", 68, hand, 2, 0.9, 1.7)
        let prior = try stroke("releasing", 70, hand, 1, 1, 1.24)
        let other = try stroke("opposite-thumb", 56, opposite, 1, 1.1, 1.7)
        let same = try stroke("same-key", 70, hand, 1, 1.25, 1.6)
        let closed = try stroke("closed-rearm", 70, hand, 1, prior.end, 1.6)
        let different = try stroke("different-key", 72, hand, 1, 1.25, 1.6)
        let free = try stroke("free-digit", 72, hand, 3, 1.25, 1.6)
        let events = [held, prior, other]
        #expect(RecitalEventMotion.preparationStart(same, events: events) == prior.end)
        #expect(RecitalEventMotion.preparationStart(closed, events: events) == nil)
        #expect(RecitalEventMotion.preparationStart(different, events: events) == prior.end)
        #expect(RecitalEventMotion.preparationStart(free, events: events) == free.start - RecitalEventMotion.approachHorizon)
        #expect(RecitalEventMotion.preparationStart(free, events: Array(events.reversed())) ==
                RecitalEventMotion.preparationStart(free, events: events))
    }

    @Test
    func focusedSuccessorPreservesTheRequestedWindowAndHand() throws {
        func event(_ id: String, _ key: Int, _ hand: RecitalSkinSurface.Hand, _ finger: Int,
                   _ start: Double, _ strike: Double, _ release: Double, _ end: Double) throws -> Generation.Event {
            try .init(id: id, attackEventIDs: [id], midi: key, hand: hand, finger: finger,
                      start: start, strike: strike, release: release, end: end)
        }
        // 原生同钟回执：太早的同手、合时的另一手、接在窗口之后的同手。
        let early = try event("early", 72, .right, 4, 2.036428571428571, 2.071428571428571,
                              2.3392857142857144, 2.3842857142857143)
        let other = try event("other", 65, .left, 3, 2.3042857142857143, 2.3392857142857144,
                              2.607142857142857, 2.652142857142857)
        let right = try event("right", 77, .right, 5, 2.572142857142857, 2.607142857142857,
                              2.875, 2.92)
        let tail = 1.8485714285714285
        let events = [early, other, right]
        #expect(Generation.Report.focusedSuccessor(in: events, after: tail, hand: .right, through: other.end) == right)
        #expect(Generation.Report.focusedSuccessor(in: events, after: tail, hand: .right, through: early.end) == early)
        #expect(Generation.Report.focusedSuccessor(in: [early, other], after: tail, hand: .right, through: other.end) == nil)

        let previous = try event("previous", 67, .left, 1, 8.692272727272726, 8.727272727272727,
                                 8.954545454545453, 8.999545454545453)
        #expect(Generation.Report.focusedSuccessor(in: [previous], after: 8.317727272727273,
                                                   hand: .left, through: 4.601344696969697) == previous)
    }

    @Test
    func focusedDiscreteBudgetDoesNotInvalidateTheOpening() async throws {
        typealias Owner = PianoPerformancePlanPreparation
        let bytes = try Data(contentsOf: testFixtureURL("R1PianoGeometry.json"))
        let keyboard = try PianoFingeringKeyboardLayout.fromPianoGeometry(bytes)
        let hash = RecitalStageResources.digest(bytes)
        let source = try await focusedSource("SingleStaffHandRoutingClear.musicxml")
        let basis = try Owner.prepare(source, request: .init(keyboardLayout: keyboard, keyboardSHA256: hash))
        let physical = try #require(basis.physicalKeyPlan)
        let transitions = try #require(physical.planning?.examinedTransitions)
        let focus = [try #require(physical.strokes.first?.id.description)]
        let tight = try Owner.prepare(source, request: .init(keyboardLayout: keyboard, keyboardSHA256: hash,
            search: .init(maximumTransitions: transitions)))
        #expect(tight.physicalKeyPlan?.strokes == physical.strokes)

        do {
            _ = try Owner.retainedPlans(source: source, keyboard: keyboard, basis: tight, focus: focus)
            Issue.record("The retained search must actually exceed its transition limit")
        } catch PianoPerformancePlanningFailure.search(let diagnostic) {
            #expect(diagnostic.status == .searchBudgetExhausted)
            #expect(diagnostic.examinedTransitions == transitions + 1)
            #expect(diagnostic.configuration.retaining != nil)
        }
        let live: () throws -> Void = { try Task.checkCancellation() }
        #expect(try Generation.Engine.focusedPlans(source: source, keyboard: keyboard, basis: tight,
                                                  focus: focus, checkBudget: live).isEmpty)
        #expect(try !Generation.Engine.focusedPlans(source: source, keyboard: keyboard, basis: basis,
                                                   focus: focus, checkBudget: live).isEmpty)
        do {
            _ = try Generation.Engine.focusedPlans(source: source, keyboard: keyboard, basis: tight,
                                                   focus: ["not-an-occurrence"], checkBudget: live)
            Issue.record("Invalid focus must not become an empty result")
        } catch PianoPerformancePlanningFailure.invalidInput {}

        let differentSource = try await focusedSource("SingleStaffHandRoutingInterleaving.musicxml")
        do {
            _ = try Generation.Engine.focusedPlans(source: differentSource, keyboard: keyboard, basis: tight,
                                                   focus: focus, checkBudget: live)
            Issue.record("A failing baseline rebuild must not become an empty result")
        } catch PianoPerformancePlanningFailure.search(let diagnostic) {
            #expect(diagnostic.status == .searchBudgetExhausted)
            #expect(diagnostic.configuration.retaining == nil)
        }
        for attempt in [1, 2] {
            var checks = 0
            #expect(throws: Generation.Failure.budgetExceeded) {
                try Generation.Engine.focusedPlans(source: source, keyboard: keyboard, basis: tight, focus: focus) {
                    try Task.checkCancellation()
                    checks += 1
                    let deadline = ContinuousClock.now.advanced(by: .seconds(checks == attempt ? -1 : 60))
                    guard .now < deadline else { throw Generation.Failure.budgetExceeded }
                }
            }
            #expect(checks == attempt)
            let cancelled = Task.detached {
                var checks = 0
                return try Generation.Engine.focusedPlans(source: source, keyboard: keyboard, basis: tight,
                                                          focus: focus) {
                    checks += 1
                    if checks == attempt { withUnsafeCurrentTask { $0?.cancel() } }
                    try Task.checkCancellation()
                }
            }
            await #expect(throws: CancellationError.self) { try await cancelled.value }
        }
    }

    private func focusedSource(_ name: String) async throws -> ScorePerformancePlan {
        let input = try await ScorePreparationService().preparePerformanceSource(songID: UUID(),
            from: testFixtureURL(name), options: .r1ReferencePlayback)
        return try input.preparePerformance(handAssignments: PianoHandRouter().assignments(for: input.handRoutingInput))
            .performancePlan
    }

    @Test(arguments: [0, 2, RecitalEventMotion.strokeDivisions])
    func concurrentAuditsCommitOnlyTheAdmittedOrderedPrefix(lookAhead: Int) async throws {
        enum Probe: Error { case failed }
        for width in [1, 3, 16] {
            var pending = [Int]()
            var committed = [Int]()
            try await Generation.Engine.orderedAudits(Array(0..<10), width: width, lookAhead: lookAhead) { i in
                if i == 2 { throw Probe.failed }
                return i * i
            } begin: { i in
                #expect(pending.isEmpty)
                guard i < 6 else { return false }
                pending.append(i)
                return true
            } commit: { i, result, next in
                #expect(pending == [i])
                if i == 5 {
                    #expect(next == Array([36, 49, 64, 81].prefix(lookAhead)))
                }
                pending.removeAll()
                committed.append((try? result.get()) ?? -1)
            }
            #expect(pending.isEmpty)
            #expect(committed == [0, 1, -1, 9, 16, 25])
        }
    }

    @Test(arguments: [0, 2, RecitalEventMotion.strokeDivisions])
    func cancellationDuringBudgetRefusalDoesNotReturnNormally(lookAhead: Int) async throws {
        for stop in [0, 1, 3] {
            let commits = try await Task.detached {
                var written = [Int]()
                do {
                    try await Generation.Engine.orderedAudits(Array(0..<4), width: 2, lookAhead: lookAhead) { $0 } begin: { i in
                        if i != stop { return true }
                        withUnsafeCurrentTask { $0?.cancel() }
                        return false
                    } commit: { i, _, _ in
                        written.append(i)
                    }
                    Issue.record("A cancelled budget refusal must not produce a normal ending")
                } catch is CancellationError {}
                return written
            }.value
            #expect(commits == Array(0..<stop))
        }
    }

    @Test(arguments: [0, 2, RecitalEventMotion.strokeDivisions])
    func cancellationInCommitStopsBeforeAnotherAttemptOrSuccess(lookAhead: Int) async throws {
        for (count, stop) in [(1, 0), (3, 0), (4, 1)] {
            let (attempts, commits) = try await Task.detached {
                var began = [Int](), written = [Int]()
                do {
                    try await Generation.Engine.orderedAudits(Array(0..<count), width: 2, lookAhead: lookAhead) { $0 } begin: { i in
                        began.append(i)
                        return true
                    } commit: { i, _, next in
                        written.append(i)
                        if i == 1 && lookAhead > 0 { #expect(next == [2, 3]) }
                        if i == stop { withUnsafeCurrentTask { $0?.cancel() } }
                    }
                    Issue.record("A cancelled final commit must not produce a successful ending")
                } catch is CancellationError {}
                return (began, written)
            }.value
            #expect(attempts == Array(0...stop))
            #expect(commits == attempts)
        }
    }

    @Test(arguments: [0, 2, RecitalEventMotion.strokeDivisions])
    func checkpointWriteFailureStopsLaterAuditCommits(lookAhead: Int) async {
        enum Probe: Error { case writeFailed }
        var attempts = [Int](), commits = [Int]()
        do {
            try await Generation.Engine.orderedAudits(Array(0..<12), width: 4, lookAhead: lookAhead) { $0 } begin: { i in
                attempts.append(i)
                return true
            } commit: { i, _, _ in
                if i == 1 { throw Probe.writeFailed }
                commits.append(i)
            }
            Issue.record("Missing checkpoint error")
        } catch {
            #expect(error is Probe)
        }
        #expect(attempts == [0, 1])
        #expect(commits == [0])
    }

    @Test(arguments: [2, RecitalEventMotion.strokeDivisions])
    func auditPreviewKeepsFailuresInPlaceAndNeverAdmitsTheLookAhead(lookAhead: Int) async throws {
        enum Probe: Error { case failed }
        for width in [1, lookAhead, lookAhead + 1, 2 * lookAhead] {
            let frames = Array(0...2 * lookAhead)
            var attempts = [Int](), commits = [Int]()
            try await Generation.Engine.orderedAudits(frames, width: width, lookAhead: lookAhead) { i in
                if i == lookAhead { throw Probe.failed }
                return i
            } begin: { i in
                attempts.append(i)
                return true
            } commit: { i, result, next in
                #expect(attempts == Array(0...i))
                #expect((try? result.get()) == (i == lookAhead ? nil : i))
                let expected = frames.dropFirst(i + 1).prefix(lookAhead).map { $0 == lookAhead ? nil : $0 }
                #expect(next == expected)
                commits.append(i)
            }
            #expect(commits == frames)
        }
    }

    @Test func materialArrivalRequiresUniqueOwnerAndAnAlreadySupportedDifferentFinger() throws {
        typealias E = RecitalEventMotion
        let held = try Generation.Event(id: "held", attackEventIDs: ["held"], midi: 72, hand: .right,
            finger: 4, start: 0.1, strike: 0.2, release: 0.8, end: 0.9)
        func arrival(_ id: String, start: Double = 0.4, strike: Double = 0.5,
                     hand: RecitalSkinSurface.Hand = .right, finger: Int = 5) throws -> Generation.Event {
            try .init(id: id, attackEventIDs: [id], midi: 76, hand: hand, finger: finger,
                start: start, strike: strike, release: 0.8, end: 0.9)
        }
        let coming = try arrival("coming")
        #expect(E.supportedMaterialArrival([held, coming], between: 0.3, and: 0.5, through: 0.5,
            owns: { $0.id == coming.id }) == coming)
        #expect(E.supportedMaterialArrival([coming], between: 0.3, and: 0.5, through: 0.5, owns: { _ in true }) == nil)
        #expect(E.supportedMaterialArrival([held, coming], between: 0.3, and: 0.5, through: 0.5, owns: { _ in false }) == nil)
        for rejected in try [arrival("too-late", start: 0.5, strike: 0.6),
                             arrival("past-strike", strike: 0.49),
                             arrival("other-hand", hand: .left), arrival("same-finger", finger: 4)] {
            #expect(E.supportedMaterialArrival([held, rejected], between: 0.3, and: 0.5, through: 0.5,
                owns: { $0.id == rejected.id }) == nil)
        }
        let ambiguous = try arrival("ambiguous")
        #expect(E.supportedMaterialArrival([held, coming, ambiguous], between: 0.3, and: 0.5, through: 0.5,
            owns: { $0.id != held.id }) == nil)
    }

    @Test func arrivalDoesNotModifyAThirdStrokeOrTreatPreparationOrReleaseAsHolding() throws {
        typealias E = RecitalEventMotion
        func event(_ id: String, _ key: Int, _ finger: Int, _ start: Double, _ strike: Double,
                   _ release: Double, _ end: Double, _ hand: RecitalSkinSurface.Hand = .right) throws -> Generation.Event {
            try .init(id: id, attackEventIDs: [id], midi: key, hand: hand, finger: finger,
                start: start, strike: strike, release: release, end: end)
        }
        let arriving = try event("arrival", 76, 5, 0.31, 0.345, 0.8, 0.845)
        let held = try event("held", 72, 4, 0.10, 0.135, 0.4, 0.445)
        func accepted(_ notes: [Generation.Event], through end: Double = 0.335) -> Bool {
            E.supportedMaterialArrival(notes + [arriving], between: 0.3, and: 0.32, through: end) {
                $0.id == arriving.id
            } == arriving
        }
        #expect(accepted([held]))
        #expect(!accepted([held], through: 0.346))
        #expect(!accepted([try event("preparing", 72, 4, 0.28, 0.315, 0.4, 0.445)]))
        #expect(!accepted([try event("releasing", 72, 4, 0.1, 0.135, 0.295, 0.340)]))
        #expect(!accepted([try event("releasing-in-tail", 72, 4, 0.1, 0.135, 0.325, 0.37)]))
        #expect(!accepted([held, try event("same-digit", 71, 5, 0.22, 0.255, 0.262, 0.307)]))
        #expect(!accepted([held, try event("other-digit", 71, 3, 0.321, 0.356, 0.4, 0.445)]))
        #expect(!accepted([held, try event("other-hand-key", 76, 2, 0.22, 0.255, 0.261, 0.306, .left)]))
        #expect(accepted([held, try event("independent", 64, 2, 0.28, 0.315, 0.325, 0.37, .left)]))
    }

    @Test func materialSearchDoesNotObserveAfterCancellation() async throws {
        typealias E = RecitalEventMotion
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            var observed = false
            do {
                _ = try E.improvingMaterialStep(from: 0.0, toward: 1.0, before: 2.0, fractions: [1],
                    blend: { a, b, u in a + (b - a) * u },
                    assess: { _ in observed = true; return 1.0 })
            } catch is CancellationError { return !observed }
            return false
        }
        let cancelled = try await task.value
        #expect(cancelled)
    }


    @Test func pairedCorrectionsRequireBothRateDisksAndAnIndependentNativeReview() async throws {
        typealias M = RecitalEventMotion
        let hands = [true, false].map {
            M.Hand(left: $0, shoulder: .zero, elbow: .zero, wrist: .zero, l1: 1, l2: 1, digits: [], axes: [],
                   lower: .init(repeating: -0.01), upper: .init(repeating: 0.01))
        }
        for side in 0...1 {
            for digit in 0..<5 {
                let j = side * 27 + digit * 4 + 7
                let values = Array(repeating: 0.0, count: 54)
                func tryPair(dt: Double, accept: Bool) async throws -> [M.Sample]? {
                    let q = (0..<4).map { M.Sample(time: Double($0) * dt, values: values) }
                    return try await M.pairedMarginCandidate(q, hand: side, digit: digit, hands: hands) { trial, _ in
                        [.init(edge: 1, lower: [1, 0, 0, 0], upper: [1, 0, 0, 0],
                               slack: trial[1].values[j] + trial[2].values[j] - 0.002)]
                    } verify: { candidate in
                        #expect(candidate.map(\.time) == q.map(\.time))
                        #expect(candidate[0].values == values && candidate[3].values == values)
                        return accept && candidate[1].values[j] >= 0.001 && candidate[2].values[j] >= 0.001
                    }
                }
                let proposed = try await tryPair(dt: 0.01, accept: true)
                let valid = try #require(proposed)
                #expect(valid.count == 2)
                for frame in valid { #expect(values.indices.filter { frame.values[$0] != 0 } == [j]) }
                for (dt, accept) in [(0.01, false), (0.000001, true), (0.0, true)] {
                    let rejected = try await tryPair(dt: dt, accept: accept)
                    #expect(rejected == nil)
                }
            }
        }
    }

    @Test func pairedProjectionFallsBackToAnInteriorStepWhenRoundingReachesPastTheRateLimit() async throws {
        typealias M = RecitalEventMotion
        let hands = [true, false].map {
            M.Hand(left: $0, shoulder: .zero, elbow: .zero, wrist: .zero, l1: 1, l2: 1, digits: [], axes: [],
                   lower: .init(repeating: -1), upper: .init(repeating: 1))
        }
        var x = Array(repeating: 0.0, count: 54)
        x[9] = 0.5
        let q = (0..<4).map { M.Sample(time: Double($0) / 1000, values: x) }
        func slack(_ point: M.Sample) -> Double { 0.005 * (point.values[9] - 0.5) - 0.00005 }
        let proposed = try await M.pairedMarginCandidate(q, hand: 0, digit: 0, hands: hands) { trial, _ in
            [.init(edge: 0, lower: .zero, upper: [0, 0, 0.005, 0], slack: slack(trial[1])),
             .init(edge: 2, lower: [0, 0, 0.005, 0], upper: .zero, slack: slack(trial[2]))]
        } verify: { trial in
            trial[1...2].allSatisfy { slack($0) >= -0.00003 }
        }
        let inner = try #require(proposed)
        for frame in inner {
            #expect(slack(frame) >= -0.00003)
            #expect(abs(frame.values[9] - 0.5) <= M.correctionSpeed * (0.001 / 1.25))
        }
    }

    @Test func skinReviewReuseRequiresIdenticalDeformationInputs() {
        let identity = matrix_identity_float4x4
        func pose(names: [String] = ["a", "b"], joint: simd_float4x4 = matrix_identity_float4x4,
                  root: simd_float4x4 = matrix_identity_float4x4, weights: [String: [String: Float]] = ["x": ["y": 0]]) -> RecitalSkinSurface.Pose {
            .init(jointNames: names, jointTransforms: [identity, joint], morphWeights: weights, modelToOutput: root)
        }
        let same = Generation.Engine.sameSkinInputs
        var changed = identity
        changed[3][2] = Float.zero.nextUp
        #expect(same(pose(), pose()))
        #expect(!same(pose(), pose(names: ["b", "a"])))
        #expect(!same(pose(), pose(joint: changed)))
        #expect(!same(pose(), pose(root: changed)))
        #expect(!same(pose(), pose(weights: ["x": ["z": 0]])))
        #expect(!same(pose(), pose(weights: ["x": ["y": -0.0]])))
        #expect(!same(pose(), pose(weights: [:])))
        #expect(!same(pose(), pose(weights: ["x": ["y": 0, "z": 0]])))
    }

    @Test func interpolationRepairRequiresEveryKnotAndChildMidpoint() throws {
        let knot = try fixtureSample(time: 0.5, value: 0.25, event: true)
        let clear = knot.encodedPoseMeasurement
        let blocked = try fixtureSample(time: 0.5, value: 0.25, clear: false).encodedPoseMeasurement
        typealias Edge = Generation.InterpolationSample
        let a = Edge(time: 0.25, lowerTime: 0, upperTime: 0.5, measurement: clear, failure: nil)
        let b = Edge(time: 0.75, lowerTime: 0.5, upperTime: 1, measurement: clear, failure: nil)
        var original = Edge(time: 0.5, lowerTime: 0, upperTime: 1, measurement: blocked, failure: nil)
        #expect(a.acceptedInterior(for: [])?.isEmpty == true)
        #expect(original.acceptedInterior(for: []) == nil)
        original.repair = .init(knots: [knot], midpoints: [a, b])
        let saved = try JSONEncoder().encode(Generation.Checkpoint.Record.interpolation(original))
        guard case .interpolation(let replay) = try JSONDecoder().decode(Generation.Checkpoint.Record.self, from: saved)
        else { Issue.record("Missing interval in checkpoint"); return }
        #expect(replay.measurement?.passesGeometry == false)
        #expect(replay.acceptedInterior(for: [])?.compactMap(\.time) == [0.5])
        let missing = try event("left", hand: .left, start: 0.2, strike: 0.25, release: 0.3, end: 0.35)
        #expect(replay.acceptedInterior(for: [missing]) == nil)
        #expect(a.acceptedInterior(for: [missing]) == nil)

        let failed = Edge(time: 0.75, lowerTime: 0.5, upperTime: 1, measurement: blocked, failure: nil)
        let failedRead = Edge(time: 0.75, lowerTime: 0.5, upperTime: 1, measurement: nil, failure: "decode")
        let offCenter = Edge(time: 0.9, lowerTime: 0.5, upperTime: 1, measurement: clear, failure: nil)
        for children in [[a], [a, a], [b, a], [a, failed], [a, failedRead], [a, offCenter]] {
            original.repair = .init(knots: [knot], midpoints: children)
            #expect(original.acceptedInterior(for: []) == nil)
        }
        for rejected in [
            try fixtureSample(time: 0.5, value: 0.25),
            try fixtureSample(time: 0.51, value: 0.25, event: true),
            try fixtureSample(time: 0.5, value: 0.25, event: true, clear: false)
        ] {
            original.repair = .init(knots: [rejected], midpoints: [a, b])
            #expect(original.acceptedInterior(for: []) == nil)
        }
    }

    @Test func heldMaterialLayeredSearchRequiresDenseConfirmationWithoutChangingOtherAxes() async throws {
        typealias M = RecitalEventMotion
        let hands = [true, false].map {
            M.Hand(left: $0, shoulder: .zero, elbow: .zero, wrist: .zero, l1: 1, l2: 1,
                   digits: [], axes: [], lower: .init(repeating: -0.01), upper: .init(repeating: 0.01))
        }
        let times = [0.0, 0.01, 0.02, 0.03]
        let original = Array(repeating: 0.001, count: 54)
        let samples = times.map { M.Sample(time: $0, values: original) }
        for side in 0...1 {
            let digit = side == 0 ? 1 : 0
            let axis = side * 27 + 7 + 4 * digit
            func rows(_ trial: [M.Sample], _: Int) -> [M.PairedMargin]? {
                [.init(edge: 1, lower: [1, 0, 0, 0], upper: [1, 0, 0, 0],
                       slack: trial[1].values[axis] + trial[2].values[axis] - 0.004)]
            }
            do {
                _ = try await M.pairedMarginCandidate(samples, hand: side, digit: digit, hands: hands,
                    observe: rows, layeredResolution: 16, confirm: { _, _ in
                        throw CancellationError()
                    }, verify: { _ in false })
                Issue.record("Cancelled geometry must not become an ordinary rejection or a candidate")
            } catch is CancellationError {}
            for denseAllows in [false, true] {
                var resolutions: [Int] = []
                let candidate = try await M.pairedMarginCandidate(samples, hand: side, digit: digit, hands: hands,
                    observe: rows, layeredResolution: 16, confirm: { trial, resolution in
                        resolutions.append(resolution)
                        #expect(trial.map(\.time) == times)
                        #expect(trial[0].values == original && trial[3].values == original)
                        for i in 1...2 {
                            #expect(trial[i].values.indices.filter { trial[i].values[$0] != original[$0] } == [axis])
                        }
                        return resolution < 16 || denseAllows
                    }, verify: { _ in
                        Issue.record("Layered verification must not fall back to the legacy callback")
                        return true
                    })
                #expect(resolutions.contains(16))
                if denseAllows {
                    #expect(candidate?.map(\.time) == [0.01, 0.02])
                } else {
                    #expect(candidate == nil)
                }
            }
        }
    }

    @Test func twoKnotHeldMaterialRepairRequiresBothOccurrenceIdentitiesInEveryChild() throws {
        typealias Edge = Generation.InterpolationSample
        let left = try event("held-left", hand: .left, start: 0, strike: 0.05, release: 0.95, end: 1)
        let right = try event("held-right", hand: .right, start: 0, strike: 0.05, release: 0.95, end: 1)
        let events = [left, right]
        let lower = 0.125, upper = 0.875
        let times = [lower] + (1...2).map { lower + (upper - lower) * (Double($0) / 3) } + [upper]
        func contact(_ e: Generation.Event, id: String? = nil, hand: String? = nil,
                     finger: Int? = nil, midi: Int? = nil) -> Generation.ContactMeasurement {
            .init(occurrenceID: id ?? e.id, hand: hand ?? e.hand.rawValue,
                  finger: finger ?? e.finger, midi: midi ?? e.midi, depth: 1,
                  coreDistanceMeters: 0.00018, nativeDistanceMeters: 0.00018,
                  coreProjectionInside: true, nativeProjectionInside: true,
                  coreNormalDot: -1, nativeNormalDot: -1, coreNormalY: -1, nativeNormalY: -1,
                  compactTriangleIndex: 0, sourceModelID: "fixture", sourcePartID: "fixture",
                  sourceTriangle: 0, sourceKeyCapTriangle: 0)
        }
        let a = contact(left), b = contact(right), identity = [a, b]
        let rawFixture = try fixtureSample(time: (lower + upper) / 2, value: 0, clear: false)
        func measure(_ contacts: [Generation.ContactMeasurement], clear: Bool = true) throws -> Generation.Measurement {
            let basis = try fixtureSample(time: 0, value: 0, clear: clear).encodedPoseMeasurement
            return .init(maximumCoreNativeDifferenceMeters: 0, lowestCoreVertexY: 1, lowestNativeVertexY: 1,
                         highestKeyCapY: 0, contacts: contacts, surface: basis.surface)
        }
        func knot(_ index: Int, before: [Generation.ContactMeasurement], after: [Generation.ContactMeasurement])
            throws -> Generation.Sample
        {
            let fixture = try fixtureSample(time: times[index], value: Double(index) / 8, event: true)
            return .init(time: fixture.time, role: fixture.role, values: fixture.values, iterations: fixture.iterations,
                         termination: fixture.termination, acceptedStepCount: fixture.acceptedStepCount,
                         candidateEligibility: .eventSample, wallSeconds: 0, timings: nil, solverDiagnostics: nil,
                         solverContactDistanceMeters: nil, solverPointTargetDistanceMeters: nil, pose: fixture.pose,
                         preconversionMeasurement: try measure(before), encodedPoseMeasurement: try measure(after))
        }
        func child(_ index: Int, contacts: [Generation.ContactMeasurement], clear: Bool = true) throws -> Edge {
            .init(time: (times[index] + times[index + 1]) / 2, lowerTime: times[index], upperTime: times[index + 1],
                  measurement: try measure(contacts, clear: clear), failure: nil)
        }
        let goodKnots = try [knot(1, before: identity, after: identity), knot(2, before: identity, after: identity)]
        let goodChildren = try (0..<3).map { try child($0, contacts: identity) }
        var parent = Edge(time: try #require(rawFixture.time), lowerTime: lower, upperTime: upper,
                          measurement: try measure(identity, clear: false), failure: nil)
        #expect(parent.acceptedInterior(for: events) == nil)
        parent.repair = .init(knots: goodKnots, midpoints: goodChildren)
        let bytes = try JSONEncoder().encode(Generation.Checkpoint.Record.interpolation(parent))
        guard case .interpolation(let readBack) = try JSONDecoder().decode(Generation.Checkpoint.Record.self, from: bytes)
        else { Issue.record("Missing two-knot midpoint repair in the checkpoint"); return }
        #expect(readBack.measurement?.passesGeometry == false)
        #expect(readBack.acceptedInterior(for: events)?.compactMap(\.time) == [times[1], times[2]])

        let falseContacts = [
            [a], [a, a], [b, a], [a, b, b], [a, contact(right, id: "other-occurrence")],
            [a, contact(right, hand: left.hand.rawValue)], [a, contact(right, finger: 2)],
            [a, contact(right, midi: right.midi + 1)]
        ]
        for contacts in falseContacts {
            for index in 1...2 {
                for encoded in [false, true] {
                    var badKnots = goodKnots
                    badKnots[index - 1] = try knot(index, before: encoded ? identity : contacts,
                                                  after: encoded ? contacts : identity)
                    #expect(badKnots[index - 1].isTimedCandidate)
                    #expect(!badKnots[index - 1].eventVerified(for: events))
                    parent.repair = .init(knots: badKnots, midpoints: goodChildren)
                    #expect(parent.acceptedInterior(for: events) == nil)
                }
            }
            for index in 0..<3 {
                var badChildren = goodChildren
                badChildren[index] = try child(index, contacts: contacts)
                #expect(badChildren[index].measurement?.passesGeometry == true)
                parent.repair = .init(knots: goodKnots, midpoints: badChildren)
                #expect(parent.acceptedInterior(for: events) == nil)
            }
        }
        let badProofs = try [
            Array(goodChildren.dropLast()), Array(goodChildren.reversed()),
            [goodChildren[0], child(1, contacts: identity, clear: false), goodChildren[2]]
        ]
        for children in badProofs {
            parent.repair = .init(knots: goodKnots, midpoints: children)
            #expect(parent.acceptedInterior(for: events) == nil)
        }
    }

    @Test func keySurfaceWitnessPreservesNativeDetailsAndReadsEarlierReports() throws {
        typealias Witness = Generation.SurfaceWitness
        let prior = Data(#"{"midi":60,"part":0,"compactTriangleIndex":1,"depthLowerBoundMeters":0.0001,"depthUpperBoundMeters":0.0003}"#.utf8)
        let earlier = try JSONDecoder().decode(Witness.self, from: prior)
        #expect(earlier.midi == 60 && earlier.compactTriangleIndex == 1)
        #expect(earlier.barycentric == nil && earlier.pointInKey == nil && earlier.exitTriangleIndex == nil)

        let native = Witness(midi: earlier.midi, part: earlier.part,
            compactTriangleIndex: earlier.compactTriangleIndex,
            depthLowerBoundMeters: earlier.depthLowerBoundMeters, depthUpperBoundMeters: earlier.depthUpperBoundMeters,
            barycentric: SIMD3(0.25, 0.25, 0.5), pointInKey: SIMD3(0.01, -0.0002, 0.03), exitTriangleIndex: 7)
        let roundTrip = try JSONDecoder().decode(Witness.self, from: JSONEncoder().encode(native))
        #expect(roundTrip.barycentric == native.barycentric)
        #expect(roundTrip.pointInKey == native.pointInKey)
        #expect(roundTrip.exitTriangleIndex == native.exitTriangleIndex)
    }

    @Test func aTransferRequiresOwnedEvidenceAndAnUnoccupiedIncomingFinger() throws {
        typealias M = RecitalEventMotion
        typealias Witness = Generation.SurfaceWitness
        let start = 0.2, end = 0.25
        for side in [RecitalSkinSurface.Hand.left, .right] {
            let other: RecitalSkinSurface.Hand = side == .left ? .right : .left
            let target = side == .left ? 58 : 62
            func note(_ id: String, _ owner: RecitalSkinSurface.Hand, _ digit: Int, _ key: Int, _ t: Double)
            throws -> Generation.Event {
                try .init(id: id, attackEventIDs: [id], midi: key, hand: owner, finger: digit,
                          start: t, strike: t + 0.05, release: t + 0.35, end: t + 0.4)
            }
            func cut(_ key: Int, triangle: Int = 1, lower: Double = 0.0001) -> Witness {
                .init(midi: key, part: 0, compactTriangleIndex: triangle,
                      depthLowerBoundMeters: lower, depthUpperBoundMeters: 0.0003,
                      barycentric: nil, pointInKey: nil, exitTriangleIndex: nil)
            }
            let held = try note("held", side, 1, 60, 0)
            let next = try note("next", side, 2, target, end)
            let pair = [held, next], cuts = [cut(60), cut(target)]
            func match(_ notes: [Generation.Event], _ hits: [Witness], issues: [Generation.SurfaceIssue] = []) -> Bool {
                let result = M.transfer(events: notes, between: start, and: end, witnesses: hits, issues: issues) {
                    $0 == held && (target == $1 || $1 == 60) && $2 == 0 && $3 == 1
                }
                return result != nil
            }
            #expect(match(pair, cuts))
            #expect(match([next, held], [cuts[1], cuts[0], cuts[0]]))
            #expect(!match(pair, [cut(60)]))
            #expect(!match(pair, cuts + [cut(61)]))
            #expect(!match(pair, [cut(60), cut(target, triangle: 2)]))
            #expect(!match(pair, [cut(60), cut(target, lower: 0)]))
            let conflicts = try [
                note("wrong side", other, 2, target, end),
                note("same finger", side, 1, target, end),
                note("already down", side, 2, target, end.nextDown),
                note("later", side, 2, target, 0.5),
            ]
            for item in conflicts { #expect(!match([held, item], cuts)) }
            let busy = try note("busy", side, 2, 65, 0)
            let conflict = try note("conflict", side, 3, target, end.nextUp)
            #expect(!match(pair + [busy], cuts))
            #expect(!match(pair + [conflict], cuts))
            let simultaneous = try note("simultaneous", side, 2, 65, end)
            #expect(!match(pair + [simultaneous], cuts))
            let returning = try Generation.Event(id: "return", attackEventIDs: ["return"], midi: target,
                hand: other, finger: 3, start: 0.115, strike: 0.15, release: 0.235, end: 0.28)
            let later = try note("later", side, 2, target, 0.30)
            #expect(match([held, later], cuts))
            #expect(!match([held, returning, later], cuts))
            func boundary(_ midi: Int?, _ part: Int?, _ index: Int?, _ reason: String = "ambiguousBoundary")
            -> Generation.SurfaceIssue {
                .init(midi: midi, part: part, triangle: index, secondTriangle: nil, vertex: nil, reason: reason)
            }
            #expect(match(pair, cuts, issues: [boundary(target, 0, 1)]))
            for other in [boundary(61, 0, 1), boundary(target, 1, 1), boundary(target, 0, 2),
                          boundary(target, 0, nil), boundary(target, 0, 1, "invalid")] {
                #expect(!match(pair, cuts, issues: [other]))
            }
        }
    }

    @Test func entrySupportRequiresASingleLandingHandWithDistinctHeldKeys() throws {
        typealias M = RecitalEventMotion
        for side in [0, 1] {
            let hand: RecitalSkinSurface.Hand = side == 0 ? .left : .right
            let other: RecitalSkinSurface.Hand = side == 0 ? .right : .left
            let neighbor = side == 0 ? 59 : 62
            func note(_ id: String, _ owner: RecitalSkinSurface.Hand, _ digit: Int, _ key: Int,
                      _ start: Double = 0, _ strike: Double = 0.1, _ up: Double = 0.4, _ end: Double = 0.5)
            throws -> Generation.Event {
                try .init(id: id, attackEventIDs: [id], midi: key, hand: owner, finger: digit,
                          start: start, strike: strike, release: up, end: end)
            }
            let entry = try note("entry", hand, 1, 60, 0.25, 0.3)
            let held = try note("guide", hand, 2, neighbor)
            let solo = [entry, held]
            var grid = [0.1, 0.2, 0.23, 0.25, 0.3].map {
                M.Sample(time: $0, values: Array(repeating: 0, count: 54))
            }
            var x = grid[2].values
            x[27 * (1 - side)] = 0.001
            grid[2] = .init(time: grid[2].time, values: x)
            let frames = grid.dropFirst()
            let independent = try note("other", other, 1, 67, 0.25, 0.3)
            let first = try #require(M.entrySupport(frames, events: solo + [independent]))
            #expect(first.hand == side && first.pivot == 3 && first.guide == solo)
            let second = try note("second", other, 2, 65)
            #expect(M.entrySupport(frames, events: solo + [independent, second]) == nil)
            #expect(M.entrySupport(frames, events: [independent, second] + solo) == nil)
            let conflicts = try [
                note("same finger", hand, 2, 64), note("same key", hand, 3, neighbor),
                note("new finger", hand, 3, 64, 0.23, 0.35),
                note("other guide", other, 4, neighbor), note("other thumb", other, 4, 60),
                note("touch boundary", other, 4, 60, 0, 0.1, 0.2, 0.25)
            ]
            for conflict in conflicts {
                #expect(M.entrySupport(frames, events: solo + [conflict]) == nil)
            }
            let prior = try note("prior", other, 4, 60, 0, 0.1, 0.2, 0.25.nextDown)
            #expect(M.entrySupport(frames, events: solo + [prior]) != nil)
            for wrong in try [
                note("too early", hand, 1, 60, 0.2, 0.3), note("too late", hand, 1, 60, 0.3, 0.35),
                note("already down", hand, 1, 60, 0.25, 0.3.nextDown),
                note("missing knot", hand, 1, 60, 0.25.nextDown, 0.3),
                note("not thumb", hand, 3, 60, 0.25, 0.3), note("duplicate key", hand, 1, neighbor, 0.25, 0.3)
            ] {
                #expect(M.entrySupport(frames, events: [wrong, held]) == nil)
            }
            #expect(M.entrySupport(frames, events: [entry]) == nil)
            #expect(M.entrySupport(frames, events: solo + [held]) == nil)
            #expect(M.entrySupport([grid[1], grid[3], grid[3], grid[4]][...], events: solo) == nil)
        }
    }

    @Test func anIdleReleaseFollowsTheNewFingerOwnerOnlyUntilReentry() throws {
        typealias M = RecitalEventMotion
        let x = M.V(1, 0, 0), y = M.V(0, 1, 0), z = M.V(0, 0, 1)
        let pad = M.PadVertex(a: .zero, b: z * 0.02, wa: 0, wb: 1)
        let digit = M.Digit(edges: [], pivots: [z * 0.5, z * 0.54, z * 0.57],
                            axes: [-x, -x, -x], vertices: [pad], restMark: z * 0.59)
        let hands = [true, false].map { left in
            M.Hand(left: left, shoulder: .zero, elbow: z * 0.25, wrist: z * 0.5, l1: 0.25, l2: 0.25,
                   digits: Array(repeating: digit, count: 5), axes: [x, y, z, x, z, x],
                   lower: .init(repeating: -1), upper: .init(repeating: 1))
        }
        for side in 0...1 {
            let exit = try Generation.Event(id: "release", attackEventIDs: ["release"], midi: 72,
                hand: side == 0 ? .left : .right, finger: 3,
                start: 0, strike: 0.05, release: 0.1, end: 0.16)
            let a = Array(repeating: 0.0, count: 54), axis = side * 27 + 15
            var b = a, miss = a
            b[axis] = 0.18
            b[axis + 2] = 0.06
            for j in axis..<axis + 4 { miss[j] = -0.002 }
            miss[(1 - side) * 27 + 14] = 0.003
            func frame(_ t: Double, _ x: [Double]) -> M.Sample { .init(time: t, values: x) }
            let times = [0.16, 0.161, 0.165, 0.17, 0.181, 0.2]
            let path = [frame(times[0], a)] + times.dropFirst().dropLast().map {
                frame($0, miss)
            } + [frame(times[5], b)]
            func trial(_ events: [Generation.Event], key: Int = 72, owner: Bool = true) -> [M.Sample]? {
                M.clearReleasedDigit(path, hands: hands, events: events, key: key) { _ in owner }
            }
            let proposal = try #require(trial([exit]))
            let other = try Generation.Event(id: "other", attackEventIDs: ["other"], midi: 60,
                hand: side == 0 ? .right : .left, finger: 2,
                start: 0, strike: 0.05, release: 0.1, end: exit.end)
            #expect(trial([other, exit])?.map(\.values) == proposal.map(\.values))
            #expect(trial([exit, other])?.map(\.values) == proposal.map(\.values))
            #expect(trial([other, exit], owner: false) == nil)
            #expect(trial([other, exit, exit]) == nil)
            #expect(proposal.map(\.time) == Array(times[1...4]))
            var bends = [Double]()
            for (i, pose) in proposal.enumerated() {
                let changed = pose.values.indices.filter { pose.values[$0] != path[i + 1].values[$0] }
                #expect(changed == Array(axis..<axis + 4))
                let u = (pose.time - times[0]) / (times[5] - times[0])
                #expect(pose.values[axis + 2] == 0.06 * u)
                bends.append((pose.values[axis] - 0.18 * u) / (u * (1 - u)))
            }
            #expect(abs(bends[0]) > 1e-7)
            #expect(bends.allSatisfy { abs($0 - bends[0]) < 1e-13 })
            #expect(M.clearReleasedDigit(Array(path.dropLast()) + [frame(times[5], a)], hands: hands,
                                         events: [exit], key: 72, owns: { _ in true }) == nil)
            #expect(trial([exit], owner: false) == nil)
            #expect(trial([exit], key: 73) == nil)
            #expect(trial([exit, exit]) == nil)
            for (key, finger) in [(72, 1), (74, 3)] {
                let next = try Generation.Event(id: "next", attackEventIDs: ["next"], midi: key, hand: exit.hand,
                    finger: finger, start: 0.2, strike: 0.23, release: 0.25, end: 0.28)
                #expect(trial([exit, next]) == nil)
            }
        }
    }

    @Test func jointGridPreservesBothStrokesAndPrepositioningAcrossHands() throws {
        let long = try event("long", hand: .left, start: 0.3, strike: 0.354, release: 1.24, end: 1.315)
        let chord = try event("other", hand: .right, start: 0.3, strike: 0.354, release: 0.52, end: 0.58)
        let grid = try RecitalEventMotion.times([long, chord], within: 0...2)
        #expect(grid.first == 0 && grid.last == 2)
        #expect(grid == grid.sorted() && grid.count == Set(grid).count)
        let gaps = zip(grid, grid.dropFirst()).map { $1 - $0 }
        #expect(try #require(gaps.max()) <= 0.1000000001)
        for e in [long, chord] {
            for (a, b) in [(e.start, e.strike), (e.release, e.end)] {
                #expect(grid.contains(a) && grid.contains(b))
                #expect(grid.filter { a <= $0 && $0 <= b }.count >= 9)
            }
            #expect(grid.contains(e.start - 0.140))
            #expect(grid.contains(e.end + 0.065))
        }
        #expect(try RecitalEventMotion.times([chord, long], within: 0...2) == grid)
        #expect(throws: Generation.Failure.self) {
            try RecitalEventMotion.times([], within: 0...3001)
        }
    }

    @Test func releaseSupportRequiresOneActualReleaseBetweenUnchangedAnchors() throws {
        typealias M = RecitalEventMotion
        for side in [0, 1] {
            let hand: RecitalSkinSurface.Hand = side == 0 ? .left : .right
            let exit = try event("exit", hand: hand, start: 0, strike: 0.1, release: 0.2, end: 0.25)
            func held(_ finger: Int = 2, _ midi: Int = 62) throws -> Generation.Event {
                try .init(id: "held", attackEventIDs: ["held"], midi: midi, hand: hand,
                          finger: finger, start: 0, strike: 0.1, release: 0.4, end: 0.45)
            }
            let events = try [exit, held()]
            let grid = [0.1, 0.2, 0.23, 0.25, 0.3].map {
                M.Sample(time: $0, values: Array(repeating: 0, count: 54))
            }
            let frames = grid.dropFirst()
            let support = try #require(M.releaseSupport(frames, events: events))
            #expect(support.hand == side && support.pivot == 3 && support.guide == events)
            #expect(M.releaseSupport(frames, events: [exit]) == nil)
            for conflict in try [held(1), held(2, exit.midi)] {
                #expect(M.releaseSupport(frames, events: [exit, conflict]) == nil)
            }
            #expect(M.releaseSupport(grid[...], events: events) == nil)
            #expect(M.releaseSupport([grid[1], grid[2], grid[4]][...], events: events) == nil)
            var changed = grid
            var x = grid[2].values
            x[27 * (1 - side)] = 0.001
            changed[2] = .init(time: grid[2].time, values: x)
            #expect(M.releaseSupport(changed.dropFirst(), events: events) == nil)
        }
    }

    @Test func jointGridKeepsAdjacentRepresentableEventsWithoutDuplicateKnots() throws {
        let start = 0.5, strike = start.nextUp
        let release = strike.nextUp, end = release.nextUp
        let short = try event("short", hand: .left, start: start, strike: strike, release: release, end: end)
        let times = try RecitalEventMotion.times([short], within: start...end)
        #expect(times == [start, strike, release, end])
        #expect(Generation.CandidateEligibility.eventSample.hasCandidate)
        #expect(!Generation.CandidateEligibility.eventRejected.hasCandidate)
    }

    @Test func supportCoverageRejectsAnOffCentreMissAndDoesNotMaskCancellation() async throws {
        typealias Engine = Generation.Engine
        for width in [1, 3, 8] {
            let valid = try await Engine.verifyBridge(edges: 5, width: width) { edge, index, _ in
                (0..<5).contains(edge) && (1..<256).contains(index)
            }
            #expect(valid)
            let coarse = try await Engine.verifyBridge(edges: 3, width: width, subdivisions: 64) { edge, index, _ in
                (0..<3).contains(edge) && (1..<64).contains(index)
            }
            #expect(coarse)
            let intervening = try await Engine.verifyBridge(edges: 3, width: width) { edge, index, _ in
                index.isMultiple(of: 4) || edge != 1 || index != 101
            }
            #expect(!intervening)
            for missed in [(0, 1), (2, 149), (4, 255)] {
                let admitted = try await Engine.verifyBridge(edges: 5, width: width) { edge, index, _ in
                    edge != missed.0 || index != missed.1
                }
                #expect(!admitted)
            }
        }
        await #expect(throws: CancellationError.self) {
            try await Engine.verifyBridge(edges: 1, width: 2) { _, _, _ in throw CancellationError() }
        }
    }

    @Test(arguments: [0, 128, 256])
    func focusedDeliveryRequiresBothFrameEndsAndEveryInteriorStep(step: Int) async throws {
        typealias Engine = Generation.Engine
        let m = try fixtureSample(time: 0, value: 0, clear: false).encodedPoseMeasurement
        let gaps = try await Engine.checkStudyEdges(frameCount: 2, width: 3) { edge, index, _ in
            guard index == step else { return }
            throw Engine.StudyGap(clip: 0, edge: edge, step: index, time: Double(step) / 256, measurement: m)
        }
        #expect(gaps.map(\.step) == [step])
        #expect(gaps.first?.edge == 0)
    }

    @Test func focusedDeliveryDoesNotTurnCancellationOrBudgetExpiryIntoGeometricEvidence() async throws {
        typealias Engine = Generation.Engine
        await #expect(throws: CancellationError.self) {
            try await Engine.checkStudyEdges(frameCount: 2, width: 2) { _, step, _ in
                if step == 128 { throw CancellationError() }
            }
        }
        do {
            _ = try await Engine.checkStudyEdges(frameCount: 2, width: 2) { _, step, _ in
                if step == 256 { throw Generation.Failure.budgetExceeded }
            }
            Issue.record("Incomplete delivery was accepted")
        } catch Generation.Failure.budgetExceeded {}
    }

    @Test func failedOptionalCorrectionCannotEraseAnInspectedEvent() async throws {
        enum Probe: Error { case measurement }
        let original = try fixtureSample(time: 0.5, value: 0.35, rejectedEvent: true, clear: false)
        let failed = try await original.attemptingCorrection { throw Probe.measurement }
        #expect(failed.values == original.values && failed.time == original.time)
        #expect(failed.candidateEligibility == .eventRejected && failed.correctionFailure != nil)
        #expect(!failed.preconversionMeasurement.passesGeometry && !failed.encodedPoseMeasurement.passesGeometry)
        await #expect(throws: CancellationError.self) {
            try await original.attemptingCorrection { throw CancellationError() }
        }
        let mismatched = try await original.attemptingCorrection {
            try fixtureSample(time: 0.6, value: 0.3, event: true)
        }
        #expect(mismatched.candidateEligibility == .eventRejected)
        let corrected = try await original.attemptingCorrection {
            try fixtureSample(time: 0.5, value: 0.3, event: true)
        }
        let bytes = try JSONEncoder().encode(Generation.Checkpoint.Record.sample(corrected))
        guard case .sample(let read) = try JSONDecoder().decode(Generation.Checkpoint.Record.self, from: bytes)
        else { Issue.record("Missing corrected event"); return }
        #expect(read.values == [0.3] && read.originalEventRejection?.values == [0.35])
        #expect(read.originalEventRejection?.encodedPoseMeasurement.surface.clear == false)
    }

    @Test func aMeasuredCorrectionCannotBorrowAnotherFingerOrInventStrokeTime() throws {
        typealias M = RecitalEventMotion
        let hands = [true, false].map {
            M.Hand(left: $0, shoulder: .zero, elbow: .zero, wrist: .zero, l1: 1, l2: 1, digits: [], axes: [],
                   lower: .init(repeating: -0.01), upper: .init(repeating: 0.01))
        }
        let values = [Double](repeating: 0, count: 54)
        for side in 0...1 {
            for finger in 0..<5 {
                let j = 27 * side + 7 + 4 * finger
                func proposal(gap: Double, room: Double, previous: [Double]? = nil, next: [Double]? = nil) throws -> M.Sample? {
                    try M.singleDigitMarginCandidate(
                        at: .init(time: 1, values: values), between: .init(time: 1 - gap, values: previous ?? values),
                        and: .init(time: 1 + gap, values: next ?? values), hand: side, digit: finger, hands: hands
                    ) { s in
                        let x = s.values[j]
                        return [
                            .init(signed: x - 0.0001, derivative: [1, 0, 0, 0], cap: false),
                            .init(signed: room - x, derivative: [-1, 0, 0, 0], cap: true)
                        ]
                    }
                }
                let proposed = try proposal(gap: 0.01, room: 0.0002)
                let result = try #require(proposed)
                #expect(result.time == 1 && result.values[j] > 0.0001 && result.values[j] < 0.0002)
                #expect(values.indices.filter { result.values[$0] != values[$0] } == [j])
                #expect(try proposal(gap: 0.01, room: 0.00005) == nil)
                #expect(try proposal(gap: 0.000001, room: 0.0002) == nil)
                #expect(try proposal(gap: 0, room: 0.0002) == nil)
                // Position is repairable along one axis, but the other axes
                // cannot reach one of the anchors at 1.25× playback.
                var anchor = values
                for index in [j + 2, j + 3] {
                    anchor[index] = 0.01
                    #expect(try proposal(gap: 0.001, room: 0.0002, previous: anchor) == nil)
                    #expect(try proposal(gap: 0.001, room: 0.0002, next: anchor) == nil)
                    anchor[index] = 0
                }
                anchor[j] = 0.008
                anchor[j + 1] = 0.008
                #expect(try proposal(gap: 0.001, room: 0.0002, next: anchor) == nil)
            }
        }
    }

    @Test func aHeldDigitCanMoveAcrossAClosedVelocityPairWithoutMovingTheClock() throws {
        typealias M = RecitalEventMotion
        let gap = 0.00008 / 1.25
        for j in stride(from: 7, to: 27, by: 4) {
            var a = M.State()
            a.x[0] = 0.2
            var b = a
            b.x[j + 1] = 0.0001
            b.x[j + 2] = -11.85 * gap
            func trial(_ available: Double, target: Double = 0.002, rightTarget: Double? = nil) -> (M.State, M.State)? {
                let w = M.Window(left: a, right: b, dl: available, dr: available,
                                 lower: .init(repeating: -0.5), upper: .init(repeating: 0.5))
                return M.linkedPress(a, b, axis: j, dt: gap, outer: w) { s, second in
                    let desired = second ? (rightTarget ?? target) : target
                    return (desired - 0.06 * s.x[j], [0.06, 0, 0, 0])
                }
            }
            let (l, r) = try #require(trial(0.004))
            #expect(l.x[j] > 0.031 && l.x[j] == r.x[j])
            #expect(abs(l.x[j + 2] - r.x[j + 2]) <= 11.85 * gap)
            #expect(l.x[0] == a.x[0] && r.x[0] == b.x[0] && r.x[j + 1] == b.x[j + 1])
            #expect(trial(0.00005) == nil)
            #expect(trial(0.004, target: 0.0002) == nil)
            #expect(trial(0.004, rightTarget: -0.001) == nil)
            #expect(trial(1, target: 0.1) == nil)
        }
    }

    @Test func idleNeighboursFollowBothHandDirectionsWithoutRetargetingPlayingFingers() {
        typealias M = RecitalEventMotion
        let times = [0.0, 0.004, 0.025, 0.02508, 0.05, 0.054]
        for left in [true, false] {
            let h = M.Hand(left: left, shoulder: .zero, elbow: .zero, wrist: .zero, l1: 1, l2: 1,
                           digits: [], axes: [], lower: .init(repeating: -0.2), upper: .init(repeating: 0.2))
            for direction in [1, -1] {
                let playing = direction == 1 ? 1 : 4
                let j = 8 + 4 * playing
                let k = j + direction * 4
                let sign = (left ? 1.0 : -1.0) * Double(direction)
                var held = Array(repeating: [false, false, false, false, false], count: times.count)
                var x = times.map { _ in M.State() }
                for i in 1...4 {
                    held[i][playing] = true
                    x[i].x[j] = -sign * (i == 2 || i == 3 ? 0.16 : 0.03)
                    x[i].x[k - 1] = 0.02
                }
                let before = x
                M.separateIdle(h, &x, times: times) { held[$0][$1] ? .playing : .idle }
                #expect(x[0].x == before[0].x && x[5].x == before[5].x)
                #expect(abs((x[2].x[k] - x[2].x[j]) * sign - 0.014) < 1e-12)
                #expect(x[2].x[k + direction * 4] * sign < -0.10)
                for i in 1..<x.count {
                    #expect(x[i].x[j] == before[i].x[j] && x[i].x[k - 1] == before[i].x[k - 1])
                    for axis in stride(from: 8, to: 27, by: 4) {
                        let delta = hypot(x[i].x[axis] - x[i - 1].x[axis], x[i].x[axis - 1] - x[i - 1].x[axis - 1])
                        #expect(delta <= 11.85 * ((times[i] - times[i - 1]) / 1.25))
                    }
                }
                var allHeld = before
                M.separateIdle(h, &allHeld, times: times) { _, _ in .playing }
                #expect(allHeld.map(\.x) == before.map(\.x))
                M.separateIdle(h, &allHeld, times: times) { i, f in
                    if f == playing + direction { return .transition }
                    return held[i][f] ? .playing : .idle
                }
                #expect(allHeld.map(\.x) == before.map(\.x))
            }
        }
    }

    @Test func refinementBalancesTheArmWithoutBorrowingTimeOrChangingDigits() {
        typealias M = RecitalEventMotion
        let axes: [M.V] = [[1, 0, 0], [0, 1, 0], [0, 0, 1], [1, 0, 0], [0, 0, 1], [1, 0, 0]]
        let h = M.Hand(left: false, shoulder: .zero, elbow: [0, 0, 0.15], wrist: [0, 0, 0.3],
                       l1: 0.15, l2: 0.15, digits: [], axes: axes, lower: .init(repeating: -1),
                       upper: .init(repeating: 1))
        let clock = [0.0, 0.05, 0.10]
        var states = clock.map { t in
            var state = M.State()
            for j in 0...2 { state.x[j] = t * 2.58 }
            state.x[12] = t * 0.5
            state.limit(h)
            return state
        }
        var narrow = states
        let source = states.map(\.x)
        let dt = clock[1] / 1.25
        #expect(M.armCost(h, source[0], source[2]) < 2 * dt)
        #expect(M.armCost(h, source[1], source[2]) > dt)
        #expect(M.balanceArm(h, &states, times: clock))
        #expect(states[0].x == source[0] && states[2].x == source[2])
        #expect(states[1].x[0] > source[1][0] && states[1].x[12] == source[1][12])
        for i in 0..<2 {
            #expect(M.armCost(h, states[i].x, states[i + 1].x) <= dt)
            #expect(M.wristRate(h, states[i].x, states[i + 1].x, dt).upper <= 6)
        }
        let arm = M.ArmFrame(h, states[1].x)
        #expect(states[1].p == arm.wrist && states[1].q.vector == arm.qH.vector)
        let solved = states.map(\.x)
        #expect(M.balanceArm(h, &states, times: clock))
        #expect(states.map(\.x) == solved)
        #expect(!M.balanceArm(h, &states, times: [0, 0.04, 0.08]))
        #expect(!M.balanceArm(h, &states, times: [0, 0, 0.10]))
        let half = 0.049703530886714135
        #expect(M.balanceArm(h, &narrow, times: [0, half, 2 * half]))
        for i in 0..<2 {
            #expect(M.armCost(h, narrow[i].x, narrow[i + 1].x) <= half / 1.25)
        }
    }

    @Test func discontinuousSupportsCannotBeJoinedByAnOtherwiseClearMidpoint() {
        typealias M = RecitalEventMotion
        let axes: [M.V] = [[1, 0, 0], [0, 1, 0], [0, 0, 1], [1, 0, 0], [0, 0, 1], [1, 0, 0]]
        let hands = [true, false].map { left in
            M.Hand(left: left, shoulder: .zero, elbow: [0, 0, 0.25], wrist: [0, 0, 0.5],
                   l1: 0.25, l2: 0.25, digits: [], axes: axes, lower: .init(repeating: -1), upper: .init(repeating: 1))
        }
        let rest = Array(repeating: 0.0, count: 54)
        let gap = 0.000078125
        #expect(M.canConnect(hands, from: rest, to: rest, elapsed: gap))
        #expect(!M.canConnect(hands, from: rest, to: rest, elapsed: 0))
        #expect(!M.canConnect(hands, from: rest, to: [], elapsed: gap))
        for side in [0, 27] {
            for j in [0, 5, 7, 12, 17, 22, 26] {
                var off = rest
                off[side + j] = 0.01
                #expect(!M.canConnect(hands, from: rest, to: off, elapsed: gap))
                #expect(M.canConnect(hands, from: rest, to: off, elapsed: 0.01))
            }
            var diagonal = rest
            diagonal[side + 7] = 0.0006
            diagonal[side + 8] = 0.0006
            #expect(!M.canConnect(hands, from: rest, to: diagonal, elapsed: gap))
        }
    }

    @Test func saturatedMCPAxisDoesNotPinItsFreePartner() {
        typealias M = RecitalEventMotion
        for sign in [-1.0, 1.0] {
            for fixed in [11, 12] {
                let free = 23 - fixed
                var state = M.State()
                state.x[fixed] = sign * 0.6
                let window = M.Window(left: state, right: state, dl: 0.001, dr: 0.002,
                                      lower: .init(repeating: -0.6), upper: .init(repeating: 0.6))
                var step = M.Vars.zero
                step[fixed] = sign * 0.12
                step[free] = -sign * 0.005
                window.apply(&state, step, 11)
                #expect(window.contains(state, 11))
                #expect(state.x[fixed] == sign * 0.6 && state.x[free] == step[free])
                step[fixed] = -step[fixed]
                window.apply(&state, step, 11)
                #expect(window.contains(state, 11))
                #expect(state.x[fixed] * sign < 0.6 && state.x[free] * sign < -0.005)
            }
        }
    }

    @Test func fingerCorrectionStaysInsideTheSpeedCircleAfterRounding() {
        typealias M = RecitalEventMotion
        let dt = 0.00008 / 1.25
        for sign in [-1.0, 1.0] {
            var state = M.State()
            state.x[11] = sign * 0.5
            var step = M.Vars.zero
            step[11] = sign * 0.1
            step[13] = sign * 0.0003
            let window = M.Window(left: state, right: state, dl: dt, dr: dt,
                                  lower: .init(repeating: -1), upper: .init(repeating: 1))
            window.apply(&state, step, 11)
            #expect(window.contains(state, 11))
            #expect(sign * state.x[11] > 0.50075)
            #expect(state.x[13] == step[13])
        }
    }

    @Test func fingerCorrectionRejectsRoundedExteriorOfSpeedCircle() {
        typealias M = RecitalEventMotion
        // Two adjacent author poses from a held-note repair. The squared
        // distance passes at this boundary, but the rounded norm is one ULP out.
        let dt = (61.295129551820736 - 61.28950455182074) / 1.25
        let radius = 11.85 * dt
        for sign in [-1.0, 1.0] {
            var anchor = M.State()
            anchor.x[11] = sign * 0.15233121031034152
            anchor.x[12] = sign * -0.059880310876618395
            var outside = anchor
            outside.x[11] = sign * 0.17601733331979563
            outside.x[12] = sign * -0.012104551314097184
            let dx = outside.x[11] - anchor.x[11]
            let dy = outside.x[12] - anchor.x[12]
            let window = M.Window(left: anchor, right: anchor, dl: dt, dr: dt,
                                  lower: .init(repeating: -1), upper: .init(repeating: 1))
            #expect(hypot(dx, dy) == radius.nextUp)
            #expect(!window.contains(outside, 11))

            var corrected = anchor
            var step = M.Vars.zero
            step[11] = 4 * dx
            step[12] = 4 * dy
            step[13] = 0.006
            step[14] = -0.011
            window.apply(&corrected, step, 11)
            let reached = hypot(corrected.x[11] - anchor.x[11], corrected.x[12] - anchor.x[12])
            #expect(reached <= radius && reached >= radius.nextDown)
            #expect(window.contains(corrected, 11))
            #expect(corrected.x[13] == step[13] && corrected.x[14] == step[14])
        }
    }

    @Test func fingerCorrectionKeepsClosedJointLimitsAfterRounding() {
        typealias Motion = RecitalEventMotion
        // The fraction to the limit is rounded. Multiplying it back can overshoot by one ULP.
        for sign in [-1.0, 1.0] {
            var state = Motion.State()
            state.x[16] = sign * 0.069
            var step = Motion.Vars.zero
            step[16] = sign * 0.515
            let window = Motion.Window(
                left: state, right: state, dl: 0.1, dr: 0.1,
                lower: .init(repeating: -0.2), upper: .init(repeating: 0.2))
            window.apply(&state, step, 15)
            var expected = Motion.Vars.zero
            expected[16] = sign * 0.2
            #expect(state.x == expected)
        }
    }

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

    @Test func writtenResearchReportKeepsCanonicalBytesAndDoesNotOverwrite() throws {
        let source = checkpointFixtureHeader().report
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("rain-report-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let expected = try encoder.encode(source)
        let written = try Generation.WrittenReport(source, to: url)
        #expect(written.sha256 == RecitalStageResources.digest(expected))
        #expect(try Data(contentsOf: url) == expected)
        #expect(throws: CocoaError.self) { _ = try Generation.WrittenReport(source, to: url) }
        #expect(try Data(contentsOf: url) == expected)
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


    private struct ReplayInput: Codable, Sendable {
        let checkpointPath: String
        let checkpointSHA256: String
        let sampleRecordIndices: [Int]
    }

    private struct ReplayReference: Codable, Sendable {
        let sampleRecordIndex: Int
        let sampleRecordSHA256: String
        let attemptRecordIndex: Int
        let attemptRecordSHA256: String
        let previousSampleRecordIndex: Int
        let time: Double
        let initialValues: [Double]
    }

    private struct ReplaySelection: Sendable {
        let reference: ReplayReference
        let previous: Generation.Sample
    }

    private struct ReplayManifest: Encodable {
        let kind = "independent-frozen-sample-replay-diagnostic/v1"
        let source: ReplayInput
        let sourceRecovery: Generation.Checkpoint.Summary
        let selections: [ReplayReference]
    }

    private struct SourceExportManifest: Encodable {
        let kind = "frozen-preparation-source-export-diagnostic/v1"
        let title: String
        let sourceCheckpointPath: String
        let sourceCheckpointSHA256: String
        /// Same .prettyPrinted/.sortedKeys bytes used by the existing publication provenance.
        let recoveredReportSHA256: String
        let sourceRecovery: Generation.Checkpoint.Summary
        let sourceGeometricInterpolationSampleCount: Int
        let newSolverSampleCount = 0
        let newGeometricInterpolationSampleCount = 0
        let gpuPoseObservationPerformed = false
        let limitations = [
            "Only original complete checkpoint samples are exported; cancelled, pending and uncomputed source ranges remain missing.",
            "The pending attempt is listed separately from uncomputedTimes in sourceRecovery.",
            "First/middle/last loader sampling validates binding only; it is not a new material-surface interpolation audit.",
            "Preparation-pose diagnostic before the first attack; no first-note, playing-quality, T22 or GPU-viewing acceptance."
        ]
    }

    private struct ReplayHandChange: Encodable {
        struct JointChange: Encodable {
            let joint: String
            let before: RecitalCompleteMotionDocument.JointTransform
            let after: RecitalCompleteMotionDocument.JointTransform
        }
        let hand: String
        let parameterIndices: [Int]
        let initialRadians: [Double]
        let resultRadians: [Double]
        /// Exact captured semantic-chain membership, compared as native Float matrices.
        let changedNativeLocalJoints: [JointChange]
    }

    private struct ReplayObservation: Encodable {
        let kind = "independent-replay-native-pose-observation/v1"
        let sourceCheckpointSHA256: String
        let source: ReplayReference
        let hands: [ReplayHandChange]
        // The full new Sample is the matching time in this run's checkpoint.jsonl.
    }

    private static func requireReplayMatch<T: Encodable>(_ actual: T, _ expected: T, _ label: String) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard try encoder.encode(actual) == encoder.encode(expected) else {
            throw Generation.Failure.input("Frozen replay identity mismatch: \(label)")
        }
    }

    private struct CheckpointLine: Decodable {
        let index: Int
        let record: Generation.Checkpoint.Record
    }

    private static func readFrozenCheckpoint(path: String, sha256: String) throws
        -> (header: Generation.Checkpoint.Header, lines: [CheckpointLine], chunks: [Data],
            recovery: Generation.Checkpoint.Recovery) {
        guard path.hasPrefix("/"), RecitalStageConfiguration.isDigest(sha256) else {
            throw Generation.Failure.input("Explicit frozen checkpoint path and digest are required")
        }
        let url = URL(fileURLWithPath: path)
        let data = try Data(contentsOf: url)
        guard RecitalStageResources.digest(data) == sha256 else {
            throw Generation.Failure.input("Frozen checkpoint digest")
        }
        let recovered = try Generation.Checkpoint.read(url)
        guard recovered.summary.rejection == nil,
              RecitalStageResources.digest(try Data(contentsOf: url)) == sha256 else {
            throw Generation.Failure.input("Frozen checkpoint changed or has an invalid prefix")
        }
        let chunks = data.split(separator: 0x0a, omittingEmptySubsequences: false).dropLast().map { Data($0) }
        let lines = try chunks.prefix(recovered.summary.completeRecordCount).map {
            try JSONDecoder().decode(CheckpointLine.self, from: $0)
        }
        guard let first = lines.first, case .header(let header) = first.record,
              lines.count == recovered.summary.completeRecordCount,
              lines.enumerated().allSatisfy({ $0.offset == $0.element.index }) else {
            throw Generation.Failure.input("Frozen checkpoint complete record prefix")
        }
        return (header, lines, chunks, recovered)
    }

    private static func readFrozenReplay(_ input: ReplayInput) throws
        -> (header: Generation.Checkpoint.Header, selections: [ReplaySelection], recovery: Generation.Checkpoint.Summary) {
        guard !input.sampleRecordIndices.isEmpty,
              Set(input.sampleRecordIndices).count == input.sampleRecordIndices.count else {
            throw Generation.Failure.input("Unique complete sample record indices are required")
        }
        let frozen = try readFrozenCheckpoint(path: input.checkpointPath, sha256: input.checkpointSHA256)
        let header = frozen.header, lines = frozen.lines, chunks = frozen.chunks
        let recovered = frozen.recovery
        let selected = Set(input.sampleRecordIndices)
        var previous: (index: Int, sample: Generation.Sample)?
        var pending: (index: Int, attempt: Generation.Checkpoint.Attempt)?
        var selections: [ReplaySelection] = []
        for line in lines {
            switch line.record {
            case .attempt(let attempt): pending = (line.index, attempt)
            case .sample(let sample):
                if selected.contains(line.index) {
                    guard let pending, let previous, let time = sample.time,
                          pending.index + 1 == line.index, pending.attempt.time == time,
                          pending.attempt.role == "timed-solve-attempt",
                          header.scheduledTimes.contains(time),
                          pending.attempt.initialValues == previous.sample.values else {
                        throw Generation.Failure.input("Replay sample \(line.index) has no exact recorded warm-start seed")
                    }
                    if !sample.candidateEligibility.hasCandidate {
                        guard sample.acceptedStepCount == 0, sample.values == pending.attempt.initialValues else {
                            throw Generation.Failure.input("Replay diagnostic \(line.index) changed without an accepted update")
                        }
                        try requireReplayMatch(sample.pose, previous.sample.pose, "original zero-update native pose")
                    }
                    let reference = ReplayReference(sampleRecordIndex: line.index,
                        sampleRecordSHA256: RecitalStageResources.digest(Data(chunks[line.index])),
                        attemptRecordIndex: pending.index,
                        attemptRecordSHA256: RecitalStageResources.digest(Data(chunks[pending.index])),
                        previousSampleRecordIndex: previous.index, time: time,
                        initialValues: pending.attempt.initialValues)
                    selections.append(.init(reference: reference, previous: previous.sample))
                }
                previous = (line.index, sample)
                pending = nil
            case .failure: pending = nil
            default: break
            }
        }
        guard selections.count == selected.count else {
            throw Generation.Failure.input("A selected record is missing, incomplete, or not a timed sample")
        }
        return (header, selections, recovered.summary)
    }

    private static func validateReplay(_ header: Generation.Checkpoint.Header, request: Generation.Request,
                                       engine: Generation.Engine, budget: Generation.Budget) throws {
        guard header.report.kind == "native-timed-solve/v1" else {
            throw Generation.Failure.input("Replay requires an original full-generation checkpoint")
        }
        try requireReplayMatch(header.report.identities, request.identities, "score/plan/performance/physical assets")
        try requireReplayMatch(header.report.requestedWindow, [request.window.lowerBound, request.window.upperBound], "window")
        try requireReplayMatch(header.report.events, request.events.filter { $0.start <= request.window.upperBound }, "events")
        try requireReplayMatch(header.report.budget, budget, "budget")
        let times = try Generation.Engine.sampleTimes(events: request.events, window: request.window,
                                                       maximumInterval: budget.maximumFrameInterval)
        try requireReplayMatch(header.scheduledTimes, times, "original complete grid")
        try requireReplayMatch(header.initialValues, Array(repeating: 0.0, count: engine.parameters.count), "source initial values")
        let parameters: [Generation.Parameter] = engine.parameters.map {
            .init(joint: $0.joint, axis: [$0.axis.x, $0.axis.y, $0.axis.z],
                  minimumRadians: $0.range.lowerBound, maximumRadians: $0.range.upperBound)
        }
        try requireReplayMatch(header.report.parameters, parameters, "parameter joints/axes/bounds")
        try requireReplayMatch(header.report.materialParts, engine.materialParts, "original material mappings")
        try requireReplayMatch(header.report.regions, engine.regions, "original ten-finger regions")
    }

    private static func replayReport(_ source: Generation.Report, samples: [Generation.Sample],
                                     failures: [Generation.FailedSample]) -> Generation.Report {
        .init(kind: "independent-frozen-sample-replay-diagnostic/v1", identities: source.identities,
              requestedWindow: source.requestedWindow, events: source.events, budget: source.budget,
              parameters: source.parameters, materialParts: source.materialParts, regions: source.regions,
              samples: samples, failures: failures, interpolationSamples: [],
              remainingRequirements: ["Each sample starts from its own frozen original Attempt; results are independent diagnostics.",
                  "No replay sample is a continuous motion frame, interpolation audit, published clip, or recovered trajectory."]
                + source.remainingRequirements)
    }

    private static func replayHandChanges(selection: ReplaySelection, result: Generation.Sample,
                                          engine: Generation.Engine) throws -> [ReplayHandChange] {
        let before = selection.previous.pose, after = result.pose
        guard before.jointNames == engine.rig.rest.jointNames, after.jointNames == before.jointNames,
              before.joints.count == before.jointNames.count, after.joints.count == before.joints.count else {
            throw Generation.Failure.input("Replay captured native joint identity")
        }
        let indices = Dictionary(uniqueKeysWithValues: before.jointNames.enumerated().map { ($0.element, $0.offset) })
        return try RecitalSkinSurface.Hand.allCases.map { hand in
            let chain = engine.rig.semantics.chain(hand)
            let names = chain.arm + chain.digits.flatMap { $0 }
            let membership = Set(names)
            let parameters = engine.parameters.indices.filter { membership.contains(engine.parameters[$0].joint) }
            var joints: [ReplayHandChange.JointChange] = []
            for name in names {
                guard let index = indices[name] else { throw Generation.Failure.input("Replay semantic joint \(name)") }
                if before.joints[index].nativeTransform.matrix != after.joints[index].nativeTransform.matrix {
                    joints.append(.init(joint: name, before: before.joints[index], after: after.joints[index]))
                }
            }
            return .init(hand: hand.rawValue, parameterIndices: parameters,
                         initialRadians: parameters.map { selection.reference.initialValues[$0] },
                         resultRadians: parameters.map { result.values[$0] }, changedNativeLocalJoints: joints)
        }
    }

    @Test func frozenReplayUsesActualAttemptsAndRejectsWrongRecordsOrIdentity() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rain-replay-pairing-\(UUID().uuidString).jsonl")
        let brokenURL = url.deletingPathExtension().appendingPathExtension("wrong-seed.jsonl")
        defer {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: brokenURL)
        }
        let a = try fixtureSample(time: 0, value: 0.25)
        let b = try fixtureSample(time: 1, value: 0.25, termination: .noEffectiveStep, acceptedStepCount: 0)
        for (destination, seed) in [(url, 0.25), (brokenURL, 0.5)] {
            let writer = try Generation.Checkpoint.Writer(url: destination)
            try writer.append(.header(checkpointFixtureHeader()))
            try writer.append(.attempt(.init(time: 0, role: "timed-solve-attempt", initialValues: [0])))
            try writer.append(.sample(a))
            try writer.append(.attempt(.init(time: 1, role: "timed-solve-attempt", initialValues: [seed])))
            try writer.append(.sample(b))
            // A cancelled later attempt does not invalidate the earlier complete pair.
            try writer.append(.attempt(.init(time: 2, role: "timed-solve-attempt", initialValues: b.values)))
            try writer.append(.end(.cancelled))
            try writer.close()
        }
        let digest = RecitalStageResources.digest(try Data(contentsOf: url))
        let recovered = try Self.readFrozenReplay(.init(checkpointPath: url.path, checkpointSHA256: digest,
                                                       sampleRecordIndices: [4]))
        #expect(recovered.selections[0].reference.attemptRecordIndex == 3)
        #expect(recovered.selections[0].reference.previousSampleRecordIndex == 2)
        #expect(recovered.selections[0].reference.initialValues == [0.25])
        for records in [[3], [6], [4, 4]] {
            #expect(throws: Generation.Failure.self) {
                try Self.readFrozenReplay(.init(checkpointPath: url.path, checkpointSHA256: digest,
                                                sampleRecordIndices: records))
            }
        }
        #expect(throws: Generation.Failure.self) {
            try Self.readFrozenReplay(.init(checkpointPath: url.path, checkpointSHA256: String(repeating: "0", count: 64),
                                            sampleRecordIndices: [4]))
        }
        #expect(throws: Generation.Failure.self) {
            try Self.readFrozenReplay(.init(checkpointPath: brokenURL.path,
                checkpointSHA256: RecitalStageResources.digest(try Data(contentsOf: brokenURL)), sampleRecordIndices: [4]))
        }
        var differentBudget = Generation.Budget()
        differentBudget.hoverHeightMeters += 0.001
        #expect(throws: Generation.Failure.self) {
            try Self.requireReplayMatch(Generation.Budget(), differentBudget, "budget")
        }
    }

    private static func writePublication(_ publication: Generation.Publication, stage: LoadedRecitalStage,
                                         program: LoadedRecital, directory: URL,
                                         sourceReportSHA256: String? = nil) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(publication.rejectedFrames).write(
            to: directory.appendingPathComponent("publication-rejections.json"), options: .withoutOverwriting)
        encoder.outputFormatting = [.sortedKeys]
        for (index, clip) in publication.clips.enumerated() {
            if let sourceReportSHA256 {
                guard clip.provenance.sourceMotionSHA256 == sourceReportSHA256 else {
                    throw Generation.Failure.input("Exported source report digest")
                }
            }
            let data = try encoder.encode(clip)
            guard data.count <= RecitalResearchMotion.maximumFileBytes else { throw RecitalArchiveError.fileTooLarge }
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

    /// Read a private, independently exported archive only if this run selected its exact plan.
    /// Never add it to the catalog of the bundled reference, even when their entry IDs coincide.
    private static func reviewFocused(
        engine: Generation.Engine, original: LoadedRecital, root: URL, studies: URL, directory: URL,
        opening: Generation.Report, started: ContinuousClock.Instant, configurationURL: URL
    ) async throws {
        guard let stage = original.stage, stage.configuration.scope == .localResearch,
              original.performance.source.jointPlanning.retaining == nil else {
            throw Generation.Failure.input("Focused study requires the original local research stage")
        }
        let studies = studies.standardizedFileURL.resolvingSymlinksInPath()
        let protected = [root, directory].map { $0.standardizedFileURL.resolvingSymlinksInPath().path + "/" }
        let studyPath = studies.path + "/"
        guard !protected.contains(where: { studyPath.hasPrefix($0) || $0.hasPrefix(studyPath) }),
              try studies.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw Generation.Failure.input("Expected an independent study directory")
        }
        let base = try RecitalArchiveLoader.containedURL(original.entry.manifest, relativeTo: root, root: root)
            .deletingLastPathComponent()
        let keyboardURL = try RecitalArchiveLoader.containedURL(original.manifest.keyboard.file, relativeTo: base, root: root)
        let keyboardBytes = try Data(contentsOf: keyboardURL)
        guard RecitalStageResources.digest(keyboardBytes) == original.manifest.keyboard.sha256 else {
            throw Generation.Failure.input("Study keyboard changed")
        }
        let keyboard = try PianoFingeringKeyboardLayout.fromPianoGeometry(keyboardBytes)
        let input = try await ScorePreparationService().preparePerformanceSource(
            songID: original.prepared.performancePlan.sourceScoreIdentity.songID,
            parsedScore: original.prepared.scoreContext.sourceScore, options: original.preparationOptions)
        let facts = try input.preparePerformance(handAssignments: PianoHandRouter().assignments(for: input.handRoutingInput))
        enum Pending: Error { case archive }
        do {
            guard let choice = try await engine.focusedComparison(original: original, source: facts.performancePlan,
                keyboard: keyboard, opening: opening, started: started, reproject: { plan in
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                    let digest = RecitalStageResources.digest(try encoder.encode(plan))
                    let relative = digest + "/Study.app/Contents/Resources/R1Recitals.bundle"
                    let bundle = try RecitalArchiveLoader.containedURL(relative, relativeTo: studies, root: studies)
                    guard bundle.path == studies.appendingPathComponent(relative).path,
                          digest != original.manifest.plan.sha256 else { throw RecitalArchiveError.unsafePath }
                    guard FileManager.default.fileExists(atPath: bundle.path) else {
                        guard let configuration = plan.physicalKeyPlan?.planning?.configuration,
                              configuration.retaining != nil else { throw Generation.Failure.missingBinding }
                        let pending = directory.appendingPathComponent("pending-" + digest + ".json")
                        try encoder.encode(configuration).write(to: pending, options: .withoutOverwriting)
                        print("RAIN_NATIVE_FOCUSED_PENDING", pending.path)
                        throw Pending.archive
                    }
                    let loader = RecitalArchiveLoader(rootURL: bundle, preparation: ScorePreparationService(),
                        stageConfigurationURL: configurationURL)
                    let entries = try await loader.catalog()
                    guard entries.count == 1, let entry = entries.first, entry.id == original.entry.id else {
                        throw Generation.Failure.input("Ambiguous or mismatched study archive")
                    }
                    let manifestURL = try RecitalArchiveLoader.containedURL(entry.manifest, relativeTo: bundle, root: bundle)
                    let data = try await loader.limitedData(manifestURL, limit: 1_048_576)
                    let spec = try JSONDecoder().decode(RecitalManifest.self, from: data)
                    guard spec.spatial == nil, spec.plan.sha256 == digest,
                          spec.score.sha256 == original.manifest.score.sha256,
                          spec.keyboard.sha256 == original.manifest.keyboard.sha256,
                          spec.leadInSeconds == original.manifest.leadInSeconds else {
                        throw Generation.Failure.input("External plan, score, keyboard or stage mismatch")
                    }
                    let cold = try await loader.load(entry)
                    guard cold.manifest.plan.sha256 == digest,
                          cold.manifest.performance.sha256 != original.manifest.performance.sha256,
                          cold.spatial == nil, cold.researchMotion == nil, cold.researchMotionID == nil else {
                        throw Generation.Failure.input("Unexpected plan or stale motion in focused study")
                    }
                    let bound = try Generation.Request.openingEndOccurrence(in: original)
                    let a = try Generation.Request(program: original, throughOccurrenceID: bound)
                    let b = try Generation.Request(program: cold, throughOccurrenceID: bound)
                    guard a.duration == b.duration, a.events.count == b.events.count,
                          cold.performance.pedals.elementsEqual(original.performance.pedals,
                              by: { $0.time == $1.time && $0.value == $1.value }) else {
                        throw Generation.Failure.input("Study duration or pedal change")
                    }
                    let times = try RecitalEventMotion.times(a.events, within: 0...a.duration)
                    guard try RecitalEventMotion.times(b.events, within: 0...b.duration) == times else {
                        throw Generation.Failure.input("Study clock change")
                    }
                    for time in times {
                        try Task.checkCancellation()
                        let depths = a.pianoMotion.keyDepths(at: time)
                        guard depths.count == 88, depths == b.pianoMotion.keyDepths(at: time) else {
                            throw Generation.Failure.input("Study key motion change")
                        }
                    }
                    return cold
                }) else { return }
            try Task.checkCancellation()
            let path = directory.appendingPathComponent("focused-" + choice.program.manifest.plan.sha256)
            try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(choice.baseline).write(to: path.appendingPathComponent("baseline.json"),
                                                       options: .withoutOverwriting)
            let report = try encoder.encode(choice.trial)
            try report.write(to: path.appendingPathComponent("report.json"), options: .withoutOverwriting)
            try encoder.encode(choice.splice).write(to: path.appendingPathComponent("verified-splice.json"),
                                                     options: .withoutOverwriting)
            let gaps = try await engine.studyGaps(choice.publication, request: choice.request,
                                                  started: started, maximumSeconds: opening.budget.maximumSeconds)
            try encoder.encode(gaps).write(to: path.appendingPathComponent("dense-gaps.json"), options: .withoutOverwriting)
            guard gaps.isEmpty else {
                print("RAIN_NATIVE_FOCUSED_REJECTED", path.path, "badEdgesOrFrames", gaps.count)
                return
            }
            try writePublication(choice.publication, stage: stage, program: choice.program, directory: path,
                                 sourceReportSHA256: RecitalStageResources.digest(report))
            try Task.checkCancellation()
            print("RAIN_NATIVE_FOCUSED_REVIEW", path.path)
        } catch is Generation.Engine.MissingSplice {
            print("RAIN_NATIVE_FOCUSED_NO_SPLICE")
        } catch Pending.archive {
            // The baseline and its checkpoint remain valid. No study has been admitted.
        }
    }

    /// Generate event motion for a real catalog entry. Iteration limits apply
    /// only to the old solver's diagnostic and frozen-replay operations.
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_RAIN_MOTION_MODE"] != nil))
    func actualRainNativeGeneration() async throws {
        let environment = ProcessInfo.processInfo.environment
        let mode = try #require(environment["HAPPYPIANIST_RAIN_MOTION_MODE"])
        try #require(mode == "probe" || mode == "generate" || mode == "replay" || mode == "source-export")
        let outputRoot = try #require(environment["HAPPYPIANIST_RAIN_MOTION_OUTPUT"])
        let preparing: Set<String>
        if let text = environment["HAPPYPIANIST_RAIN_MOTION_PREPARE_OCCURRENCES"] {
            let ids = text.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            try #require(mode == "generate" && environment["HAPPYPIANIST_RAIN_MOTION_RESEARCH_ROOT"] == nil)
            try #require(!ids.isEmpty && !ids.contains("") && Set(ids).count == ids.count)
            preparing = Set(ids)
        } else { preparing = [] }
        let iterationText = environment["HAPPYPIANIST_RAIN_MOTION_ITERATIONS"] ?? "0"
        let iterations = try #require(Int(iterationText))
        var budget = Generation.Budget()
        budget.maximumIterations = iterations
        try budget.validate()
        let replayInput: ReplayInput?
        let sourceExportInput: (path: String, sha256: String)?
        if mode == "replay" || mode == "source-export" {
            let path = try #require(environment["HAPPYPIANIST_RAIN_MOTION_SOURCE_CHECKPOINT"])
            let digest = try #require(environment["HAPPYPIANIST_RAIN_MOTION_SOURCE_SHA256"])
            if mode == "replay" {
                let records = try #require(environment["HAPPYPIANIST_RAIN_MOTION_SAMPLE_RECORDS"])
                    .split(separator: ",", omittingEmptySubsequences: false)
                let indices = try records.map { text -> Int in
                    let index = try #require(Int(text))
                    try #require(index > 0)
                    return index
                }
                replayInput = .init(checkpointPath: path, checkpointSHA256: digest, sampleRecordIndices: indices)
                sourceExportInput = nil
            } else {
                replayInput = nil
                sourceExportInput = (path, digest)
            }
        } else {
            replayInput = nil
            sourceExportInput = nil
        }

        let root = try #require(Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle"))
        let loader = RecitalArchiveLoader(rootURL: root,
            preparation: ScorePreparationService(),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL)
        let catalog = try await loader.catalog()
        let manifest = environment["HAPPYPIANIST_RAIN_MOTION_MANIFEST"] ?? "SeedScores/R1Reference/manifest.json"
        let references = catalog.filter { $0.manifest == manifest }
        try #require(references.count == 1)
        let entry = try #require(references.first)
        let program = try await loader.load(entry)
        let stage = try #require(program.stage)
        let through = try environment["HAPPYPIANIST_RAIN_MOTION_THROUGH"]
            ?? Generation.Request.openingEndOccurrence(in: program)
        let full = try Generation.Request(program: program, throughOccurrenceID: through)
        let request: Generation.Request
        if preparing.isEmpty { request = full }
        else {
            let targets = full.events.filter { preparing.contains($0.id) }
            try #require(targets.count == preparing.count)
            let earliest = try #require(targets.map(\.start).min())
            let latest = try #require(targets.map(\.end).max())
            let clock = try RecitalEventMotion.times(full.events, within: 0...full.duration)
            let start = try #require(clock.last(where: { $0 <= max(0, earliest - RecitalEventMotion.approachHorizon) }))
            request = try Generation.Request(restricting: full, to: start...latest)
        }
        let engine = try await Generation.Engine.capture(stage: stage)
        let performerTitle = stage.configuration.performer.title
        let directory = URL(fileURLWithPath: outputRoot, isDirectory: true)
            .appendingPathComponent("\(stage.configuration.performer.id)-\(mode)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let explorationBudget = budget
        let checkpointURL = directory.appendingPathComponent("checkpoint.jsonl")
        let reportURL = directory.appendingPathComponent("report.json")
        typealias Finished = (report: Generation.Report, written: Generation.WrittenReport?)
        let task: Task<Finished, Error> = Task.detached(priority: .userInitiated) {
            if let sourceExportInput {
                try Task.checkCancellation()
                let frozen = try Self.readFrozenCheckpoint(path: sourceExportInput.path, sha256: sourceExportInput.sha256)
                try Self.validateReplay(frozen.header, request: request, engine: engine, budget: explorationBudget)
                guard let source = frozen.recovery.report, let firstAttack = request.events.first?.start,
                      source.samples.allSatisfy({ $0.time.map { $0 < firstAttack } ?? true }),
                      source.samples.allSatisfy({ $0.preconversionMeasurement.contacts.isEmpty
                          && $0.encodedPoseMeasurement.contacts.isEmpty }) else {
                    throw Generation.Failure.input("Preparation-only source export must precede the first musical attack")
                }
                let written = try Generation.WrittenReport(source, to: reportURL)
                let reportDigest = written.sha256
                let title = "\(performerTitle) 准备姿态诊断 · 未触键"
                let manifest = SourceExportManifest(title: title, sourceCheckpointPath: sourceExportInput.path,
                    sourceCheckpointSHA256: sourceExportInput.sha256, recoveredReportSHA256: reportDigest,
                    sourceRecovery: frozen.recovery.summary,
                    sourceGeometricInterpolationSampleCount: source.interpolationSamples.count)
                try encoder.encode(manifest).write(to: directory.appendingPathComponent("source-export-manifest.json"),
                                                   options: .withoutOverwriting)
                print("RAIN_NATIVE_SOURCE_EXPORT_STARTED", sourceExportInput.path, sourceExportInput.sha256,
                      "samples", source.samples.count, "sourceGeometryAudits", source.interpolationSamples.count)
                try Task.checkCancellation()
                let publication = try engine.publication(source: written, stage: stage, title: title)
                try Self.writePublication(publication, stage: stage, program: program, directory: directory,
                                          sourceReportSHA256: reportDigest)
                try Task.checkCancellation()
                print("RAIN_NATIVE_SOURCE_EXPORT_COMPLETE", directory.path, "reportSHA256", reportDigest,
                      "sourceEnding", frozen.recovery.summary.ending?.rawValue ?? "incomplete",
                      "newSolverSamples", 0, "newGeometryAudits", 0, "gpuObserved", false)
                return (source, written)
            }
            if !preparing.isEmpty {
                let report = try await engine.generate(request: request, stage: stage, budget: explorationBudget,
                    preparing: preparing)
                return (report, nil)
            }
            let writer = try Generation.Checkpoint.Writer(url: checkpointURL)
            defer { try? writer.close() }
            do {
                let result: Generation.Report
                if mode == "probe" {
                    result = try engine.probe(request: request, budget: explorationBudget, checkpoint: writer.append)
                } else if let replayInput {
                    let frozen = try Self.readFrozenReplay(replayInput)
                    try Self.validateReplay(frozen.header, request: request, engine: engine, budget: explorationBudget)
                    let manifest = ReplayManifest(source: replayInput, sourceRecovery: frozen.recovery,
                                                  selections: frozen.selections.map(\.reference))
                    try encoder.encode(manifest).write(to: directory.appendingPathComponent("replay-source.json"),
                                                       options: .withoutOverwriting)
                    let source = frozen.header.report
                    let empty = Self.replayReport(source, samples: [], failures: [])
                    try writer.append(.header(.init(report: empty,
                        scheduledTimes: frozen.selections.map { $0.reference.time },
                        initialValues: frozen.selections[0].reference.initialValues)))
                    var samples: [Generation.Sample] = [], failures: [Generation.FailedSample] = []
                    for selection in frozen.selections {
                        try Task.checkCancellation()
                        let reference = selection.reference
                        try writer.append(.attempt(.init(time: reference.time, role: "independent-replay-attempt",
                                                        initialValues: reference.initialValues)))
                        print("RAIN_NATIVE_REPLAY_STARTED", "sourceRecord", reference.sampleRecordIndex,
                              "time", reference.time, "checkpoint", checkpointURL.path)
                        let sample: Generation.Sample
                        do {
                            sample = try engine.solve(request: request, time: reference.time,
                                                      initial: reference.initialValues, budget: explorationBudget)
                        } catch is CancellationError { throw CancellationError() }
                        catch {
                            let failure = Generation.FailedSample(time: reference.time, reason: String(describing: error))
                            failures.append(failure)
                            try writer.append(.failure(failure))
                            print("RAIN_NATIVE_REPLAY_FAILED", "sourceRecord", reference.sampleRecordIndex,
                                  "time", reference.time, "checkpoint", checkpointURL.path, failure.reason)
                            continue
                        }
                        samples.append(sample)
                        try writer.append(.sample(sample))
                        let observation = ReplayObservation(sourceCheckpointSHA256: replayInput.checkpointSHA256,
                            source: reference, hands: try Self.replayHandChanges(selection: selection, result: sample, engine: engine))
                        let observationURL = directory.appendingPathComponent("replay-native-record-\(reference.sampleRecordIndex).json")
                        try encoder.encode(observation).write(to: observationURL, options: .withoutOverwriting)
                        print("RAIN_NATIVE_REPLAY_COMPLETE", "sourceRecord", reference.sampleRecordIndex,
                              "time", reference.time, "checkpoint", checkpointURL.path, "nativeObservation", observationURL.path)
                    }
                    result = Self.replayReport(source, samples: samples, failures: failures)
                } else {
                    let started = ContinuousClock.now
                    result = try await engine.generate(request: request, stage: stage, budget: explorationBudget, checkpoint: writer.append)
                    if let path = environment["HAPPYPIANIST_RAIN_MOTION_RESEARCH_ROOT"] {
                        guard path.hasPrefix("/") else { throw Generation.Failure.input("Expected absolute research root") }
                        try await Self.reviewFocused(engine: engine, original: program, root: root,
                            studies: URL(fileURLWithPath: path, isDirectory: true), directory: directory,
                            opening: result, started: started,
                            configurationURL: try #require(RecitalStageResources.bundledConfigurationURL))
                    }
                }
                try writer.append(.end(.returned))
                return (result, nil)
            } catch {
                try? writer.append(.end(error is CancellationError ? .cancelled : .failed))
                throw error
            }
        }
        let finished: Finished
        do {
            finished = try await withTaskCancellationHandler {
                try await withThrowingTaskGroup(of: Finished.self) { group in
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
        let report = finished.report
        let written: Generation.WrittenReport?
        if mode == "source-export" {
            written = try #require(finished.written)
            #expect(!FileManager.default.fileExists(atPath: checkpointURL.path))
            let bytes = try Data(contentsOf: reportURL, options: .mappedIfSafe)
            #expect(RecitalStageResources.digest(bytes) == written?.sha256)
        } else {
            if mode == "generate" {
                written = try Generation.WrittenReport(report, to: reportURL)
            } else {
                written = nil
                try encoder.encode(report).write(to: reportURL, options: .withoutOverwriting)
            }
            if preparing.isEmpty {
                let recovered = try Generation.Checkpoint.read(checkpointURL)
                try encoder.encode(recovered.summary).write(
                    to: directory.appendingPathComponent("checkpoint-recovery.json"), options: .withoutOverwriting)
                #expect(recovered.summary.rejection == nil && recovered.summary.incompleteTrailingBytes == 0)
                #expect(recovered.summary.completeSampleCount == report.samples.count)
            } else {
                #expect(!FileManager.default.fileExists(atPath: checkpointURL.path))
            }
        }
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
        if mode == "generate" {
            let context = try #require(report.eventContext)
            #expect(report.kind == "native-event/v2")
            #expect(context.duration == program.duration && context.solveSeconds >= 0)
            #expect(report.events == request.events)
            let source = try #require(written)
            let publication = try engine.publication(source: source, stage: stage, title: "\(performerTitle) 原生连续短段研究")
            try Self.writePublication(publication, stage: stage, program: program, directory: directory,
                                      sourceReportSHA256: source.sha256)
        }
        // Assertions protect truthful evidence, not musical/physical quality.
        #expect(report.samples.allSatisfy { $0.values.allSatisfy(\.isFinite) })
        #expect(report.samples.filter { $0.role == "untimed-entry-preparation" }.allSatisfy { $0.time == nil })
        if mode == "probe" { #expect(report.kind == "native-endpoint-probe/v1") }
        if mode == "replay" {
            #expect(report.kind == "independent-frozen-sample-replay-diagnostic/v1")
            #expect(report.interpolationSamples.isEmpty)
        }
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
                               acceptedStepCount: Int = 1, event: Bool = false, rejectedEvent: Bool = false,
                               clear: Bool = true) throws -> Generation.Sample {
        let surface = try JSONDecoder().decode(Generation.SurfaceReview.self, from: Data(
            #"{"clear":\#(clear),"skinStatus":"persistence-test","crossingPairs":[],"crossingKinds":[],"keyWitnesses":[],"issues":[],"reviewedKeyFaces":0,"depthBoundFacetTests":0}"#.utf8))
        let measurement = Generation.Measurement(maximumCoreNativeDifferenceMeters: 0, lowestCoreVertexY: 1,
            lowestNativeVertexY: 1, highestKeyCapY: 0, contacts: [], surface: surface)
        let eligibility: Generation.CandidateEligibility = rejectedEvent ? .eventRejected : (event ? .eventSample :
            Generation.Engine.candidateEligibility(termination: termination, acceptedStepCount: acceptedStepCount))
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
