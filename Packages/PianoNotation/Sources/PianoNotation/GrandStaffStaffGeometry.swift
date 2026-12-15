import CoreGraphics
import MusicCore

/// A staff definition changes the printed coordinate system, not the rhythmic
/// coordinate or the performed pitch. Frames and glyphs share that system.
struct GrandStaffStaffGeometry: Equatable {
    static let minimumGap = 4.0
    static let minimumClearance = 1.4
    static let maximumAutomaticGap = 6.0

    /// One vertical spacing rule for preparation, scrolling and paper. Bounds
    /// from a complete score provide a conservative envelope for any slice.
    static func gaps(states: [State], ranges: [Int: ClosedRange<Int>],
                     contentStaffNumbers: Set<Int>, writtenStaffDistances: [Int: Double]) -> [Int: Double] {
        var gaps: [Int: Double] = [:]
        func extent(_ number: Int, state: State, above: Bool) -> Double {
            let definition = state.definition(number), dim = Dimensions(definition)
            guard definition.printsStaff, dim.hasStaffCoordinates else { return 0 }
            let range = ranges[number] ?? 0...0
            return above ? max(0, dim.baseline(range.upperBound) - dim.height)
                : max(0, -dim.baseline(range.lowerBound))
        }
        for state in states {
            let numbers = state.staffNumbers.filter {
                let definition = state.definition($0)
                return definition.occupiesSpace && Dimensions(definition).hasStaffCoordinates
            }
            for (previous, next) in zip(numbers, numbers.dropFirst()) {
                let needed = extent(previous, state: state, above: false) + extent(next, state: state, above: true) + minimumClearance
                let automatic = contentStaffNumbers.contains(previous) || contentStaffNumbers.contains(next)
                    ? max(minimumGap, needed) : min(maximumAutomaticGap, max(minimumGap, needed))
                let gap = writtenStaffDistances[next].map { max(needed, $0) } ?? automatic
                gaps[next] = max(gaps[next] ?? 0, gap)
            }
        }
        return gaps
    }

    struct Extent: Equatable, Sendable {
        let tick: Int
        let staffNumber: Int
        let step: Int
        let sourceLocation: ScoreSourceLocation?

        var reference: GrandStaffStaffAnchor.Reference {
            .init(staff: staffNumber, tick: tick, sourceLocation: sourceLocation)
        }
    }

    struct State: Equatable, Sendable {
        let staves: [Int: ScoreStaffLayout.Definition]
        let groups: [ScoreStaffLayout.GroupSpan]
        var symbols: [ScoreStaffLayout.GroupSymbol] { groups.compactMap(\.symbol) }
        var staffNumbers: [Int] { staves.keys.sorted() }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.staves == rhs.staves && lhs.groups.count == rhs.groups.count
                && zip(lhs.groups, rhs.groups).allSatisfy { a, b in
                    a.identity == b.identity && a.memberPartIDs == b.memberPartIDs
                        && a.staffNumbers == b.staffNumbers && a.symbol == b.symbol
                        && a.barline == b.barline && a.barlineColor == b.barlineColor
                }
        }

        static let standard = Self(staves: [1: .init(), 2: .init()], groups: [
            .init(identity: .neutral, memberPartIDs: [], staffNumbers: [1, 2],
                  startTick: 0, endTick: .max, symbol: .grandStaff)
        ])

        init(staves: [Int: ScoreStaffLayout.Definition], groups: [ScoreStaffLayout.GroupSpan]) {
            self.staves = staves
            self.groups = groups
        }

        init(_ layout: ScoreStaffLayout, at tick: Int, atSource source: ScoreSourceLocation? = nil,
             writtenMeasures: GrandStaffWrittenMeasureLayout = .init()) {
            if writtenMeasures.hasIndependentBoundaries, source != nil, !layout.staves.isEmpty {
                self = Self.mapped(layout, at: tick, source: source, writtenMeasures: writtenMeasures)
                return
            }
            if layout.staves.isEmpty {
                self.init(staves: Self.standard.staves,
                          groups: layout.groupSpans.isEmpty ? Self.standard.groups : layout.groups(atTick: tick, atSource: source))
            } else {
                self.init(staves: Dictionary(uniqueKeysWithValues: layout.staves.keys.map {
                    ($0, layout.pianoDefinition(staffNumber: $0, atTick: tick, atSource: source))
                }), groups: layout.groups(atTick: tick, atSource: source))
            }
        }

