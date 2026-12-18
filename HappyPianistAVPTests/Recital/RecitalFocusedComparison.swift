#if DEBUG
import Foundation
import MusicCore
import PianoPerformance
import RecitalAssets
import ScorePerformance
import ScorePreparation
import simd
@testable import HappyPianistAVP

// The only selector input is a completed native inspection. No song, label, key or note index.
extension RecitalNativeMotionGeneration.Report {
    typealias G = RecitalNativeMotionGeneration
    struct Rejection {
        let time: Double
        let measurement: G.Measurement
    }
    var firstRejectedGeometry: Rejection? {
        guard kind == "native-event/v2", failures.isEmpty else { return nil }
        let first = samples.first { !$0.eventVerified(for: events) }
        let edge = interpolationSamples.first { $0.acceptedInterior(for: events) == nil }
        if let edge, edge.time < (first?.time ?? .infinity) {
            guard edge.failure == nil, let m = edge.measurement, m.covers(events, at: edge.time),
                  !m.passesGeometry else { return nil }
            return Rejection(time: edge.time, measurement: m)
        }
        guard let first, let time = first.time, first.candidateEligibility == .eventRejected,
              first.encodedPoseMeasurement.covers(events, at: time), !first.encodedPoseMeasurement.passesGeometry
        else { return nil }
        return Rejection(time: time, measurement: first.encodedPoseMeasurement)
    }
    func impacted(_ m: G.Measurement) -> Set<String> {
        Set(m.surface.crossingPairs.flatMap { $0 }.compactMap { index in
            materialParts.first { index >= $0.globalTriangleOffset &&
                index - $0.globalTriangleOffset < $0.sourceTriangleIndices.count }?.hand
        })
    }
    static func focusedSuccessor(in events: [G.Event], after tail: Double,
                                 hand: RecitalSkinSurface.Hand, through requiredEnd: Double) -> G.Event? {
        events.filter {
            $0.hand == hand && $0.end > tail + RecitalEventMotion.releaseHorizon && $0.end >= requiredEnd
        }.min { $0.end < $1.end }
    }

    func trigger(editable: Set<String>) -> G.Event? {
        guard let rejection = firstRejectedGeometry, rejection.measurement.passesContacts else { return nil }
        let m = rejection.measurement
        let sides = impacted(m)
        let contacts = m.contacts.filter { sides.contains($0.hand) }
        guard sides.count == 1, contacts.count == 1, let contact = contacts.first,
              editable.contains(contact.occurrenceID) else { return nil }
        return events.first { $0.id == contact.occurrenceID }
    }
    func approaching(_ active: G.Event, after t: Double, editable: Set<String>) -> G.Event? {
        guard let rejection = firstRejectedGeometry, rejection.time > t,
              rejection.measurement.contacts.contains(where: { $0.occurrenceID == active.id }),
              rejection.measurement.surface.crossingPairs.contains(where: { pair in
                  let sides = Set(pair.compactMap { index in materialParts.first { part in
                      index >= part.globalTriangleOffset &&
                      index - part.globalTriangleOffset < part.sourceTriangleIndices.count
                  }?.hand })
                  return sides.count == 2 && sides.contains(active.hand.rawValue)
              }) else { return nil }
        let approaching = events.filter { $0.hand != active.hand && $0.start > rejection.time &&
            $0.start - rejection.time < RecitalEventMotion.approachHorizon } // existing preparation horizon
        guard approaching.count == 1, let note = approaching.first, editable.contains(note.id) else { return nil }
        return note
    }
    func pressedKeyCollision(in edited: Set<String>) -> Set<String> {
        guard let stop = firstRejectedGeometry else { return [] }
        let m = stop.measurement
        let choices = m.contacts.filter { contact in
            edited.contains(contact.occurrenceID) && m.surface.keyWitnesses.contains {
                materialParts.indices.contains($0.part) && materialParts[$0.part].hand == contact.hand
            }
        }
        guard choices.count == 1, let c = choices.first else { return [] }
        func strikesOwnKey(_ measurement: G.Measurement) -> Bool {
            measurement.surface.keyWitnesses.contains {
                $0.midi == c.midi && materialParts.indices.contains($0.part) && materialParts[$0.part].hand == c.hand
            }
        }
        // The earlier edge may already be valid after repair; only the still
        // rejected witness while holding that very occurrence authorizes a retry.
        guard strikesOwnKey(m) || interpolationSamples.contains(where: { edge in
            guard edge.time < stop.time, edge.repair != nil, let raw = edge.measurement,
                  raw.contacts.contains(where: { $0.occurrenceID == c.occurrenceID }),
                  strikesOwnKey(raw), edge.acceptedInterior(for: events) != nil else { return false }
            return true
        }) else { return [] }
        return [c.occurrenceID]
    }
    struct Audit: Codable {
        let passed: Set<Double>, edges: Set<ClosedRange<Double>>
        init(_ report: G.Report) {
            passed = Set(report.samples.filter { $0.eventVerified(for: report.events) }.compactMap(\.time))
            edges = Set(report.interpolationSamples.compactMap { edge in
                edge.acceptedInterior(for: report.events) == nil ? nil : edge.lowerTime...edge.upperTime
            })
        }
        func preserves(_ old: Self) -> Bool {
            old.passed.isSubset(of: passed) && old.edges.isSubset(of: edges)
        }
    }
}

