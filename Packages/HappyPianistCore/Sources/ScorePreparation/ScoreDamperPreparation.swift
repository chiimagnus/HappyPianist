import Foundation
import MusicCore
import MusicXML
import ScorePerformance

public extension ScorePerformancePreparation {
    func fingerDamperBridges(keyCenters: [Int: Double]) -> [String: PianoFingerDamperBridge] {
        let measures = scoreContext.preparedScore.measures.filter { $0.partID == scoreContext.structuralPartID }
            .map(MusicXMLCoreMapping.measure)
        return ScoreFingerDamperPreparation.bridges(plan: performancePlan, context: scoreContext, measures: measures,
                                                    keyCenters: keyCenters)
    }
}

public extension PreparedScorePerformance {
    /// Use the same score-derived bridges that ranked the frozen fingertips. The
    /// absolute playback offset is added once; the score and its CC remain unchanged.
    func coupledDamperEvents(bridges: [String: PianoFingerDamperBridge],
                             leadInSeconds: Double) -> [ScorePerformanceChannelEvent] {
        let plan = performancePlan
        guard let physical = plan.physicalKeyPlan, physical.planning?.configuration.couplesFingeringAndDamper == true
        else { return [] }
        let strokes = Dictionary(uniqueKeysWithValues: physical.strokes.map { ($0.id.description, $0) })
        return bridges.values.sorted { $0.window.lowerBound < $1.window.lowerBound }.flatMap {
            bridge -> [ScorePerformanceChannelEvent] in
            guard let from = strokes[bridge.from], let to = strokes[bridge.to],
                  let a = from.performance, let b = to.performance,
                  bridge.usesPedal(fromHand: from.handAssignment.hand, fromFinger: a.finger,
                                   toHand: to.handAssignment.hand, toFinger: b.finger)
            else { return [] }
            return bridge.events(leadInSeconds: leadInSeconds)
        }
    }
}

private enum ScoreFingerDamperPreparation {
    struct Entry {
        let note: PianoDamperForecast.Note
        let occurrence: String
        let scoreNote: ScorePerformanceNoteEvent?
    }

