import CoreGraphics
import MusicCore
import Foundation
import Observation

struct GrandStaffNotationPresentationViewModel {
    private let layoutService: GrandStaffNotationLayoutService
    private let viewportLayoutService: GrandStaffNotationViewportLayoutService

    init(
        layoutService: GrandStaffNotationLayoutService = GrandStaffNotationLayoutService(),
        viewportLayoutService: GrandStaffNotationViewportLayoutService = GrandStaffNotationViewportLayoutService()
    ) {
        self.layoutService = layoutService
        self.viewportLayoutService = viewportLayoutService
    }

    func makePresentation(
        size: CGSize,
        lineSpacing: CGFloat,
        projection: ScoreNotationProjection,
        overlay: ScoreNotationProjection.Overlay,
        measureSpans: [ScoreMeasureSpan],
        context: GrandStaffNotationContext?,
        focusedHand: ScoreHand?,
        scrollTick: Double?
    ) -> GrandStaffNotationPresentation {
        makePresentation(
            size: size,
            lineSpacing: lineSpacing,
            prepared: layoutService.prepare(input: .init(projection: projection, measureSpans: measureSpans)),
            overlay: overlay,
            context: context,
            focusedHand: focusedHand,
            scrollTick: scrollTick
        )
    }

    func prepareOffMain(
        input: GrandStaffNotationLayoutService.Input
    ) async throws -> GrandStaffNotationLayoutService.Prepared {
        let task = Task.detached(priority: .userInitiated) { [layoutService] in
            try Task.checkCancellation()
            let prepared = layoutService.prepare(input: input)
            try Task.checkCancellation()
            return prepared
        }
        return try await withTaskCancellationHandler {
            let prepared = try await task.value
            try Task.checkCancellation()
            return prepared
        } onCancel: {
            task.cancel()
        }
    }