/// Soft ranking only. Distances come from this Rain's neutral original-vertex pad centroids
/// and the same calibrated contact sites as the event solver. No threshold implies feasibility.
struct RecitalFocusedShape {
    typealias Event = RecitalNativeMotionGeneration.Event
    let centers: [SIMD3<Double>]
    let keys: [RecitalEventMotion.Key]
    let events: [Event]

    init(engine: RecitalNativeMotionGeneration.Engine, geometry: PianoGeometry, events: [Event]) throws {
        let skin = try engine.rig.skin.deform(engine.rig.rest)
        var marks = Array(repeating: SIMD3<Double>.zero, count: 10)
        for region in engine.regions {
            let group = region.vertices.map { SIMD3<Double>(skin[$0.compactPart].positions[$0.compactIndex]) }
            guard !group.isEmpty else { throw RecitalNativeMotionGeneration.Failure.missingBinding }
            marks[(region.hand == "left" ? 0 : 5) + region.finger - 1] = group.reduce(.zero,+) / Double(group.count)
        }
        guard engine.regions.count == marks.count, marks.allSatisfy({ simd_length_squared($0) > 0 }) else {
            throw RecitalNativeMotionGeneration.Failure.missingBinding
        }
        self.centers = marks
        self.keys = geometry.keys.map(RecitalEventMotion.Key.init)
        self.events = events
    }

    /// Same physical digit through a compressed release and same-key reattack is one search component.
    /// A manual finger freezes that component; explicit substitutions are not folded into it.
    func repeated(_ event: Event, editable: Set<String>, timing: PianoMechanicalTiming) -> [Event]? {
        let repeated = events.filter { $0.midi == event.midi }
        guard let i = repeated.firstIndex(where: { $0.id == event.id }) else { return nil }
        func joined(_ a: Event, _ b: Event) -> Bool {
            a.hand == b.hand && a.finger == b.finger && b.start >= a.end &&
                b.start - a.end < timing.attackSeconds
        }
        var lo = i, hi = i
        while lo > 0 && joined(repeated[lo-1],repeated[lo]) { lo -= 1 }
        while hi+1 < repeated.count && joined(repeated[hi],repeated[hi+1]) { hi += 1 }
        let group = Array(repeated[lo...hi])
        return group.allSatisfy { editable.contains($0.id) } ? group : nil
    }

    func displacement(_ scope: Set<String>, fingers: [String:Int]) -> Double {
        var sum = 0.0
        for (i,a) in events.enumerated() {
            for b in events.dropFirst(i+1) {
                if b.start >= a.end { break }
                guard a.hand == b.hand && (scope.contains(a.id) || scope.contains(b.id)) else { continue }
                let v = fingers[a.id] ?? a.finger, w = fingers[b.id] ?? b.finger
                let base = a.hand == .left ? 0 : 5
                let neutral = centers[base + w - 1] - centers[base + v - 1]
                let proposed = keys[b.midi - 21].restingContact(finger:w) - keys[a.midi - 21].restingContact(finger:v)
                sum += simd_length_squared(proposed - neutral) * (min(a.end,b.end)-b.start)
            }
        }
        return sum
    }

