import CoreGraphics
import MusicCore

struct GrandStaffNotationViewportLayoutService {
    static let maximumLineSpacing: CGFloat = 22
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

    /// Measured once before selecting the scrolling window. All consumers use
    /// the same fixed-header positions, including an unusually wide written key or clef.
    struct Header: Equatable {
        let clefs: [Int: GrandStaffClefInk.Placement]
        let keys: [Int: GrandStaffKeyLayout.Run]
        let meters: [Int: GrandStaffMeterInk.Placement]
        let keyOrigin: Double
        let meterOrigin: Double
        let leading: Double
        let width: Double

        init(context: GrandStaffNotationContext?, staffState: GrandStaffStaffGeometry.State = .standard,
             metrics: GrandStaffEngravingMetrics = .init()) {
            var clefs: [Int: GrandStaffClefInk.Placement] = [:]
            var keys: [Int: GrandStaffKeyLayout.Run] = [:]
            var meters: [Int: GrandStaffMeterInk.Placement] = [:]
            for staff in [1, 2] where staffState.definition(staff).printsStaff {
                let dimensions = GrandStaffStaffGeometry.Dimensions(staffState.definition(staff))
                guard dimensions.inkScale > 0 else { continue }
                clefs[staff] = context?.headerClef(staffNumber: staff, dimensions: dimensions, metrics: metrics)
                keys[staff] = context?.keyRun(staffNumber: staff, dimensions: dimensions, metrics: metrics)
                if let meter = context?.meters[staff] {
                    meters[staff] = GrandStaffMeterInk.make(meter, metrics: metrics)?.placed(meter.style,
                        automaticX: 0, scale: 1, dimensions: dimensions)
                }
            }
            self.clefs = clefs
            self.keys = keys
            self.meters = meters
            let clefRight = max(0.6, clefs.values.map { max($0.maxX, $0.x + $0.ink.advance * $0.scale) }.max() ?? 0)
            let keyStart = max(3.1, clefRight + 0.3)
            keyOrigin = keyStart
            let keyRight = keys.values.map { $0.horizontalBounds(scale: 1).upperBound }.max().map { keyStart + $0 }
            let meterStart = max(5.8, clefRight + 0.8, keyRight.map { $0 + 0.8 } ?? 0)
            meterOrigin = meterStart
            let meterRight = meters.values.map { $0.bounds.maxX }.max().map { meterStart + $0 }
            let clefLeft = clefs.values.map(\.minX).min() ?? 0
            let keyLeft = keys.values.map { $0.horizontalBounds(scale: 1).lowerBound + keyStart }.min() ?? 0
            let meterLeft = meters.values.map { $0.bounds.minX + meterStart }.min() ?? 0
            let connectorLeft = staffState.symbols.compactMap { symbol -> Double? in
                guard symbol.kind != .none else { return nil }
                let position = GrandStaffWrittenPosition(symbol.style)
                return position?.x(automatic: 0, origin: 0) ?? 0
            }.min() ?? 0
            leading = max(0, -min(clefLeft, keyLeft, meterLeft, connectorLeft))
            width = max(7, max(clefRight, keyRight ?? 0, meterRight ?? 0) + 0.8)
        }

        func contentMinX(lineSpacing: CGFloat) -> CGFloat {
            // An integral point boundary also stays integral at every raster scale.
            // A fractional clip lets scrolling antialiasing leak into header pixels.
            ceil(4 + lineSpacing * (leading + width))
        }
    }

    struct Layout: Equatable {
        let size: CGSize
        let context: GrandStaffNotationContext?
        let header: Header
        var headerMeterInk: [Int: GrandStaffMeterInk.Placement] { header.meters }
        var headerClefInk: [Int: GrandStaffClefInk.Placement] { header.clefs }
        let requiredHeight: CGFloat
        let canvasYOffset: CGFloat

        var lineSpacing: CGFloat
        var noteWidth: CGFloat
        var noteHeight: CGFloat
        var noteheadColumnWidth: CGFloat
        var smuflFontSize: CGFloat

        let contextMinX: CGFloat
        let contextWidth: CGFloat
        let contentMinX: CGFloat
        let contentMaxX: CGFloat
        let horizontalStaffSpaceCapacity: Double

        var trebleTopLineY: CGFloat
        var trebleBottomLineY: CGFloat
        var bassTopLineY: CGFloat
        var bassBottomLineY: CGFloat

        var staffGeometry: GrandStaffStaffGeometry? = nil
        var scopedFrame: GrandStaffStaffGeometry.Frame? = nil
        var engravingMetrics: GrandStaffEngravingMetrics = .init()
        var globalUnit: CGFloat { staffGeometry?.unit ?? lineSpacing }

