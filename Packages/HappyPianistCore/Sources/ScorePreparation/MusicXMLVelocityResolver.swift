import MusicXML
import Foundation
import MusicCore

public struct MusicXMLVelocityResolver {
    public let dynamicEvents: [MusicXMLDynamicEvent]
    public let wedgeEvents: [MusicXMLWedgeEvent]
    public let wedgeEnabled: Bool
    public let defaultVelocity: UInt8
    public let dynamicCurves: [ScoreDynamicCurve]
    public let wedgeApproximations: [MusicXMLWedgeApproximation]

    public init(
        dynamicEvents: [MusicXMLDynamicEvent],
        wedgeEvents: [MusicXMLWedgeEvent] = [],
        wedgeEnabled: Bool = false,
        defaultVelocity: UInt8 = 96
    ) {
        let dynamicEvents = dynamicEvents.filter { $0.pianoVelocity != nil }
        self.dynamicEvents = dynamicEvents
        self.wedgeEvents = wedgeEvents
        self.wedgeEnabled = wedgeEnabled
        self.defaultVelocity = defaultVelocity

        let pairing = MusicXMLWedgePairing(events: wedgeEvents)
        let curveBuild = Self.buildDynamicCurves(
            spans: pairing.spans,
            wedgeEvents: wedgeEvents,
            dynamicEvents: dynamicEvents,
            defaultVelocity: defaultVelocity
        )
        dynamicCurves = curveBuild.curves
        wedgeApproximations = pairing.issues.map {
            MusicXMLWedgeApproximation(sourceID: wedgeEvents[$0.index].sourceID.map(MusicXMLCoreMapping.directionID), reason: $0.reason.rawValue)
        } + curveBuild.approximations
    }

    public func velocity(for note: MusicXMLNoteEvent) -> UInt8 {
        resolution(for: note).velocity
    }

    public func resolution(for note: MusicXMLNoteEvent) -> MusicXMLVelocityResolution {
        let baseVelocity: Int
        let selectedCurve: ScoreDynamicCurve?
        let curveVelocity: Double?
        let usesGenericDynamicBaseline: Bool

        if let override = note.pianoDynamicsVelocity {
            baseVelocity = Int(override)
            selectedCurve = nil
            curveVelocity = nil
            usesGenericDynamicBaseline = false
        } else {
            let dynamicEvent = resolvedDynamicEvent(
                partID: note.partID,
                tick: note.tick,
                staff: note.staff,
                voice: note.voice
            )
            baseVelocity = Int(dynamicEvent?.pianoVelocity ?? defaultVelocity)
            let candidate = wedgeEnabled ? curve(
                partID: note.partID,
                tick: note.tick,
                staff: note.staff,
                voice: note.voice
            ) : nil
            selectedCurve = candidate.flatMap { curve in
                if let dynamicEvent, dynamicEvent.tick > curve.startTick { return nil }
                return curve
            }
            curveVelocity = selectedCurve?.interpolatedVelocity(at: note.tick)
            usesGenericDynamicBaseline = dynamicEvent == nil
        }

        let articulationDelta = articulationDelta(for: note)
        let resolvedBase = Int((curveVelocity ?? Double(baseVelocity)).rounded())
        let unclampedVelocity = resolvedBase + articulationDelta
        let output = UInt8(min(127, max(0, unclampedVelocity)))

        return MusicXMLVelocityResolution(
            baseVelocity: baseVelocity,
            curveVelocity: curveVelocity,
            articulationDelta: articulationDelta,
            unclampedVelocity: unclampedVelocity,
            velocity: output,
            curve: selectedCurve,
            usesGenericDynamicBaseline: usesGenericDynamicBaseline
        )
    }

    private func articulationDelta(for note: MusicXMLNoteEvent) -> Int {
        var value = 0
        if note.articulations.contains(.accent) {
            value += 10
        }
        if note.articulations.contains(.marcato) {
            value += 15
        }
        return value
    }

    private func resolvedDynamicEvent(
        partID: String,
        tick: Int,
        staff: Int?,
        voice: Int?
    ) -> MusicXMLDynamicEvent? {
        Self.latestDynamicEvent(
            in: dynamicEvents,
            partID: partID,
            atOrBeforeTick: tick,
            staff: staff,
            voice: voice
        )
    }

