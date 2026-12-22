import Foundation
import MusicCore
import ScorePerformance
import MusicXML

public struct ScorePerformancePlanBuilder {
    public init() {}

    public func build(
        sourceIdentity: ScorePerformanceSourceIdentity,
        order: MusicXMLOrderSelection,
        logicalInstrument: MusicXMLLogicalInstrument,
        notes: [MusicXMLNoteEvent],
        timingSchedule: ScoreTimingSchedule,
        velocityResolver: MusicXMLVelocityResolver,
        expressivity: MusicXMLExpressivityOptions,
        handAssignments: [ScoreSourceNoteID: ScoreHandAssignment],
        tempoMap: ScoreTempoMap? = nil,
        pedalTimeline: MusicXMLPedalTimeline? = nil,
        tempoAnnotations: [MusicXMLTempoWordAnnotation] = [],
        fermataTimeline: MusicXMLFermataTimeline? = nil,
        interpretationProfile: MusicXMLInterpretationProfile = .generic,
        sourceNotes: [MusicXMLNoteEvent]? = nil,
        includePhysicalKeyOwnership: Bool = true
    ) -> ScorePerformancePlan {
        let memberPartIDs = Set(logicalInstrument.memberPartIDs)
        let timingByNoteIndex = timingSchedule.entries.reduce(into: [Int: ScoreTimingEntry]()) { entries, entry in
            entries[entry.noteIndex] = entry
        }
        let replacedNoteIndices = timingSchedule.notationResolutions.reduce(into: Set<Int>()) { indices, resolution in
            guard case .generated = resolution.status else { return }
            indices.formUnion(resolution.replacesSourceNoteIndices)
        }
        var approximations = planApproximations(
            sourceIdentity: sourceIdentity,
            order: order,
            logicalInstrument: logicalInstrument,
            timingSchedule: timingSchedule
        )
        var events: [ScorePerformanceNoteEvent] = []
        var activeTieEventIndexByKey: [TieKey: Int] = [:]
        let writtenTieRoutes = crossLaneTieRoutes(in: sourceNotes ?? notes)

        for noteIndex in notes.indices.sorted(by: { noteOrder($0, $1, notes: notes, timing: timingByNoteIndex) }) {
            let note = notes[noteIndex]
            guard memberPartIDs.contains(note.partID), note.isSoundingNote else { continue }
            guard note.isGrace == false || expressivity.graceEnabled else { continue }
            guard replacedNoteIndices.contains(noteIndex) == false else { continue }
            guard let midiNote = note.pianoMIDINote else {
                approximations.append(unsupportedNote(note, reason: "pitched-note-missing-midi"))
                continue
            }
            guard let sourceNoteID = note.sourceID.map(MusicXMLCoreMapping.noteID),
                  let performedNoteID = note.performedID.map(MusicXMLCoreMapping.noteOccurrence) else {
                approximations.append(unsupportedNote(note, reason: "pitched-note-missing-source-identity"))
                continue
            }
            guard let timing = timingByNoteIndex[noteIndex] else {
                approximations.append(unsupportedNote(note, reason: "pitched-note-missing-timing-entry"))
                continue
            }

            let event = makeSourceEvent(
                note: note,
                sourceNoteID: sourceNoteID,
                performedNoteID: performedNoteID,
                midiNote: midiNote,
                timing: timing,
                velocityResolver: velocityResolver,
                handAssignments: handAssignments
            )
            let lane = TieKey.lane(partID: note.partID, midiNote: midiNote, staff: event.staff, voice: event.voice)
            let incoming = note.sourceID.flatMap { writtenTieRoutes.predecessors[$0] }
                .map(TieKey.writtenLink) ?? lane
            let outgoing = note.sourceID.flatMap { writtenTieRoutes.origins.contains($0) ? $0 : nil }
                .map(TieKey.writtenLink) ?? lane

            switch tieCategory(for: note) {
            case .start:
                events.append(event)
                activeTieEventIndexByKey[outgoing] = events.count - 1
            case .middle, .end:
                let eventIndex: Int
                if let prior = activeTieEventIndexByKey.removeValue(forKey: incoming),
                   events[prior].midiNote == event.midiNote,
                   events[prior].writtenOffTick == event.writtenOnTick {
                    events[prior] = mergingTie(events[prior], with: event)
                    eventIndex = prior
                } else {
                    events.append(event)
                    eventIndex = events.count - 1
                }
                if note.startsTie { activeTieEventIndexByKey[outgoing] = eventIndex }
            case .normal:
                activeTieEventIndexByKey[lane] = nil
                events.append(event)
            }
        }

        events.append(contentsOf: generatedEvents(
            from: timingSchedule.generatedNotes,
            notes: notes,
            memberPartIDs: memberPartIDs,
            timingByNoteIndex: timingByNoteIndex,
            velocityResolver: velocityResolver,
            handAssignments: handAssignments,
            approximations: &approximations
        ))
        events.sort(by: eventOrder)
        approximations.append(contentsOf: events.flatMap { event in
            event.timingProvenance.compactMap { provenance in
                guard provenance.kind == .approximation, let reason = provenance.detail else { return nil }
                return ScorePerformanceApproximation(
                    scope: .note,
                    eventIdentity: event.id.description,
                    reason: reason
                )
            }
        })
        approximations.append(contentsOf: velocityResolver.wedgeApproximations.map { approximation in
            ScorePerformanceApproximation(
                scope: .note,
                eventIdentity: approximation.sourceID?.description,
                reason: approximation.reason
            )
        })
        approximations.append(contentsOf: tempoAnnotations.compactMap { annotation in
            guard case let .approximation(reason) = annotation.resolution else { return nil }
            return ScorePerformanceApproximation(
                scope: .annotation,
                eventIdentity: annotation.sourceID?.description,
                reason: reason
            )
        })

        let annotations = performanceAnnotations(
            notes: notes,
            noteEvents: events,
            timingSchedule: timingSchedule,
            tempoAnnotations: tempoAnnotations,
            fermataTimeline: fermataTimeline
        )

        applyR1Rearticulation(events: &events, notes: notes, timingByNoteIndex: timingByNoteIndex,
            tempoMap: tempoMap ?? ScoreTempoMap(performanceEvents: []),
            pauseTicks: Set(annotations.filter { $0.kind == .pause }.map(\.tick)),
            profile: interpretationProfile, approximations: &approximations)

        let controllers = pedalTimeline?.controllerChanges().map(controllerEvent) ?? []
        let usesPianoOwnership = interpretationProfile.id == ScorePhysicalKeyPlan.r1PhysicalOwnershipID
        let physicalKeyPlan = includePhysicalKeyOwnership && usesPianoOwnership
            ? makePhysicalKeyPlan(events: events, notes: notes, timingByNoteIndex: timingByNoteIndex,
                handAssignments: handAssignments, tempoMap: tempoMap ?? ScoreTempoMap(performanceEvents: []),
                controllers: controllers, pauseTicks: Set(annotations.filter { $0.kind == .pause }.map(\.tick)),
                profile: interpretationProfile) : nil
        return ScorePerformancePlan(
            id: ScorePerformancePlanID(rawValue: [
                sourceIdentity.songID.uuidString.lowercased(),
                sourceIdentity.scoreRevision,
                sourceIdentity.logicalInstrumentID,
                order.applied.rawValue,
                usesPianoOwnership && !includePhysicalKeyOwnership ? "r1-piano-audition-v1" : interpretationProfile.id,
            ].joined(separator: "|")),
            sourceScoreIdentity: sourceIdentity,
            order: ScorePerformanceOrderSelection(musicXMLOrder: order),
            resolution: ScorePerformanceTickResolution(ticksPerQuarter: ScoreTimebase.ticksPerQuarter),
            noteEvents: events,
            tempoEvents: tempoMap?.performanceEvents() ?? [],
            controllerEvents: controllers,
            annotations: annotations,
            approximations: approximations,
            physicalKeyPlan: physicalKeyPlan
        )
    }
}

