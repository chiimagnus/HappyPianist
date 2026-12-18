import Foundation
import MusicCore
import PianoPerformance
import ScorePerformance
import Testing

@Test
func focusedPlanReplaysWithExactlyItsEligibleDigitUnlocked() throws {
    typealias Owner = PianoPerformancePlanPreparation
    let layout = PianoFingeringKeyboardLayout(keys: (21...108).map { midi in
        .init(midiNote: midi, kind: [1, 3, 6, 8, 10].contains(midi % 12) ? .black : .white,
              localX: Double(midi - 60) * 0.014, contactHalfWidth: 0.005)
    })
    let source = focusedSource(), hash = String(repeating: "a", count: 64)
    let basis = try Owner.prepare(source, request: .init(keyboardLayout: layout, keyboardSHA256: hash))
    let old = try #require(basis.physicalKeyPlan?.strokes)
    #expect(old[1].performance?.fingeringSource == .score)
    #expect(old[1].performance?.finger == 2)
    for i in [0, 2] {
        let id = old[i].id.description
        let choices = try Owner.retainedPlans(source: source, keyboard: layout, basis: basis, focus: [id])
        let next = try #require(choices.first { $0.physicalKeyPlan?.strokes[i].performance?.finger != old[i].performance?.finger })
        let physical = try #require(next.physicalKeyPlan)
        #expect(next.noteEvents == basis.noteEvents)
        #expect(physical.strokes.map(\.handAssignment) == old.map(\.handAssignment))
        #expect(physical.strokes.map(\.sourceHandAssignment) == old.map(\.sourceHandAssignment))
        #expect(physical.strokes.map { $0.performance?.mechanicalGate } == old.map { $0.performance?.mechanicalGate })
        for j in old.indices where j != i { #expect(physical.strokes[j] == old[j]) }
        let configuration = try #require(physical.planning?.configuration)
        #expect(configuration.search.explorationOccurrenceIDs == [id])
        #expect(configuration.retaining != nil)
        let request = PianoPerformancePlanningRequest(configuration: configuration, keyboardLayout: layout)
        #expect(try Owner.prepare(source, request: request) == next)
        let shifted = PianoPerformancePlanningConfiguration(keyboardSHA256: hash,
            leadInSeconds: configuration.leadInSeconds + 0.035, search: configuration.search,
            candidateIndex: configuration.candidateIndex, retaining: configuration.retaining)
        let staleClock = PianoPerformancePlanningRequest(configuration: shifted, keyboardLayout: layout)
        for (facts, replay) in [(focusedSource(revision: "different"), request),
                                (focusedSource(firstHand: .right), request), (source, staleClock)] {
            do {
                _ = try Owner.prepare(facts, request: replay)
                Issue.record("A different score, hand owner or clock reused the baseline")
            } catch PianoPerformancePlanningFailure.invalidInput {}
        }
    }
    for ids in [[old[1].id.description], ["missing"], [], [old[0].id.description, old[0].id.description]] {
        do {
            _ = try Owner.retainedPlans(source: source, keyboard: layout, basis: basis, focus: ids)
            Issue.record("An explicit or invalid target was explored")
        } catch PianoPerformancePlanningFailure.invalidInput {}
    }
}

/// Read the version supplied by older recital files, not the evolving default.
private func archiveRequest(keyboard: PianoFingeringKeyboardLayout, sha: String,
                            search: PianoFingeringSearchOptions = .init(), index: Int = 0,
                            retaining: PianoPerformancePlanningConfiguration.RetainedCandidate? = nil,
                            handTicket: Data? = nil) throws -> PianoPerformancePlanningRequest {
    let editable = PianoPerformancePlanningConfiguration(keyboardSHA256: sha, search: search,
                                                          candidateIndex: index, retaining: retaining)
    let original = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(editable)) as? [String: Any])
    var saved = original
    saved["algorithmID"] = handTicket == nil ? "r1-bimanual-fingering-v2" : "r1-retained-hand-fingering-v1"
    let configuration = try JSONDecoder().decode(PianoPerformancePlanningConfiguration.self,
                                                 from: JSONSerialization.data(withJSONObject: saved))
    if let handTicket { return try .init(configuration: configuration, keyboardGeometryBytes: handTicket) }
    return .init(configuration: configuration, keyboardLayout: keyboard)
}