        private static func mapped(_ layout: ScoreStaffLayout, at tick: Int, source: ScoreSourceLocation?,
                                   writtenMeasures: GrandStaffWrittenMeasureLayout) -> Self {
            let partByStaff = layout.staves.compactMapValues { spans -> String? in
                let parts = Set(spans.compactMap(\.partID))
                return parts.count == 1 ? parts.first : nil
            }
            let queries = Dictionary(uniqueKeysWithValues: Set(partByStaff.values).compactMap { part in
                writtenMeasures.query(at: tick, source: source, in: part).map { (part, $0) }
            })
            let staves = Dictionary(uniqueKeysWithValues: layout.staves.keys.map { staff -> (Int, ScoreStaffLayout.Definition) in
                guard let part = partByStaff[staff] else {
                    return (staff, layout.pianoDefinition(staffNumber: staff, atTick: tick, atSource: source))
                }
                guard let query = queries[part] else { return (staff, .init(isPresent: false)) }
                return (staff, layout.pianoDefinition(staffNumber: staff, atTick: query.tick, atSource: query.source))
            })
            // Resolve existing group queries in each member Part, then retain
            // only that Part's own present members. Source spans and clearing
            // states still belong to ScoreStaffLayout's existing resolver.
            var groups: [ScoreStaffLayout.GroupSpan] = []
            var members: [ScoreStaffLayout.GroupSpan.Identity: Set<Int>] = [:]
            for part in queries.keys.sorted() {
                guard let query = queries[part] else { continue }
                for group in layout.groups(atTick: query.tick, atSource: query.source) {
                    if case let .part(owner) = group.identity, owner != part { continue }
                    let owned = group.staffNumbers.filter { partByStaff[$0] == part && staves[$0]?.isPresent == true }
                    guard !owned.isEmpty else { continue }
                    if members[group.identity] == nil { groups.append(group) }
                    members[group.identity, default: []].formUnion(owned)
                }
            }
            groups = groups.compactMap { group in
                let numbers = (members[group.identity] ?? []).sorted()
                guard let first = numbers.first, let last = numbers.last else { return nil }
                let symbol = group.symbol.map {
                    ScoreStaffLayout.GroupSymbol(kind: $0.kind, topStaff: first, bottomStaff: last, style: $0.style)
                }
                return .init(identity: group.identity, memberPartIDs: group.memberPartIDs, staffNumbers: numbers,
                    startTick: group.startTick, endTick: group.endTick, symbol: symbol, barline: group.barline,
                    barlineColor: group.barlineColor, name: group.name, abbreviation: group.abbreviation,
                    hasGroupTime: group.hasGroupTime, sourceLocation: group.sourceLocation)
            }
            return .init(staves: staves, groups: groups)
        }

