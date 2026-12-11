import CoreGraphics

struct GrandStaffNotationViewportLayoutService {
    static let minimumStaffBottomDistance = 8.0
    static let maximumStaffBottomDistance = 10.0

    struct StaffStepBounds: Equatable {
        let minTrebleStep: Int
        let maxTrebleStep: Int
        let minBassStep: Int
        let maxBassStep: Int

        static let `default` = StaffStepBounds(
            minTrebleStep: 0,
            maxTrebleStep: 8,
            minBassStep: 0,
            maxBassStep: 8
        )
    }

    struct Layout: Equatable {
        let size: CGSize
        let context: GrandStaffNotationContext?
        let headerMeterInk: [Int: GrandStaffMeterInk.Placement]
        let requiredHeight: CGFloat
        let canvasYOffset: CGFloat

        let lineSpacing: CGFloat
        let noteWidth: CGFloat
        let noteHeight: CGFloat
        let noteheadColumnWidth: CGFloat
        let smuflFontSize: CGFloat

        let contextMinX: CGFloat
        let contextWidth: CGFloat
        let contentMinX: CGFloat
        let contentMaxX: CGFloat
        let horizontalStaffSpaceCapacity: Double

        let trebleTopLineY: CGFloat
        let trebleBottomLineY: CGFloat
        let bassTopLineY: CGFloat
        let bassBottomLineY: CGFloat

        let trebleClefY: CGFloat
        let bassClefY: CGFloat

        func xPosition(_ normalized: Double, clamped: Bool = true) -> CGFloat {
            let position = clamped ? max(-0.2, min(1.2, normalized)) : normalized
            return contentMinX + CGFloat(position) * (contentMaxX - contentMinX)
        }

        func yPosition(staffStep: Int, staffNumber: Int) -> CGFloat {
            let bottomLineY = (staffNumber >= 2) ? bassBottomLineY : trebleBottomLineY
            return bottomLineY - CGFloat(staffStep) * lineSpacing / 2
        }
    }

