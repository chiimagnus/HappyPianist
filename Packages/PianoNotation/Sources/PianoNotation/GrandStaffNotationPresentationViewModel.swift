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
        writtenStaffDistance: Double? = nil
    ) -> GrandStaffNotationPresentation {
        let staffState = layoutService.staffState(prepared: prepared, overlay: overlay, scrollTick: scrollTick)
        let header = GrandStaffNotationViewportLayoutService.Header(context: context, staffState: staffState, metrics: prepared.metrics)
        let viewportWidthStaffSpaces = viewportLayoutService.horizontalStaffSpaceCapacity(
            size: size,
            lineSpacing: lineSpacing,
            header: header
        )
        let relatedTicks = overlay.activeTickRange.map { prepared.relatedExtentTicks(overlapping: $0) } ?? []
        let staffStepBounds = resolvedStaffStepBounds(
            prepared: prepared,
            activeTickRange: overlay.activeTickRange,
            relatedTicks: relatedTicks
        )

        let notationLayout = layoutService.makeLayout(
            prepared: prepared,
            overlay: overlay,
            context: context,
            viewportWidthStaffSpaces: viewportWidthStaffSpaces,
            scrollTick: scrollTick
        )

        let lyricInterstaffRoom = prepared.lyricExtentSteps.contains { entry in
            guard (overlay.activeTickRange?.contains(entry.tick) ?? true) || relatedTicks.contains(entry.tick) else { return false }
            let top = prepared.input.projection.staffLayout.pianoDefinition(staffNumber: entry.staffNumber, atTick: entry.tick).lineCount
            return entry.staffNumber == 1 ? entry.step < 0 : entry.step > (top - 1) * 2
        }
        let viewportLayout = viewportLayoutService.makeLayout(
            size: size,
            lineSpacing: lineSpacing,
            items: notationLayout.items,
            chords: notationLayout.chords,
            beams: notationLayout.beams,
            marks: notationLayout.marks,
            writtenPointMarks: prepared.writtenPointMarks.filter { overlay.activeTickRange?.contains($0.tick) ?? true },
            wedges: prepared.wedges,
            noteLines: prepared.noteLines,
            directionLines: prepared.directionLines,
            endings: prepared.endings,
            context: notationLayout.context,
            staffStepBounds: staffStepBounds,
            tremoloHeadroomStaffSpaces: prepared.tremoloHeadroomStaffSpaces,
            measuredHeader: header,
            staffState: staffState,
            staffLayout: prepared.input.projection.staffLayout,
            staffRegions: notationLayout.staffRegions,
            allStaffStates: notationLayout.staffRegions.isEmpty ? [] :
                GrandStaffStaffGeometry.allStates(prepared.input.projection.staffLayout, range: overlay.activeTickRange),
            writtenStaffDistance: writtenStaffDistance, lyricInterstaffRoom: lyricInterstaffRoom,
            engravingMetrics: prepared.metrics
        )

        return GrandStaffNotationPresentation(
            notationLayout: notationLayout,
            viewportLayout: viewportLayout,
            focusedHand: focusedHand,
            chordsByID: Dictionary(uniqueKeysWithValues: notationLayout.chords.map { ($0.id, $0) }),
            itemsByChordID: Dictionary(grouping: notationLayout.items, by: { $0.chordID ?? "" }),
            beamedChordIDs: Set(notationLayout.beams.flatMap(\.chordIDs)),
            defaultScrollAnchorY: resolvedDefaultScrollAnchorY(layout: viewportLayout)
        )
    }

    private func resolvedDefaultScrollAnchorY(
        layout: GrandStaffNotationViewportLayoutService.Layout
    ) -> CGFloat {
        let trebleTop = layout.trebleTopLineY + layout.canvasYOffset
        let bassBottom = layout.bassBottomLineY + layout.canvasYOffset
        let center = (trebleTop + bassBottom) / 2
        return min(max(0, center), layout.requiredHeight)
    }

    private func resolvedStaffStepBounds(
        prepared: GrandStaffNotationLayoutService.Prepared,
        activeTickRange: Range<Int>?,
        relatedTicks: Set<Int>
    ) -> GrandStaffNotationViewportLayoutService.StaffStepBounds {
        var minTrebleStep = 0
        var maxTrebleStep = 8
        var minBassStep = 0
        var maxBassStep = 8

        // A clipped span may still depend on both of its source anchors.
        for entry in prepared.staffExtentSteps where (activeTickRange?.contains(entry.tick) ?? true) || relatedTicks.contains(entry.tick) {
            let step = entry.step
            if entry.staffNumber >= 2 {
                minBassStep = min(minBassStep, step)
                maxBassStep = max(maxBassStep, step)
            } else {
                minTrebleStep = min(minTrebleStep, step)
                maxTrebleStep = max(maxTrebleStep, step)
            }
        }

        return GrandStaffNotationViewportLayoutService.StaffStepBounds(
            minTrebleStep: minTrebleStep,
            maxTrebleStep: maxTrebleStep,
            minBassStep: minBassStep,
            maxBassStep: maxBassStep
        )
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
