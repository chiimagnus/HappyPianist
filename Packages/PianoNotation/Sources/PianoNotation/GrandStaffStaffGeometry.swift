import CoreGraphics
import MusicCore

/// A staff definition changes the printed coordinate system, not the rhythmic
/// coordinate or the performed pitch. Frames and glyphs share that system.
struct GrandStaffStaffGeometry: Equatable {
    struct State: Equatable {
        let upper: ScoreStaffLayout.Definition
        let lower: ScoreStaffLayout.Definition
        let symbols: [ScoreStaffLayout.GroupSymbol]

        static let standard = Self(upper: .init(), lower: .init(), symbols: [.grandStaff])

        init(upper: ScoreStaffLayout.Definition, lower: ScoreStaffLayout.Definition,
             symbols: [ScoreStaffLayout.GroupSymbol]) {
            self.upper = upper
            self.lower = lower
            self.symbols = symbols
        }

        init(_ layout: ScoreStaffLayout, at tick: Int) {
            self.init(upper: layout.pianoDefinition(staffNumber: 1, atTick: tick),
                      lower: layout.pianoDefinition(staffNumber: 2, atTick: tick),
                      symbols: layout.symbols(atTick: tick).isEmpty ? [.grandStaff] : layout.symbols(atTick: tick))
        }

        func definition(_ staff: Int) -> ScoreStaffLayout.Definition { staff >= 2 ? lower : upper }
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
            lineCount = min(64, max(0, definition.lineCount))
            staffScale = Double(Staff.scale(definition.staffScale))
            inkScale = Double(Staff.scale(definition.notationScale))
        }

        var centerStep: Int { max(0, lineCount - 1) }
        var height: Double { Double(centerStep) * staffScale }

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
        var topStep: Int { centerStep * 2 }
        var prints: Bool { definition.printsStaff && inkScale > 0 }

        func y(_ step: Double) -> CGFloat { bottom - CGFloat(step) * spacing / 2 }

        static func scale(_ value: Double) -> CGFloat {
            value.isFinite && value >= 0 ? min(8, CGFloat(value)) : 1
        }
    }

    struct Frame: Equatable {
        let state: State
        let unit: CGFloat
        let upper: Staff
        let lower: Staff

        init(state: State, origin: CGFloat, gap: CGFloat, unit: CGFloat) {
            self.state = state
            self.unit = unit
            func staff(_ definition: ScoreStaffLayout.Definition, top: CGFloat) -> Staff {
                let dimensions = Dimensions(definition)
                return .init(definition: definition, top: top,
                      spacing: unit * dimensions.staffScale,
                      inkScale: dimensions.inkScale)
            }
            upper = staff(state.upper, top: origin)
            let lowerTop = state.upper.occupiesSpace && state.lower.occupiesSpace ? upper.bottom + gap : origin
            lower = staff(state.lower, top: lowerTop)
        }

        func staff(_ number: Int) -> Staff { number >= 2 ? lower : upper }
        var bottom: CGFloat {
            max(upper.definition.occupiesSpace ? upper.bottom : upper.top,
                lower.definition.occupiesSpace ? lower.bottom : lower.top)
        }
    }

    let header: Frame
    let scoreLayout: ScoreStaffLayout
    let regions: [Region]
    let origin: CGFloat
    let gap: CGFloat
    let unit: CGFloat

    func topY(atNormalizedX x: Double, staffBlend: Double) -> CGFloat {
        let frame = frame(at: x)
        return frame.upper.top + (frame.lower.top - frame.upper.top) * staffBlend
    }

    func frame(atTick tick: Int) -> Frame {
        Frame(state: State(scoreLayout, at: tick), origin: origin, gap: gap, unit: unit)
    }

    func frame(at x: Double) -> Frame {
        guard let region = regions.first(where: { x >= $0.startX && x < $0.endX })
                ?? (x < (regions.first?.startX ?? 0) ? regions.first : regions.last) else { return header }
        return Frame(state: region.state, origin: origin, gap: gap, unit: unit)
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
        definition(staffNumber: staffNumber, atTick: tick) ?? .init()
    }
}