    /// All fixed hands, notes and release facts have already been verified in the score owner.
    func ranked(_ alternatives: [ScorePerformancePlan], scope: Set<String>, locked: [String:Int]) -> [(ScorePerformancePlan,Double)] {
        var options: [(ScorePerformancePlan,Double)] = []
        for plan in alternatives {
            guard let physical = plan.physicalKeyPlan else { continue }
            let fingers = Dictionary(uniqueKeysWithValues:physical.strokes.compactMap { stroke -> (String,Int)? in
                guard let number = stroke.performance?.finger else { return nil }
                return (stroke.id.description,number)
            })
            guard fingers.count == events.count, locked.allSatisfy({fingers[$0.key] == $0.value}),
                  events.allSatisfy({ scope.contains($0.id) ? fingers[$0.id] != $0.finger : fingers[$0.id] == $0.finger })
            else { continue }
            let cost = displacement(scope,fingers:fingers)
            if cost.isFinite { options.append((plan,cost)) }
        }
        return options.sorted { $0.1 < $1.1 } // stable in planner order
    }
}

/// Research only. Each projection must rebuild the one score plan through the existing archive owner.
/// The result is evidence for a later motion audit, never a selected release plan or precomputed path.
extension RecitalNativeMotionGeneration.Engine {
    static func focusedPlans(source: ScorePerformancePlan, keyboard: PianoFingeringKeyboardLayout,
                             basis: ScorePerformancePlan, focus: [String],
                             writtenVoices: [ScoreSourceNoteID: String] = [:], checkBudget: () throws -> Void) throws -> [ScorePerformancePlan] {
        try checkBudget()
        let plans: [ScorePerformancePlan]
        do {
            plans = try PianoPerformancePlanPreparation.retainedPlans(source: source, keyboard: keyboard,
                basis: basis, focus: focus, writtenVoices: writtenVoices)
        } catch PianoPerformancePlanningFailure.search(let diagnostic) where diagnostic.configuration.retaining != nil &&
            (diagnostic.status == .noDiscreteSolution || diagnostic.status == .searchBudgetExhausted) {
            print("RAIN_NATIVE_FOCUSED_NO_CANDIDATE", diagnostic.status.rawValue, diagnostic.examinedTransitions)
            plans = []
        }
        try checkBudget()
        return plans
    }

