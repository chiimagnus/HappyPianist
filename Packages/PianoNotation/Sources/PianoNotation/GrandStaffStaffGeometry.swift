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

    struct State: Equatable {
        let staves: [Int: ScoreStaffLayout.Definition]
        let groups: [ScoreStaffLayout.GroupSpan]
        var symbols: [ScoreStaffLayout.GroupSymbol] { groups.compactMap(\.symbol) }
        var staffNumbers: [Int] { staves.keys.sorted() }

        static let standard = Self(staves: [1: .init(), 2: .init()], groups: [
            .init(identity: .neutral, memberPartIDs: [], staffNumbers: [1, 2],
                  startTick: 0, endTick: .max, symbol: .grandStaff)
        ])

        init(staves: [Int: ScoreStaffLayout.Definition], groups: [ScoreStaffLayout.GroupSpan]) {
            self.staves = staves
            self.groups = groups
        }

        init(_ layout: ScoreStaffLayout, at tick: Int) {
            if layout.staves.isEmpty {
                self.init(staves: Self.standard.staves,
                          groups: layout.groupSpans.isEmpty ? Self.standard.groups : layout.groups(atTick: tick))
            } else {
                self.init(staves: Dictionary(uniqueKeysWithValues: layout.staves.keys.map {
                    ($0, layout.pianoDefinition(staffNumber: $0, atTick: tick))
                }), groups: layout.groups(atTick: tick))
            }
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

    func topY(atNormalizedX x: Double, staffAnchor: GrandStaffStaffAnchor) -> CGFloat {
        staffAnchor.y { reference in
            (reference.tick.map { frame(atTick: $0) } ?? frame(at: x)).staff(reference.staff).top
        }
    }

    func frame(atTick tick: Int) -> Frame {
        Frame(state: State(scoreLayout, at: tick), origin: origin, gap: gap, unit: unit, gaps: gaps)
    }

    func frame(at x: Double) -> Frame {
        guard let region = regions.first(where: { x >= $0.startX && x < $0.endX })
                ?? (x < (regions.first?.startX ?? 0) ? regions.first : regions.last) else { return header }
        return Frame(state: region.state, origin: origin, gap: gap, unit: unit, gaps: gaps)
    }

    static func regions(_ layout: ScoreStaffLayout, activeRange: Range<Int>?, normalized: (Int) -> Double) -> [Region] {
        guard !layout.staves.isEmpty || !layout.groupSpans.isEmpty else { return [] }
        var ticks = Set(layout.staves.values.flatMap { $0.flatMap { [$0.startTick, $0.endTick] } }
                        + layout.groupSpans.flatMap { [$0.startTick, $0.endTick] })
        if let activeRange {
            ticks = ticks.filter { activeRange.contains($0) }
            ticks.insert(activeRange.lowerBound)
            ticks.insert(activeRange.upperBound)
        }
        let ordered = ticks.sorted()
        guard ordered.count > 1 else { return [] }
        let regions = zip(ordered, ordered.dropFirst()).enumerated().compactMap { index, pair -> Region? in
            let start = index == 0 ? -Double.infinity : normalized(pair.0)
            let end = index == ordered.count - 2 ? Double.infinity : normalized(pair.1)
            guard end >= -0.2, start <= 1.2, start < end else { return nil }
            return .init(startX: start, endX: end, phaseOriginX: normalized(pair.0), state: State(layout, at: pair.0))
        }
        return regions
    }

    static func allStates(_ layout: ScoreStaffLayout, range: Range<Int>?) -> [State] {
        let ticks = Set(layout.staves.values.flatMap { $0.flatMap { [$0.startTick, $0.endTick] } }
                        + layout.groupSpans.flatMap { [$0.startTick, $0.endTick] })
        return ticks.filter { range?.contains($0) ?? true }.map { State(layout, at: $0) }
            + [State(layout, at: range?.lowerBound ?? ticks.min() ?? 0)]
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
    func pianoDefinition(staffNumber: Int, atTick tick: Int) -> Definition {
        definition(staffNumber: staffNumber, atTick: tick)
            ?? .init(isPresent: staves.isEmpty && (1...2).contains(staffNumber))
    }
}
