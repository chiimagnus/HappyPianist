import Foundation
import MusicCore

public struct ScorePerformanceTimeline: Equatable, Sendable {
    struct TransportMetrics: Equatable, Sendable {
        static let empty = TransportMetrics(
            retriggeredEventCount: 0,
            preventedStaleOffCount: 0,
            orphanOffCount: 0
        )

        let retriggeredEventCount: Int
        let preventedStaleOffCount: Int
        let orphanOffCount: Int
    }

    public enum EventKind: Equatable, Sendable {
        case pauseSeconds(TimeInterval)
        case noteOff(midi: Int)
        case controlChange(controller: UInt8, value: UInt8)
        case tempo(quarterBPM: Double, endTick: Int?, endQuarterBPM: Double?)
        case noteOn(midi: Int, velocity: UInt8)
    }

    public struct Event: Equatable, Identifiable, Sendable {
        public let id: Int
        public let sourceEventID: String?
        public let tick: Int
        public let kind: EventKind

        public init(id: Int, sourceEventID: String? = nil, tick: Int, kind: EventKind) {
            self.id = id
            self.sourceEventID = sourceEventID
            self.tick = tick
            self.kind = kind
        }
    }

    private struct RawEvent: Sendable {
        let tick: Int
        let priority: Int
        let sourceEventID: String?
        let kind: EventKind
    }

    public static let empty = ScorePerformanceTimeline(events: [])

    public let events: [Event]
    public let notationAnchorTicks: [Int]
    public let physicalKeyPlanIssues: [ScorePerformanceApproximation]
    let rangeStartApproximations: [PerformanceRangeStateResolver.Approximation]
    let transportMetrics: TransportMetrics

    init(
        events: [Event],
        rangeStartApproximations: [PerformanceRangeStateResolver.Approximation] = [],
        transportMetrics: TransportMetrics = .empty,
        physicalKeyPlanIssues: [ScorePerformanceApproximation] = [],
        notationAnchorTicks: [Int] = []
    ) {
        self.events = events
        self.notationAnchorTicks = notationAnchorTicks
        self.rangeStartApproximations = rangeStartApproximations
        self.transportMetrics = transportMetrics
        self.physicalKeyPlanIssues = physicalKeyPlanIssues
    }

