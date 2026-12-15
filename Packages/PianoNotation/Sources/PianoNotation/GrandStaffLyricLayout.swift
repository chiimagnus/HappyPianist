import Foundation
import MusicCore
import SwiftUI

/// One score-wide underlay. Labels and connectors are measured before horizontal
/// spacing; both presentations clip the same source-relative geometry.
struct GrandStaffLyricLayout: Equatable, Sendable {
    struct Note {
        let id: ScoreNoteOccurrenceID
        let tick: Int
        let staff: Int
        let voice: Int
        let source: ScoreNotationProjection.SourceNote
        var sourceLocation: ScoreSourceLocation? = nil
        var graceChordID: String? = nil
    }

    struct Run: Equatable, Sendable {
        let path: Path
        let argb: UInt32?
    }

    struct Label: Equatable, Sendable {
        let owner: ScoreNoteOccurrenceID
        let ordinal: Int
        let verse: ScoreWrittenLyric.Verse
        let tick: Int
        let staff: Int
        let point: GrandStaffLinePoint
        let runs: [Run]
        let bounds: CGRect

        var id: String { "\(owner.description):lyric:\(ordinal)" }
    }

    struct Connector: Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case hyphens(path: Path, interval: Double, first: Double)
            case extend(width: Double)
        }

        let startOwner: ScoreNoteOccurrenceID
        let endOwner: ScoreNoteOccurrenceID
        let ticks: ClosedRange<Int>
        let staff: Int
        let body: GrandStaffLineBody
        let kind: Kind
        let argb: UInt32?
    }

    fileprivate struct Scope: Hashable {
        let part: String
        let staff: Int
        let voice: Int

        init(_ note: Note) {
            part = note.id.sourceID.partID
            staff = note.staff
            voice = note.voice
        }
    }

    fileprivate struct Lane: Hashable {
        let scope: Scope
        let above: Bool
        let verse: ScoreWrittenLyric.Verse
    }

    /// Engraving after measurement needs the note location and duration only.
    /// Keeping the full source note here also copies all of its written styles
    /// into every temporary anchor on the layout stack.
    fileprivate struct AnchorNote {
        let id: ScoreNoteOccurrenceID
        let tick: Int
        let staff: Int
        let durationTicks: Int
        let sourceLocation: ScoreSourceLocation?
        let graceChordID: String?

        var columnID: GrandStaffHorizontalSpacingService.RhythmicColumnID {
            .init(tick: tick, sourceLocation: sourceLocation, graceChordID: graceChordID)
        }

        func precedes(_ other: Self) -> Bool {
            if tick != other.tick { return tick < other.tick }
            if let a = sourceLocation, let b = other.sourceLocation {
                if a.isAfter(b) { return false }
                if b.isAfter(a) { return true }
            }
            return (id.occurrenceIndex, id.sourceID.sourceOrdinal) <
                (other.id.occurrenceIndex, other.id.sourceID.sourceOrdinal)
        }

        init(_ note: Note) {
            id = note.id
            tick = note.tick
            staff = note.staff
            durationTicks = note.source.writtenDurationTicks
            sourceLocation = note.sourceLocation
            graceChordID = note.graceChordID
        }
    }

    fileprivate struct AutomaticEnd {
        let note: AnchorNote
        let right: Double
        let dimensions: GrandStaffStaffGeometry.Dimensions
    }

    private struct Side: Hashable {
        let staff: Int
        let above: Bool
    }

    struct Anchor {
        fileprivate let note: AnchorNote
        fileprivate let ordinal: Int
        fileprivate let source: ScoreWrittenLyric
        fileprivate let verse: ScoreWrittenLyric.Verse
        fileprivate let lane: Lane
        fileprivate let epoch: Int
        fileprivate let visible: Bool
        fileprivate let runs: [Run]
        fileprivate let bounds: CGRect
        fileprivate let hyphen: Path?
        fileprivate let xOffset: Double
        fileprivate let noteLeft: Double
        fileprivate let noteRight: Double
        fileprivate let dimensions: GrandStaffStaffGeometry.Dimensions
        fileprivate var baseline: Double = 0
        fileprivate var automaticEnd: AutomaticEnd?

        fileprivate var startSyllable: ScoreWrittenLyric.Syllabic? { source.initialSyllabic }
        fileprivate var endSyllable: ScoreWrittenLyric.Syllabic? { source.finalSyllabic }
        fileprivate var extensionFact: ScoreWrittenLyric.Component? {
            source.components.first { if case .extend = $0.kind { true } else { false } }
        }
        fileprivate var extensionMode: ScoreWrittenLyric.Extension? {
            guard case let .extend(mode) = extensionFact?.kind else { return nil }
            return mode
        }
        fileprivate var hasText: Bool { !runs.isEmpty }
        fileprivate var y: Double { dimensions.height - baseline }
        fileprivate var extensionBaseline: Double {
            extensionFact.flatMap { GrandStaffWrittenPosition($0.style) }?
                .y(automatic: baseline - 0.12, origin: dimensions.height) ?? baseline - 0.12
        }
        fileprivate var staffAnchor: GrandStaffStaffAnchor { .init(note.staff, atTick: note.tick, atSource: note.sourceLocation) }
    }

    let labels: [Label]
    let connectors: [Connector]
    static let empty = Self(labels: [], connectors: [])

    static func measure(notes: [Note], items: [GrandStaffNotationItem], chords: [GrandStaffNotationChord],
                        beamedChordIDs: Set<String>, rests: [GrandStaffNotationRest], marks: [GrandStaffNotationMark],
                        measures: [ScoreMeasureSpan], staffLayout: ScoreStaffLayout, paper: Bool,
                        metrics: GrandStaffEngravingMetrics) -> [Anchor] {
        guard notes.contains(where: { !$0.source.appearance.lyrics.isEmpty }) else { return [] }
        let itemByID = Dictionary(uniqueKeysWithValues: items.map { ($0.occurrenceID, $0) })
        let measureByID = Dictionary(measures.map { ($0.occurrenceID, $0) }, uniquingKeysWith: { first, _ in first })
        var epochs: [ScoreMeasureOccurrenceID: Int] = [:]
        for part in Dictionary(grouping: measures, by: \.partID).values {
            var previous: ScoreMeasureSpan?
            var epoch = 0
            for measure in part.sorted(by: { ($0.startTick, $0.occurrenceIndex) < ($1.startTick, $1.occurrenceIndex) }) {
                if let previous, measure.sourceMeasureIndex != previous.sourceMeasureIndex + 1 { epoch += 1 }
                epochs[measure.occurrenceID] = epoch
                previous = measure
            }
        }
        func dimensions(_ staff: Int, _ tick: Int, _ source: ScoreSourceLocation?) -> GrandStaffStaffGeometry.Dimensions {
            .init(staffLayout.pianoDefinition(staffNumber: staff, atTick: tick, atSource: source))
        }
        func headGeometry(_ note: Note, _ dim: GrandStaffStaffGeometry.Dimensions)
            -> (center: Double, left: Double, right: Double) {
            let item = itemByID[note.id.description]
            let size = note.source.appearance.effectiveSize(isGrace: note.source.isGrace, isCue: note.source.isCue)
            let typography = GrandStaffNoteMusicSize(note.source.appearance, metrics: metrics)
            let scale = dim.inkScale * (item?.glyphScale(metrics: metrics) ?? typography.headScale(size: size, metrics: metrics))
            let center = (item?.noteheadXOffset ?? 0) * metrics.noteheadColumnWidth * scale
            let head = item?.noteheadBounds(metrics: metrics) ?? metrics.noteheadViewportBounds
            return (center, center + head.minX * scale, center + head.maxX * scale)
        }
        // A name and a number may identify the same verse. Infer the missing
        // identifier only when a source declaration establishes a unique alias.
        var numbersByName: [Scope: [String: Set<String>]] = [:]
        var namesByNumber: [Scope: [String: Set<String>]] = [:]
        for note in notes {
            for lyric in note.source.appearance.lyrics {
                guard let number = lyric.declaredVerse.number, let name = lyric.declaredVerse.name else { continue }
                numbersByName[Scope(note), default: [:]][name, default: []].insert(number)
                namesByNumber[Scope(note), default: [:]][number, default: []].insert(name)
            }
        }
        func resolvedVerse(_ raw: ScoreWrittenLyric.Verse, scope: Scope) -> ScoreWrittenLyric.Verse {
            let number = raw.number ?? raw.name.flatMap {
                let candidates = numbersByName[scope]?[$0] ?? []
                return candidates.count == 1 ? candidates.first : nil
            }
            let name = raw.name ?? number.flatMap {
                let candidates = namesByNumber[scope]?[$0] ?? []
                return candidates.count == 1 ? candidates.first : nil
            }
            return .init(number: number, name: name)
        }
        var anchors: [Anchor] = []
        for note in notes where !note.source.appearance.lyrics.isEmpty {
            let scope = Scope(note)
            let id = note.sourceLocation?.measure
            let dim = dimensions(note.staff, note.tick, note.sourceLocation)
            guard dim.inkScale > 0 else { continue }
            let head = headGeometry(note, dim)
            for (ordinal, lyric) in note.source.appearance.lyrics.enumerated() {
                let verse = resolvedVerse(lyric.verse, scope: scope)
                let identity = ScoreWrittenLyric.Verse(number: verse.number, name: verse.number == nil ? verse.name : nil)
                let lane = Lane(scope: scope, above: lyric.style.placement == .above, verse: identity)
                let printed = lyric.isPrinted(note: note.source.appearance, isNotePrinted: note.source.isPrintObjectVisible)
                    && lyric.applies(toRepeatPass: paper ? nil : (id.flatMap { measureByID[$0]?.repeatPass } ?? 1))
                let ink = printed ? textRuns(lyric, verse: verse, scale: dim.inkScale, metrics: metrics) : ([], CGRect.zero)
                let written = GrandStaffWrittenPosition(lyric.style)
                let x = written?.x(automatic: head.center, origin: head.left) ?? head.center
                let syllable = lyric.finalSyllabic
                let hyphen: Path? = if printed && (syllable == .begin || syllable == .middle) {
                    hyphenInk(lyric, verse: verse, scale: dim.inkScale, metrics: metrics)
                } else { nil }
                anchors.append(.init(note: .init(note), ordinal: ordinal, source: lyric, verse: verse, lane: lane,
                    epoch: id.flatMap { epochs[$0] } ?? 0, visible: printed, runs: ink.0, bounds: ink.1, hyphen: hyphen,
                    xOffset: x, noteLeft: head.left, noteRight: head.right, dimensions: dim))
            }
        }

        // Automatic extensions use the subsequent drawable notes of the same
        // voice/verse, ending before the next anchor, a rest or a traversal jump.
        let automatic = anchors.indices.filter {
            anchors[$0].visible && anchors[$0].hasText
                && anchors[$0].extensionMode == .automatic
        }
        if !automatic.isEmpty {
            let scopes = Set(automatic.map { anchors[$0].lane.scope })
            let notesByScope = Dictionary(grouping: notes.filter { scopes.contains(Scope($0)) }, by: Scope.init)
                .mapValues { $0.sorted { AnchorNote($0).precedes(AnchorNote($1)) } }
            let indexByID = Dictionary(uniqueKeysWithValues: notesByScope.values.flatMap {
                $0.enumerated().map { ($1.id, $0) }
            })
            for group in Dictionary(grouping: anchors.indices, by: { anchors[$0].lane }).values {
                let ordered = group.sorted {
                    let a = anchors[$0], b = anchors[$1]
                    if a.note.id == b.note.id { return a.ordinal < b.ordinal }
                    return a.note.precedes(b.note)
                }
                for (offset, index) in ordered.enumerated() {
                    let a = anchors[index]
                    guard a.visible, a.hasText, a.extensionMode == .automatic,
                          let notes = notesByScope[a.lane.scope], let noteIndex = indexByID[a.note.id] else { continue }
                    let next = ordered.dropFirst(offset + 1).first.map { anchors[$0] }
                    // Explicit continuation/stop declarations own their endpoints.
                    if let next, next.visible, next.epoch == a.epoch, !next.hasText, next.extensionFact != nil { continue }
                    var end: AutomaticEnd?
                    for note in notes.dropFirst(noteIndex + 1) {
                        let candidate = AnchorNote(note)
                        guard (note.sourceLocation.flatMap { epochs[$0.measure] } ?? 0) == a.epoch,
                              next.map({ candidate.precedes($0.note) }) ?? true,
                              !note.source.isRest else { break }
                        guard a.note.precedes(candidate), a.note.columnID != candidate.columnID,
                              note.source.isPrintObjectVisible else { continue }
                        let dim = dimensions(note.staff, note.tick, note.sourceLocation)
                        guard dim.inkScale > 0 else { break }
                        end = .init(note: .init(note), right: headGeometry(note, dim).right, dimensions: dim)
                    }
                    anchors[index].automaticEnd = end
                }
            }
        }

        // Establish verse baselines from the complete score, not the current
        // note's pitch or the scroll window. Reserve measured ink for every row.
        var occupied: [Side: Double] = [:]
        func include(staff: Int, height: Double, low: Double, high: Double) {
            let below = Side(staff: staff, above: false), above = Side(staff: staff, above: true)
            occupied[below] = max(occupied[below] ?? 0, -low)
            occupied[above] = max(occupied[above] ?? 0, high - height)
        }
        for item in items {
            let dim = dimensions(item.staffNumber, item.tick, item.sourceLocation)
            let y = dim.baseline(item.staffStep)
            let scale = dim.inkScale * item.glyphScale(metrics: metrics)
            let head = item.noteheadBounds(metrics: metrics) ?? metrics.noteheadViewportBounds
            include(staff: item.staffNumber, height: dim.height,
                low: y + head.minY * scale, high: y + head.maxY * scale)
        }
        for rest in rests where rest.isBodyVisible {
            let dim = dimensions(rest.staffNumber, rest.tick, rest.sourceLocation)
            let scale = dim.inkScale * rest.glyphScale(metrics: metrics)
            let bounds = rest.glyphToken.flatMap(metrics.bounds) ?? metrics.noteheadViewportBounds
            let y = dim.baseline(rest.staffStep)
            include(staff: rest.staffNumber, height: dim.height,
                low: y + bounds.minY * scale, high: y + bounds.maxY * scale)
        }
        for chord in chords where chord.noteType.grandStaffHasStem {
            for stem in [chord.stem] + [chord.oppositeStem].compactMap({ $0 }) where stem.isVisible {
                guard let end = itemByID[stem.endItemID] else { continue }
                let dim = dimensions(end.staffNumber, end.tick, end.sourceLocation)
                let center = dim.baseline(end.staffStep)
                let sign = stem.direction == .up ? 1.0 : -1.0
                let primary = stem.direction == chord.stem.direction
                let beamed = primary && beamedChordIDs.contains(chord.id)
                let length = (primary ? chord.tremoloStemLength(beamed: beamed, metrics: metrics) : metrics.defaultStemLength)
                    * dim.inkScale * chord.glyphScale(metrics: metrics)
                let automatic = center + sign * length
                let tip = stem.written.flatMap { written in
                    written.staffNumber == end.staffNumber || written.position?.defaultY == nil
                        ? written.tipY(automatic: automatic, noteCenter: center, staffTop: dim.height, direction: stem.direction) : nil
                } ?? automatic
                let extent = max(metrics.stemThickness / 2, beamed ? metrics.beamThickness / 2 : 0)
                include(staff: end.staffNumber, height: dim.height, low: min(center, tip) - extent, high: max(center, tip) + extent)
            }
        }
        for mark in marks {
            let dim = dimensions(mark.staffNumber, mark.tick, mark.sourceLocation)
            let y = -mark.pointBaselineFromStaffBottom(metrics: metrics)
            let bounds = mark.pointInkBounds(metrics: metrics)
            include(staff: mark.staffNumber, height: dim.height,
                low: y + (bounds?.minY ?? -dim.globalInk(0.6)),
                high: y + (bounds?.maxY ?? dim.globalInk(0.6)))
        }
        let lanes = Dictionary(grouping: anchors.indices.filter { anchors[$0].visible }, by: { anchors[$0].lane })
        let ordered = lanes.keys.sorted { a, b in
            if a.scope.staff != b.scope.staff { return a.scope.staff < b.scope.staff }
            if a.above != b.above { return a.above && !b.above }
            let an = a.verse.number.flatMap(Int.init) ?? Int.max
            let bn = b.verse.number.flatMap(Int.init) ?? Int.max
            if an != bn { return an < bn }
            return (a.verse.number ?? "", a.verse.name ?? "", a.scope.part, a.scope.voice)
                < (b.verse.number ?? "", b.verse.name ?? "", b.scope.part, b.scope.voice)
        }
        for lane in ordered {
            guard let indices = lanes[lane] else { continue }
            let side = Side(staff: lane.scope.staff, above: lane.above)
            let boxes = indices.map { anchors[$0].bounds }
            let ascent = max(0.4, boxes.map(\.maxY).max() ?? 0)
            let descent = max(0.2, -(boxes.map(\.minY).min() ?? 0))
            let margin = (occupied[side] ?? 0) + 0.55
            for index in indices {
                let height = anchors[index].dimensions.height
                let automatic = lane.above ? height + margin + descent : -margin - ascent
                anchors[index].baseline = GrandStaffWrittenPosition(anchors[index].source.style)?
                    .y(automatic: automatic, origin: height) ?? automatic
            }
            occupied[side] = margin + ascent + descent
        }
        return anchors
    }

    private static func textRuns(_ lyric: ScoreWrittenLyric, verse: ScoreWrittenLyric.Verse,
                                 scale: Double, metrics: GrandStaffEngravingMetrics) -> ([Run], CGRect) {
        let em = 0.92
        let scale = scale * metrics.editorialScale(lyric.editorial)
        var pen = 0.0
        var runs: [Run] = []
        var bounds = CGRect.null
        for component in lyric.components where component.kind == .text || component.kind == .elision {
            let ink: GrandStaffWrittenTextInk
            if component.kind == .elision, component.text.isEmpty {
                let name = component.style.smuflName ?? "lyricsElision"
                guard name.hasPrefix("lyrics"), let token = GrandStaffGlyphToken(rawValue: name) else { continue }
                let style = metrics.lyricAttributes(verse, local: component.style)
                let size = metrics.wordFontRatio(style.fontSize, referenceEmStaffSpaces: em)
                ink = GrandStaffWrittenTextInk.measure(token.glyph, attributes: .init(), musicFont: true,
                    referenceEmStaffSpaces: em * size)
            } else {
                ink = GrandStaffWrittenTextInk.measure(component.text, attributes: component.style,
                    referenceEmStaffSpaces: em, metrics: metrics, lyricVerse: verse)
            }
            let path = Path(ink.path).applying(.init(a: scale, b: 0, c: 0, d: scale, tx: pen, ty: 0))
            if !path.isEmpty {
                bounds = bounds.union(path.boundingRect)
                let color = component.style.declaredFields.contains(.color) ? component.style.color : lyric.style.color
                runs.append(.init(path: path, argb: color))
            }
            pen += ink.advance * scale
        }
        guard !bounds.isNull else { return ([], .zero) }
        let enclosure = metrics.editorialEnclosurePath(bounds: bounds, editorial: lyric.editorial)
        if !enclosure.isEmpty {
            bounds = bounds.union(enclosure.boundingRect)
            runs.append(.init(path: enclosure, argb: lyric.style.color))
        }
        let offset: Double = switch lyric.style.justification {
        case .left: -bounds.minX
        case .right: -bounds.maxX
        default: -bounds.midX
        }
        let shifted = runs.map { Run(path: $0.path.applying(.init(translationX: offset, y: 0)), argb: $0.argb) }
        return (shifted, bounds.offsetBy(dx: offset, dy: 0))
    }

    private static func hyphenInk(_ lyric: ScoreWrittenLyric, verse: ScoreWrittenLyric.Verse,
                                  scale: Double, metrics: GrandStaffEngravingMetrics) -> Path? {
        let style = lyric.components.last { $0.kind == .text }?.style ?? .init()
        let ink = GrandStaffWrittenTextInk.measure("-", attributes: style, referenceEmStaffSpaces: 0.92,
            metrics: metrics, lyricVerse: verse)
        let path = Path(ink.path).applying(.init(scaleX: scale, y: scale))
        guard !path.isEmpty else { return nil }
        return path.applying(.init(translationX: -path.boundingRect.midX, y: 0))
    }

    static func columns(_ anchors: [Anchor]) -> [GrandStaffHorizontalSpacingService.RhythmicColumn] {
        anchors.filter { $0.visible && $0.hasText }.map { anchor in
            // Reserve the measured hyphen, not a fixed amount that can drop
            // syllable connectors when the written font or size changes.
            let gap = anchor.hyphen.map { $0.boundingRect.width + 0.24 } ?? 0
            return .init(tick: anchor.note.tick, durationTicks: anchor.note.durationTicks,
                leftExtent: max(0, -anchor.xOffset - anchor.bounds.minX),
                rightExtent: max(0, anchor.xOffset + anchor.bounds.maxX + gap),
                sourceLocation: anchor.note.sourceLocation, graceChordID: anchor.note.graceChordID)
        }
    }

    /// Reserve measured source labels and connector endpoints before horizontal
    /// spacing. A connector that is later too short to draw cannot enlarge this
    /// envelope; every drawn connector interpolates between these same endpoints.
    static func measuredExtentSteps(_ anchors: [Anchor], metrics: GrandStaffEngravingMetrics)
        -> [GrandStaffStaffGeometry.Extent] {
        var result: [GrandStaffStaffGeometry.Extent] = []
        func include(_ note: AnchorNote, dimensions: GrandStaffStaffGeometry.Dimensions,
                     baseline: Double, low: Double, high: Double) {
            result += dimensions.staffSteps(lower: baseline + low, upper: baseline + high)
                .map { .init(tick: note.tick, staffNumber: note.staff, step: $0, sourceLocation: note.sourceLocation) }
        }
        for anchor in anchors where anchor.visible && anchor.hasText {
            include(anchor.note, dimensions: anchor.dimensions, baseline: anchor.baseline,
                low: anchor.bounds.minY, high: anchor.bounds.maxY)
        }
        let half = metrics.lineWidth(.lyricExtension, fallback: 0.10) / 2
        forEachConnection(anchors, hyphen: { a, b in
            guard let path = a.hyphen else { return }
            for endpoint in [a, b] {
                include(endpoint.note, dimensions: endpoint.dimensions, baseline: endpoint.baseline,
                    low: path.boundingRect.minY, high: path.boundingRect.maxY)
            }
        }, extensionLine: { a, b in
            for endpoint in [a, b] {
                include(endpoint.note, dimensions: endpoint.dimensions, baseline: endpoint.extensionBaseline,
                    low: -half, high: half)
            }
        }, automaticExtension: { anchor, end in
            include(anchor.note, dimensions: anchor.dimensions, baseline: anchor.extensionBaseline,
                low: -half, high: half)
            include(end.note, dimensions: end.dimensions, baseline: anchor.baseline - 0.12,
                low: -half, high: half)
        })
        return result
    }

    static func prepare(_ anchors: [Anchor], spacing: GrandStaffHorizontalSpacingService.Layout,
                        metrics: GrandStaffEngravingMetrics) -> Self {
        func position(_ anchor: Anchor) -> Double {
            (spacing.rhythmicPosition(atTick: anchor.note.tick, atSource: anchor.note.sourceLocation) ?? spacing.position(at: Double(anchor.note.tick)))
                + anchor.xOffset
        }
        func point(_ anchor: Anchor, x: Double, y: Double? = nil) -> GrandStaffLinePoint {
            .init(x: x, staffAnchor: anchor.staffAnchor, y: y ?? anchor.y)
        }
        let labels = anchors.filter { $0.visible && $0.hasText }.map {
            Label(owner: $0.note.id, ordinal: $0.ordinal, verse: $0.verse, tick: $0.note.tick,
                staff: $0.note.staff, point: point($0, x: position($0)), runs: $0.runs, bounds: $0.bounds)
        }
        var connectors: [Connector] = []
        func append(_ start: Anchor, _ end: AnchorNote, startPoint: GrandStaffLinePoint,
                    endPoint: GrandStaffLinePoint, kind: Connector.Kind, color: UInt32?) {
            guard startPoint.x < endPoint.x, start.note.tick <= end.tick else { return }
            connectors.append(.init(startOwner: start.note.id, endOwner: end.id,
                ticks: start.note.tick...end.tick, staff: start.note.staff,
                body: .init(start: startPoint, end: endPoint, phase: 0), kind: kind, argb: color))
        }
        func hyphens(_ a: Anchor, _ b: Anchor) {
            let left = position(a) + a.bounds.maxX + 0.12, right = position(b) + b.bounds.minX - 0.12
            guard let path = a.hyphen else { return }
            let style = a.source.components.last { $0.kind == .text }?.style ?? .init()
            let bounds = path.boundingRect
            guard right - left >= bounds.width else { return }
            let distance = metrics.defaults.distances[.hyphen].flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 1.2
            let interval = max(bounds.width + 0.25, distance)
            let first = ((right - left) - floor(((right - left) - bounds.width) / interval) * interval) / 2
            append(a, b.note, startPoint: point(a, x: left), endPoint: point(b, x: right),
                kind: .hyphens(path: path, interval: interval, first: first),
                color: style.declaredFields.contains(.color) ? style.color : a.source.style.color)
        }
        func extensionPoint(_ anchor: Anchor) -> GrandStaffLinePoint {
            let written = anchor.extensionFact.flatMap { GrandStaffWrittenPosition($0.style) }
            let automaticX = anchor.hasText ? anchor.xOffset + anchor.bounds.maxX + 0.15 : anchor.noteRight
            let rhythmic = position(anchor) - anchor.xOffset
            let x = rhythmic + (written?.x(automatic: automaticX, origin: anchor.noteLeft) ?? automaticX)
            let y = anchor.dimensions.height - anchor.extensionBaseline
            return point(anchor, x: x, y: y)
        }
        func extensionLine(_ a: Anchor, end: AnchorNote, point: GrandStaffLinePoint) {
            let style = a.extensionFact?.style
            let color = style?.declaredFields.contains(.color) == true ? style?.color : a.source.style.color
            append(a, end, startPoint: extensionPoint(a), endPoint: point,
                kind: .extend(width: metrics.lineWidth(.lyricExtension, fallback: 0.10)), color: color)
        }
        func extensionLine(_ a: Anchor, _ b: Anchor) {
            extensionLine(a, end: b.note, point: extensionPoint(b))
        }
        forEachConnection(anchors, hyphen: hyphens, extensionLine: extensionLine) { anchor, end in
            let x = (spacing.rhythmicPosition(atTick: end.note.tick, atSource: end.note.sourceLocation) ?? spacing.position(at: Double(end.note.tick))) + end.right
            extensionLine(anchor, end: end.note, point: .init(x: x, staffAnchor: .init(end.note.staff, atTick: end.note.tick, atSource: end.note.sourceLocation),
                y: end.dimensions.height - anchor.baseline + 0.12))
        }
        let orderedLabels = labels.sorted { ($0.tick, $0.staff, $0.owner.description, $0.ordinal)
            < ($1.tick, $1.staff, $1.owner.description, $1.ordinal) }
        let orderedConnectors = connectors.sorted {
            ($0.ticks.lowerBound, $0.staff, $0.startOwner.description, $0.endOwner.description, $0.body.start.y, $0.body.start.x)
                < ($1.ticks.lowerBound, $1.staff, $1.startOwner.description, $1.endOwner.description, $1.body.start.y, $1.body.start.x)
        }
        return .init(labels: orderedLabels, connectors: orderedConnectors)
    }

    /// Source traversal determines connector membership once for both measured
    /// bounds and final horizontal placement. A leading hyphen keeps its font
    /// at the trailing baseline, even when the next label uses a smaller font.
    private static func forEachConnection(_ anchors: [Anchor],
        hyphen: (Anchor, Anchor) -> Void, extensionLine: (Anchor, Anchor) -> Void,
        automaticExtension: (Anchor, AutomaticEnd) -> Void
    ) {
        for group in Dictionary(grouping: anchors, by: \.lane).values {
            let ordered = group.sorted {
                if $0.note.id == $1.note.id { return $0.ordinal < $1.ordinal }
                return $0.note.precedes($1.note)
            }
            var previousText: Anchor?
            var open: Anchor?
            var epoch: Int?
            for anchor in ordered {
                if epoch != anchor.epoch || !anchor.visible {
                    previousText = nil
                    open = nil
                }
                epoch = anchor.epoch
                guard anchor.visible else { continue }
                if anchor.hasText {
                    if let a = previousText, (a.endSyllable == .begin || a.endSyllable == .middle),
                       (anchor.startSyllable == .middle || anchor.startSyllable == .end) { hyphen(a, anchor) }
                    previousText = anchor
                }
                switch anchor.extensionMode {
                case .start: open = anchor
                case .continuation:
                    if let a = open { extensionLine(a, anchor); open = anchor }
                case .stop:
                    if let a = open { extensionLine(a, anchor) }
                    open = nil
                default:
                    if anchor.extensionFact != nil {
                        if anchor.hasText {
                            if let end = anchor.automaticEnd {
                                automaticExtension(anchor, end)
                                open = nil
                            } else {
                                open = anchor
                            }
                        } else if let a = open {
                            extensionLine(a, anchor)
                            open = anchor
                        }
                    } else if anchor.hasText {
                        open = nil
                    }
                }
            }
        }
    }

    func visible(spacing: GrandStaffHorizontalSpacingService.Layout, scrollPosition: Double,
                 viewportWidth: Double, overlay: ScoreNotationProjection.Overlay,
                 activePositionRange: ClosedRange<Double>? = nil) -> Self {
        let activeRange = overlay.activeMeasureOccurrences == nil ? overlay.activeTickRange : nil
        let origin = scrollPosition - viewportWidth / 2
        let lower = origin - viewportWidth * 0.18, upper = origin + viewportWidth * 1.18
        let labels = labels.compactMap { label -> Label? in
            guard label.point.staffAnchor.weights.keys.contains(where: { overlay.contains(tick: label.tick, source: $0.sourceLocation) }),
                  label.point.x + label.bounds.maxX >= lower,
                  label.point.x + label.bounds.minX <= upper else { return nil }
            let point = GrandStaffLinePoint(x: label.point.x - origin, staffAnchor: label.point.staffAnchor, y: label.point.y)
            return .init(owner: label.owner, ordinal: label.ordinal, verse: label.verse, tick: label.tick,
                staff: label.staff, point: point, runs: label.runs, bounds: label.bounds)
        }
        let clipLower = max(lower, activePositionRange?.lowerBound ?? activeRange.map { spacing.barlinePosition(atTick: $0.lowerBound)
            ?? spacing.position(at: Double($0.lowerBound)) } ?? lower)
        let clipUpper = min(upper, activePositionRange?.upperBound ?? activeRange.map { spacing.barlinePosition(atTick: $0.upperBound)
            ?? spacing.position(at: Double($0.upperBound)) } ?? upper)
        let connectors = connectors.compactMap { connector -> Connector? in
            if let range = activeRange, connector.ticks.lowerBound >= range.upperBound
                || connector.ticks.upperBound < range.lowerBound { return nil }
            guard let body = connector.body.clipped(lower: clipLower, upper: clipUpper, origin: origin) else { return nil }
            return .init(startOwner: connector.startOwner, endOwner: connector.endOwner, ticks: connector.ticks,
                staff: connector.staff, body: body, kind: connector.kind, argb: connector.argb)
        }
        return .init(labels: labels, connectors: connectors)
    }

}