        func definition(_ staff: Int) -> ScoreStaffLayout.Definition {
            staves[staff] ?? .init(isPresent: false)
        }
    }

    struct Region: Equatable {
        let startX: Double
        let endX: Double
        let phaseOriginX: Double
        let state: State
    }

    /// Physical and typographic dimensions in the score's global staff spaces.
    /// Neither local scale changes the MusicXML tenths unit.
    struct Dimensions: Equatable, Sendable {
        let lineCount: Int
        let staffScale: Double
        let inkScale: Double

        static let standard = Self(.init())

        init(_ definition: ScoreStaffLayout.Definition) {
            lineCount = max(0, definition.lineCount)
            staffScale = definition.staffScale
            inkScale = definition.notationScale
        }

        var centerStep: Int { max(0, lineCount - 1) }
        var height: Double { Double(centerStep) * staffScale }
        var hasStaffCoordinates: Bool {
            staffScale >= 0 && Self.canRepresent([staffScale, height])
                && Int(exactly: Double(centerStep) * 2) != nil
        }
        var hasInkCoordinates: Bool {
            inkScale >= 0 && Self.canRepresent([inkScale * 4])
        }

        func baseline(_ step: Int) -> Double { Double(step) * staffScale / 2 }

        /// Resolve global written coordinates within a glyph-scaled local space.
        func localInk(_ value: Double) -> Double { value / (inkScale > 0 ? inkScale : 1) }
        func globalInk(_ value: Double) -> Double { value * inkScale }
        func localX(_ position: GrandStaffWrittenPosition?, automatic: Double, origin: Double) -> Double {
            guard let position else { return automatic }
            return localInk(position.x(automatic: globalInk(automatic), origin: globalInk(origin)))
        }
        func localY(_ position: GrandStaffWrittenPosition?, automaticStep: Int) -> Double {
            let automatic = baseline(automaticStep)
            return localInk(position?.y(automatic: automatic, origin: height) ?? automatic)
        }

        /// Global endpoints and their complete ranges must fit native raster
        /// coordinates before constructing paths or converting staff steps.
        /// This is representability, not a promise to allocate an arbitrary bitmap.
        static func canRepresent(_ coordinates: [Double]) -> Bool {
            coordinates.allSatisfy { value in
                value.isFinite && Int(exactly: ceil(abs(value) * 2
                    * GrandStaffNotationViewportLayoutService.maximumLineSpacing)) != nil
            }
        }

        func staffSteps(lower: Double, upper: Double) -> [Int] {
            guard Self.canRepresent([lower, upper, upper - lower]) else { return [] }
            // A zero-height staff has no distinct pitch-line geometry. Its
            // ink still uses the independent notation size and global unit.
            let stepScale = staffScale > 0 ? staffScale : 1
            return [floor(lower * 2 / stepScale), ceil(upper * 2 / stepScale)]
                .compactMap { Int(exactly: $0) }
        }
    }

    struct Staff: Equatable {
        let definition: ScoreStaffLayout.Definition
        let top: CGFloat
        let spacing: CGFloat
        let inkScale: CGFloat
        var dimensions: Dimensions { .init(definition) }
        var lineCount: Int { dimensions.lineCount }
        var height: CGFloat { CGFloat(max(0, lineCount - 1)) * spacing }
        var bottom: CGFloat { top + height }
        var centerStep: Int { dimensions.centerStep }
        var topStep: Int { dimensions.hasStaffCoordinates ? centerStep * 2 : 0 }
        var prints: Bool { definition.printsStaff && dimensions.hasStaffCoordinates && dimensions.hasInkCoordinates && inkScale > 0 }

        func y(_ step: Double) -> CGFloat { bottom - CGFloat(step) * spacing / 2 }

        /// Drawing already snaps each line to the native pixel grid. Retain
        /// each visible row and every written style transition, coalescing only
        /// consecutive identical strokes that become the same geometry.
        func visibleLineIndices(in clip: ClosedRange<CGFloat>, padding: CGFloat,
                                displayScale: CGFloat, aligned: (CGFloat) -> CGFloat) -> [Int] {
            guard dimensions.hasStaffCoordinates, lineCount > 0, clip.lowerBound.isFinite,
                  clip.upperBound.isFinite, padding.isFinite, displayScale.isFinite, displayScale > 0 else { return [] }
            let lower: Int, upper: Int
            if spacing > 0 {
                let first = floor((bottom - clip.upperBound - padding) / spacing)
                let last = ceil((bottom - clip.lowerBound + padding) / spacing)
                guard last >= 0, first < CGFloat(lineCount),
                      let a = Int(exactly: max(0, min(CGFloat(lineCount - 1), first))),
                      let b = Int(exactly: max(0, min(CGFloat(lineCount - 1), last))) else { return [] }
                lower = a; upper = b
            } else {
                guard top + padding >= clip.lowerBound, top - padding <= clip.upperBound else { return [] }
                lower = 0; upper = lineCount - 1
            }
            guard lower <= upper else { return [] }
            if spacing * displayScale >= 1 { return Array(lower...upper) }
            var indices: Set<Int> = [lower, upper]
            func include(_ value: CGFloat) {
                guard value.isFinite, let index = Int(exactly: max(CGFloat(lower), min(CGFloat(upper), value))) else { return }
                indices.insert(index)
                if index > lower { indices.insert(index - 1) }
                if index < upper { indices.insert(index + 1) }
            }
            if spacing > 0,
               let firstRow = Int(exactly: floor(aligned(y(Double(upper) * 2)) * displayScale)),
               let lastRow = Int(exactly: ceil(aligned(y(Double(lower) * 2)) * displayScale)),
               firstRow <= lastRow {
                for row in firstRow...lastRow {
                    let index = (bottom - CGFloat(row) / displayScale) / spacing
                    include(floor(index)); include(ceil(index))
                }
            }
            for number in definition.lineStyles.keys where number > 0 && number <= lineCount {
                include(CGFloat(number - 1))
            }
            var previous: (y: CGFloat, line: ScoreStaffLayout.Line)?
            return indices.sorted().filter { index in
                let line = definition.lineStyles[index + 1] ?? .init()
                guard line.isVisible else { return false }
                let position = aligned(y(Double(index) * 2))
                if let previous, previous.y == position, previous.line == line { return false }
                previous = (position, line)
                return true
            }
        }

    }

    struct Frame: Equatable {
        let state: State
        let unit: CGFloat
        let staves: [Int: Staff]
        let origin: CGFloat
        var staffNumbers: [Int] { state.staffNumbers }

        init(state: State, origin: CGFloat, gap: CGFloat, unit: CGFloat,
             gaps: [Int: CGFloat] = [:]) {
            self.state = state
            self.unit = unit
            self.origin = origin
            var staves: [Int: Staff] = [:]
            var cursor = origin
            var hasPrevious = false
            for number in state.staffNumbers {
                let definition = state.definition(number)
                let dimensions = Dimensions(definition)
                let top = cursor + (hasPrevious ? gaps[number] ?? gap : 0)
                let staff = Staff(definition: definition, top: top,
                    spacing: unit * dimensions.staffScale, inkScale: dimensions.inkScale)
                staves[number] = staff
                if definition.occupiesSpace && dimensions.hasStaffCoordinates {
                    cursor = staff.bottom
                    hasPrevious = true
                }
            }
            self.staves = staves
        }

        func staff(_ number: Int) -> Staff {
            staves[number] ?? .init(definition: .init(isPresent: false),
                                    top: origin, spacing: unit, inkScale: 1)
        }
        var occupiedStaffNumbers: [Int] {
            staffNumbers.filter { staff($0).definition.occupiesSpace && staff($0).dimensions.hasStaffCoordinates }
        }
        var top: CGFloat { occupiedStaffNumbers.first.map { staff($0).top } ?? origin }
        var bottom: CGFloat { occupiedStaffNumbers.last.map { staff($0).bottom } ?? origin }
        var isRepresentable: Bool {
            Dimensions.canRepresent([Double(top / unit), Double(bottom / unit)])
        }
    }

    let header: Frame
    let scoreLayout: ScoreStaffLayout
    let regions: [Region]
    let origin: CGFloat
    let gap: CGFloat
    let unit: CGFloat
    var gaps: [Int: CGFloat] = [:]
    var writtenMeasures: GrandStaffWrittenMeasureLayout = .init()

    func topY(atNormalizedX x: Double, staffAnchor: GrandStaffStaffAnchor) -> CGFloat {
        staffAnchor.y { reference in
            (reference.tick.map { frame(atTick: $0, atSource: reference.sourceLocation) } ?? frame(at: x)).staff(reference.staff).top
        }
    }

    func frame(atTick tick: Int, atSource source: ScoreSourceLocation? = nil) -> Frame {
        Frame(state: State(scoreLayout, at: tick, atSource: source, writtenMeasures: writtenMeasures),
            origin: origin, gap: gap, unit: unit, gaps: gaps)
    }

    func frame(at x: Double) -> Frame {
        guard let region = regions.first(where: { x >= $0.startX && x < $0.endX })
                ?? (x < (regions.first?.startX ?? 0) ? regions.first : regions.last) else { return header }
        return Frame(state: region.state, origin: origin, gap: gap, unit: unit, gaps: gaps)
    }

    private static func positions(_ layout: ScoreStaffLayout, overlay: ScoreNotationProjection.Overlay,
                                  measures: [ScoreMeasureSpan]) -> Set<GrandStaffHorizontalSpacingService.Position> {
        typealias Position = GrandStaffHorizontalSpacingService.Position
        let declared = layout.staves.values.flatMap { $0 }.map {
            Position(tick: $0.startTick, source: $0.sourceLocation)
        } + layout.groupSpans.map { Position(tick: $0.startTick, source: $0.sourceLocation) }
        let neutralEnds = layout.staves.values.flatMap { $0 }.filter { $0.sourceLocation == nil }.map {
            Position(tick: $0.endTick)
        }
        var result = Set(declared + neutralEnds)
        if let selected = overlay.activeMeasureOccurrences {
            result = result.filter { overlay.contains(tick: $0.tick, source: $0.source) }
            for measure in measures where selected.contains(measure.occurrenceID) {
                if !result.contains(where: { $0.tick == measure.startTick && $0.source?.measure == measure.occurrenceID }) {
                    result.insert(.init(tick: measure.startTick, source: .init(measure: measure.occurrenceID)))
                }
            }
        } else if let range = overlay.activeTickRange {
            result = result.filter { $0.tick >= range.lowerBound && $0.tick <= range.upperBound }
            if !result.contains(where: { $0.tick == range.lowerBound }) {
                result.insert(.init(tick: range.lowerBound))
            }
        }
        return result
    }

    // Absolute staff-state anchors belong to immutable score preparation.
    // A selected paper range can introduce additional boundary states.
    struct RegionPoint: Sendable {
        let x: Double
        let tick: Int
        let source: ScoreSourceLocation?
        let state: State
    }

    static func regionPoints(_ layout: ScoreStaffLayout, overlay: ScoreNotationProjection.Overlay = .empty,
                             measures: [ScoreMeasureSpan], writtenMeasures: GrandStaffWrittenMeasureLayout = .init(),
                             position: (Int, ScoreSourceLocation?) -> Double) -> [RegionPoint] {
        guard !layout.staves.isEmpty || !layout.groupSpans.isEmpty else { return [] }
        return positions(layout, overlay: overlay, measures: measures).map {
            .init(x: position($0.tick, $0.source), tick: $0.tick, source: $0.source,
                  state: State(layout, at: $0.tick, atSource: $0.source, writtenMeasures: writtenMeasures))
        }
    }

    static func regions(_ points: [RegionPoint], normalized: (Double) -> Double) -> [Region] {
        let states = points.map { point in
            RegionPoint(x: normalized(point.x), tick: point.tick, source: point.source, state: point.state)
        }.sorted { lhs, rhs in
            if lhs.x != rhs.x { return lhs.x < rhs.x }
            if let a = lhs.source, let b = rhs.source {
                let ma = a.measure.sourceMeasureID, mb = b.measure.sourceMeasureID
                let ownerA = (a.measure.occurrenceIndex, ma.sourceMeasureIndex, ma.partID,
                    ma.sourceNumberToken == nil ? 0 : 1, ma.sourceNumberToken ?? "")
                let ownerB = (b.measure.occurrenceIndex, mb.sourceMeasureIndex, mb.partID,
                    mb.sourceNumberToken == nil ? 0 : 1, mb.sourceNumberToken ?? "")
                if ownerA != ownerB { return ownerA < ownerB }
                // A bare owner is the column's broad snapshot, not a later
                // declaration. Apply precise source declarations after it.
                // Querying that owner still includes all applicable attributes.
                if (a.elementPath == nil) != (b.elementPath == nil) { return a.elementPath == nil }
                if let ap = a.elementPath, let bp = b.elementPath, ap != bp {
                    return ap.lexicographicallyPrecedes(bp)
                }
            } else if (lhs.source == nil) != (rhs.source == nil) {
                return lhs.source == nil
            }
            return lhs.tick < rhs.tick
        }
        var distinct: [(x: Double, state: State)] = []
        for state in states {
            if distinct.last?.x == state.x { distinct[distinct.count - 1] = (state.x, state.state) }
            else { distinct.append((state.x, state.state)) }
        }
        return distinct.indices.compactMap { index in
            let start = index == 0 ? -Double.infinity : distinct[index].x
            let end = index + 1 == distinct.count ? Double.infinity : distinct[index + 1].x
            guard end >= -0.2, start <= 1.2, start < end else { return nil }
            return .init(startX: start, endX: end, phaseOriginX: distinct[index].x, state: distinct[index].state)
        }
    }

    private struct VerticalStaff: Hashable {
        let number: Int
        let lineCount: Int
        let staffScale: Double
        let inkScale: Double
        let printsStaff: Bool
        let occupiesSpace: Bool

        init(number: Int, definition: ScoreStaffLayout.Definition) {
            let dimensions = Dimensions(definition)
            self.number = number
            lineCount = dimensions.lineCount
            staffScale = dimensions.staffScale
            inkScale = dimensions.inkScale
            printsStaff = definition.printsStaff
            occupiesSpace = definition.occupiesSpace
        }
    }

    // Repeated measures with the same vertical geometry contribute the same
    // extrema. Actual source/group states remain intact in regionPoints.
    static func verticalStates(_ states: [State]) -> [State] {
        var seen: Set<[VerticalStaff]> = []
        return states.filter { state in
            seen.insert(state.staffNumbers.map {
                VerticalStaff(number: $0, definition: state.definition($0))
            }).inserted
        }
    }

    static func allStates(_ layout: ScoreStaffLayout, overlay: ScoreNotationProjection.Overlay = .empty,
                          measures: [ScoreMeasureSpan] = [], writtenMeasures: GrandStaffWrittenMeasureLayout = .init(),
                          related: Set<GrandStaffStaffAnchor.Reference> = []) -> [State] {
        if overlay.activeMeasureOccurrences != nil {
            return positions(layout, overlay: overlay, measures: measures).map {
                State(layout, at: $0.tick, atSource: $0.source, writtenMeasures: writtenMeasures)
            } + related.compactMap { reference in
                reference.tick.map { State(layout, at: $0, atSource: reference.sourceLocation, writtenMeasures: writtenMeasures) }
            }
        }
        let range = overlay.activeTickRange
        let ticks = Set(layout.staves.values.flatMap { $0.flatMap { [$0.startTick, $0.endTick] } }
                        + layout.groupSpans.flatMap { [$0.startTick, $0.endTick] })
        let declared = layout.staves.values.flatMap { $0 }.filter { range?.contains($0.startTick) ?? true }
            .map { State(layout, at: $0.startTick, atSource: $0.sourceLocation, writtenMeasures: writtenMeasures) }
        return declared + ticks.filter { range?.contains($0) ?? true }.map { State(layout, at: $0, writtenMeasures: writtenMeasures) }
            + [State(layout, at: range?.lowerBound ?? ticks.min() ?? 0, writtenMeasures: writtenMeasures)]
            + related.compactMap { reference in
                reference.tick.map { State(layout, at: $0, atSource: reference.sourceLocation, writtenMeasures: writtenMeasures) }
            }
    }
}

/// Piano engraving owns the two-staff and contextual size defaults.
extension ScoreStaffLayout.GroupSymbol {
    static let grandStaff = Self(kind: .brace, topStaff: 1, bottomStaff: 2)
}

extension ScoreStaffLayout.Definition {
    var staffScale: Double {
        if let staffSizePercent { return staffSizePercent / 100 }
        switch kind {
        case .cue, .ossia, .editorial: return 0.7
        default: return 1
        }
    }
    var notationScale: Double { notationSizePercent.map { $0 / 100 } ?? staffScale }
}

/// Empty neutral layouts use the piano's ordinary five-line display.
extension ScoreStaffLayout {
    func pianoDefinition(staffNumber: Int, atTick tick: Int, atSource source: ScoreSourceLocation? = nil) -> Definition {
        definition(staffNumber: staffNumber, atTick: tick, atSource: source)
            ?? .init(isPresent: staves.isEmpty && (1...2).contains(staffNumber))
    }
}