@Test
func archivedFocusedRepeatUsesActualPathAfterAnInterveningOnset() throws {
    typealias Owner = PianoPerformancePlanPreparation
    let layout = PianoFingeringKeyboardLayout(keys: (21...108).map { midi in
        .init(midiNote: midi, kind: [1, 3, 6, 8, 10].contains(midi % 12) ? .black : .white,
              localX: Double(midi - 60) * 0.014, contactHalfWidth: 0.005)
    })
    let source = focusedSource(interleaved: true)
    let value = try Owner.prepare(source, request: archiveRequest(keyboard: layout, sha: String(repeating: "c", count: 64)))
    let old = try #require(value.physicalKeyPlan?.strokes)
    let gates = old.compactMap { $0.performance?.mechanicalGate }
    try #require(gates.count == 3)
    #expect(gates[0].releaseEnd < gates[1].attackStart)
    #expect(gates[1].attackStart < gates[2].attackStart)
    #expect(gates[2].attackStart - gates[0].releaseEnd < PianoMechanicalTiming.r1.attackSeconds)
    try #require(old[0].performance?.finger == old[2].performance?.finger)
    let ids = [old[0].id.description, old[2].id.description]
    for id in ids {
        do {
            _ = try Owner.retainedPlans(source: source, keyboard: layout, basis: value, focus: [id])
            Issue.record("A reattack split across an intervening onset was accepted")
        } catch PianoPerformancePlanningFailure.invalidInput {}
    }
    let variants = try Owner.retainedPlans(source: source, keyboard: layout, basis: value, focus: ids)
    #expect(variants.contains { $0.physicalKeyPlan?.strokes[0].performance?.finger != old[0].performance?.finger })
    for variant in variants {
        let plan = try #require(variant.physicalKeyPlan)
        #expect(plan.strokes[0].performance?.finger == plan.strokes[2].performance?.finger)
        #expect(plan.strokes[1] == old[1])
        let config = try #require(plan.planning?.configuration)
        #expect(try Owner.prepare(source, request: .init(configuration: config, keyboardLayout: layout)) == variant)
    }
}

