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
    /// Never add it to the catalog of the original recital, even when their entry IDs coincide.
    private static func reviewFocused(
        engine: Generation.Engine, original: LoadedRecital, root: URL, studies: URL, directory: URL,
        opening: Generation.Report, started: ContinuousClock.Instant, configurationURL: URL
    ) async throws {
        guard let stage = original.stage, stage.configuration.scope == .localResearch,
              original.planningConfiguration?.retaining == nil else {
            throw Generation.Failure.input("Focused study requires the original local research stage")
        }
        let studies = studies.standardizedFileURL.resolvingSymlinksInPath()
        let protected = [root, directory].map { $0.standardizedFileURL.resolvingSymlinksInPath().path + "/" }
        let studyPath = studies.path + "/"
        guard !protected.contains(where: { studyPath.hasPrefix($0) || $0.hasPrefix(studyPath) }),
              try studies.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
            throw Generation.Failure.input("Expected an independent study directory")
        }
        let keyboard = try PianoFingeringKeyboardLayout.fromPianoGeometry(stage.geometryBytes)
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
                    let relative = digest
                    let bundle = try RecitalArchiveLoader.containedURL(relative, relativeTo: studies, root: studies)
                    guard bundle.path == studies.appendingPathComponent(relative).path,
                          digest != original.planHash else { throw RecitalArchiveError.unsafePath }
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
                          spec.score.sha256 == original.scoreHash else {
                        throw Generation.Failure.input("External plan, score, keyboard or stage mismatch")
                    }
                    let cold = try await loader.load(entry)
                    guard cold.planHash == digest,
                          cold.planHash != original.planHash,
                          cold.leadInSeconds == original.leadInSeconds,
                          cold.spatial == nil, cold.researchMotion == nil else {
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
            let path = directory.appendingPathComponent("focused-" + (try #require(choice.program.planHash)))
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
    /// only to the endpoint diagnostic, not event generation.
    @MainActor
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAPPYPIANIST_RAIN_MOTION_MODE"] != nil))
    func actualRainNativeGeneration() async throws {
        let environment = ProcessInfo.processInfo.environment
        let mode = try #require(environment["HAPPYPIANIST_RAIN_MOTION_MODE"])
        try #require(mode == "probe" || mode == "generate")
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
        let root = try testResearchArchiveRoot(environment: environment)
        let loader = RecitalArchiveLoader(rootURL: root,
            preparation: ScorePreparationService(),
            stageConfigurationURL: RecitalStageResources.bundledConfigurationURL)
        let catalog = try await loader.catalog()
        let references: [RecitalCatalog.Entry]
        if let manifest = environment["HAPPYPIANIST_RAIN_MOTION_MANIFEST"] {
            references = catalog.filter { $0.manifest == manifest }
        } else {
            references = catalog
        }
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
        let task: Task<Generation.Report, Error> = Task.detached(priority: .userInitiated) {
            if !preparing.isEmpty {
                let report = try await engine.generate(request: request, stage: stage, budget: explorationBudget,
                    preparing: preparing)
                return report
            }
            let writer = try Generation.Checkpoint.Writer(url: checkpointURL)
            defer { try? writer.close() }
            do {
                let result: Generation.Report
                if mode == "probe" {
                    result = try engine.probe(request: request, budget: explorationBudget, checkpoint: writer.append)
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
                "plan": request.identities.plan,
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
        let written: Generation.WrittenReport?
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
            #expect(report.kind == Generation.eventVersion)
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
        #expect(report.identities.plan == program.planHash)
        #expect(report.identities.physicalConfiguration == stage.configuration.physicalIdentity)
    }

    private func checkpointFixtureHeader() -> Generation.Checkpoint.Header {
        let report = Generation.Report(kind: "checkpoint-io-test-not-motion",
            identities: .init(score: "fixture-score", plan: "fixture-plan",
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
            #"{"clear":\#(clear),"skinStatus":"persistence-test","crossingPairs":[],"crossingKinds":[],"keyWitnesses":[],"issues":[],"reviewedKeyFaces":0,"depthBoundFacetTests":0,"frontRail":{"status":"clear","intersections":[],"issues":[],"testedPairs":0}}"#.utf8))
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