extension ScorePerformanceOrderSelection {
    init(musicXMLOrder order: MusicXMLOrderSelection) {
        let requested: ScorePerformanceOrder = switch order.requested {
        case .written: .written
        case .performed: .performed
        }
        let applied: ScorePerformanceOrder = switch order.applied {
        case .written: .written
        case .performed: .performed
        }
        self.init(requested: requested, applied: applied, approximationReason: order.approximationReason)
    }
}

private extension ScorePerformanceNoteEvent {
    var isDoubleTremoloAttack: Bool {
        purpose == .tremolo && contributingPerformedNoteIDs.count > 1
    }
}

private extension ScorePerformancePlanBuilder {

    func makePhysicalKeyPlan(
        events: [ScorePerformanceNoteEvent], notes: [MusicXMLNoteEvent],
        timingByNoteIndex: [Int: ScoreTimingEntry],
        handAssignments: [ScoreSourceNoteID: ScoreHandAssignment],
        tempoMap: ScoreTempoMap, controllers: [ScorePerformanceControllerEvent],
        pauseTicks: Set<Int>, profile: MusicXMLInterpretationProfile
    ) -> ScorePhysicalKeyPlan {
        let sourceIndexByID = Dictionary(grouping: notes.indices, by: { notes[$0].performedID.map(MusicXMLCoreMapping.noteOccurrence) })
            .compactMapValues { $0.count == 1 ? $0[0] : nil }
        let sourceIndices = events.map { event in
            event.contributingPerformedNoteIDs.compactMap { sourceIndexByID[$0] }
        }
        // A tremolo span explains the attack, but only its sounding member plays this key.
        // Ties still impose constraints from every contributing segment.
        let playingSources = events.indices.map { index in
            let event = events[index]
            return event.isDoubleTremoloAttack
                ? [sourceIndexByID[event.performedNoteID]].compactMap { $0 }
                : sourceIndices[index]
        }
        var issues: [ScorePerformanceApproximation] = []
        func reject(_ reason: String, _ index: Int) {
            issues.append(.init(scope: .note, eventIdentity: events[index].id.description, reason: reason))
        }
        let resolvedHands = events.map { ScorePhysicalKeyPlan.resolvedHandAssignment(for: $0) }
        func sourceHandsAgree(_ indices: [Int], with hand: ScoreHand) -> Bool {
            let incompatible = indices.contains { sourceIndex in
                guard let id = notes[sourceIndex].sourceID.map(MusicXMLCoreMapping.noteID), let assignment = handAssignments[id],
                      assignment.hand != .unknown,
                      [ScoreHandAssignmentProvenance.score, .user, .teacher].contains(assignment.provenance)
                else { return false }
                return assignment.hand != hand
            }
            return !incompatible && ScorePhysicalKeyPlan.fingeringsAreCompatible(
                indices.flatMap { notes[$0].soundingFingerings.map(MusicXMLCoreMapping.fingering) }, with: hand)
        }
        func ordinarySource(_ index: Int, permitsRelease: Bool) -> Bool {
            let note = notes[index]
            guard note.isSoundingNote, !note.isGrace, note.articulations.isEmpty, note.soundingPerformanceNotations.isEmpty,
                  note.soundingArpeggiates.isEmpty, note.attackTicks == nil || note.attackTicks == 0,
                  let timing = timingByNoteIndex[index],
                  timing.releasePolicy == .writtenDuration || timing.releasePolicy == .slurLegato
                    || (permitsRelease && timing.releasePolicy == .performanceOffsets)
            else { return false }
            return permitsRelease || note.releaseTicks == nil
        }
        let completeTies = events.indices.map { index in
            let indices = sourceIndices[index]
            let categories = indices.map { tieCategory(for: notes[$0]) }
            return events[index].purpose == .source && indices.count == events[index].contributingPerformedNoteIDs.count
                && categories.count > 1 && categories.first == .start && categories.last == .end
                && categories.dropFirst().dropLast().allSatisfy { $0 == .middle }
                && indices.allSatisfy { ordinarySource($0, permitsRelease: false) }
                && zip(indices, indices.dropFirst()).allSatisfy {
                    timingByNoteIndex[$0.0]?.writtenOffTick == timingByNoteIndex[$0.1]?.writtenOnTick
                }
        }
        let independent = events.indices.map { index in
            let indices = sourceIndices[index]
            return events[index].purpose == .source && indices.count == 1
                && events[index].contributingPerformedNoteIDs.count == 1
                && tieCategory(for: notes[indices[0]]) == .normal
                && ordinarySource(indices[0], permitsRelease: true)
        }
        for index in events.indices {
            let sources = sourceIndices[index]
            if sources.count != events[index].contributingPerformedNoteIDs.count || playingSources[index].isEmpty {
                reject("physical-key-source-identity-ambiguous", index)
            }
            // The logical event retains only its first tie segment's fingering facts.
            // An extra continuation constraint must not be silently dropped or invented in the physical table.
            if Set(playingSources[index].flatMap { notes[$0].soundingFingerings.map(MusicXMLCoreMapping.fingering) }) != Set(events[index].fingerings) {
                reject("physical-key-continuation-fingering-unrepresented", index)
            }
            if sources.contains(where: {
                notes[$0].startsTie && notes[$0].releaseTicks != nil
                    && timingByNoteIndex[$0]?.provenance.contains(.performanceOffset) == true
            }) {
                reject("physical-key-tie-start-release-conflict", index)
            }
            guard let hand = resolvedHands[index] else {
                reject("physical-key-hand-or-fingering-unresolved", index)
                continue
            }
            if !sourceHandsAgree(playingSources[index], with: hand.hand) {
                reject("physical-key-source-hand-or-fingering-conflict", index)
            }
        }

        let byKey = Dictionary(grouping: events.indices, by: { events[$0].midiNote })
        var attackMembers: [Int: [Int]] = [:]
        for sameKey in byKey.values {
            for group in Dictionary(grouping: sameKey, by: { events[$0].performedOnTick }).values {
                let members = group.sorted {
                    events[$0].velocity == events[$1].velocity
                        ? events[$0].id.description < events[$1].id.description
                        : events[$0].velocity > events[$1].velocity
                }
                attackMembers[members[0]] = members
            }
        }
        let attackIndices = attackMembers.keys.sorted { eventOrder(events[$0], events[$1]) }
        var releases = events.map(\.performedOffTick)
        var handSources = Array(events.indices)
        for index in attackIndices {
            let members = attackMembers[index]!
            releases[index] = members.map { events[$0].performedOffTick }.max()!
            let sources = members.flatMap { playingSources[$0] }
            let candidates = members.sorted { left, right in
                let explicit: (Int) -> Bool = {
                    resolvedHands[$0].map { [.score, .user, .teacher].contains($0.provenance) } ?? false
                }
                if explicit(left) != explicit(right) { return explicit(left) }
                return members.firstIndex(of: left)! < members.firstIndex(of: right)!
            }
            if let source = candidates.first(where: {
                resolvedHands[$0].map { sourceHandsAgree(sources, with: $0.hand) } ?? false
            }) {
                handSources[index] = source
            } else {
                reject("physical-key-unison-hand-or-fingering-conflict", index)
            }
        }
        var rearmTargets = Array<ScorePerformanceNoteEventID?>(repeating: nil, count: events.count)
        func releaseForNextAttack(_ previous: Int, _ next: Int) -> Bool {
            guard !pauseTicks.contains(where: {
                events[previous].performedOnTick < $0 && $0 <= events[next].performedOnTick
            }), let release = rearmReleaseTick(after: events[previous].performedOnTick,
                before: events[next].performedOnTick, tempoMap: tempoMap, profile: profile) else {
                reject("physical-key-rearm-timing-unsupported", previous)
                return false
            }
            guard ScorePhysicalKeyPlan.pedalCoversRearm(from: release, to: events[next].performedOnTick,
                events: controllers) else {
                reject("physical-key-rearm-sustain-uncovered", previous)
                return false
            }
            releases[previous] = release
            rearmTargets[previous] = events[next].id
            return true
        }
        for midi in byKey.keys.sorted() {
            let ordered = byKey[midi]!.filter { attackMembers[$0] != nil }
                .sorted { eventOrder(events[$0], events[$1]) }
            for position in ordered.indices.dropFirst() {
                let index = ordered[position], previous = ordered[position - 1]
                let next = events[index], members = attackMembers[index]!
                let active = byKey[midi]!.filter {
                    events[$0].performedOnTick < next.performedOnTick
                        && events[$0].performedOffTick > next.performedOnTick
                }
                if active.isEmpty {
                    // A retained owner's final carrier may meet another independent attack exactly.
                    // Preserve the logical end; only its physical rearm is represented under CC64.
                    let owner = handSources[previous]
                    if !attackMembers[previous]!.contains(owner) && releases[previous] == next.performedOnTick {
                        if completeTies[owner] && members.allSatisfy({ independent[$0] }) {
                            _ = releaseForNextAttack(previous, index)
                        } else {
                            reject("physical-key-retained-tail-rearm-unsupported", previous)
                        }
                    }
                    continue
                }
                guard active.count == 1, let owner = active.first, completeTies[owner],
                      members.allSatisfy({ independent[$0] && events[$0].performedOffTick <= events[owner].performedOffTick }),
                      handSources[previous] == owner
                        || (attackMembers[previous]!.contains(owner)
                            && resolvedHands[handSources[previous]]?.hand == resolvedHands[owner]?.hand) else {
                    reject("physical-key-overlapping-logical-owners-unsupported", index)
                    continue
                }
                guard let hand = resolvedHands[owner],
                      sourceHandsAgree(playingSources[owner] + members.flatMap { playingSources[$0] }, with: hand.hand) else {
                    reject("physical-key-owner-hand-or-fingering-conflict", index)
                    continue
                }
                guard releaseForNextAttack(previous, index) else { continue }
                handSources[index] = owner
                releases[index] = events[owner].performedOffTick
            }
        }

        let strokes = attackIndices.map { index in
            let attack = events[index], source = events[handSources[index]]
            let members = attackMembers[index]!
            let owners = (byKey[attack.midiNote] ?? []).compactMap { owner -> ScorePhysicalKeyOwner? in
                let start = max(attack.performedOnTick, events[owner].performedOnTick)
                let end = min(releases[index], events[owner].performedOffTick)
                return start < end ? .init(noteEventID: events[owner].id, startTick: start, endTick: end) : nil
            }
            let ownerIDs = Set(owners.map(\.noteEventID))
            let fingerings = events.filter { ownerIDs.contains($0.id) }.flatMap(\.fingerings)
                .reduce(into: [ScoreFingering]()) { if !$0.contains($1) { $0.append($1) } }
            var provenance = attack.timingProvenance + [
                ScorePerformanceProvenance(kind: .interpretationProfile, sourceIdentity: source.id.description,
                    detail: (members.contains(handSources[index]) ? "physical-key-stroke:" : "retained-key-owner:") + profile.id)
            ]
            if members.count > 1 {
                provenance.append(.init(kind: .interpretationProfile, sourceIdentity: attack.id.description,
                    detail: "shared-unison-attack:\(profile.id);velocity=maximum-source"))
            }
            if let next = rearmTargets[index] {
                provenance.append(.init(kind: .interpretationProfile, sourceIdentity: next.description,
                    detail: "piano-physical-rearm:\(profile.id);physicalReleaseTick=\(releases[index]);preferredGapSeconds=\(profile.repeatedKeyRearmSeconds ?? 0);maximumIOIFraction=\(profile.maximumRepeatedKeyRearmFraction)"))
            }
            return ScorePhysicalKeyStroke(id: attack.id,
                attackEventIDs: members.map { events[$0].id }.sorted { $0.description < $1.description },
                midiNote: attack.midiNote, velocity: attack.velocity,
                onTick: attack.performedOnTick, physicalReleaseTick: releases[index], owners: owners,
                handAssignment: resolvedHands[handSources[index]] ?? .unknown, handSourceEventID: source.id,
                fingerings: fingerings, rearmForEventID: rearmTargets[index], provenance: provenance)
        }
        return ScorePhysicalKeyPlan(interpretationProfileID: profile.id, strokes: strokes, issues: issues)
    }

