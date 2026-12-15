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
        let owner = note.currentMeasure(in: measures)
        func currentOwner(_ event: MusicXMLTransposeEvent) -> MusicXMLMeasureOccurrenceID? {
            guard let id = event.measureOccurrenceID,
                  measures.contains(where: { $0.occurrenceID == id && $0.containsSourcePoint(event.tick) })
            else { return nil }
            return id
        }
        func isAfter(_ a: MusicXMLMeasureOccurrenceID, _ path: MusicXMLSourceReference?,
                     _ b: MusicXMLMeasureOccurrenceID, _ boundary: MusicXMLSourceReference?) -> Bool {
            if a.occurrenceIndex != b.occurrenceIndex { return a.occurrenceIndex > b.occurrenceIndex }
            if a.sourceMeasureID.sourceMeasureIndex != b.sourceMeasureID.sourceMeasureIndex {
                return a.sourceMeasureID.sourceMeasureIndex > b.sourceMeasureID.sourceMeasureIndex
            }
            guard let path, let boundary else { return false }
            return boundary.partwiseElementPath.lexicographicallyPrecedes(path.partwiseElementPath)
        }
        return transposeEvents.filter { event in
            guard event.tick <= note.tick, event.scope.applies(to: note) else { return false }
            guard event.tick == note.tick, let owner, let declaredOwner = currentOwner(event) else { return true }
            let reference = owner.sourceMeasureID == note.sourceID?.measureID ? note.sourceReference : nil
            return !isAfter(declaredOwner, event.sourceReference, owner.occurrenceID, reference)
        }.max {
            if $0.tick != $1.tick { return $0.tick < $1.tick }
            if owner != nil, let a = currentOwner($0), let b = currentOwner($1) {
                if isAfter(b, $1.sourceReference, a, $0.sourceReference) { return true }
                if isAfter(a, $0.sourceReference, b, $1.sourceReference) { return false }
            }
            return $0.scope.specificity < $1.scope.specificity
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

extension MusicXMLMeasure {
    /// An instantaneous written declaration may precede the right barline at
    /// the measure's end tick. Its real source visit disambiguates that edge.
    func containsSourcePoint(_ tick: Int) -> Bool { startTick <= tick && tick <= endTick }
}

extension MusicXMLNoteEvent {
    /// Resolve the current typed visit before consulting retained provenance.
    /// Callers may pass a preindexed subset of the score's measures.
    public func currentMeasure(in measures: [MusicXMLMeasure]) -> MusicXMLMeasure? {
        let visits = measures.filter {
            $0.partID == partID && $0.measureNumber == measureNumber
                && (durationTicks == 0 ? $0.containsSourcePoint(tick)
                    : $0.startTick <= tick && tick < $0.endTick)
        }
        if visits.count == 1 { return visits.first }
        let sources = visits.filter { $0.sourceMeasureID == sourceID?.measureID }
        if sources.count == 1 { return sources.first }
        let occurrences = visits.filter { $0.occurrenceIndex == performedOccurrenceIndex }
        return occurrences.count == 1 ? occurrences.first : nil
    }
}

private extension MusicXMLScope {
    func applies(to note: MusicXMLNoteEvent) -> Bool {
        partID == note.partID && (staff == nil || staff == note.staff) && (voice == nil || voice == note.voice)
    }
    var specificity: Int { (staff == nil ? 0 : 1) + (voice == nil ? 0 : 1) }
}