    func makeLayout(
        size: CGSize,
        lineSpacing: CGFloat = 14,
        items: [GrandStaffNotationItem],
        chords: [GrandStaffNotationChord] = [],
        beams: [GrandStaffNotationBeam] = [],
        marks: [GrandStaffNotationMark] = [],
        writtenPointMarks: [GrandStaffNotationMark] = [],
        wedges: [GrandStaffWedgeSegment] = [],
        noteLines: [GrandStaffNoteLineSegment] = [],
        directionLines: [GrandStaffDirectionLineSegment] = [],
        endings: [GrandStaffEndingSegment] = [],
        context: GrandStaffNotationContext?,
        staffStepBounds: StaffStepBounds? = nil,
        tremoloHeadroomStaffSpaces: Double = 0
    ) -> Layout {
        let resolvedLineSpacing = max(8, min(22, lineSpacing))
        let engravingMetrics = GrandStaffEngravingMetrics()

        let bounds = staffStepBounds ?? {
            let trebleSteps = items.filter { $0.staffNumber <= 1 }.flatMap {
                [$0.staffStep] + $0.textInkStaffSteps(metrics: engravingMetrics) + ($0.accidentalLayout?.writtenInkStaffSteps ?? [])
            }
            let bassSteps = items.filter { $0.staffNumber >= 2 }.flatMap {
                [$0.staffStep] + $0.textInkStaffSteps(metrics: engravingMetrics) + ($0.accidentalLayout?.writtenInkStaffSteps ?? [])
            }
            return StaffStepBounds(
                minTrebleStep: trebleSteps.min() ?? 0,
                maxTrebleStep: trebleSteps.max() ?? 8,
                minBassStep: bassSteps.min() ?? 0,
                maxBassStep: bassSteps.max() ?? 8
            )
        }()

        let trebleExtraAboveUnits = CGFloat(max(0, bounds.maxTrebleStep - 8)) * 0.5
        let bassExtraBelowUnits = CGFloat(max(0, -bounds.minBassStep)) * 0.5

        let trebleExtraBelowUnits = CGFloat(max(0, -bounds.minTrebleStep)) * 0.5
        let bassExtraAboveUnits = CGFloat(max(0, bounds.maxBassStep - 8)) * 0.5

        let boundsMarks = marks + writtenPointMarks
        let topMarkLevel = boundsMarks.filter { $0.placement == .above }.map(\.collisionLevel).max()
        let bottomMarkLevel = boundsMarks.filter { $0.placement == .below }.map(\.collisionLevel).max()
        let topPaddingUnits = max(2.6, topMarkLevel.map { 5.2 + CGFloat($0) * 1.35 } ?? 0)
        let bottomPaddingUnits = max(1.8, bottomMarkLevel.map { 3.2 + CGFloat($0) * 1.35 } ?? 0)
        let staffHeightUnits: CGFloat = 4.0
        // In engraved piano music, the gap between treble/bass staves is typically
        // noticeably larger than the intra-staff line spacing, leaving room for
        // middle-C ledger lines and shared dynamics.
        let baseInterStaffGapUnits: CGFloat = Self.minimumStaffBottomDistance - staffHeightUnits
        let maxInterStaffGapUnits: CGFloat = Self.maximumStaffBottomDistance - staffHeightUnits
        let interStaffCollisionPadUnits: CGFloat = 1.4

        let requiredInterStaffGapUnits = trebleExtraBelowUnits + bassExtraAboveUnits + interStaffCollisionPadUnits
        let interStaffGapUnits = min(maxInterStaffGapUnits, max(baseInterStaffGapUnits, requiredInterStaffGapUnits))

        let totalHeightUnits =
            topPaddingUnits
                + trebleExtraAboveUnits
                + staffHeightUnits
                + interStaffGapUnits
                + staffHeightUnits
                + bassExtraBelowUnits
                + bottomPaddingUnits

        let noteWidth = resolvedLineSpacing * engravingMetrics.noteheadViewportBounds.width
        let noteHeight = resolvedLineSpacing * engravingMetrics.noteheadViewportBounds.height
        let noteheadColumnWidth = resolvedLineSpacing * engravingMetrics.noteheadColumnWidth
        let smuflFontSize = resolvedLineSpacing * engravingMetrics.smuflEmSize

        let contextMinX: CGFloat = 4
        let contextWidth: CGFloat = resolvedLineSpacing * 7.0
        let contentMinX: CGFloat = contextMinX + contextWidth
        let contentMaxX: CGFloat = min(size.width - 18, size.width * 0.96)
        let staffSpaceCapacity = horizontalStaffSpaceCapacity(
            size: size,
            lineSpacing: resolvedLineSpacing
        )

        let topPadding = topPaddingUnits * resolvedLineSpacing
        let trebleTopLineY = topPadding + trebleExtraAboveUnits * resolvedLineSpacing
        let trebleBottomLineY = trebleTopLineY + resolvedLineSpacing * 4
        let bassTopLineY = trebleBottomLineY + interStaffGapUnits * resolvedLineSpacing
        let bassBottomLineY = bassTopLineY + resolvedLineSpacing * 4

        let wedgePoints = wedges.flatMap { [$0.start, $0.end] }
        let wedgeBounds = wedgePoints.map { point -> (CGFloat, CGFloat) in
            let center = trebleTopLineY + (bassTopLineY - trebleTopLineY) * point.staffBlend
                + resolvedLineSpacing * point.y
            let halfSpread = resolvedLineSpacing * max(0.4, point.spread / 2)
            return (center - halfSpread, center + halfSpread)
        }
        let noteLineBounds = noteLines.flatMap { line in
            let padding = (line.wave?.halfHeight(metrics: engravingMetrics) ?? 0.2)
                + (line.label.map { $0.fontSize * 1.5 } ?? 0)
            return [line.start, line.end].map { endpoint -> (CGFloat, CGFloat) in
                let center = trebleTopLineY + (bassTopLineY - trebleTopLineY) * endpoint.staffBlend
                    + resolvedLineSpacing * endpoint.y
                return (center - resolvedLineSpacing * padding, center + resolvedLineSpacing * padding)
            }
        }
        let lineExtents = directionLines.flatMap(\.verticalExtents) + endings.flatMap(\.verticalExtents)
        let directionLineBounds = lineExtents.map { extent -> (CGFloat, CGFloat) in
            let center = trebleTopLineY + (bassTopLineY - trebleTopLineY) * extent.point.staffBlend
                + resolvedLineSpacing * extent.point.y
            return (center + resolvedLineSpacing * extent.range.lowerBound,
                center + resolvedLineSpacing * extent.range.upperBound)
        }
        let headerMeterInk = context?.meters.compactMapValues { meter in
            GrandStaffMeterInk.make(meter)?.placed(meter.attributes, automaticX: 0, scale: 1)
        } ?? [:]
        let headerMeterBounds = headerMeterInk.map { staff, ink -> (CGFloat, CGFloat) in
            let center = (staff >= 2 ? bassBottomLineY : trebleBottomLineY) - resolvedLineSpacing * 2
            return (center - ink.bounds.maxY * resolvedLineSpacing, center - ink.bounds.minY * resolvedLineSpacing)
        }
        let headerKeyBounds: [(CGFloat, CGFloat)] = [1, 2].compactMap { staff in
            guard let run = context?.keyRun(staffNumber: staff) else { return nil }
            let steps = run.additionalInkStaffSteps(scale: 1)
            guard let low = steps.min(), let high = steps.max() else { return nil }
            let bottom = staff >= 2 ? bassBottomLineY : trebleBottomLineY
            return (bottom - CGFloat(high) * resolvedLineSpacing / 2,
                    bottom - CGFloat(low) * resolvedLineSpacing / 2)
        }
        let measuredMarkBounds = boundsMarks.compactMap { mark -> (CGFloat, CGFloat)? in
            if let bounds = mark.verticalMarkBounds(staffBottomDistance:
                    Double((bassBottomLineY - trebleBottomLineY) / resolvedLineSpacing)) {
                return (trebleBottomLineY + bounds.minY * resolvedLineSpacing,
                        trebleBottomLineY + bounds.maxY * resolvedLineSpacing)
            }
            guard let bounds = mark.pointInkBounds(metrics: engravingMetrics) else { return nil }
            let baseline = mark.pointBaselineFromStaffBottom(metrics: engravingMetrics)
            let staffBottom = mark.staffNumber >= 2 ? bassBottomLineY : trebleBottomLineY
            let y = staffBottom + baseline * resolvedLineSpacing
            return (y - bounds.maxY * resolvedLineSpacing, y - bounds.minY * resolvedLineSpacing)
        }
        let trebleClefStep = clefAnchorStaffStep(signToken: context?.trebleClefSignToken, line: context?.trebleClefLine) ?? 4
        let bassClefStep = clefAnchorStaffStep(signToken: context?.bassClefSignToken, line: context?.bassClefLine) ?? 4
        let trebleClefY = trebleBottomLineY - CGFloat(trebleClefStep) * resolvedLineSpacing / 2
        let bassClefY = bassBottomLineY - CGFloat(bassClefStep) * resolvedLineSpacing / 2
        let headerClefBounds: [(CGFloat, CGFloat)] = context.map { value in
            [(value.trebleClefSymbol, value.trebleClefSignToken, value.trebleClefOctaveChange, trebleClefY),
             (value.bassClefSymbol, value.bassClefSignToken, value.bassClefOctaveChange, bassClefY)].map { glyph, sign, shift, baseline in
                let ink = GrandStaffClefInk.make(glyph: glyph, signToken: sign, octaveChange: shift)
                return (baseline - ink.bounds.maxY * resolvedLineSpacing,
                        baseline - ink.bounds.minY * resolvedLineSpacing)
            }
        } ?? []
        let canvasMetrics = canvasMetrics(
            lineSpacing: resolvedLineSpacing,
            noteWidth: noteWidth,
            noteHeight: noteHeight,
            size: size,
            items: items,
            chords: chords,
            beams: beams,
            trebleBottomLineY: trebleBottomLineY,
            bassBottomLineY: bassBottomLineY,
            contextMinY: min(0, headerClefBounds.map(\.0).min() ?? 0, headerMeterBounds.map(\.0).min() ?? 0, headerKeyBounds.map(\.0).min() ?? 0, wedgeBounds.map(\.0).min() ?? 0, measuredMarkBounds.map(\.0).min() ?? 0, noteLineBounds.map(\.0).min() ?? 0, directionLineBounds.map(\.0).min() ?? 0),
            contextMaxY: max(totalHeightUnits * resolvedLineSpacing, headerClefBounds.map(\.1).max() ?? 0, headerMeterBounds.map(\.1).max() ?? 0, headerKeyBounds.map(\.1).max() ?? 0, wedgeBounds.map(\.1).max() ?? 0,
                measuredMarkBounds.map(\.1).max() ?? 0, noteLineBounds.map(\.1).max() ?? 0, directionLineBounds.map(\.1).max() ?? 0),
            staffStepBounds: bounds,
            tremoloHeadroomStaffSpaces: tremoloHeadroomStaffSpaces,
            engravingMetrics: engravingMetrics
        )

        return Layout(
            size: CGSize(width: size.width, height: canvasMetrics.requiredHeight),
            context: context,
            headerMeterInk: headerMeterInk,
            requiredHeight: canvasMetrics.requiredHeight,
            canvasYOffset: canvasMetrics.contentYOffset,
            lineSpacing: resolvedLineSpacing,
            noteWidth: noteWidth,
            noteHeight: noteHeight,
            noteheadColumnWidth: noteheadColumnWidth,
            smuflFontSize: smuflFontSize,
            contextMinX: contextMinX,
            contextWidth: contextWidth,
            contentMinX: contentMinX,
            contentMaxX: contentMaxX,
            horizontalStaffSpaceCapacity: staffSpaceCapacity,
            trebleTopLineY: trebleTopLineY,
            trebleBottomLineY: trebleBottomLineY,
            bassTopLineY: bassTopLineY,
            bassBottomLineY: bassBottomLineY,
            trebleClefY: trebleClefY,
            bassClefY: bassClefY
        )
    }