    static func bridges(plan: ScorePerformancePlan, context: PreparedScoreContext,
                        measures: [ScoreMeasureSpan], keyCenters: [Int: Double]) -> [String: PianoFingerDamperBridge] {
        guard let strokes = plan.physicalKeyPlan?.strokes,
              !plan.controllerEvents.contains(where: { [64, 66, 67].contains($0.controllerNumber) }),
              !context.sourceScore.pedalEvents.contains(where: {
                  context.logicalInstrument.memberPartIDs.contains($0.partID)
              }) else { return [:] }
        let tempo = ScoreTempoMap(performanceEvents: plan.tempoEvents)
        let timeline = ScorePerformanceTimeline.build(plan: plan, tempoMap: tempo, handSelection: .both)
        let schedule = ScorePerformanceTimeSchedule(timeline: timeline,
            tickToSeconds: tempo.timeSeconds(atTick:), startTick: 0)
        let contacts = PianoKeyContactTimeline(plan: plan, timeline: timeline, schedule: schedule)
        let detached: Set<MusicXMLArticulation> = [.staccato, .staccatissimo, .detachedLegato]
        let detachedIDs = Set(context.sourceScore.notes.compactMap { note -> ScoreSourceNoteID? in
            guard let sourceID = note.sourceID, !note.articulations.isDisjoint(with: detached) else { return nil }
            return MusicXMLCoreMapping.noteID(sourceID)
        })
        let logical = Dictionary(uniqueKeysWithValues: plan.noteEvents.map { ($0.id, $0) })
        let physical = Dictionary(uniqueKeysWithValues: strokes.map { ($0.id.description, $0) })
        let entries: [Entry] = contacts.contacts.compactMap { contact in
            guard let stroke = physical[contact.occurrenceID], let start = contact.onsetSeconds,
                  let end = contact.releaseSeconds else { return nil }
            let nextBeat = stroke.onTick.addingReportingOverflow(plan.resolution.ticksPerQuarter)
            guard !nextBeat.overflow else { return nil }
            let quarter = tempo.timeSeconds(atTick: nextBeat.partialValue) - tempo.timeSeconds(atTick: stroke.onTick)
            let detach = stroke.attackEventIDs.contains {
                guard let note = logical[$0] else { return true }
                return note.purpose != .source || detachedIDs.contains(note.sourceNoteID)
            }
            let single = stroke.attackEventIDs.count == 1 && stroke.owners.count == 1 && stroke.rearmForEventID == nil
            return .init(note: .init(midi: contact.midiNote, onset: start, release: end,
                                     quarterSeconds: quarter, isDetached: detach),
                         occurrence: contact.occurrenceID, scoreNote: single ? logical[stroke.id] : nil)
        }
        guard entries.count == strokes.count else { return [:] }
        func seconds(at tick: Int) -> Double {
            schedule.timeSeconds(atTick: tick, tickToSeconds: tempo.timeSeconds(atTick:))
        }
        let phraseBreaks = plan.annotations.filter { $0.kind == .phrase }.map { seconds(at: $0.tick) }
        let pauseStarts = schedule.orderedScheduledEvents.compactMap { item -> Double? in
            if case let .pauseSeconds(length) = item.event.kind { return item.timeSeconds - length }
            return nil
        }
        let jumps = zip(measures, measures.dropFirst()).compactMap { left, right -> Double? in
            guard right.sourceMeasureIndex > left.sourceMeasureIndex,
                  right.sourceMeasureIndex - left.sourceMeasureIndex == 1 else { return seconds(at: right.startTick) }
            return nil
        }
        let windows = PianoDamperForecast.windows(notes: entries.map(\.note),
            phraseBoundaries: phraseBreaks + pauseStarts + jumps)
        guard !windows.isEmpty else { return [:] }
        let voices = context.writtenPlanningVoices
        let attacks = Dictionary(grouping: entries, by: { $0.note.onset }).values.sorted {
            $0[0].note.onset < $1[0].note.onset
        }
        let timing = PianoMechanicalTiming.r1
        var best: [Int: (bridge: PianoFingerDamperBridge, centerSpeed: Double)] = [:]
        var index = 0
        for position in attacks.indices.dropLast() {
            let fromGroup = attacks[position], toGroup = attacks[position + 1]
            guard fromGroup.count == 1, toGroup.count == 1, let a = fromGroup.first, let b = toGroup.first,
                  position == 0 || a.note.onset - attacks[position - 1][0].note.onset > timing.attackSeconds,
                  position + 2 == attacks.count || attacks[position + 2][0].note.onset - b.note.onset > timing.attackSeconds,
                  let from = a.scoreNote, let to = b.scoreNote,
                  from.sourceNoteID.partID == to.sourceNoteID.partID, from.staff == to.staff,
                  let voice = voices[from.sourceNoteID], voice == voices[to.sourceNoteID],
                  from.writtenOffTick == to.writtenOnTick, // no written silence to erase
                  from.fingerings.isEmpty || to.fingerings.isEmpty,
                  a.note.midi != b.note.midi, !a.note.isDetached, !b.note.isDetached
            else { continue }
            let gap = b.note.onset - a.note.release
            // Leave full uncompromised release and attack envelopes, plus a positive relocation slot.
            let transferSeconds = gap - timing.attackSeconds - timing.releaseSeconds
            guard transferSeconds >= 0.012,
                  gap <= min(0.185, 0.37 * a.note.quarterSeconds) + 1e-9,
                  let fromX = keyCenters[a.note.midi], let toX = keyCenters[b.note.midi] else { continue }
            // 只限制是否为这个手势预测音响接续，不是手腕极限或真实路径。
            // 先保留原机械回程和下键，再在真正空档内估计同指横移。
            let centerSpeed = abs(toX - fromX) / transferSeconds
            guard centerSpeed <= 0.65 else { continue }
            while index < windows.count, windows[index].upperBound <= b.note.onset { index += 1 }
            guard index < windows.count else { break }
            let window = windows[index]
            guard window.lowerBound + 0.001 < a.note.release, window.upperBound > b.note.onset else { continue }
            if centerSpeed < (best[index]?.centerSpeed ?? .infinity) {
                best[index] = (.init(from: a.occurrence, to: b.occurrence, window: window), centerSpeed)
            }
        }
        // ponytail: 每窗只让机械余量最宽松的一条声部边拥有一次踩抬，不比较组合多条边。
        return Dictionary(uniqueKeysWithValues: best.values.map { ($0.bridge.to, $0.bridge) })
    }
}
