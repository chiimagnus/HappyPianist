import Foundation

public struct ScoreAttributeTimeline: Equatable, Sendable {
    private let timeSignatureEvents: [ScoreTimeSignatureEvent]
    private let keySignatureEvents: [ScoreKeySignatureEvent]
    private let clefEvents: [ScoreClefEvent]
    public let displayStaffScopes: [Int: ScoreEventScope]

    public init(
        timeSignatureEvents: [ScoreTimeSignatureEvent],
        keySignatureEvents: [ScoreKeySignatureEvent],
        clefEvents: [ScoreClefEvent],
        displayStaffScopes: [Int: ScoreEventScope]? = nil
    ) {
        self.timeSignatureEvents = timeSignatureEvents.sorted { $0.tick < $1.tick }
        self.keySignatureEvents = keySignatureEvents.sorted { $0.tick < $1.tick }
        self.clefEvents = clefEvents.sorted { $0.tick < $1.tick }
        if let displayStaffScopes {
            self.displayStaffScopes = displayStaffScopes
        } else {
            let partIDs = Set(timeSignatureEvents.map(\.scope.partID) + keySignatureEvents.map(\.scope.partID)
                + clefEvents.map(\.scope.partID))
            // Only a single source part has unambiguous staff numbers without a projection.
            if partIDs.count == 1, let partID = partIDs.first {
                self.displayStaffScopes = [
                    1: .init(partID: partID, staff: 1, voice: nil),
                    2: .init(partID: partID, staff: 2, voice: nil)
                ]
            } else {
                self.displayStaffScopes = [:]
            }
        }
    }

    public func timeSignature(
        atTick tick: Int,
        partID: String? = nil,
        staffNumber: Int? = nil
    ) -> ScoreTimeSignatureEvent? {
        lastApplicable(
            atOrBeforeTick: tick,
            events: timeSignatureEvents,
            partID: partID,
            staffNumber: staffNumber,
            scope: \.scope,
            eventTick: \.tick
        )
    }

    public func meter(atTick tick: Int, partID: String? = nil, staffNumber: Int? = nil) -> ScoreMeter? {
        timeSignature(atTick: tick, partID: partID, staffNumber: staffNumber)?.meter
    }

    public func keySignature(
        atTick tick: Int,
        partID: String? = nil,
        staffNumber: Int? = nil
    ) -> ScoreKeySignatureEvent? {
        lastApplicable(
            atOrBeforeTick: tick,
            events: keySignatureEvents,
            partID: partID,
            staffNumber: staffNumber,
            scope: \.scope,
            eventTick: \.tick
        )
    }

    public func clef(atTick tick: Int, partID: String? = nil, staffNumber: Int) -> ScoreClefEvent? {
        let filtered = clefEvents.filter { event in
            let eventStaff = event.scope.staff ?? event.numberToken.flatMap(Int.init) ?? 1
            return !event.clef.isAdditional && (partID == nil || event.scope.partID == partID) && eventStaff == staffNumber
        }
        return filtered.last { $0.tick <= max(0, tick) }
    }

    private func lastApplicable<Event>(
        atOrBeforeTick tick: Int,
        events: [Event],
        partID: String?,
        staffNumber: Int?,
        scope: KeyPath<Event, ScoreEventScope>,
        eventTick: KeyPath<Event, Int>
    ) -> Event? {
        let clamped = max(0, tick)
        // ponytail: attribute changes are sparse; index per staff only if real-score profiling shows this scan matters.
        return events
            .filter { event in
                let eventScope = event[keyPath: scope]
                return event[keyPath: eventTick] <= clamped &&
                    (partID == nil || eventScope.partID == partID) &&
                    (staffNumber == nil ? eventScope.staff == nil : eventScope.staff == nil || eventScope.staff == staffNumber)
            }
            .max { lhs, rhs in
                let lhsTick = lhs[keyPath: eventTick]
                let rhsTick = rhs[keyPath: eventTick]
                if lhsTick != rhsTick { return lhsTick < rhsTick }
                return lhs[keyPath: scope].staff == nil && rhs[keyPath: scope].staff != nil
            }
    }
}