    private func curve(
        partID: String,
        tick: Int,
        staff: Int?,
        voice: Int?
    ) -> ScoreDynamicCurve? {
        dynamicCurves
            .filter { curve in
                curve.scope.partID == partID
                    && curve.startTick <= tick
                    && tick <= curve.endTick
                    && Self.scope(curve.scope, matchesStaff: staff, voice: voice)
            }
            .max(by: { lhs, rhs in
                if lhs.startTick != rhs.startTick { return lhs.startTick < rhs.startTick }
                let lhsSpecificity = Self.scopeSpecificity(lhs.scope, staff: staff, voice: voice)
                let rhsSpecificity = Self.scopeSpecificity(rhs.scope, staff: staff, voice: voice)
                if lhsSpecificity != rhsSpecificity { return lhsSpecificity < rhsSpecificity }
                return lhs.numberToken < rhs.numberToken
            })
    }

    private static func buildDynamicCurves(
        spans: [MusicXMLWedgePairing.Span],
        wedgeEvents: [MusicXMLWedgeEvent],
        dynamicEvents: [MusicXMLDynamicEvent],
        defaultVelocity: UInt8
    ) -> (curves: [ScoreDynamicCurve], approximations: [MusicXMLWedgeApproximation]) {
        var curves: [ScoreDynamicCurve] = []
        var approximations: [MusicXMLWedgeApproximation] = []

        for span in spans {
            let start = wedgeEvents[span.startIndex]
            let stop = wedgeEvents[span.stopIndex]
            guard stop.tick > start.tick else {
                approximations.append(MusicXMLWedgeApproximation(
                    sourceID: start.sourceID.map(MusicXMLCoreMapping.directionID),
                    reason: "wedge-zero-duration"
                ))
                continue
            }

            let startEvent = latestDynamicEvent(
                in: dynamicEvents,
                partID: start.scope.partID,
                atOrBeforeTick: start.tick,
                staff: start.scope.staff,
                voice: start.scope.voice
            )
            guard let targetEvent = firstDynamicEvent(
                in: dynamicEvents,
                partID: start.scope.partID,
                atOrAfterTick: start.tick + 1,
                staff: start.scope.staff,
                voice: start.scope.voice
            ) else {
                approximations.append(MusicXMLWedgeApproximation(
                    sourceID: start.sourceID.map(MusicXMLCoreMapping.directionID),
                    reason: "wedge-missing-target-dynamic"
                ))
                continue
            }

            let startVelocity = Int(startEvent?.pianoVelocity ?? defaultVelocity)
            let endVelocity = Int(targetEvent.pianoVelocity ?? defaultVelocity)
            let directionConflicts = switch start.kind {
            case .crescendoStart:
                endVelocity < startVelocity
            case .diminuendoStart:
                endVelocity > startVelocity
            case .stop, .continue, .unsupported:
                false
            }
            if directionConflicts {
                approximations.append(MusicXMLWedgeApproximation(
                    sourceID: start.sourceID.map(MusicXMLCoreMapping.directionID),
                    reason: "wedge-direction-conflicts-with-target"
                ))
            }

            curves.append(ScoreDynamicCurve(
                startTick: start.tick,
                endTick: min(stop.tick, targetEvent.tick),
                startVelocity: startVelocity,
                endVelocity: endVelocity,
                scope: MusicXMLCoreMapping.scope(start.scope),
                numberToken: start.normalizedNumberToken,
                kind: MusicXMLCoreMapping.wedgeKind(start.kind),
                provenance: .explicitWedge(
                    startSourceID: start.sourceID.map(MusicXMLCoreMapping.directionID),
                    stopSourceID: stop.sourceID.map(MusicXMLCoreMapping.directionID),
                    targetSourceID: targetEvent.sourceID.map(MusicXMLCoreMapping.directionID)
                )
            ))
        }

        return (
            curves: curves.sorted { lhs, rhs in
                if lhs.startTick != rhs.startTick { return lhs.startTick < rhs.startTick }
                if lhs.endTick != rhs.endTick { return lhs.endTick < rhs.endTick }
                return lhs.numberToken < rhs.numberToken
            },
            approximations: approximations
        )
    }

