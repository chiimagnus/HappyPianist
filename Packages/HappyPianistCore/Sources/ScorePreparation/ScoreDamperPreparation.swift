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
        guard bridges.values.contains(where: { $0.authoredSupport == nil }) else { return [] }
        var selectedWindows = Set<ClosedRange<Double>>()
        let hands = Dictionary(grouping: physical.strokes, by: \.handAssignment.hand)
        for (hand, strokes) in hands {
            let attacks = Dictionary(grouping: strokes.filter { $0.performance != nil }, by: {
                $0.performance?.mechanicalGate.attackStart ?? 0
            }).sorted { $0.key < $1.key }
            for (previous, next) in zip(attacks, attacks.dropFirst()) {
                guard previous.value.count == 1, next.value.count == 1,
                      let from = previous.value.first, let to = next.value.first,
                      let a = from.performance, let b = to.performance,
                      from.midiNote != to.midiNote,
                      let bridge = bridges[to.id.description],
                      let window = bridge.activatedPrediction(
                        after: from.id.description, hand: hand, fromFinger: a.finger, toFinger: b.finger)
                else { continue }
                selectedWindows.insert(window)
            }
        }
        return ScorePerformanceChannelEvent.playbackOrdered(selectedWindows.flatMap { window in
            PianoFingerDamperBridge.events(for: window, leadInSeconds: leadInSeconds)
        })
    }
}

private enum ScoreFingerDamperPreparation {
    struct Voice: Hashable {
        let part: String
        let staff: Int
        let token: String
    }
    struct Entry {
        let note: PianoDamperForecast.Note
        let occurrence: String
        let scoreNote: ScorePerformanceNoteEvent?
        let voices: Set<Voice>
    }

    static func bridges(plan: ScorePerformancePlan, context: PreparedScoreContext,
                        measures: [ScoreMeasureSpan], keyCenters: [Int: Double]) -> [String: PianoFingerDamperBridge] {
        guard let strokes = plan.physicalKeyPlan?.strokes else { return [:] }
        let hasWrittenPedal = plan.controllerEvents.contains(where: { [64, 66, 67].contains($0.controllerNumber) })
            || context.sourceScore.pedalEvents.contains {
                context.logicalInstrument.memberPartIDs.contains($0.partID)
            }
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
        let voiceTokens = context.writtenPlanningVoices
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
            let voices = Set(stroke.attackEventIDs.compactMap { id -> Voice? in
                guard let note = logical[id], let token = voiceTokens[note.sourceNoteID] else { return nil }
                return .init(part: note.sourceNoteID.partID, staff: note.staff, token: token)
            })
            return .init(note: .init(midi: contact.midiNote, onset: start, release: end,
                                     quarterSeconds: quarter, isDetached: detach),
                         occurrence: contact.occurrenceID, scoreNote: single ? logical[stroke.id] : nil, voices: voices)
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
        let boundaries = (phraseBreaks + pauseStarts + jumps).sorted()
        let windows = hasWrittenPedal ? authoredSustainWindows(
            schedule.channelEvents(tickToSeconds: tempo.timeSeconds(atTick:)),
            lastRelease: entries.map { $0.note.release }.max() ?? 0
        ) : PianoDamperForecast.windows(notes: entries.map(\.note), phraseBoundaries: boundaries)
        guard !windows.isEmpty else { return [:] }

        var byVoice: [Voice: [Entry]] = [:]
        for entry in entries {
            for voice in entry.voices { byVoice[voice, default: []].append(entry) }
        }
        let timing = PianoMechanicalTiming.r1
        var bridges: [String: PianoFingerDamperBridge] = [:]
        for entriesInVoice in byVoice.values {
            let attacks = Dictionary(grouping: entriesInVoice, by: { $0.note.onset }).sorted { $0.key < $1.key }
            var windowIndex = 0
            for (fromGroup, toGroup) in zip(attacks, attacks.dropFirst()) {
                guard fromGroup.value.count == 1, toGroup.value.count == 1,
                      let a = fromGroup.value.first, let b = toGroup.value.first,
                      let from = a.scoreNote, let to = b.scoreNote,
                      from.writtenOffTick == to.writtenOnTick, // no written silence to erase
                      from.fingerings.isEmpty || to.fingerings.isEmpty,
                      a.note.midi != b.note.midi, !a.note.isDetached, !b.note.isDetached
                else { continue }
                let gap = b.note.onset - a.note.release
                let transferSeconds = gap - timing.attackSeconds - timing.releaseSeconds
                guard transferSeconds >= 0.012,
                      gap <= (hasWrittenPedal ? a.note.quarterSeconds
                                            : min(0.185, 0.37 * a.note.quarterSeconds)) + 1e-9,
                      let fromX = keyCenters[a.note.midi], let toX = keyCenters[b.note.midi] else { continue }
                // 只筛音响接续是否值得影响指法，键中心的横移速率不是人体硬门。
                let centerSpeed = abs(toX - fromX) / transferSeconds
                guard centerSpeed <= 0.65 else { continue }
                while windowIndex < windows.count, windows[windowIndex].upperBound <= b.note.onset { windowIndex += 1 }
                guard windowIndex < windows.count else { break }
                let window = windows[windowIndex]
                guard window.lowerBound + 0.001 < a.note.release, window.upperBound > b.note.onset,
                      !boundaries.contains(where: { a.note.onset < $0 && $0 <= b.note.onset })
                else { continue }
                let bridge = PianoFingerDamperBridge(from: a.occurrence, to: b.occurrence, window: window,
                                                      authoredSupport: hasWrittenPedal ? .fullSustain : nil)
                bridges[bridge.to] = bridge
            }
        }
        return bridges
    }

    private static func authoredSustainWindows(_ events: [ScorePerformanceChannelEvent],
                                               lastRelease: Double) -> [ClosedRange<Double>] {
        var windows: [ClosedRange<Double>] = []
        var down: Double?
        // 与本机音源使用相同的开关点。开启时只换深度不等于抬踏；源 CC 原样保留。
        for event in events {
            guard case let .controlChange(controller: 64, value: value) = event.kind else { continue }
            if PianoPedalSwitch.isDown(value) {
                down = down ?? event.timeSeconds
            } else if let start = down {
                if start < event.timeSeconds { windows.append(start...event.timeSeconds) }
                down = nil
            }
        }
        // 只界定模型分析到曲尾的区间，不补写作者没写的抬踏。
        if let down, down < lastRelease { windows.append(down...lastRelease) }
        return windows
    }
}
