import CoreGraphics
import MusicCore

struct GrandStaffNotationViewportLayoutService {
    static let maximumLineSpacing: CGFloat = 22

    struct StaffStepBounds: Equatable, Sendable {
        let ranges: [Int: ClosedRange<Int>]
        static let `default` = Self(ranges: [1: 0...8, 2: 0...8])
        func range(_ staff: Int) -> ClosedRange<Int> { ranges[staff] ?? 0...0 }

        static func resolve(states: [GrandStaffStaffGeometry.State],
                            extents: [GrandStaffStaffGeometry.Extent],
                            overlay: ScoreNotationProjection.Overlay = .empty,
                            related: Set<GrandStaffStaffAnchor.Reference> = []) -> Self {
            var ranges: [Int: ClosedRange<Int>] = [:]
            for state in states {
                for number in state.staffNumbers {
                    let dimensions = GrandStaffStaffGeometry.Dimensions(state.definition(number))
                    guard dimensions.hasStaffCoordinates else { continue }
                    let previous = ranges[number] ?? 0...0
                    ranges[number] = previous.lowerBound...max(previous.upperBound, dimensions.centerStep * 2)
                }
            }
            for entry in extents where overlay.contains(tick: entry.tick, source: entry.sourceLocation)
                || related.contains(entry.reference) {
                let previous = ranges[entry.staffNumber] ?? 0...0
                ranges[entry.staffNumber] = min(previous.lowerBound, entry.step)...max(previous.upperBound, entry.step)
            }
            return .init(ranges: ranges)
        }
    }

    /// Measured once before selecting the scrolling window. All consumers use
    /// the same fixed-header positions, including an unusually wide written key or clef.
    struct Header: Equatable {
        let clefs: [Int: GrandStaffClefInk.Placement]
        let keys: [Int: GrandStaffKeyLayout.Run]
        let meters: [Int: GrandStaffMeterInk.Placement]
        let groups: GrandStaffGroupLayout
        let groupMeters: [GrandStaffGroupMeterInk]
        let keyOrigin: Double
        let meterOrigin: Double
        let leading: Double
        let width: Double