    private static func latestDynamicEvent(
        in dynamicEvents: [MusicXMLDynamicEvent],
        partID: String,
        atOrBeforeTick tick: Int,
        staff: Int?,
        voice: Int?
    ) -> MusicXMLDynamicEvent? {
        dynamicEvents
            .filter { event in
                event.scope.partID == partID
                    && event.tick <= tick
                    && scope(MusicXMLCoreMapping.scope(event.scope), matchesStaff: staff, voice: voice)
            }
            .max(by: { lhs, rhs in
                compareDynamicEvents(lhs, rhs, staff: staff, voice: voice)
            })
    }

    private static func firstDynamicEvent(
        in dynamicEvents: [MusicXMLDynamicEvent],
        partID: String,
        atOrAfterTick tick: Int,
        staff: Int?,
        voice: Int?
    ) -> MusicXMLDynamicEvent? {
        dynamicEvents
            .filter { event in
                event.scope.partID == partID
                    && event.tick >= tick
                    && scope(MusicXMLCoreMapping.scope(event.scope), matchesStaff: staff, voice: voice)
            }
            .min(by: { lhs, rhs in
                if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
                let lhsSpecificity = scopeSpecificity(MusicXMLCoreMapping.scope(lhs.scope), staff: staff, voice: voice)
                let rhsSpecificity = scopeSpecificity(MusicXMLCoreMapping.scope(rhs.scope), staff: staff, voice: voice)
                if lhsSpecificity != rhsSpecificity { return lhsSpecificity > rhsSpecificity }
                let lhsSource = sourcePrecedence(lhs.source)
                let rhsSource = sourcePrecedence(rhs.source)
                if lhsSource != rhsSource { return lhsSource > rhsSource }
                let lhsIdentity = lhs.sourceID?.description ?? ""
                let rhsIdentity = rhs.sourceID?.description ?? ""
                if lhsIdentity != rhsIdentity { return lhsIdentity < rhsIdentity }
                return (lhs.pianoVelocity ?? 0) > (rhs.pianoVelocity ?? 0)
            })
    }

    private static func compareDynamicEvents(
        _ lhs: MusicXMLDynamicEvent,
        _ rhs: MusicXMLDynamicEvent,
        staff: Int?,
        voice: Int?
    ) -> Bool {
        if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
        let lhsSpecificity = scopeSpecificity(MusicXMLCoreMapping.scope(lhs.scope), staff: staff, voice: voice)
        let rhsSpecificity = scopeSpecificity(MusicXMLCoreMapping.scope(rhs.scope), staff: staff, voice: voice)
        if lhsSpecificity != rhsSpecificity { return lhsSpecificity < rhsSpecificity }
        let lhsSource = sourcePrecedence(lhs.source)
        let rhsSource = sourcePrecedence(rhs.source)
        if lhsSource != rhsSource { return lhsSource < rhsSource }
        let lhsIdentity = lhs.sourceID?.description ?? ""
        let rhsIdentity = rhs.sourceID?.description ?? ""
        if lhsIdentity != rhsIdentity { return lhsIdentity < rhsIdentity }
        return (lhs.pianoVelocity ?? 0) < (rhs.pianoVelocity ?? 0)
    }

    private static func scope(_ scope: ScoreEventScope, matchesStaff staff: Int?, voice: Int?) -> Bool {
        (scope.staff == nil || scope.staff == staff)
            && (scope.voice == nil || scope.voice == voice)
    }

    private static func scopeSpecificity(_ scope: ScoreEventScope, staff: Int?, voice: Int?) -> Int {
        var value = 0
        if scope.staff != nil, scope.staff == staff { value += 1 }
        if scope.voice != nil, scope.voice == voice { value += 2 }
        return value
    }

    private static func sourcePrecedence(_ source: MusicXMLDynamicEventSource) -> Int {
        switch source {
        case .directionDynamics:
            0
        case .soundDynamicsAttribute:
            1
        }
    }
}

public struct MusicXMLWedgeApproximation: Equatable, Sendable {
    public let sourceID: ScoreDirectionSourceID?
    public let reason: String
}