    func rearmReleaseTick(after onsetTick: Int, before nextOnsetTick: Int,
                          tempoMap: ScoreTempoMap, profile: MusicXMLInterpretationProfile) -> Int? {
        guard let preferredGap = profile.repeatedKeyRearmSeconds, preferredGap > 0,
              nextOnsetTick > onsetTick else { return nil }
        let onsetSeconds = tempoMap.timeSeconds(atTick: onsetTick)
        let nextSeconds = tempoMap.timeSeconds(atTick: nextOnsetTick)
        let gap = min(preferredGap, (nextSeconds - onsetSeconds) * profile.maximumRepeatedKeyRearmFraction)
        let targetSeconds = nextSeconds - gap
        var lower = onsetTick + 1, upper = nextOnsetTick - 1
        guard gap.isFinite, gap > 0, lower <= upper,
              tempoMap.timeSeconds(atTick: lower) <= targetSeconds else { return nil }
        // Canonical ticks and the actual tempo ramp define the gap; round release earlier.
        while lower < upper {
            let midpoint = lower + (upper - lower + 1) / 2
            if tempoMap.timeSeconds(atTick: midpoint) <= targetSeconds { lower = midpoint }
            else { upper = midpoint - 1 }
        }
        return lower
    }

    func applyR1Rearticulation(
        events: inout [ScorePerformanceNoteEvent],
        notes: [MusicXMLNoteEvent],
        timingByNoteIndex: [Int: ScoreTimingEntry],
        tempoMap: ScoreTempoMap,
        pauseTicks: Set<Int>,
        profile: MusicXMLInterpretationProfile,
        approximations: inout [ScorePerformanceApproximation]
    ) {
        guard let preferredGap = profile.repeatedKeyRearmSeconds else { return }
        let sourceIndexByIdentity = Dictionary(grouping: notes.indices, by: { notes[$0].performedID.map(MusicXMLCoreMapping.noteOccurrence) })
            .compactMapValues { indices in indices.count == 1 ? indices[0] : nil }
        var eligible: [ScoreNoteOccurrenceID: TieCategory] = [:]
        var tremoloSources = Set<ScoreNoteOccurrenceID>()
        for (identity, index) in sourceIndexByIdentity {
            guard let identity else { continue }
            let note = notes[index]
            guard note.isSoundingNote, !note.isGrace, note.articulations.isEmpty, note.releaseTicks == nil,
                  let releasePolicy = timingByNoteIndex[index]?.releasePolicy,
                  releasePolicy == .writtenDuration || releasePolicy == .slurLegato else { continue }
            let notations = note.soundingPerformanceNotations
            let category = tieCategory(for: note)
            if notations.isEmpty { eligible[identity] = category }
            guard category == .normal, releasePolicy == .writtenDuration, note.attackTicks ?? 0 == 0,
                  note.soundingArpeggiates.isEmpty, note.soundingSlurs.isEmpty,
                  notations.allSatisfy(\.isDoubleTremoloEndpoint) else { continue }
            tremoloSources.insert(identity)
            // An unpaired endpoint keeps its ordinary source attack and diagnostic.
            if !notations.isEmpty { eligible[identity] = .normal }
        }
        let byKey = Dictionary(grouping: events.indices, by: { events[$0].midiNote })
        for midi in byKey.keys.sorted() {
            let groups = Dictionary(grouping: byKey[midi]!, by: { events[$0].performedOnTick })
                .values.map { $0.sorted { eventOrder(events[$0], events[$1]) } }
                .sorted { events[$0[0]].performedOnTick < events[$1[0]].performedOnTick }
            var priorMaximumOff = Int.min
            for (beforeIndices, nextIndices) in zip(groups, groups.dropFirst()) {
                let before = events[beforeIndices[0]], next = events[nextIndices[0]]
                let hasEarlierOverlap = priorMaximumOff > before.performedOnTick
                defer {
                    priorMaximumOff = max(priorMaximumOff,
                        beforeIndices.map { events[$0].performedOffTick }.max()!)
                }
                // A same-key unison is one attack. Only notes ending at this transition
                // may use the existing editorial rearticulation; continuing owners stay intact.
                guard !hasEarlierOverlap,
                      beforeIndices.map({ events[$0].performedOffTick }).max() == next.performedOnTick,
                      !pauseTicks.contains(where: { before.performedOnTick < $0 && $0 <= next.performedOnTick })
                else { continue }
                let independentNext = nextIndices.allSatisfy { index in
                    let event = events[index]
                    return event.purpose != .source || event.contributingPerformedNoteIDs.first
                        .flatMap { sourceIndexByIdentity[$0] }.map { !notes[$0].stopsTie } == true
                }
                func mayRearticulate(_ index: Int) -> Bool {
                    let event = events[index]
                    if event.isDoubleTremoloAttack {
                        return independentNext && tremoloSources.contains(event.performedNoteID)
                    }
                    let categories = event.contributingPerformedNoteIDs.compactMap { eligible[$0] }
                    let completeTie = categories.count > 1 && categories.first == .start && categories.last == .end
                        && categories.dropFirst().dropLast().allSatisfy { $0 == .middle }
                    return event.purpose == .source
                        && categories.count == event.contributingPerformedNoteIDs.count
                        && ((categories.count == 1 && categories.first == .normal) || (completeTie && independentNext))
                }
                let ending = beforeIndices.filter { events[$0].performedOffTick == next.performedOnTick }
                guard ending.allSatisfy(mayRearticulate) else { continue }
                guard let lower = rearmReleaseTick(after: before.performedOnTick, before: next.performedOnTick,
                    tempoMap: tempoMap, profile: profile) else {
                    approximations += ending.map {
                        .init(scope: .note, eventIdentity: events[$0].id.description,
                            reason: "r1-rearticulation-insufficient-tick-resolution")
                    }
                    continue
                }
                let affected = beforeIndices.filter { events[$0].performedOffTick > lower }
                guard affected.allSatisfy(mayRearticulate) else { continue }
                for index in affected {
                    let event = events[index]
                    let provenance = ScorePerformanceProvenance(kind: .interpretationProfile,
                        sourceIdentity: next.id.description,
                        detail: "piano-rearticulation:\(profile.id);originalOffTick=\(event.performedOffTick);performedOffTick=\(lower);preferredGapSeconds=\(preferredGap);maximumIOIFraction=\(profile.maximumRepeatedKeyRearmFraction)")
                    events[index] = ScorePerformanceNoteEvent(
                        id: event.id, sourceNoteID: event.sourceNoteID, performedNoteID: event.performedNoteID,
                        contributingSourceNoteIDs: event.contributingSourceNoteIDs,
                        contributingPerformedNoteIDs: event.contributingPerformedNoteIDs, purpose: event.purpose,
                        writtenOnTick: event.writtenOnTick, writtenOffTick: event.writtenOffTick,
                        performedOnTick: event.performedOnTick, performedOffTick: lower,
                        writtenPitch: event.writtenPitch, midiNote: event.midiNote,
                        velocityResolution: event.velocityResolution, staff: event.staff, voice: event.voice,
                        handAssignment: event.handAssignment, fingerings: event.fingerings,
                        timingProvenance: event.timingProvenance + [provenance]
                    )
                }
            }
        }
    }

