import Foundation

public enum MusicXMLPositionError: Error, Equatable, Sendable {
    case integerOverflow
}

enum MusicXMLTickPosition {
    static func adding(_ lhs: Int, _ rhs: Int) throws -> Int {
        let result = lhs.addingReportingOverflow(rhs)
        guard !result.overflow else { throw MusicXMLPositionError.integerOverflow }
        return result.partialValue
    }
    static func difference(_ lhs: Int, _ rhs: Int) throws -> Int {
        let result = lhs.subtractingReportingOverflow(rhs)
        guard !result.overflow else { throw MusicXMLPositionError.integerOverflow }
        return result.partialValue
    }
    static func retimed(_ tick: Int, from sourceStart: Int, to outputStart: Int) throws -> Int {
        try adding(outputStart, difference(tick, sourceStart))
    }
}

public struct MusicXMLReferenceAttributeVisit: Equatable, Sendable {
    public let group: MusicXMLReferenceAttributes
    public let measure: MusicXMLMeasure
    public let tick: Int
    public init(group: MusicXMLReferenceAttributes, measure: MusicXMLMeasure, tick: Int) {
        self.group = group; self.measure = measure; self.tick = tick
    }
}

extension MusicXMLScore {
    /// Returns current state, including declarations restored by structural traversal.
    /// With no staff number, only part-wide declarations apply.
    public func timeSignature(
        atTick tick: Int, partID: String? = nil, staffNumber: Int? = nil
    ) -> MusicXMLTimeSignatureEvent? {
        lastApplicableAttribute(atTick: tick, events: timeSignatureEvents,
            partID: partID, staffNumber: staffNumber, scope: \.scope, eventTick: \.tick)
    }

    public func keySignature(
        atTick tick: Int, partID: String? = nil, staffNumber: Int? = nil
    ) -> MusicXMLKeySignatureEvent? {
        lastApplicableAttribute(atTick: tick, events: keySignatureEvents,
            partID: partID, staffNumber: staffNumber, scope: \.scope, eventTick: \.tick)
    }

    /// Additional clefs do not replace persistent state. At an equal tick the last
    /// declaration for the requested staff wins, preserving current event order.
    public func clef(
        atTick tick: Int, partID: String? = nil, staffNumber: Int
    ) -> MusicXMLClefEvent? {
        let boundary = max(0, tick)
        var latest: MusicXMLClefEvent?
        for event in clefEvents where event.tick <= boundary
            && !event.clef.isAdditional
            && (partID == nil || event.scope.partID == partID)
            && (event.scope.staff ?? event.clef.staffNumber) == staffNumber {
            if let previous = latest, previous.tick > event.tick { continue }
            latest = event
        }
        return latest
    }

    /// Reference declarations accompany every current visit but never become restored effective state.
    public func referenceAttributeVisits() throws -> [MusicXMLReferenceAttributeVisit] {
        let visits = Dictionary(grouping: measures, by: \.sourceMeasureID)
        return try referenceAttributes.flatMap { group in
            try (visits[group.sourceMeasureID] ?? []).map { visit in
                .init(group: group, measure: visit,
                      tick: try MusicXMLTickPosition.adding(visit.startTick, group.offsetTicks))
            }
        }
    }

    public func effectiveTranspose(for note: MusicXMLNoteEvent) -> MusicXMLTransposeEvent? {
        transposeEvents.filter { $0.tick <= note.tick && $0.scope.applies(to: note) }
            .max {
                $0.tick == $1.tick ? $0.scope.specificity < $1.scope.specificity : $0.tick < $1.tick
            }
    }

    public func effectiveOctaveShifts(for note: MusicXMLNoteEvent) -> [MusicXMLOctaveShiftEvent] {
        let applicable = octaveShiftEvents.filter { $0.tick <= note.tick && $0.scope.applies(to: note) }
            .sorted {
                $0.tick == $1.tick ? $0.scope.specificity < $1.scope.specificity : $0.tick < $1.tick
            }
        let latest = applicable.reduce(into: [String: MusicXMLOctaveShiftEvent]()) {
            $0[$1.numberToken ?? "1"] = $1
        }
        return latest.values.filter { $0.kind != .stop }
            .sorted { ($0.numberToken ?? "1") < ($1.numberToken ?? "1") }
    }
}

private func lastApplicableAttribute<Event>(
    atTick tick: Int, events: [Event], partID: String?, staffNumber: Int?,
    scope: KeyPath<Event, MusicXMLScope>, eventTick: KeyPath<Event, Int>
) -> Event? {
    let boundary = max(0, tick)
    return events.lazy.filter { event in
        let eventScope = event[keyPath: scope]
        return event[keyPath: eventTick] <= boundary
            && (partID == nil || eventScope.partID == partID)
            && (staffNumber == nil ? eventScope.staff == nil
                : eventScope.staff == nil || eventScope.staff == staffNumber)
    }.max { lhs, rhs in
        let lhsTick = lhs[keyPath: eventTick], rhsTick = rhs[keyPath: eventTick]
        if lhsTick != rhsTick { return lhsTick < rhsTick }
        return lhs[keyPath: scope].staff == nil && rhs[keyPath: scope].staff != nil
    }
}

private extension MusicXMLScope {
    func applies(to note: MusicXMLNoteEvent) -> Bool {
        partID == note.partID && (staff == nil || staff == note.staff) && (voice == nil || voice == note.voice)
    }
    var specificity: Int { (staff == nil ? 0 : 1) + (voice == nil ? 0 : 1) }
}
