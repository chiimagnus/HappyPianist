import Foundation

/// Resolves one score timeline to seconds. Event identity queries intentionally
/// use the last occurrence of an ID; ordered events retain every position.
public struct ScorePerformanceTimeSchedule: Equatable, Sendable {
    public struct ScheduledEvent: Equatable, Sendable {
        public let event: ScorePerformanceTimeline.Event
        public let timeSeconds: TimeInterval
    }

    public struct NotationAnchor: Equatable, Sendable {
        public let tick: Int
        public let timeSeconds: TimeInterval
    }

    public let orderedScheduledEvents: [ScheduledEvent]
    public let notationAnchors: [NotationAnchor]
    private let timeSecondsByEventID: [Int: TimeInterval]
    private let timeSecondsByTick: [Int: TimeInterval]
    private struct PauseBoundary: Equatable, Sendable {
        let tick: Int
        let cumulativeSeconds: TimeInterval
    }
    private let pauseBoundaries: [PauseBoundary]
    private let baseSeconds: TimeInterval
    private let leadInSeconds: TimeInterval

    public init(
        timeline: ScorePerformanceTimeline,
        tickToSeconds: (Int) -> TimeInterval,
        startTick: Int,
        leadInSeconds: TimeInterval = 0
    ) {
        let baseTick = max(0, startTick)
        let baseSeconds = tickToSeconds(baseTick)
        self.baseSeconds = baseSeconds
        self.leadInSeconds = leadInSeconds
        let startIndex = timeline.firstEventIndex(atOrAfter: baseTick)

        var pausePrefixSeconds: TimeInterval = 0
        var pauses: [PauseBoundary] = []
        var scheduledEvents: [ScheduledEvent] = []
        var eventTimes: [Int: TimeInterval] = [:]
        var tickTimes: [Int: TimeInterval] = [:]
        scheduledEvents.reserveCapacity(max(16, timeline.events.count - startIndex))
        eventTimes.reserveCapacity(max(16, timeline.events.count - startIndex))

        for event in timeline.events[startIndex...] {
            if case let .pauseSeconds(seconds) = event.kind {
                pausePrefixSeconds += seconds
                pauses.append(PauseBoundary(tick: event.tick, cumulativeSeconds: pausePrefixSeconds))
            }
            let timeSeconds = tickToSeconds(event.tick) - baseSeconds + pausePrefixSeconds + leadInSeconds
            scheduledEvents.append(ScheduledEvent(event: event, timeSeconds: timeSeconds))
            eventTimes[event.id] = timeSeconds
            tickTimes[event.tick] = timeSeconds
        }

        notationAnchors = timeline.notationAnchorTicks.filter { $0 >= baseTick }.map { tick in
            let seconds = tickTimes[tick] ?? Self.boundarySeconds(
                atTick: tick, tickToSeconds: tickToSeconds, pauses: pauses,
                baseSeconds: baseSeconds, leadInSeconds: leadInSeconds
            )
            // Anchor-only ticks remain directly queryable without navigation events.
            tickTimes[tick] = seconds
            return NotationAnchor(tick: tick, timeSeconds: seconds)
        }
        orderedScheduledEvents = scheduledEvents
        timeSecondsByEventID = eventTimes
        timeSecondsByTick = tickTimes
        pauseBoundaries = pauses
    }

    public func timeSeconds(forEventID eventID: Int) -> TimeInterval? {
        timeSecondsByEventID[eventID]
    }

    /// Time after the last event (and every pause) at this tick, or its notation
    /// anchor. Use the ordered entry for events straddling same-tick pauses.
    public func timeSeconds(atTick tick: Int) -> TimeInterval? {
        timeSecondsByTick[tick]
    }

    /// Resolves any score boundary, including rests without transport events.
    /// Supply the same tempo mapping used at initialization. Pauses are included
    /// only from startTick onward, and through the queried tick. Earlier ticks
    /// retain their signed offset from the schedule origin; they do not replay
    /// pauses that were excluded when the schedule started.
    public func timeSeconds(atTick tick: Int, tickToSeconds: (Int) -> TimeInterval) -> TimeInterval {
        if let scheduled = timeSecondsByTick[tick] { return scheduled }
        return Self.boundarySeconds(
            atTick: tick, tickToSeconds: tickToSeconds, pauses: pauseBoundaries,
            baseSeconds: baseSeconds, leadInSeconds: leadInSeconds
        )
    }

    /// Projects channel events from these exact scheduled positions. A cut keeps
    /// pauses and releases at its tick, excludes attacks/controllers/tempo there,
    /// and closes remaining note identities using this schedule's boundary time.
    public func channelEvents(
        tickToSeconds: (Int) -> TimeInterval,
        endTick: Int? = nil
    ) -> [ScorePerformanceChannelEvent] {
        var events: [ScorePerformanceChannelEvent] = []
        events.reserveCapacity(128)
        var openNotes: [String: Int] = [:]
        for scheduled in orderedScheduledEvents {
            let event = scheduled.event
            if let endTick {
                if event.tick > endTick { break }
                if event.tick == endTick {
                    switch event.kind {
                    case .pauseSeconds, .noteOff: break
                    case .controlChange, .tempo, .noteOn: continue
                    }
                }
            }
            let kind: ScorePerformanceChannelEvent.Kind
            switch event.kind {
            case let .noteOff(midi):
                kind = .noteOff(midi: midi)
                openNotes.removeValue(forKey: event.sourceEventID ?? "timeline:\(event.id)")
            case let .controlChange(controller, value):
                kind = .controlChange(controller: controller, value: value)
            case let .noteOn(midi, velocity):
                kind = .noteOn(midi: midi, velocity: velocity)
                openNotes[event.sourceEventID ?? "timeline:\(event.id)"] = midi
            case .pauseSeconds, .tempo:
                continue
            }
            events.append(ScorePerformanceChannelEvent(
                sourceEventID: event.sourceEventID, timeSeconds: scheduled.timeSeconds, kind: kind
            ))
        }
        if let endTick {
            let endSeconds = timeSeconds(atTick: endTick, tickToSeconds: tickToSeconds)
            for (sourceEventID, midi) in openNotes.sorted(by: { $0.key < $1.key }) {
                events.append(ScorePerformanceChannelEvent(
                    sourceEventID: sourceEventID, timeSeconds: endSeconds, kind: .noteOff(midi: midi)
                ))
            }
        }
        return events
    }

    private static func boundarySeconds(
        atTick tick: Int,
        tickToSeconds: (Int) -> TimeInterval,
        pauses: [PauseBoundary],
        baseSeconds: TimeInterval,
        leadInSeconds: TimeInterval
    ) -> TimeInterval {
        var low = 0
        var high = pauses.count
        while low < high {
            let mid = (low + high) / 2
            if pauses[mid].tick <= tick { low = mid + 1 }
            else { high = mid }
        }
        let pauseSeconds = low > 0 ? pauses[low - 1].cumulativeSeconds : 0
        return tickToSeconds(tick) - baseSeconds + pauseSeconds + leadInSeconds
    }
}