    enum TieKey: Hashable {
        case lane(partID: String, midiNote: Int, staff: Int, voice: Int)
        case writtenLink(MusicXMLNoteID)
    }

    func crossLaneTieRoutes(in notes: [MusicXMLNoteEvent])
        -> (predecessors: [MusicXMLNoteID: MusicXMLNoteID], origins: Set<MusicXMLNoteID>) {
        // Pair written endpoints before filtering playback eligibility. A cue or a local
        // written tie may be the intended endpoint, not a reason to route to another voice.
        let candidates = notes.filter { $0.ties.contains { $0.sourceElement == .notation } }
        let source = Dictionary(grouping: candidates, by: \.sourceID).compactMapValues { $0.count == 1 ? $0.first : nil }
        let links = MusicXMLCurvePairing(notes: candidates).spans.compactMap {
            span -> (start: MusicXMLNoteID, stop: MusicXMLNoteID)? in
            guard span.kind == .tie, span.endpoints.count == 2,
                  let start = span.endpoints.first, let stop = span.endpoints.last,
                  start.role == .start, stop.role == .stop, start.sourceNoteID != stop.sourceNoteID,
                  !start.isEditorialReference, !stop.isEditorialReference
            else { return nil }
            return (start.sourceNoteID, stop.sourceNoteID)
        }
        let byStart = Dictionary(grouping: links, by: \.start)
        let byStop = Dictionary(grouping: links, by: \.stop)
        func authorizesSound(_ note: MusicXMLNoteEvent, role: MusicXMLPlaybackCurveRole) -> Bool {
            note.isSoundingNote && !note.isGrace && !note.soundingTies.contains(where: \.hasTimeOnly)
                && note.soundingTies.contains { $0.sourceElement == .sound && $0.playbackRole == role }
        }
        let crossLane = links.filter { link in
            guard byStart[link.start]?.count == 1, byStop[link.stop]?.count == 1,
                  let left = source[link.start], let right = source[link.stop],
                  authorizesSound(left, role: .start), authorizesSound(right, role: .stop)
            else { return false }
            return (left.staff ?? 1) != (right.staff ?? 1) || (left.voice ?? 1) != (right.voice ?? 1)
        }
        return (Dictionary(uniqueKeysWithValues: crossLane.map { ($0.stop, $0.start) }), Set(crossLane.map(\.start)))
    }