        func frame(at x: Double) -> GrandStaffStaffGeometry.Frame? {
            scopedFrame ?? staffGeometry?.frame(at: x)
        }

        func scoped(at x: Double, staffNumber: Int) -> Self {
            guard let geometry = staffGeometry, scopedFrame == nil else { return self }
            return scoped(to: geometry.frame(at: x), staffNumber: staffNumber)
        }

        func scoped(atTick tick: Int, staffNumber: Int) -> Self {
            guard let geometry = staffGeometry, scopedFrame == nil else { return self }
            return scoped(to: geometry.frame(atTick: tick), staffNumber: staffNumber)
        }

        func scoped(to frame: GrandStaffStaffGeometry.Frame, staffNumber: Int) -> Self {
            var result = self
            let scale = frame.staff(staffNumber).inkScale
            result.scopedFrame = frame
            result.lineSpacing = frame.unit * scale
            result.noteWidth *= scale
            result.noteHeight *= scale
            result.noteheadColumnWidth *= scale
            result.smuflFontSize *= scale
            result.trebleTopLineY = frame.upper.top
            result.trebleBottomLineY = frame.upper.bottom
            result.bassTopLineY = frame.lower.top
            result.bassBottomLineY = frame.lower.bottom
            return result
        }

        func prints(at x: Double, staffNumber: Int) -> Bool {
            frame(at: x)?.staff(staffNumber).prints ?? true
        }

        func staffY(_ step: Double, staffNumber: Int) -> CGFloat {
            if let scopedFrame { return scopedFrame.staff(staffNumber).y(step) }
            let bottom = staffNumber >= 2 ? bassBottomLineY : trebleBottomLineY
            return bottom - CGFloat(step) * lineSpacing / 2
        }

        func prints(atTick tick: Int, staffNumber: Int) -> Bool {
            staffGeometry?.frame(atTick: tick).staff(staffNumber).prints ?? true
        }

        func staffLinePoint(x: Double, staffBlend: Double, y: Double) -> CGPoint {
            let top = staffGeometry?.topY(atNormalizedX: x / horizontalStaffSpaceCapacity, staffBlend: staffBlend)
                ?? (trebleTopLineY + (bassTopLineY - trebleTopLineY) * staffBlend)
            return .init(x: contentMinX + x * globalUnit, y: top + y * globalUnit)
        }

        func staffTopStep(_ staff: Int) -> Int { scopedFrame?.staff(staff).topStep ?? 8 }
        func staffCenterStep(_ staff: Int) -> Int { scopedFrame?.staff(staff).centerStep ?? 4 }

        func xPosition(_ normalized: Double, clamped: Bool = true) -> CGFloat {
            let position = clamped ? max(-0.2, min(1.2, normalized)) : normalized
            return contentMinX + CGFloat(position) * (contentMaxX - contentMinX)
        }