@Test
func archivedFocusedFastRepeatsRequireWholeChainsOnSearchAndReplay() throws {
    typealias Owner = PianoPerformancePlanPreparation
    let layout = PianoFingeringKeyboardLayout(keys: (21...108).map { midi in
        .init(midiNote: midi, kind: [1, 3, 6, 8, 10].contains(midi % 12) ? .black : .white,
              localX: Double(midi - 60) * 0.014, contactHalfWidth: 0.005)
    })
    let hash = String(repeating: "c", count: 64)
    let request = try archiveRequest(keyboard: layout, sha: hash)
    let source = focusedSource(repeatGapMS: 100)
    let base = try Owner.prepare(source, request: request)
    let old = try #require(base.physicalKeyPlan?.strokes)
    let ids = old.map { $0.id.description }
    try #require(Set(old.compactMap { $0.performance?.finger }).count == 1)
    let all = try Owner.retainedPlans(source: source, keyboard: layout, basis: base, focus: ids)
    let cfg = try #require(all.first?.physicalKeyPlan?.planning?.configuration)
    for subset in 1..<7 {
        let focus = ids.indices.compactMap { subset & (1 << $0) == 0 ? nil : ids[$0] }
        do {
            _ = try Owner.retainedPlans(source: source, keyboard: layout, basis: base, focus: focus)
            Issue.record("A proper subset of a fast-repeat chain was accepted")
        } catch PianoPerformancePlanningFailure.invalidInput {}
        let partial = try archiveRequest(keyboard: layout, sha: hash,
            search: .init(explorationOccurrenceIDs: focus), retaining: cfg.retaining)
        do {
            _ = try Owner.prepare(source, request: partial)
            Issue.record("Cold replay accepted a split chain")
        } catch PianoPerformancePlanningFailure.invalidInput {}
    }
    let named = focusedSource(repeatGapMS: 100, middleDigit: old[0].performance?.finger)
    let explicit = try Owner.prepare(named, request: request)
    for focus in [[ids[0]], [ids[2]], [ids[0], ids[2]], ids] {
        do {
            _ = try Owner.retainedPlans(source: named, keyboard: layout, basis: explicit, focus: focus)
            Issue.record("An explicit same-digit anchor was detached")
        } catch PianoPerformancePlanningFailure.invalidInput {}
    }
    let slow = focusedSource(repeatGapMS: 180)
    let independent = try Owner.prepare(slow, request: request)
    for id in ids {
        let free = try Owner.retainedPlans(source: slow, keyboard: layout, basis: independent, focus: [id])
        #expect(!free.isEmpty)
    }
    let search = PianoFingeringSearchOptions(explorationOccurrenceIDs: ids)
    var tested = false
    for index in 0..<search.maximumCandidates {
        let alternate: ScorePerformancePlan
        do {
            alternate = try Owner.prepare(source, request: archiveRequest(keyboard: layout, sha: hash,
                search: search, index: index))
        } catch PianoPerformancePlanningFailure.unavailableCandidate { break }
        let strokes = try #require(alternate.physicalKeyPlan?.strokes)
        guard strokes[0].performance?.finger != strokes[1].performance?.finger else { continue }
        let options = try Owner.retainedPlans(source: source, keyboard: layout, basis: alternate, focus: [ids[0]])
        #expect(options.allSatisfy { $0.physicalKeyPlan?.strokes[1] == strokes[1] })
        tested = true
        break
    }
    #expect(tested)
}