    enum TieCategory {
        case start
        case middle
        case end
        case normal
    }

    func makeSourceEvent(
        note: MusicXMLNoteEvent,
        sourceNoteID: ScoreSourceNoteID,
        performedNoteID: ScoreNoteOccurrenceID,
        midiNote: Int,
        timing: ScoreTimingEntry,
        velocityResolver: MusicXMLVelocityResolver,
        handAssignments: [ScoreSourceNoteID: ScoreHandAssignment]
    ) -> ScorePerformanceNoteEvent {
        ScorePerformanceNoteEvent(
            id: ScorePerformanceNoteEventID(performedNoteID: performedNoteID, generatedOrdinal: nil),
            sourceNoteID: sourceNoteID,
            performedNoteID: performedNoteID,
            contributingSourceNoteIDs: [sourceNoteID],
            contributingPerformedNoteIDs: [performedNoteID],
            purpose: .source,
            writtenOnTick: timing.writtenOnTick,
            writtenOffTick: timing.writtenOffTick,
            performedOnTick: timing.performedOnTick,
            performedOffTick: timing.performedOffTick,
            writtenPitch: note.writtenPitch.flatMap(MusicXMLCoreMapping.pitch),
            midiNote: midiNote,
            velocityResolution: velocityResolution(velocityResolver.resolution(for: note)),
            staff: note.staff ?? 1,
            voice: note.voice ?? 1,
            handAssignment: handAssignments[sourceNoteID] ?? .unknown,
            fingerings: note.soundingFingerings.map(MusicXMLCoreMapping.fingering),
            timingProvenance: timing.provenance.map(provenance)
        )
    }