        func yPosition(staffStep: Int, staffNumber: Int) -> CGFloat {
            if let scopedFrame { return scopedFrame.staff(staffNumber).y(Double(staffStep)) }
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
        tremoloHeadroomStaffSpaces: Double = 0,
        measuredHeader: Header? = nil,
        staffState: GrandStaffStaffGeometry.State = .standard,
        staffLayout: ScoreStaffLayout = .init(),
        staffRegions: [GrandStaffStaffGeometry.Region] = [],
        allStaffStates: [GrandStaffStaffGeometry.State] = [],
        writtenStaffDistance: Double? = nil,
        lyricInterstaffRoom: Bool = false,
        engravingMetrics: GrandStaffEngravingMetrics = .init()
    ) -> Layout {
        let header = measuredHeader ?? Header(context: context, staffState: staffState, metrics: engravingMetrics)
        let resolvedLineSpacing = max(8, min(Self.maximumLineSpacing, lineSpacing))

        let bounds = staffStepBounds ?? {
            let trebleSteps = items.filter { $0.staffNumber <= 1 }.flatMap {
                [$0.staffStep] + $0.measuredHeadStaffSteps(metrics: engravingMetrics) + ($0.accidentalLayout?.writtenInkStaffSteps ?? [])
            }
            let bassSteps = items.filter { $0.staffNumber >= 2 }.flatMap {
                [$0.staffStep] + $0.measuredHeadStaffSteps(metrics: engravingMetrics) + ($0.accidentalLayout?.writtenInkStaffSteps ?? [])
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
        // Pitch gestures already contribute exact positioned bounds below. A
        // placement hint must not add a second margin, especially with default-y.
        let laneMarks = boundsMarks.filter { $0.pitchGestureInk == nil }
        let topMarkLevel = laneMarks.filter { $0.placement == .above }.map(\.collisionLevel).max()
        let bottomMarkLevel = laneMarks.filter { $0.placement == .below }.map(\.collisionLevel).max()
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
        let interStaffGapUnits = writtenStaffDistance.map {
            max(requiredInterStaffGapUnits, min(256, CGFloat($0)))
        } ?? (lyricInterstaffRoom ? max(baseInterStaffGapUnits, requiredInterStaffGapUnits)
            : min(maxInterStaffGapUnits, max(baseInterStaffGapUnits, requiredInterStaffGapUnits)))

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

        let contextMinX: CGFloat = 4 + resolvedLineSpacing * header.leading
        let contentMinX = header.contentMinX(lineSpacing: resolvedLineSpacing)
        let contextWidth = contentMinX - contextMinX
        let contentMaxX: CGFloat = min(size.width - 18, size.width * 0.96)
        let staffSpaceCapacity = horizontalStaffSpaceCapacity(
            size: size,
            lineSpacing: resolvedLineSpacing, header: header
        )

        let topPadding = topPaddingUnits * resolvedLineSpacing
        let trebleTopLineY = topPadding + trebleExtraAboveUnits * resolvedLineSpacing
        let trebleBottomLineY = trebleTopLineY + resolvedLineSpacing * 4
        let bassTopLineY = trebleBottomLineY + interStaffGapUnits * resolvedLineSpacing
        let bassBottomLineY = bassTopLineY + resolvedLineSpacing * 4

        let headerFrame = GrandStaffStaffGeometry.Frame(state: staffState, origin: trebleTopLineY,
            gap: interStaffGapUnits * resolvedLineSpacing, unit: resolvedLineSpacing)
        let geometry: GrandStaffStaffGeometry? = if staffState == .standard && staffRegions.isEmpty {
            nil
        } else {
            GrandStaffStaffGeometry(header: headerFrame,
                scoreLayout: staffLayout, regions: staffRegions, origin: trebleTopLineY, gap: interStaffGapUnits * resolvedLineSpacing,
                unit: resolvedLineSpacing)
        }
        func lineTop(_ x: Double, _ blend: Double) -> CGFloat {
            geometry?.topY(atNormalizedX: x / staffSpaceCapacity, staffBlend: blend)
                ?? (trebleTopLineY + (bassTopLineY - trebleTopLineY) * blend)
        }
        let wedgePoints = wedges.flatMap { [$0.start, $0.end] }
        let wedgeBounds = wedgePoints.map { point -> (CGFloat, CGFloat) in
            let center = lineTop(point.x, point.staffBlend)
                + resolvedLineSpacing * point.y
            let halfSpread = resolvedLineSpacing * max(0.4, point.spread / 2 + max(0, engravingMetrics.hairpinThickness - 0.16) / 2)
            return (center - halfSpread, center + halfSpread)
        }
        let noteLineBounds = noteLines.flatMap { line in
            let enclosurePadding = [line.leadingEnclosure, line.trailingEnclosure]
                .filter { !$0.isEmpty }.map { Double($0.boundingRect.height) / 2 }.max() ?? 0
            let padding = max(enclosurePadding, line.wave?.halfHeight(metrics: engravingMetrics) ?? 0.2 * line.editorialScale)
                + (line.label.map { hypot($0.bounds.width / 2, $0.bounds.height + 0.2) } ?? 0)
            return [line.start, line.end].map { endpoint -> (CGFloat, CGFloat) in
                let center = lineTop(endpoint.x, endpoint.staffBlend)
                    + resolvedLineSpacing * endpoint.y
                return (center - resolvedLineSpacing * padding, center + resolvedLineSpacing * padding)
            }
        }
        let lineExtents = directionLines.flatMap(\.verticalExtents) + endings.flatMap(\.verticalExtents)
        let directionLineBounds = lineExtents.map { extent -> (CGFloat, CGFloat) in
            let center = lineTop(extent.point.x, extent.point.staffBlend)
                + resolvedLineSpacing * extent.point.y
            return (center + resolvedLineSpacing * extent.range.lowerBound,
                center + resolvedLineSpacing * extent.range.upperBound)
        }
        let headerMeterBounds = header.meters.map { staff, ink -> (CGFloat, CGFloat) in
            let physical = headerFrame.staff(staff)
            let center = physical.y(Double(physical.centerStep))
            return (center - ink.bounds.maxY * resolvedLineSpacing, center - ink.bounds.minY * resolvedLineSpacing)
        }
        let headerKeyBounds: [(CGFloat, CGFloat)] = [1, 2].compactMap { staff in
            guard let run = header.keys[staff] else { return nil }
            let steps = run.additionalInkStaffSteps(scale: 1)
            guard let low = steps.min(), let high = steps.max() else { return nil }
            let physical = headerFrame.staff(staff)
            return (physical.y(Double(high)), physical.y(Double(low)))
        }
        let measuredMarkBounds = boundsMarks.compactMap { mark -> (CGFloat, CGFloat)? in
            if let bounds = mark.verticalMarkBounds(staffBottomDistance:
                    Double((bassBottomLineY - trebleBottomLineY) / resolvedLineSpacing)) {
                return (trebleBottomLineY + bounds.minY * resolvedLineSpacing,
                        trebleBottomLineY + bounds.maxY * resolvedLineSpacing)
            }
            guard let bounds = mark.pointInkBounds(metrics: engravingMetrics) else { return nil }
            let baseline = mark.pointBaselineFromStaffBottom(metrics: engravingMetrics)
            let staffBottom: CGFloat
            if mark.pitchGestureInk != nil {
                let frame = GrandStaffStaffGeometry.Frame(state: .init(staffLayout, at: mark.tick),
                    origin: trebleTopLineY, gap: interStaffGapUnits * resolvedLineSpacing, unit: resolvedLineSpacing)
                staffBottom = frame.staff(mark.staffNumber).bottom
            } else {
                staffBottom = mark.staffNumber >= 2 ? bassBottomLineY : trebleBottomLineY
            }
            let y = staffBottom + baseline * resolvedLineSpacing
            return (y - bounds.maxY * resolvedLineSpacing, y - bounds.minY * resolvedLineSpacing)
        }
        let headerClefBounds = header.clefs.map { staff, run -> (CGFloat, CGFloat) in
            let baseline = headerFrame.staff(staff).y(Double(run.staffStep)) - run.verticalOffset * resolvedLineSpacing
            let unit = resolvedLineSpacing * run.scale
            return (baseline - run.ink.bounds.maxY * unit, baseline - run.ink.bounds.minY * unit)
        }
        // Reserve the full score's largest printed staff frame, not just the
        // state of the current scroll position.
        let frames = allStaffStates.map { GrandStaffStaffGeometry.Frame(state: $0,
            origin: trebleTopLineY, gap: interStaffGapUnits * resolvedLineSpacing, unit: resolvedLineSpacing) }
        let frameMinY = frames.flatMap { frame in
            [frame.upper.y(Double(bounds.maxTrebleStep)), frame.lower.y(Double(bounds.maxBassStep))]
        }.min() ?? 0
        let frameMaxY = frames.flatMap { frame in
            [frame.bottom, frame.upper.y(Double(bounds.minTrebleStep)), frame.lower.y(Double(bounds.minBassStep))]
        }.max() ?? 0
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
            contextMinY: min(0, frameMinY, headerClefBounds.map(\.0).min() ?? 0, headerMeterBounds.map(\.0).min() ?? 0, headerKeyBounds.map(\.0).min() ?? 0, wedgeBounds.map(\.0).min() ?? 0, measuredMarkBounds.map(\.0).min() ?? 0, noteLineBounds.map(\.0).min() ?? 0, directionLineBounds.map(\.0).min() ?? 0),
            contextMaxY: max(frameMaxY, totalHeightUnits * resolvedLineSpacing, headerClefBounds.map(\.1).max() ?? 0, headerMeterBounds.map(\.1).max() ?? 0, headerKeyBounds.map(\.1).max() ?? 0, wedgeBounds.map(\.1).max() ?? 0,
                measuredMarkBounds.map(\.1).max() ?? 0, noteLineBounds.map(\.1).max() ?? 0, directionLineBounds.map(\.1).max() ?? 0),
            staffStepBounds: bounds,
            tremoloHeadroomStaffSpaces: tremoloHeadroomStaffSpaces,
            engravingMetrics: engravingMetrics
        )

        return Layout(
            size: CGSize(width: size.width, height: canvasMetrics.requiredHeight),
            context: context,
            header: header,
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
            staffGeometry: geometry, engravingMetrics: engravingMetrics
        )
    }

    func horizontalStaffSpaceCapacity(size: CGSize, lineSpacing: CGFloat, header: Header = .init(context: nil)) -> Double {
        let resolvedLineSpacing = max(8, min(Self.maximumLineSpacing, lineSpacing))
        let contentMinX = header.contentMinX(lineSpacing: resolvedLineSpacing)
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


}
