import Foundation

public struct ScoreAttributeTimeline: Equatable, Sendable {
    private let timeSignatureEvents: [ScoreTimeSignatureEvent]
    private let keySignatureEvents: [ScoreKeySignatureEvent]
    private let clefEvents: [ScoreClefEvent]
    private let measuresByID: [ScoreMeasureOccurrenceID: ScoreMeasureSpan]
    public let displayStaffScopes: [Int: ScoreEventScope]

    public init(
        timeSignatureEvents: [ScoreTimeSignatureEvent],
        keySignatureEvents: [ScoreKeySignatureEvent],
        clefEvents: [ScoreClefEvent],
        displayStaffScopes: [Int: ScoreEventScope] = [:],
        measureSpans: [ScoreMeasureSpan] = []
    ) {
        self.timeSignatureEvents = timeSignatureEvents.sorted { $0.tick < $1.tick }
        self.keySignatureEvents = keySignatureEvents.sorted { $0.tick < $1.tick }
        self.clefEvents = clefEvents.sorted { $0.tick < $1.tick }
        self.displayStaffScopes = displayStaffScopes
        measuresByID = Dictionary(measureSpans.map { ($0.occurrenceID, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func timeSignature(
        atTick tick: Int,
        partID: String? = nil,
        staffNumber: Int? = nil,
        atSource source: ScoreSourceLocation? = nil
    ) -> ScoreTimeSignatureEvent? {
        lastApplicable(atOrBeforeTick: tick, events: timeSignatureEvents,
            partID: partID, staffNumber: staffNumber, source: source,
            scope: \.scope, eventTick: \.tick, eventSource: \.sourceLocation)
    }

    public func meter(atTick tick: Int, partID: String? = nil, staffNumber: Int? = nil,
                      atSource source: ScoreSourceLocation? = nil) -> ScoreMeter? {
        timeSignature(atTick: tick, partID: partID, staffNumber: staffNumber, atSource: source)?.meter
    }

    /// Excluding the query position returns the state entering a source visit,
    /// without changing the inclusive meaning of a bare measure owner.
    public func keySignature(
        atTick tick: Int,
        partID: String? = nil,
        staffNumber: Int? = nil,
        atSource source: ScoreSourceLocation? = nil,
        includingPosition: Bool = true
    ) -> ScoreKeySignatureEvent? {
        lastApplicable(atOrBeforeTick: tick, events: keySignatureEvents,
            partID: partID, staffNumber: staffNumber, source: source,
            scope: \.scope, eventTick: \.tick, eventSource: \.sourceLocation,
            includingPosition: includingPosition)
    }

    public func clef(atTick tick: Int, partID: String? = nil, staffNumber: Int,
                     atSource source: ScoreSourceLocation? = nil,
                     includingPosition: Bool = true) -> ScoreClefEvent? {
        lastApplicable(atOrBeforeTick: tick, events: clefEvents.filter { !$0.clef.isAdditional },
            partID: partID, staffNumber: staffNumber, source: source,
            scope: \.scope, eventTick: \.tick, eventSource: \.sourceLocation,
            allowsPartScope: false, prefersLast: true, includingPosition: includingPosition)
    }

    private func isAfter(_ event: ScoreSourceLocation?, _ query: ScoreSourceLocation?) -> Bool {
        guard let event, let query,
              event.measure.sourceMeasureID.partID == query.measure.sourceMeasureID.partID else { return false }
        return event.isAfter(query)
    }

    /// Retained provenance resolves equal-tick declarations, while a caller's
    /// current typed tick still decides membership if it was moved out of that visit.
    private func locatedEvent(tick: Int, partID: String, source: ScoreSourceLocation?)
        -> (position: ScoreMeasureSpan.Position, source: ScoreSourceLocation?)? {
        if let source {
            guard let declared = measuresByID[source.measure] else { return nil }
            if declared.startTick <= tick, tick <= declared.endTick {
                return (declared.position(atTick: tick), source)
            }
        }
        guard let current = measuresByID.values.filter({
            $0.partID == partID && $0.startTick <= tick && tick < $0.endTick
        }).max(by: { $0.occurrenceIndex < $1.occurrenceIndex }) else { return nil }
        return (current.position(atTick: tick), nil)
    }

    private func lastApplicable<Event>(
        atOrBeforeTick tick: Int,
        events: [Event],
        partID: String?,
        staffNumber: Int?,
        source: ScoreSourceLocation?,
        scope: KeyPath<Event, ScoreEventScope>,
        eventTick: KeyPath<Event, Int>,
        eventSource: KeyPath<Event, ScoreSourceLocation?>,
        allowsPartScope: Bool = true,
        prefersLast: Bool = false,
        includingPosition: Bool = true
    ) -> Event? {
        let query: ScoreMeasureSpan.Position?
        if let source, !measuresByID.isEmpty {
            guard let measure = measuresByID[source.measure] else { return nil }
            query = measure.position(atTick: tick)
        } else {
            query = nil
        }
        let boundary = max(0, tick)
        // ponytail: attribute changes are sparse; index per staff only if real-score profiling shows this scan matters.
        return events.enumerated().compactMap { index, event
            -> (index: Int, event: Event, position: ScoreMeasureSpan.Position?, source: ScoreSourceLocation?)? in
            let eventScope = event[keyPath: scope], time = event[keyPath: eventTick]
            guard partID == nil || eventScope.partID == partID,
                  staffNumber == nil ? eventScope.staff == nil
                    : eventScope.staff == staffNumber || (allowsPartScope && eventScope.staff == nil) else { return nil }
            if let query {
                guard let located = locatedEvent(tick: time, partID: eventScope.partID, source: event[keyPath: eventSource]),
                      located.position < query || (includingPosition && located.position == query
                        && !isAfter(located.source, source)) else { return nil }
                return (index, event, located.position, located.source)
            }
            guard time < boundary || (includingPosition && time == boundary
                && !isAfter(event[keyPath: eventSource], source)) else { return nil }
            return (index, event, nil, event[keyPath: eventSource])
        }.max { lhs, rhs in
            if let a = lhs.position, let b = rhs.position, a != b { return a < b }
            if lhs.position == nil {
                let a = lhs.event[keyPath: eventTick], b = rhs.event[keyPath: eventTick]
                if a != b { return a < b }
            }
            if isAfter(lhs.source, rhs.source) { return false }
            if isAfter(rhs.source, lhs.source) { return true }
            let a = lhs.event[keyPath: scope].staff, b = rhs.event[keyPath: scope].staff
            if (a == nil) != (b == nil) { return a == nil }
            return prefersLast && lhs.index < rhs.index
        }?.event
    }
}