    func makePresentation(
        size: CGSize,
        lineSpacing: CGFloat,
        prepared: GrandStaffNotationLayoutService.Prepared,
        overlay: ScoreNotationProjection.Overlay,
        context: GrandStaffNotationContext?,
        focusedHand: ScoreHand?,
        scrollTick: Double?,
        writtenStaffDistances: [Int: Double] = [:],
        useAbbreviatedGroupNames: Bool? = nil
    ) -> GrandStaffNotationPresentation {
        let context = layoutService.context(context, prepared: prepared, overlay: overlay, scrollTick: scrollTick)
        let staffState = layoutService.staffState(prepared: prepared, overlay: overlay, scrollTick: scrollTick)
        let isFullScore = overlay.activeTickRange == nil && overlay.activeMeasureOccurrences == nil
        let states: [GrandStaffStaffGeometry.State]
        let staffStepBounds: GrandStaffNotationViewportLayoutService.StaffStepBounds
        let contentStaffNumbers: Set<Int>
        if isFullScore {
            states = prepared.fullStaffStates
            staffStepBounds = prepared.fullStaffStepBounds
            contentStaffNumbers = prepared.fullContentStaffNumbers
        } else {
            let related = prepared.relatedExtentReferences(overlapping: overlay)
            states = GrandStaffStaffGeometry.allStates(prepared.input.projection.staffLayout, overlay: overlay,
                measures: prepared.input.notationMeasures, writtenMeasures: prepared.input.writtenMeasures, related: related)
            staffStepBounds = .resolve(states: states, extents: prepared.staffExtentSteps, overlay: overlay, related: related)
            contentStaffNumbers = Set(prepared.contentExtentSteps.filter {
                overlay.contains(tick: $0.tick, source: $0.sourceLocation) || related.contains($0.reference)
            }.map(\.staffNumber))
        }
        let gaps = GrandStaffStaffGeometry.gaps(states: [staffState] + states, ranges: staffStepBounds.ranges,
            contentStaffNumbers: contentStaffNumbers, writtenStaffDistances: writtenStaffDistances)
        let frame = GrandStaffStaffGeometry.Frame(state: staffState, origin: 0,
            gap: GrandStaffStaffGeometry.minimumGap, unit: 1, gaps: gaps.mapValues { CGFloat($0) })
        let firstEnd = prepared.input.notationMeasures.first(where: { $0.endTick > $0.startTick })?.endTick ?? Int.max
        let abbreviations = useAbbreviatedGroupNames ?? ((scrollTick ?? 0) >= Double(firstEnd))
        let header = GrandStaffNotationViewportLayoutService.Header(context: context, staffState: staffState,
            metrics: prepared.metrics, frame: frame, abbreviations: abbreviations)
        let viewportWidthStaffSpaces = viewportLayoutService.horizontalStaffSpaceCapacity(
            size: size, lineSpacing: lineSpacing, header: header)

        let notationLayout = layoutService.makeLayout(
            prepared: prepared,
            overlay: overlay,
            context: context,
            viewportWidthStaffSpaces: viewportWidthStaffSpaces,
            scrollTick: scrollTick
        )

        let viewportLayout = viewportLayoutService.makeLayout(
            size: size,
            lineSpacing: lineSpacing,
            items: notationLayout.items,
            chords: notationLayout.chords,
            beams: notationLayout.beams,
            marks: notationLayout.marks,
            writtenPointMarks: prepared.writtenPointMarks.filter { overlay.contains(tick: $0.tick, source: $0.sourceLocation) },
            attributeChanges: notationLayout.attributeChanges,
            wedges: overlay.activeMeasureOccurrences == nil ? prepared.wedges : notationLayout.wedges,
            noteLines: overlay.activeMeasureOccurrences == nil ? prepared.noteLines : notationLayout.noteLines,
            directionLines: overlay.activeMeasureOccurrences == nil ? prepared.directionLines : notationLayout.directionLines,
            endings: overlay.activeMeasureOccurrences == nil ? prepared.endings : notationLayout.endings,
            context: notationLayout.context,
            staffStepBounds: staffStepBounds,
            tremoloHeadroomStaffSpaces: prepared.tremoloHeadroomStaffSpaces,
            measuredHeader: header,
            staffState: staffState,
            staffLayout: prepared.input.projection.staffLayout,
            writtenMeasures: prepared.input.writtenMeasures,
            staffRegions: notationLayout.staffRegions,
            allStaffStates: notationLayout.staffRegions.isEmpty ? [] : states,
            writtenStaffDistances: writtenStaffDistances, contentStaffNumbers: contentStaffNumbers,
            engravingMetrics: prepared.metrics
        )

        return GrandStaffNotationPresentation(
            notationLayout: notationLayout,
            viewportLayout: viewportLayout,
            focusedHand: focusedHand,
            chordsByID: Dictionary(uniqueKeysWithValues: (notationLayout.chords + notationLayout.offscreenChords).map { ($0.id, $0) }),
            itemsByChordID: Dictionary(grouping: notationLayout.items + notationLayout.offscreenItems, by: { $0.chordID ?? "" }),
            beamedChordIDs: Set(notationLayout.beams.flatMap(\.chordIDs)),
            defaultScrollAnchorY: resolvedDefaultScrollAnchorY(layout: viewportLayout)
        )
    }

    private func resolvedDefaultScrollAnchorY(
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) -> CGFloat {
        let frame = layout.staffGeometry.header
        let center = (frame.top + frame.bottom) / 2 + layout.canvasYOffset
        return min(max(0, center), layout.requiredHeight)
    }

}

@MainActor
@Observable
final class GrandStaffNotationPreparation {
    private(set) var prepared: GrandStaffNotationLayoutService.Prepared?
    @ObservationIgnored private var preparationID = UUID()

    func load(
        input: GrandStaffNotationLayoutService.Input,
        using prepare: @Sendable (GrandStaffNotationLayoutService.Input) async throws -> GrandStaffNotationLayoutService.Prepared
    ) async {
        guard !Task.isCancelled else { return }
        let identity = UUID()
        preparationID = identity
        prepared = nil
        guard let value = try? await prepare(input),
              !Task.isCancelled, preparationID == identity, value.input == input
        else { return }
        prepared = value
    }

    func clear() {
        preparationID = UUID()
        prepared = nil
    }
}