        init(context: GrandStaffNotationContext?, staffState: GrandStaffStaffGeometry.State = .standard,
             metrics: GrandStaffEngravingMetrics = .init(), frame: GrandStaffStaffGeometry.Frame? = nil,
             abbreviations: Bool = false) {
            let frame = frame ?? .init(state: staffState, origin: 0,
                gap: GrandStaffStaffGeometry.minimumGap, unit: 1)
            let groups = GrandStaffGroupLayout(frame: frame, abbreviations: abbreviations, metrics: metrics)
            self.groups = groups
            let groupMeters = GrandStaffGroupMeterInk.make((context?.meters ?? [:]).sorted { $0.key < $1.key }.map {
                .init(id: String($0.key), staff: $0.key, meter: $0.value)
            }, frame: frame, metrics: metrics)
            self.groupMeters = groupMeters
            let groupedStaffs = Set(groupMeters.flatMap(\.sourceIDs))
            var clefs: [Int: GrandStaffClefInk.Placement] = [:]
            var keys: [Int: GrandStaffKeyLayout.Run] = [:]
            var meters: [Int: GrandStaffMeterInk.Placement] = [:]
            for staff in staffState.staffNumbers where staffState.definition(staff).printsStaff {
                let dimensions = GrandStaffStaffGeometry.Dimensions(staffState.definition(staff))
                guard dimensions.hasStaffCoordinates, dimensions.hasInkCoordinates,
                      dimensions.inkScale > 0 else { continue }
                clefs[staff] = context?.headerClef(staffNumber: staff, dimensions: dimensions, metrics: metrics)
                keys[staff] = context?.keyRun(staffNumber: staff, dimensions: dimensions, metrics: metrics)
                if !groupedStaffs.contains(String(staff)), let meter = context?.meters[staff] {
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
            let groupBounds = groupMeters.compactMap { $0.placed(in: frame, metrics: metrics)?.ink.bounds }
            let meterRight = (meters.values.map { $0.bounds.maxX } + groupBounds.map(\.maxX)).max().map { meterStart + $0 }
            let clefLeft = clefs.values.map(\.minX).min() ?? 0
            let keyLeft = keys.values.map { $0.horizontalBounds(scale: 1).lowerBound + keyStart }.min() ?? 0
            let meterLeft = (meters.values.map { $0.bounds.minX } + groupBounds.map(\.minX)).map { $0 + meterStart }.min() ?? 0
            leading = max(groups.leading, -min(clefLeft, keyLeft, meterLeft))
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

        var staffGeometry: GrandStaffStaffGeometry
        var scopedFrame: GrandStaffStaffGeometry.Frame? = nil
        var engravingMetrics: GrandStaffEngravingMetrics = .init()
        var globalUnit: CGFloat { staffGeometry.unit }
        var currentFrame: GrandStaffStaffGeometry.Frame { scopedFrame ?? staffGeometry.header }
        func staffTopLineY(_ staff: Int) -> CGFloat { currentFrame.staff(staff).top }
        func staffBottomLineY(_ staff: Int) -> CGFloat { currentFrame.staff(staff).bottom }

        func frame(at x: Double) -> GrandStaffStaffGeometry.Frame {
            scopedFrame ?? staffGeometry.frame(at: x)
        }

        func scoped(at x: Double, staffNumber: Int) -> Self {
            guard scopedFrame == nil else { return self }
            return scoped(to: staffGeometry.frame(at: x), staffNumber: staffNumber)
        }

        func scoped(atTick tick: Int, staffNumber: Int, atSource source: ScoreSourceLocation? = nil) -> Self {
            guard scopedFrame == nil else { return self }
            return scoped(to: staffGeometry.frame(atTick: tick, atSource: source), staffNumber: staffNumber)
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
            return result
        }

        func prints(at x: Double, staffNumber: Int) -> Bool {
            frame(at: x).staff(staffNumber).prints
        }

        func staffY(_ step: Double, staffNumber: Int) -> CGFloat {
            currentFrame.staff(staffNumber).y(step)
        }

        func prints(atTick tick: Int, staffNumber: Int, atSource source: ScoreSourceLocation? = nil) -> Bool {
            staffGeometry.frame(atTick: tick, atSource: source).staff(staffNumber).prints
        }

        func staffLinePoint(x: Double, staffAnchor: GrandStaffStaffAnchor, y: Double) -> CGPoint {
            let top = staffGeometry.topY(atNormalizedX: x / horizontalStaffSpaceCapacity, staffAnchor: staffAnchor)
            return .init(x: contentMinX + x * globalUnit, y: top + y * globalUnit)
        }

        func staffTopStep(_ staff: Int) -> Int { currentFrame.staff(staff).topStep }
        func staffCenterStep(_ staff: Int) -> Int { currentFrame.staff(staff).centerStep }

        func xPosition(_ normalized: Double, clamped: Bool = true) -> CGFloat {
            let position = clamped ? max(-0.2, min(1.2, normalized)) : normalized
            return contentMinX + CGFloat(position) * (contentMaxX - contentMinX)
        }

        func yPosition(staffStep: Int, staffNumber: Int) -> CGFloat {
            currentFrame.staff(staffNumber).y(Double(staffStep))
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
        attributeChanges: [GrandStaffNotationAttributeChange] = [],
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
        writtenMeasures: GrandStaffWrittenMeasureLayout = .init(),
        staffRegions: [GrandStaffStaffGeometry.Region] = [],
        allStaffStates: [GrandStaffStaffGeometry.State] = [],
        writtenStaffDistances: [Int: Double] = [:],
        contentStaffNumbers: Set<Int> = [],
        engravingMetrics: GrandStaffEngravingMetrics = .init()
    ) -> Layout {
        let unit = max(8, min(Self.maximumLineSpacing, lineSpacing))
        let states = [staffState] + allStaffStates
        let bounds = staffStepBounds ?? {
            var ranges: [Int: ClosedRange<Int>] = [:]
            for number in staffState.staffNumbers {
                let dim = GrandStaffStaffGeometry.Dimensions(staffState.definition(number))
                guard dim.hasStaffCoordinates else { continue }
                let steps = items.filter { $0.staffNumber == number }.flatMap {
                    [$0.staffStep] + $0.measuredHeadStaffSteps(metrics: engravingMetrics, dimensions: dim)
                        + ($0.accidentalLayout?.writtenInkStaffSteps(dimensions: dim) ?? [])
                } + [0, dim.centerStep * 2]
                ranges[number] = (steps.min() ?? 0)...(steps.max() ?? 0)
            }
            return StaffStepBounds(ranges: ranges)
        }()

        func above(_ number: Int, in state: GrandStaffStaffGeometry.State) -> CGFloat {
            let definition = state.definition(number)
            let dim = GrandStaffStaffGeometry.Dimensions(definition)
            guard definition.printsStaff, dim.hasStaffCoordinates else { return 0 }
            return CGFloat(max(0, dim.baseline(bounds.range(number).upperBound) - dim.height))
        }
        func below(_ number: Int, in state: GrandStaffStaffGeometry.State) -> CGFloat {
            let definition = state.definition(number)
            let dim = GrandStaffStaffGeometry.Dimensions(definition)
            guard definition.printsStaff, dim.hasStaffCoordinates else { return 0 }
            return CGFloat(max(0, -dim.baseline(bounds.range(number).lowerBound)))
        }
        func occupied(_ state: GrandStaffStaffGeometry.State) -> [Int] {
            state.staffNumbers.filter {
                let definition = state.definition($0)
                return definition.occupiesSpace && GrandStaffStaffGeometry.Dimensions(definition).hasStaffCoordinates
            }
        }

        let boundsMarks = marks + writtenPointMarks
        let laneMarks = boundsMarks.filter { !$0.followsNotePitch && $0.writtenPosition?.defaultY == nil }
        let topMarkLevel = laneMarks.filter { $0.placement == .above }.map(\.collisionLevel).max()
        let bottomMarkLevel = laneMarks.filter { $0.placement == .below }.map(\.collisionLevel).max()
        let topPadding: CGFloat = max(2.6, topMarkLevel.map { 5.2 + CGFloat($0) * 1.35 } ?? 0)
        let bottomPadding: CGFloat = max(1.8, bottomMarkLevel.map { 3.2 + CGFloat($0) * 1.35 } ?? 0)
        let minimumGap = CGFloat(GrandStaffStaffGeometry.minimumGap)
        let gapUnits = GrandStaffStaffGeometry.gaps(states: states, ranges: bounds.ranges,
            contentStaffNumbers: contentStaffNumbers, writtenStaffDistances: writtenStaffDistances).mapValues { CGFloat($0) }
        let topExtra = states.compactMap { state in
            occupied(state).first.map { above($0, in: state) }
        }.max() ?? 0
        let origin = topPadding * unit + topExtra * unit
        let gaps = gapUnits.mapValues { $0 * unit }
        func frame(_ state: GrandStaffStaffGeometry.State) -> GrandStaffStaffGeometry.Frame {
            .init(state: state, origin: origin, gap: minimumGap * unit, unit: unit, gaps: gaps)
        }
        let headerFrame = frame(staffState)
        let header = measuredHeader ?? Header(context: context, staffState: staffState,
            metrics: engravingMetrics, frame: headerFrame)
        let geometry = GrandStaffStaffGeometry(header: headerFrame, scoreLayout: staffLayout,
            regions: staffRegions, origin: origin, gap: minimumGap * unit, unit: unit, gaps: gaps,
            writtenMeasures: writtenMeasures)
        let frames = states.map(frame).filter(\.isRepresentable)
        let totalHeightUnits = states.compactMap { state -> CGFloat? in
            let unitFrame = GrandStaffStaffGeometry.Frame(state: state, origin: topPadding + topExtra,
                gap: minimumGap, unit: 1, gaps: gapUnits)
            guard unitFrame.isRepresentable else { return nil }
            return unitFrame.bottom + (occupied(state).last.map { below($0, in: state) } ?? 0) + bottomPadding
        }.max() ?? (topPadding + bottomPadding)

        let noteWidth = unit * engravingMetrics.noteheadViewportBounds.width
        let noteHeight = unit * engravingMetrics.noteheadViewportBounds.height
        let noteheadColumnWidth = unit * engravingMetrics.noteheadColumnWidth
        let smuflFontSize = unit * engravingMetrics.smuflEmSize
        let contextMinX: CGFloat = 4 + unit * header.leading
        let contentMinX = header.contentMinX(lineSpacing: unit)
        let contextWidth = contentMinX - contextMinX
        let contentMaxX: CGFloat = min(size.width - 18, size.width * 0.96)
        let capacity = horizontalStaffSpaceCapacity(size: size, lineSpacing: unit, header: header)
        func lineTop(_ x: Double, _ anchor: GrandStaffStaffAnchor) -> CGFloat {
            geometry.topY(atNormalizedX: x / capacity, staffAnchor: anchor)
        }
        let wedgeBounds = wedges.flatMap { [$0.start, $0.end] }.map { point -> (CGFloat, CGFloat) in
            let center = lineTop(point.x, point.staffAnchor) + unit * point.y
            let half = unit * max(0.4, point.spread / 2 + max(0, engravingMetrics.hairpinThickness - 0.16) / 2)
            return (center - half, center + half)
        }
        let noteLineBounds = noteLines.flatMap { line in
            let enclosure = [line.leadingEnclosure, line.trailingEnclosure].filter { !$0.isEmpty }
                .map { Double($0.boundingRect.height) / 2 }.max() ?? 0
            let padding = max(enclosure, line.wave?.halfHeight(metrics: engravingMetrics) ?? 0.2 * line.editorialScale)
                + (line.label.map { hypot($0.bounds.width / 2, $0.bounds.height + 0.2) } ?? 0)
            return [line.start, line.end].map { endpoint -> (CGFloat, CGFloat) in
                let center = lineTop(endpoint.x, endpoint.staffAnchor) + unit * endpoint.y
                return (center - unit * padding, center + unit * padding)
            }
        }
        let lineBounds = (directionLines.flatMap(\.verticalExtents) + endings.flatMap(\.verticalExtents)).map {
            extent -> (CGFloat, CGFloat) in
            let center = lineTop(extent.point.x, extent.point.staffAnchor) + unit * extent.point.y
            return (center + unit * extent.range.lowerBound, center + unit * extent.range.upperBound)
        }
        let headerMeterBounds = header.meters.map { staff, ink -> (CGFloat, CGFloat) in
            let physical = headerFrame.staff(staff)
            let center = physical.y(Double(physical.centerStep))
            return (center - ink.bounds.maxY * unit, center - ink.bounds.minY * unit)
        }
        let headerKeyBounds = header.keys.compactMap { staff, run -> (CGFloat, CGFloat)? in
            let steps = run.additionalInkStaffSteps(scale: 1)
            guard let low = steps.min(), let high = steps.max() else { return nil }
            let physical = headerFrame.staff(staff)
            return (physical.y(Double(high)), physical.y(Double(low)))
        }
        let measuredMarkBounds = boundsMarks.compactMap { mark -> (CGFloat, CGFloat)? in
            let frame = geometry.frame(atTick: mark.tick, atSource: mark.sourceLocation)
            guard frame.isRepresentable, frame.staff(mark.staffNumber).prints else { return nil }
            if let bounds = mark.verticalMarkBounds(staffBottom: { Double(frame.staff($0).bottom / unit) }) {
                return (bounds.minY * unit, bounds.maxY * unit)
            }
            guard let bounds = mark.pointInkBounds(metrics: engravingMetrics) else { return nil }
            let baseline = mark.pointBaselineFromStaffBottom(metrics: engravingMetrics)
            let y = frame.staff(mark.staffNumber).bottom + baseline * unit
            return (y - bounds.maxY * unit, y - bounds.minY * unit)
        }
        let headerClefBounds = header.clefs.map { staff, run -> (CGFloat, CGFloat) in
            let baseline = headerFrame.staff(staff).y(Double(run.staffStep)) - run.verticalOffset * unit
            let inkUnit = unit * run.scale
            return (baseline - run.ink.bounds.maxY * inkUnit, baseline - run.ink.bounds.minY * inkUnit)
        }
        let inkRanges = frames.flatMap { frame in
            frame.staffNumbers.compactMap { number -> (CGFloat, CGFloat)? in
                let staff = frame.staff(number)
                guard staff.prints else { return nil }
                let range = bounds.range(number)
                return (staff.y(Double(range.upperBound)) - noteHeight * staff.inkScale * 0.9,
                        staff.y(Double(range.lowerBound)) + noteHeight * staff.inkScale * 0.9)
            }
        }
        let groupMeterBounds = header.groupMeters.compactMap { value -> (CGFloat, CGFloat)? in
            guard let placed = value.placed(in: headerFrame, metrics: engravingMetrics) else { return nil }
            let center = headerFrame.origin + placed.centerY * unit
            return (center - placed.ink.bounds.maxY * unit, center - placed.ink.bounds.minY * unit)
        }
        let inlineGroupMeterBounds = attributeChanges.flatMap { change in
            let frame = geometry.frame(atTick: change.tick)
            return change.groupMeters.compactMap { value -> (CGFloat, CGFloat)? in
                guard let placed = value.placed(in: frame, metrics: engravingMetrics) else { return nil }
                let center = frame.origin + placed.centerY * unit
                return (center - placed.ink.bounds.maxY * unit, center - placed.ink.bounds.minY * unit)
            }
        }
        let groupNameBounds = header.groups.entries.flatMap { entry in
            entry.name?.placedRuns(in: headerFrame).map { run -> (CGFloat, CGFloat) in
                let bounds = run.path.boundingBoxOfPath
                return (headerFrame.origin - bounds.maxY * unit, headerFrame.origin - bounds.minY * unit)
            } ?? []
        }
        let contextBounds = headerClefBounds + headerMeterBounds + headerKeyBounds + groupNameBounds + groupMeterBounds + inlineGroupMeterBounds
            + wedgeBounds + measuredMarkBounds + noteLineBounds + lineBounds
        let finiteBounds = contextBounds.filter {
            GrandStaffStaffGeometry.Dimensions.canRepresent([Double($0.0 / unit), Double($0.1 / unit)])
        }
        let maxInkScale = frames.flatMap { frame in
            frame.staffNumbers.map { frame.staff($0) }.filter(\.prints).map(\.inkScale)
        }.max() ?? 1
        let canvas = canvasMetrics(lineSpacing: unit, inkRanges: inkRanges,
            contextMinY: min(0, finiteBounds.map(\.0).min() ?? 0),
            contextMaxY: max(totalHeightUnits * unit, frames.map(\.bottom).max() ?? 0,
                            finiteBounds.map(\.1).max() ?? 0),
            maximumInkScale: maxInkScale, tremoloHeadroomStaffSpaces: tremoloHeadroomStaffSpaces,
            engravingMetrics: engravingMetrics)

        return Layout(size: CGSize(width: size.width, height: canvas.requiredHeight),
            context: context, header: header, requiredHeight: canvas.requiredHeight,
            canvasYOffset: canvas.contentYOffset, lineSpacing: unit,
            noteWidth: noteWidth, noteHeight: noteHeight, noteheadColumnWidth: noteheadColumnWidth,
            smuflFontSize: smuflFontSize, contextMinX: contextMinX, contextWidth: contextWidth,
            contentMinX: contentMinX, contentMaxX: contentMaxX,
            horizontalStaffSpaceCapacity: capacity, staffGeometry: geometry, engravingMetrics: engravingMetrics)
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
        inkRanges: [(CGFloat, CGFloat)],
        contextMinY: CGFloat,
        contextMaxY: CGFloat,
        maximumInkScale: CGFloat,
        tremoloHeadroomStaffSpaces: Double,
        engravingMetrics: GrandStaffEngravingMetrics
    ) -> CanvasMetrics {
        var minY = min(contextMinY, inkRanges.map(\.0).min() ?? contextMinY)
        var maxY = max(contextMaxY, inkRanges.map(\.1).max() ?? contextMaxY)
        let beamWidth = lineSpacing * engravingMetrics.beamThickness
        let stemLength = lineSpacing * engravingMetrics.defaultStemLength
        let beamStride = lineSpacing * engravingMetrics.beamSpacing
        let headroom = (stemLength
            + CGFloat(max(0, engravingMetrics.maximumBeamCount - 1)) * beamStride + beamWidth) * maximumInkScale
        let tremolo = lineSpacing * tremoloHeadroomStaffSpaces
        minY -= max(headroom, tremolo)
        maxY += max(headroom * 0.65, tremolo)
        let padding = lineSpacing * 0.8
        return .init(requiredHeight: max(1, maxY - minY + padding * 2),
                     contentYOffset: -minY + padding)
    }
}