    func generatedEvents(
        from generatedNotes: [ScoreGeneratedNoteEvent],
        notes: [MusicXMLNoteEvent],
        memberPartIDs: Set<String>,
        timingByNoteIndex: [Int: ScoreTimingEntry],
        velocityResolver: MusicXMLVelocityResolver,
        handAssignments: [ScoreSourceNoteID: ScoreHandAssignment],
        approximations: inout [ScorePerformanceApproximation]
    ) -> [ScorePerformanceNoteEvent] {
        let ordered = generatedNotes.sorted { lhs, rhs in
            if lhs.onTick != rhs.onTick { return lhs.onTick < rhs.onTick }
            if lhs.midiNote != rhs.midiNote { return lhs.midiNote < rhs.midiNote }
            let lhsSource = lhs.sourceNoteIndices.first ?? Int.max
            let rhsSource = rhs.sourceNoteIndices.first ?? Int.max
            if lhsSource != rhsSource { return lhsSource < rhsSource }
            return lhs.ordinal < rhs.ordinal
        }
        var nextOrdinalByPerformedNoteID: [ScoreNoteOccurrenceID: Int] = [:]
        var output: [ScorePerformanceNoteEvent] = []

        for generated in ordered {
            let validIndices = generated.sourceNoteIndices.filter {
                notes.indices.contains($0) && memberPartIDs.contains(notes[$0].partID)
            }
            guard let primaryIndex = validIndices.first,
                  let primarySourceID = notes[primaryIndex].sourceID.map(MusicXMLCoreMapping.noteID),
                  let primaryPerformedID = notes[primaryIndex].performedID.map(MusicXMLCoreMapping.noteOccurrence)
            else {
                approximations.append(ScorePerformanceApproximation(
                    scope: .note,
                    eventIdentity: generated.sourceNotationID?.description,
                    reason: "generated-note-missing-source-identity"
                ))
                continue
            }
            let sourceNoteIDs = validIndices.compactMap { notes[$0].sourceID.map(MusicXMLCoreMapping.noteID) }
            let performedNoteIDs = validIndices.compactMap { notes[$0].performedID.map(MusicXMLCoreMapping.noteOccurrence) }
            let timings = validIndices.compactMap { timingByNoteIndex[$0] }
            let generatedOrdinal = nextOrdinalByPerformedNoteID[primaryPerformedID, default: 0]
            nextOrdinalByPerformedNoteID[primaryPerformedID] = generatedOrdinal + 1
            let primaryNote = notes[primaryIndex]

            output.append(ScorePerformanceNoteEvent(
                id: ScorePerformanceNoteEventID(
                    performedNoteID: primaryPerformedID,
                    generatedOrdinal: generatedOrdinal
                ),
                sourceNoteID: primarySourceID,
                performedNoteID: primaryPerformedID,
                contributingSourceNoteIDs: sourceNoteIDs,
                contributingPerformedNoteIDs: performedNoteIDs,
                purpose: purpose(generated.purpose),
                writtenOnTick: timings.map(\.writtenOnTick).min() ?? primaryNote.tick,
                writtenOffTick: timings.map(\.writtenOffTick).max()
                    ?? (primaryNote.tick + max(0, primaryNote.durationTicks)),
                performedOnTick: generated.onTick,
                performedOffTick: max(generated.onTick, generated.offTick),
                writtenPitch: primaryNote.writtenPitch.flatMap(MusicXMLCoreMapping.pitch),
                midiNote: generated.midiNote,
                velocityResolution: velocityResolution(velocityResolver.resolution(for: primaryNote)),
                staff: primaryNote.staff ?? 1,
                voice: primaryNote.voice ?? 1,
                handAssignment: handAssignments[primarySourceID] ?? .unknown,
                fingerings: primaryNote.soundingFingerings.map(MusicXMLCoreMapping.fingering),
                timingProvenance: [ScorePerformanceProvenance(
                    kind: .performanceNotation,
                    sourceIdentity: generated.sourceNotationID?.description,
                    detail: "\(generated.notationKind.rawValue):\(generated.interpretationProfileID)"
                )]
            ))
        }
        return output
    }

    func planApproximations(
        sourceIdentity: ScorePerformanceSourceIdentity,
        order: MusicXMLOrderSelection,
        logicalInstrument: MusicXMLLogicalInstrument,
        timingSchedule: ScoreTimingSchedule
    ) -> [ScorePerformanceApproximation] {
        var output: [ScorePerformanceApproximation] = []
        if sourceIdentity.logicalInstrumentID != logicalInstrument.id {
            output.append(ScorePerformanceApproximation(
                scope: .plan,
                eventIdentity: logicalInstrument.id,
                reason: "source-logical-instrument-mismatch"
            ))
        }
        if let reason = order.approximationReason {
            output.append(ScorePerformanceApproximation(
                scope: .plan,
                eventIdentity: nil,
                reason: reason
            ))
        }
        for resolution in timingSchedule.notationResolutions {
            guard case let .unsupported(reason) = resolution.status else { continue }
            output.append(ScorePerformanceApproximation(
                scope: .note,
                eventIdentity: resolution.sourceNotationID?.description,
                reason: reason
            ))
        }
        return output
    }