    public func firstEventIndex(atOrAfter tick: Int) -> Int {
        var low = 0
        var high = events.count
        while low < high {
            let mid = (low + high) / 2
            if events[mid].tick < tick {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    public static func build(
        plan: ScorePerformancePlan,
        tempoMap: ScoreTempoMap,
        handSelection: ScorePerformanceHandSelection,
        activeRange: ScorePerformanceRange? = nil,
        transportStartTick: Int? = nil
    ) -> ScorePerformanceTimeline {
        let physicalIssues = plan.physicalKeyValidationIssues
        guard physicalIssues.isEmpty else {
            return ScorePerformanceTimeline(events: [], physicalKeyPlanIssues: physicalIssues)
        }
        let strokes = plan.playbackKeyStrokes
        var rawEvents: [RawEvent] = []
        rawEvents.reserveCapacity(
            plan.noteEvents.count * 2 + plan.controllerEvents.count + plan.tempoEvents.count + plan.annotations.count
        )
        // Notation follows every logical piano occurrence, independently of the
        // selected audible hand and the physical key ownership/rearm intervals.
        let notationAnchorTicks = Set(plan.noteEvents.filter { (21...108).contains($0.midiNote) }.flatMap { note in
            [note.performedOnTick, max(note.performedOnTick + 1, note.performedOffTick)]
        }).filter { activeRange?.tickRange.contains($0) ?? true }.sorted()

        let stateStartTick = transportStartTick ?? activeRange?.tickRange.lowerBound
        let rangeStartState = stateStartTick.map {
            PerformanceRangeStateResolver().resolve(
                plan: plan,
                at: $0,
                handSelection: handSelection
            )
        }
        let rangeEndTick = activeRange?.tickRange.upperBound
        let rangeEndState = rangeEndTick.map {
            PerformanceRangeStateResolver().resolveEnd(plan: plan, at: $0)
        }
        let heldNotes = (rangeStartState?.heldNotes ?? []).map { note in
            PerformanceTransportReducer.Note(
                eventID: note.eventID,
                midiNote: note.midiNote,
                velocity: note.velocity,
                onTick: note.onTick,
                offTick: rangeEndTick.map { min(note.offTick, $0) } ?? note.offTick
            )
        }
        let transportNotes = heldNotes + strokes.compactMap { note in
            guard handSelection.allows(hand: note.handAssignment.hand),
                  stateStartTick.map({ note.onTick >= $0 }) ?? true,
                  activeRange?.tickRange.contains(note.onTick) ?? true
            else {
                return nil
            }
            return PerformanceTransportReducer.Note(
                eventID: note.id,
                midiNote: note.midiNote,
                velocity: note.velocity,
                onTick: note.onTick,
                offTick: max(
                    note.onTick + 1,
                    activeRange.map { min(note.physicalReleaseTick, $0.tickRange.upperBound) }
                        ?? note.physicalReleaseTick
                )
            )
        }
        let transport = PerformanceTransportReducer().reduce(notes: transportNotes)
        for command in transport.commands {
            let kind: EventKind
            let priority: Int
            switch command.kind {
            case .noteOff:
                kind = .noteOff(midi: command.midiNote)
                priority = 1
            case let .noteOn(velocity):
                kind = .noteOn(midi: command.midiNote, velocity: velocity)
                priority = 3
            }
            rawEvents.append(RawEvent(
                tick: command.tick,
                priority: priority,
                sourceEventID: command.eventID.description,
                kind: kind
            ))
        }

        let selectedTempoEvents = (rangeStartState?.tempo.map { [$0] } ?? []) + plan.tempoEvents.filter { event in
            (stateStartTick.map { $0 <= event.tick } ?? true)
                && (activeRange?.tickRange.contains(event.tick) ?? true)
        }
        for (index, tempo) in selectedTempoEvents.enumerated() {
            rawEvents.append(RawEvent(
                tick: tempo.tick,
                priority: 2,
                sourceEventID: tempo.sourceDirectionID?.description
                    ?? "tempo:\(tempo.performedOccurrenceIndex):\(tempo.tick):\(index)",
                kind: .tempo(
                    quarterBPM: tempo.quarterBPM,
                    endTick: tempo.endTick,
                    endQuarterBPM: tempo.endQuarterBPM
                )
            ))
        }

        let selectedControllerEvents = (rangeStartState?.controllers ?? [])
            + plan.controllerEvents.filter { event in
                (stateStartTick.map { $0 <= event.tick } ?? true)
                    && (activeRange?.tickRange.contains(event.tick) ?? true)
            }
            + (rangeEndState?.controllerResets ?? [])
        for (index, controller) in selectedControllerEvents.enumerated() {
            rawEvents.append(RawEvent(
                tick: controller.tick,
                priority: 2,
                sourceEventID: controller.sourceDirectionID?.description
                    ?? "controller:\(controller.performedOccurrenceIndex):\(controller.tick):\(index)",
                kind: .controlChange(
                    controller: controller.controllerNumber,
                    value: controller.value
                )
            ))
        }

        // 优先级 0 让唯一的延长记号暂停保留同一时刻的音符释放，且不改计划音符 tick。
        for (index, annotation) in plan.annotations.enumerated() {
            guard annotation.kind == .pause,
                  let durationTicks = annotation.durationTicks,
                  durationTicks > 0,
                  containsAnnotationTick(annotation.tick, activeRange: activeRange)
            else {
                continue
            }
            let seconds = tempoMap.timeSeconds(atTick: annotation.tick + durationTicks)
                - tempoMap.timeSeconds(atTick: annotation.tick)
            guard seconds > 0 else { continue }
            rawEvents.append(RawEvent(
                tick: annotation.tick,
                priority: 0,
                sourceEventID: annotation.sourceDirectionID?.description
                    ?? annotation.provenance.compactMap(\.sourceIdentity).first
                    ?? "annotation:\(annotation.performedOccurrenceIndex):\(annotation.tick):\(index)",
                kind: .pauseSeconds(seconds)
            ))
        }

        let sortedEvents = rawEvents
            .enumerated()
            .sorted { lhs, rhs in
                if lhs.element.tick != rhs.element.tick {
                    return lhs.element.tick < rhs.element.tick
                }
                if lhs.element.priority != rhs.element.priority {
                    return lhs.element.priority < rhs.element.priority
                }
                return lhs.offset < rhs.offset
            }
            .enumerated()
            .map { offset, indexedEvent in
                let event = indexedEvent.element
                return Event(
                    id: offset,
                    sourceEventID: event.sourceEventID,
                    tick: event.tick,
                    kind: event.kind
                )
            }

        return ScorePerformanceTimeline(
            events: sortedEvents,
            rangeStartApproximations: rangeStartState?.approximations ?? [],
            transportMetrics: TransportMetrics(
                retriggeredEventCount: transport.retriggeredEventCount,
                preventedStaleOffCount: transport.preventedStaleOffCount,
                orphanOffCount: transport.orphanOffCount
            ),
            notationAnchorTicks: notationAnchorTicks
        )
    }

    private static func containsAnnotationTick(_ tick: Int, activeRange: ScorePerformanceRange?) -> Bool {
        guard let activeRange else { return true }
        return tick >= activeRange.tickRange.lowerBound && tick <= activeRange.tickRange.upperBound
    }
}