    func focusedComparison(original: LoadedRecital, source: ScorePerformancePlan,
                           keyboard: PianoFingeringKeyboardLayout,
                           opening: RecitalNativeMotionGeneration.Report, started: ContinuousClock.Instant,
                           reproject: (ScorePerformancePlan) async throws -> LoadedRecital) async throws
    -> (baseline: RecitalNativeMotionGeneration.Report, trial: RecitalNativeMotionGeneration.Report,
        program: LoadedRecital, request: RecitalNativeMotionGeneration.Request,
        publication: RecitalNativeMotionGeneration.Publication, splice: ClosedRange<Double>)? {
        typealias G = RecitalNativeMotionGeneration
        func remaining() throws -> G.Budget {
            try Task.checkCancellation()
            var limit = opening.budget
            let elapsed = started.duration(to: .now).components
            limit.maximumSeconds -= Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
            guard limit.maximumSeconds > 0 else { throw G.Failure.budgetExceeded }
            return limit
        }
        let basis = original.prepared.performancePlan
        let entry = original.performance.source.jointPlanning
        let editable = Set(basis.physicalKeyPlan?.strokes.compactMap {
            $0.performance?.fingeringSource == .planned && $0.fingerings.isEmpty ? $0.id.description : nil
        } ?? [])
        guard let stage = original.stage, stage.configuration.scope == .localResearch,
              entry.retaining == nil,
              let first = opening.trigger(editable: editable), let failure = opening.firstRejectedGeometry else { return nil }
        let bound = try G.Request.openingEndOccurrence(in: original)
        let reference = try G.Request(program: original, throughOccurrenceID: bound)
        guard reference.events == opening.events, reference.window.upperBound == opening.requestedWindow.last,
              reference.identities.plan == opening.identities.plan,
              reference.identities.score == opening.identities.score,
              reference.identities.performance == opening.identities.performance,
              reference.identities.physicalConfiguration == opening.identities.physicalConfiguration,
              try publication(report: opening, stage: stage, title: original.entry.title).clips.isEmpty else { return nil }
        let measured = try RecitalFocusedShape(engine: self, geometry: stage.geometry, events: opening.events)
        guard let primary = measured.repeated(first, editable: editable, timing: entry.mechanicalTiming) else { return nil }
        func projected(_ ids: [String], locks: [String: Int] = [:]) async throws -> LoadedRecital? {
            guard ids.count <= 32, ids.count == Set(ids).count else { return nil }
            let options = try Self.focusedPlans(source: source, keyboard: keyboard, basis: basis, focus: ids,
                writtenVoices: original.prepared.scoreContext.writtenPlanningVoices, checkBudget: { _ = try remaining() })
            let selected = measured.ranked(options, scope: Set(ids), locked: locks).first
            _ = try remaining()
            guard let (plan, _) = selected else { return nil }
            let program = try await reproject(plan)
            guard program.prepared.performancePlan == plan, program.duration == original.duration,
                  program.manifest.score.sha256 == original.manifest.score.sha256,
                  program.manifest.keyboard.sha256 == original.manifest.keyboard.sha256,
                  program.audioSequence.midiData == original.audioSequence.midiData,
                  program.stage?.configuration.physicalIdentity == stage.configuration.physicalIdentity else {
                throw G.Failure.input("Inconsistent focused projection")
            }
            return program
        }
        func checked(_ program: LoadedRecital, through end: String) async throws -> G.Report {
            let request = try G.Request(program: program, throughOccurrenceID: end)
            let report = try await generate(request: request, stage: stage, budget: remaining())
            guard report.failures.isEmpty else { throw G.Failure.input("Incomplete focused inspection") }
            return report
        }
        var ids = primary.map(\.id)
        guard var program = try await projected(ids) else { return nil }
        var test = try await checked(program, through: bound)
        var needsHelp = try publication(report: test, stage: stage, title: program.entry.title).clips.isEmpty
        if needsHelp,
           let next = test.approaching(first, after: failure.time, editable: editable),
           let group = measured.repeated(next, editable: editable, timing: entry.mechanicalTiming) {
            let preserved = Dictionary(uniqueKeysWithValues: test.events.filter { ids.contains($0.id) }.map { ($0.id, $0.finger) })
            ids += group.map(\.id)
            guard let combined = try await projected(ids, locks: preserved) else { return nil }
            program = combined
            test = try await checked(combined, through: bound)
            needsHelp = try publication(report: test, stage: stage, title: program.entry.title).clips.isEmpty
        }
        let spread = needsHelp
            ? test.pressedKeyCollision(in: Set(ids)) : []
        guard let tail = opening.events.filter({ ids.contains($0.id) }).map(\.end).max(),
              let after = G.Report.focusedSuccessor(in: opening.events, after: tail, hand: first.hand,
                                                    through: reference.window.upperBound) else { return nil }
        let referenceLong = try await checked(original, through: after.id)
        guard try publication(report: referenceLong, stage: stage, title: original.entry.title).clips.isEmpty
        else { return nil }
        let request = try G.Request(program: program, throughOccurrenceID: after.id)
        var splice: ClosedRange<Double>?
        let trial = try await generate(request: request, stage: stage, budget: remaining(), spreadIDs: spread,
            preserving: G.Request(program: original, throughOccurrenceID: after.id), onSplice: { splice = $0 })
        let audit = G.Report.Audit(trial)
        guard trial.failures.isEmpty, referenceLong.samples.map(\.time) == trial.samples.map(\.time),
              let splice, audit.preserves(.init(opening)), audit.preserves(.init(referenceLong)),
              audit.edges.contains(splice) else { return nil }
        _ = try remaining()
        let reviewed = try publication(report: trial, stage: stage, title: program.entry.title)
        guard !reviewed.clips.isEmpty else { return nil }
        return (referenceLong, trial, program, request, reviewed, splice)
    }
}
#endif