    func horizontalStaffSpaceCapacity(size: CGSize, lineSpacing: CGFloat) -> Double {
        let resolvedLineSpacing = max(8, min(22, lineSpacing))
        let contentMinX: CGFloat = 4 + resolvedLineSpacing * 7
        let contentMaxX: CGFloat = min(size.width - 18, size.width * 0.96)
        return Double(max(1, contentMaxX - contentMinX) / resolvedLineSpacing)
    }

    private struct CanvasMetrics: Equatable {
        let requiredHeight: CGFloat
        let contentYOffset: CGFloat
    }

    private func canvasMetrics(
        lineSpacing: CGFloat,
        noteWidth _: CGFloat,
        noteHeight: CGFloat,
        size _: CGSize,
        items _: [GrandStaffNotationItem],
        chords _: [GrandStaffNotationChord],
        beams _: [GrandStaffNotationBeam],
        trebleBottomLineY: CGFloat,
        bassBottomLineY: CGFloat,
        contextMinY: CGFloat,
        contextMaxY: CGFloat,
        staffStepBounds: StaffStepBounds,
        tremoloHeadroomStaffSpaces: Double,
        engravingMetrics: GrandStaffEngravingMetrics
    ) -> CanvasMetrics {
        var minY: CGFloat = contextMinY
        var maxY: CGFloat = contextMaxY

        func yPosition(staffStep: Int, staffNumber: Int) -> CGFloat {
            let bottomLineY = (staffNumber >= 2) ? bassBottomLineY : trebleBottomLineY
            return bottomLineY - CGFloat(staffStep) * lineSpacing / 2
        }

        // Keep the scrollable vertical extents stable so the staff doesn't "jump"
        // when a high/low note enters or leaves the horizontal window.
        let trebleTopY = yPosition(staffStep: staffStepBounds.maxTrebleStep, staffNumber: 1)
        let trebleBottomY = yPosition(staffStep: staffStepBounds.minTrebleStep, staffNumber: 1)
        let bassTopY = yPosition(staffStep: staffStepBounds.maxBassStep, staffNumber: 2)
        let bassBottomY = yPosition(staffStep: staffStepBounds.minBassStep, staffNumber: 2)

        minY = min(minY, trebleTopY - noteHeight * 0.9)
        minY = min(minY, bassTopY - noteHeight * 0.9)
        maxY = max(maxY, trebleBottomY + noteHeight * 0.9)
        maxY = max(maxY, bassBottomY + noteHeight * 0.9)

        // Add deterministic headroom/footroom so stems and beams won't clip,
        // while keeping the scroll extents stable (no vertical jumping).
        let beamStrokeWidth = lineSpacing * engravingMetrics.beamThickness
        let stemLength = lineSpacing * engravingMetrics.defaultStemLength
        let beamStackStride = lineSpacing * engravingMetrics.beamSpacing
        let headroom = stemLength
            + CGFloat(max(0, engravingMetrics.maximumBeamCount - 1)) * beamStackStride
            + beamStrokeWidth

        let tremoloHeadroom = lineSpacing * tremoloHeadroomStaffSpaces
        minY -= max(headroom, tremoloHeadroom)
        maxY += max(headroom * 0.65, tremoloHeadroom)

        let padding: CGFloat = lineSpacing * 0.8
        let requiredHeight = max(1, (maxY - minY) + padding * 2)
        let contentYOffset = -minY + padding
        return CanvasMetrics(requiredHeight: requiredHeight, contentYOffset: contentYOffset)
    }

    private func clefAnchorStaffStep(signToken: String?, line: Int?) -> Int? {
        if let line, (1 ... 5).contains(line) {
            return (line - 1) * 2
        }

        guard let token = signToken?.uppercased(), token.isEmpty == false else { return nil }
        switch token {
        case "G":
            return 2
        case "F":
            return 6
        case "C":
            return 4
        default:
            return nil
        }
    }
}