    func performanceAnnotations(
        notes: [MusicXMLNoteEvent],
        noteEvents: [ScorePerformanceNoteEvent],
        timingSchedule: ScoreTimingSchedule,
        tempoAnnotations: [MusicXMLTempoWordAnnotation],
        fermataTimeline: MusicXMLFermataTimeline?
    ) -> [ScorePerformanceAnnotation] {
        var output = timingSchedule.directives.map { directive in
            let matchingEvent = directive.sourceNotationID.flatMap { notationID in
                noteEvents.first {
                    $0.contributingSourceNoteIDs.contains(notationID.sourceNoteID)
                        && $0.performedOffTick == directive.tick
                }
            }
            return ScorePerformanceAnnotation(
                sourceDirectionID: nil,
                performedOccurrenceIndex: matchingEvent?.performedNoteID.occurrenceIndex ?? 0,
                tick: directive.tick,
                durationTicks: directive.durationTicks,
                kind: .pause,
                text: directive.kind.rawValue,
                provenance: [ScorePerformanceProvenance(
                    kind: .performanceNotation,
                    sourceIdentity: directive.sourceNotationID?.description,
                    detail: directive.interpretationProfileID
                )]
            )
        }
        output.append(contentsOf: tempoAnnotations.map { annotation in
            ScorePerformanceAnnotation(
                sourceDirectionID: annotation.sourceID,
                performedOccurrenceIndex: annotation.performedOccurrenceIndex,
                tick: annotation.tick,
                durationTicks: nil,
                kind: .tempoWord,
                text: annotation.text,
                provenance: [tempoAnnotationProvenance(annotation)]
            )
        })
        output.append(contentsOf: phraseAnnotations(notes: notes, noteEvents: noteEvents))
        output.append(contentsOf: fermataAnnotations(
            noteEvents: noteEvents,
            fermataTimeline: fermataTimeline
        ))
        return output.sorted(by: annotationOrder)
    }

    func phraseAnnotations(
        notes: [MusicXMLNoteEvent],
        noteEvents: [ScorePerformanceNoteEvent]
    ) -> [ScorePerformanceAnnotation] {
        var firstEventIndexByPerformedID: [ScoreNoteOccurrenceID: Int]?
        return notes.flatMap { note -> [ScorePerformanceAnnotation] in
            let breathMarks = note.soundingPerformanceNotations.filter { $0.kind == .breathMark }
            guard !breathMarks.isEmpty,
                  let performedID = note.performedID.map(MusicXMLCoreMapping.noteOccurrence) else {
                return []
            }
            if firstEventIndexByPerformedID == nil {
                var indices: [ScoreNoteOccurrenceID: Int] = [:]
                for eventIndex in noteEvents.indices {
                    for id in noteEvents[eventIndex].contributingPerformedNoteIDs where indices[id] == nil {
                        indices[id] = eventIndex
                    }
                }
                firstEventIndexByPerformedID = indices
            }
            guard let eventIndex = firstEventIndexByPerformedID?[performedID] else { return [] }
            let tick = noteEvents[eventIndex].performedOffTick
            return breathMarks.map { notation in
                ScorePerformanceAnnotation(
                    sourceDirectionID: nil,
                    performedOccurrenceIndex: note.performedOccurrenceIndex,
                    tick: tick,
                    durationTicks: nil,
                    kind: .phrase,
                    text: notation.textToken,
                    provenance: [ScorePerformanceProvenance(
                        kind: .performanceNotation,
                        sourceIdentity: notation.sourceID?.description,
                        detail: notation.kind.rawValue
                    )]
                )
            }
        }
    }

    func fermataAnnotations(
        noteEvents: [ScorePerformanceNoteEvent],
        fermataTimeline: MusicXMLFermataTimeline?
    ) -> [ScorePerformanceAnnotation] {
        guard let fermataTimeline else { return [] }
        return fermataTimeline.holds.map { hold in
            let matchingPerformedIDs = Set(hold.contributingPerformedNoteIDs)
            let holdTick = noteEvents
                .filter { event in
                    event.contributingPerformedNoteIDs.contains { matchingPerformedIDs.contains($0) }
                }
                .map(\.performedOffTick)
                .max() ?? hold.tick
            return ScorePerformanceAnnotation(
                sourceDirectionID: hold.sourceDirectionID,
                performedOccurrenceIndex: hold.performedOccurrenceIndex,
                tick: holdTick,
                durationTicks: hold.extraTicks,
                kind: .pause,
                text: "fermata",
                provenance: hold.provenanceSourceIdentities.map { sourceIdentity in
                    ScorePerformanceProvenance(
                        kind: .interpretationProfile,
                        sourceIdentity: sourceIdentity,
                        detail: fermataTimeline.interpretationProfileID
                    )
                }
            )
        }
    }

    func mergingTie(
        _ event: ScorePerformanceNoteEvent,
        with continuation: ScorePerformanceNoteEvent
    ) -> ScorePerformanceNoteEvent {
        ScorePerformanceNoteEvent(
            id: event.id,
            sourceNoteID: event.sourceNoteID,
            performedNoteID: event.performedNoteID,
            contributingSourceNoteIDs: appendingUnique(
                event.contributingSourceNoteIDs,
                continuation.contributingSourceNoteIDs
            ),
            contributingPerformedNoteIDs: appendingUnique(
                event.contributingPerformedNoteIDs,
                continuation.contributingPerformedNoteIDs
            ),
            purpose: event.purpose,
            writtenOnTick: min(event.writtenOnTick, continuation.writtenOnTick),
            writtenOffTick: max(event.writtenOffTick, continuation.writtenOffTick),
            performedOnTick: min(event.performedOnTick, continuation.performedOnTick),
            performedOffTick: max(event.performedOffTick, continuation.performedOffTick),
            writtenPitch: event.writtenPitch,
            midiNote: event.midiNote,
            velocityResolution: event.velocityResolution,
            staff: event.staff,
            voice: event.voice,
            handAssignment: event.handAssignment,
            fingerings: event.fingerings,
            timingProvenance: appendingUnique(event.timingProvenance, continuation.timingProvenance)
        )
    }

    func tieCategory(for note: MusicXMLNoteEvent) -> TieCategory {
        if note.startsTie, note.stopsTie { return .middle }
        if note.startsTie { return .start }
        if note.stopsTie { return .end }
        return .normal
    }