@Test
func archivedRetainedHandTicketReplaysCompleteSameKeyChainAndRejectsPartialScope() throws {
    typealias Owner = PianoPerformancePlanPreparation
    let (bytes, hash) = try handTicketGeometry()
    let layout = try PianoFingeringKeyboardLayout.fromPianoGeometry(bytes)
    let source = focusedSource(repeatGapMS:100,inferredHands:true)
    let stock = try archiveRequest(keyboard: layout, sha: hash)
    let basis = try Owner.prepare(source,request:stock)
    let old = try #require(basis.physicalKeyPlan?.strokes)
    let scope = old.map { $0.id.description }
    let oldHand = try #require(old.first?.handAssignment.hand)
    let oldFinger = try #require(old.first?.performance?.finger)
    try #require(old.allSatisfy{$0.handAssignment.hand == oldHand && $0.performance?.finger == oldFinger})
    #expect(try Owner.retainedPlans(source:source,keyboard:layout,basis:basis,focus:scope)
        .allSatisfy{$0.physicalKeyPlan?.strokes.allSatisfy{$0.handAssignment.hand == oldHand} == true})
    let trial = try Owner.retainedHandPlans(source:source,keyboardGeometryBytes:bytes,basis:basis,focus:scope)
    try #require(!trial.isEmpty)
    #expect(trial.contains{$0.physicalKeyPlan?.strokes.first?.handAssignment.hand != oldHand})
    for candidate in trial {
        let physical = try #require(candidate.physicalKeyPlan)
        let hand = try #require(physical.strokes.first?.handAssignment.hand)
        let digit = try #require(physical.strokes.first?.performance?.finger)
        #expect(physical.strokes.allSatisfy{$0.handAssignment.hand == hand && $0.performance?.finger == digit})
        #expect(physical.strokes.map{$0.performance?.mechanicalGate} == old.map{$0.performance?.mechanicalGate})
        #expect(candidate.noteEvents == basis.noteEvents)
        #expect(candidate.id != basis.id)
        let cfg = try #require(physical.planning?.configuration)
        let decoded = try JSONDecoder().decode(PianoPerformancePlanningConfiguration.self,from:JSONEncoder().encode(cfg))
        #expect(decoded.revisitsInferredHands)
        #expect(try Owner.prepare(source,request:.init(configuration:decoded,keyboardGeometryBytes:bytes)) == candidate)
        #expect(throws:PianoPerformancePlanningFailure.self) {
            _ = try Owner.prepare(source,request:.init(configuration:decoded,keyboardLayout:layout))
        }
        #expect(throws:PianoPerformancePlanningFailure.self) {
            _ = try PianoPerformancePlanningRequest(configuration:decoded,keyboardGeometryBytes:bytes+Data([10]))
        }
    }
    for incomplete in 1..<7 {
        let subset = scope.indices.filter{incomplete & (1 << $0) != 0}.map{scope[$0]}
        #expect(throws:PianoPerformancePlanningFailure.self) {
            _ = try Owner.retainedHandPlans(source:source,keyboardGeometryBytes:bytes,basis:basis,focus:subset)
        }
        let cfg = try #require(trial.first?.physicalKeyPlan?.planning?.configuration)
        let withheld = try archiveRequest(keyboard: layout, sha: hash,
            search: .init(explorationOccurrenceIDs: subset), retaining: cfg.retaining, handTicket: bytes)
        #expect(throws:PianoPerformancePlanningFailure.self) {
            _ = try Owner.prepare(source,request:withheld)
        }
    }
    let explicit = focusedSource(repeatGapMS:100,middleDigit:oldFinger,inferredHands:true)
    let named = try Owner.prepare(explicit,request:stock)
    #expect(throws:PianoPerformancePlanningFailure.self) {
        _ = try Owner.retainedHandPlans(source:explicit,keyboardGeometryBytes:bytes,basis:named,focus:scope)
    }
}

private func focusedSource(revision: String = "original", firstHand: ScoreHand = .left, interleaved: Bool = false,
                           repeatGapMS: Int? = nil, middleDigit: Int? = nil,
                           inferredHands: Bool = false) -> ScorePerformancePlan {
    let profile = ScorePhysicalKeyPlan.r1PhysicalOwnershipID
    let keys = repeatGapMS != nil ? [60, 60, 60] : (interleaved ? [60, 62, 60] : [48, 60, 67])
    let notes: [ScorePerformanceNoteEvent] = keys.enumerated().map { ordinal, midi in
        let staff = repeatGapMS == nil && !interleaved && ordinal == 0 ? 2 : 1
        let source = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0, sourceMeasureNumberToken: "1",
                                       staff: staff, voice: 1, sourceOrdinal: ordinal)
        let occurrence = ScoreNoteOccurrenceID(sourceID: source, occurrenceIndex: 0)
        let on = repeatGapMS.map { (200 + $0) * ordinal } ?? [0, 290, 300][ordinal]
        let off = repeatGapMS == nil ? [200, 605, 555][ordinal] : on + 200
        let tick = interleaved || repeatGapMS != nil ? on * ScoreTimebase.ticksPerQuarter / 500 : 1440 * ordinal
        let end = interleaved || repeatGapMS != nil ? off * ScoreTimebase.ticksPerQuarter / 500 : tick + 480
        let digit = repeatGapMS != nil ? middleDigit : (interleaved ? 3 : 2)
        return .init(id: .init(performedNoteID: occurrence, generatedOrdinal: nil),
            sourceNoteID: source, performedNoteID: occurrence, contributingSourceNoteIDs: [source],
            contributingPerformedNoteIDs: [occurrence], purpose: .source, writtenOnTick: tick,
            writtenOffTick: end, performedOnTick: tick, performedOffTick: end,
            writtenPitch: nil, midiNote: midi, velocityResolution: .init(baseVelocity: 80, curveVelocity: nil,
                articulationDelta: 0, unclampedVelocity: 80, velocity: 80, usesGenericDynamicBaseline: false),
            staff: staff, voice: 1, handAssignment: .init(hand: staff == 2 ? firstHand : .right,
                provenance: inferredHands ? .heuristic : [ScoreHandAssignmentProvenance.teacher, .score, .user][ordinal]),
            fingerings: ordinal == 1 ? digit.map {
                [.init(text: String($0), hand: .right, provenance: .score)]
            } ?? [] : [],
            timingProvenance: [])
    }
    let strokes: [ScorePhysicalKeyStroke] = notes.map { note in
        .init(id: note.id, midiNote: note.midiNote, velocity: note.velocity, onTick: note.performedOnTick,
            physicalReleaseTick: note.performedOffTick, owners: [.init(noteEventID: note.id,
                startTick: note.performedOnTick, endTick: note.performedOffTick)],
            handAssignment: note.handAssignment, handSourceEventID: note.id, fingerings: note.fingerings,
            rearmForEventID: nil, provenance: [.init(kind: .interpretationProfile, sourceIdentity: note.id.description,
                detail: "physical-key-stroke:" + profile)])
    }
    return .init(id: .init(rawValue: "fixture|" + profile), sourceScoreIdentity: .init(
        songID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, scoreRevision: revision,
        logicalInstrumentID: "piano"), order: .init(requested: .written, applied: .written),
        resolution: .init(ticksPerQuarter: 480), noteEvents: notes, tempoEvents: [], controllerEvents: [],
        annotations: [], approximations: [], physicalKeyPlan: .init(interpretationProfileID: profile,
            strokes: strokes, issues: []))
}

@Test
func currentRetainedWindowCanAlternateAfterRearmWithoutChangingAnyHandOrGate() throws {
    typealias Owner = PianoPerformancePlanPreparation
    let layout = PianoFingeringKeyboardLayout(keys: (21...108).map { midi in
        .init(midiNote: midi, kind: [1, 3, 6, 8, 10].contains(midi % 12) ? .black : .white,
              localX: Double(midi - 60) * 0.014, contactHalfWidth: 0.005)
    })
    let source = focusedSource(repeatGapMS: 100)
    let basis = try Owner.prepare(source, request: .init(keyboardLayout: layout, keyboardSHA256: String(repeating:"c",count:64)))
    let before = try #require(basis.physicalKeyPlan?.strokes)
    let ids = before.map { $0.id.description }
    // The original selected path is a same-digit chain; revisit the whole chain, not its individual notes.
    try #require(Set(before.compactMap { $0.performance?.finger }).count == 1)
    #expect(throws: PianoPerformancePlanningFailure.self) {
        _ = try Owner.retainedPlans(source: source, keyboard: layout, basis: basis, focus: Array(ids.prefix(2)))
    }
    let choices = try Owner.retainedPlans(source: source, keyboard: layout, basis: basis, focus: ids)
    let changed = try #require(choices.first { next in
        Set(next.physicalKeyPlan?.strokes.compactMap { $0.performance?.finger } ?? []).count > 1
    })
    #expect(changed.noteEvents == basis.noteEvents)
    let new = try #require(changed.physicalKeyPlan?.strokes)
    #expect(new.map(\.handAssignment) == before.map(\.handAssignment))
    #expect(new.map { $0.performance?.mechanicalGate } == before.map { $0.performance?.mechanicalGate })
    let cfg = try #require(changed.physicalKeyPlan?.planning?.configuration)
    #expect(cfg.algorithmID == PianoPerformancePlanningConfiguration.currentAlgorithmID)
    #expect(try Owner.prepare(source, request: .init(configuration: cfg, keyboardLayout: layout)) == changed)
}