    func noteOrder(
        _ lhsIndex: Int,
        _ rhsIndex: Int,
        notes: [MusicXMLNoteEvent],
        timing: [Int: ScoreTimingEntry]
    ) -> Bool {
        let lhsOnTick = timing[lhsIndex]?.performedOnTick ?? Int.max
        let rhsOnTick = timing[rhsIndex]?.performedOnTick ?? Int.max
        if lhsOnTick != rhsOnTick { return lhsOnTick < rhsOnTick }
        let lhs = notes[lhsIndex]
        let rhs = notes[rhsIndex]
        if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
        if (lhs.staff ?? 1) != (rhs.staff ?? 1) { return (lhs.staff ?? 1) < (rhs.staff ?? 1) }
        if (lhs.voice ?? 1) != (rhs.voice ?? 1) { return (lhs.voice ?? 1) < (rhs.voice ?? 1) }
        return (lhs.sourceID?.description ?? "") < (rhs.sourceID?.description ?? "")
    }

    func eventOrder(_ lhs: ScorePerformanceNoteEvent, _ rhs: ScorePerformanceNoteEvent) -> Bool {
        if lhs.performedOnTick != rhs.performedOnTick { return lhs.performedOnTick < rhs.performedOnTick }
        if lhs.midiNote != rhs.midiNote { return lhs.midiNote < rhs.midiNote }
        if lhs.staff != rhs.staff { return lhs.staff < rhs.staff }
        if lhs.voice != rhs.voice { return lhs.voice < rhs.voice }
        return lhs.id.description < rhs.id.description
    }

    func velocityResolution(_ resolution: MusicXMLVelocityResolution) -> ScorePerformanceVelocityResolution {
        ScorePerformanceVelocityResolution(
            baseVelocity: resolution.baseVelocity,
            curveVelocity: resolution.curveVelocity,
            articulationDelta: resolution.articulationDelta,
            unclampedVelocity: resolution.unclampedVelocity,
            velocity: resolution.velocity,
            usesGenericDynamicBaseline: resolution.usesGenericDynamicBaseline
        )
    }

    func controllerEvent(_ event: MusicXMLPedalTimeline.ControllerChange) -> ScorePerformanceControllerEvent {
        ScorePerformanceControllerEvent(
            sourceDirectionID: event.sourceDirectionID,
            performedOccurrenceIndex: event.performedOccurrenceIndex,
            tick: event.tick,
            controllerNumber: event.controllerNumber,
            value: event.value,
            outputCapabilityRequirement: .continuousControlChange
        )
    }

    func tempoAnnotationProvenance(_ annotation: MusicXMLTempoWordAnnotation) -> ScorePerformanceProvenance {
        let detail: String
        let kind: ScorePerformanceProvenanceKind
        switch annotation.resolution {
        case .tempoRamp:
            kind = .score
            detail = "tempo-ramp"
        case .tempoEvent:
            kind = .score
            detail = "tempo-event"
        case .explicitEventAtMarker:
            kind = .score
            detail = "explicit-event-at-marker"
        case let .approximation(reason):
            kind = .approximation
            detail = reason
        }
        return ScorePerformanceProvenance(
            kind: kind,
            sourceIdentity: annotation.sourceID?.description,
            detail: detail
        )
    }

    func provenance(_ value: ScoreTimingProvenance) -> ScorePerformanceProvenance {
        switch value {
        case .score:
            ScorePerformanceProvenance(kind: .score, sourceIdentity: nil, detail: nil)
        case .performanceOffset:
            ScorePerformanceProvenance(kind: .performanceOffset, sourceIdentity: nil, detail: nil)
        case let .grace(kind):
            ScorePerformanceProvenance(kind: .grace, sourceIdentity: nil, detail: String(describing: kind))
        case let .arpeggio(numberToken, direction):
            ScorePerformanceProvenance(
                kind: .arpeggio,
                sourceIdentity: nil,
                detail: "number=\(numberToken),direction=\(direction.rawValue)"
            )
        case let .interpretationProfile(id):
            ScorePerformanceProvenance(kind: .interpretationProfile, sourceIdentity: nil, detail: id)
        case let .performanceNotation(kind, sourceID, profileID):
            ScorePerformanceProvenance(
                kind: .performanceNotation,
                sourceIdentity: sourceID?.description,
                detail: "\(kind.rawValue):\(profileID)"
            )
        case let .approximation(reason):
            ScorePerformanceProvenance(kind: .approximation, sourceIdentity: nil, detail: reason)
        }
    }

    func purpose(_ value: ScoreGeneratedNotePurpose) -> ScorePerformanceNotePurpose {
        switch value {
        case .ornament: .ornament
        case .tremolo: .tremolo
        case .glissando: .glissando
        }
    }

    func annotationOrder(_ lhs: ScorePerformanceAnnotation, _ rhs: ScorePerformanceAnnotation) -> Bool {
        if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
        if lhs.kind.rawValue != rhs.kind.rawValue { return lhs.kind.rawValue < rhs.kind.rawValue }
        if lhs.performedOccurrenceIndex != rhs.performedOccurrenceIndex {
            return lhs.performedOccurrenceIndex < rhs.performedOccurrenceIndex
        }
        let lhsSource = lhs.sourceDirectionID?.description ?? lhs.provenance.first?.sourceIdentity ?? ""
        let rhsSource = rhs.sourceDirectionID?.description ?? rhs.provenance.first?.sourceIdentity ?? ""
        if lhsSource != rhsSource { return lhsSource < rhsSource }
        return (lhs.text ?? "") < (rhs.text ?? "")
    }

    func unsupportedNote(_ note: MusicXMLNoteEvent, reason: String) -> ScorePerformanceApproximation {
        ScorePerformanceApproximation(
            scope: .note,
            eventIdentity: note.performedID?.description ?? note.sourceID?.description,
            reason: reason
        )
    }

    func appendingUnique<Value: Equatable>(_ lhs: [Value], _ rhs: [Value]) -> [Value] {
        rhs.reduce(into: lhs) { output, value in
            if output.contains(value) == false {
                output.append(value)
            }
        }
    }
}
