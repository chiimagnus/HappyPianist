import MusicCore
import SwiftUI

/// Abbreviated written ink replaces only the affected graphical occurrences.
/// All transport events and original written notes remain in the projection.
enum GrandStaffMeasureStyleLayout {
    struct Symbol: Equatable, Sendable {
        /// Every actual member of a grouped mark; the constructors always supply at least one.
        let spans: [ScoreMeasureStyleSpan]
        var style: ScoreMeasureStyleSpan { spans[0] }
        var startSource: ScoreSourceLocation { .init(measure: style.measure.occurrenceID) }
        var endSource: ScoreSourceLocation { .init(measure: spans[spans.count - 1].measure.occurrenceID) }
        var anchorSource: ScoreSourceLocation {
            let member = spans.last { $0.startTick <= anchorTick && anchorTick <= $0.endTick } ?? style
            return .init(measure: member.measure.occurrenceID)
        }
        let startTick: Int
        let endTick: Int
        let anchorTick: Int
        let isMeasureCentered: Bool
        let path: Path
        let eventHands: [ScorePerformanceNoteEventID: ScoreHand]
        let argb: UInt32?

        var eventIDs: Set<ScorePerformanceNoteEventID> { Set(eventHands.keys) }

        var bounds: CGRect { path.boundingRect }
        var staffNumber: Int { style.staff }
    }

    struct Placement: Equatable, Sendable {
        let symbol: Symbol
        let xPosition: Double
        let highlightedHands: Set<ScoreHand>

        var isHighlighted: Bool { !highlightedHands.isEmpty }
    }

    struct Prepared: Sendable {
        var hiddenIDs: Set<String> = []
        var rhythmicSlashes: [String: ScoreMeasureStyleSpan] = [:]
        var extraEvents: [String: Set<ScorePerformanceNoteEventID>] = [:]
        var hiddenBarlineStaffs: [Int: Set<Int>] = [:]
        var symbols: [Symbol] = []

        var columns: [GrandStaffHorizontalSpacingService.RhythmicColumn] {
            symbols.flatMap { symbol in
                let duration = symbol.endTick - symbol.startTick
                let center = GrandStaffHorizontalSpacingService.RhythmicColumn(tick: symbol.anchorTick,
                    durationTicks: duration, leftExtent: max(0, -symbol.bounds.minX),
                    rightExtent: max(0, symbol.bounds.maxX), sourceLocation: symbol.anchorSource)
                guard symbol.isMeasureCentered else { return [center] }
                // Preserve the whole musical duration in the scrolling coordinate
                // even when all interior note and barline columns disappear.
                return [center,
                    .init(tick: symbol.startTick, durationTicks: duration, leftExtent: 0, rightExtent: 0,
                        sourceLocation: symbol.startSource),
                    .init(tick: symbol.endTick, durationTicks: duration, leftExtent: 0, rightExtent: 0,
                        sourceLocation: symbol.endSource)]
            }
        }

        var staffExtents: [GrandStaffStaffGeometry.Extent] {
            symbols.flatMap { symbol in
                [floor(4 + 2 * symbol.bounds.minY), ceil(4 + 2 * symbol.bounds.maxY)]
                    .compactMap { Int(exactly: $0) }
                    .map { .init(tick: symbol.anchorTick, staffNumber: symbol.staffNumber, step: $0,
                        sourceLocation: symbol.anchorSource) }
            }
        }
    }

    private struct Scope: Hashable {
        let part: String
        let measure: Int
        let staff: Int
    }

    private struct Member {
        let source: ScoreNotationProjection.SourceNote
        let occurrence: ScoreNotationProjection.PerformedOccurrence
        var id: String { occurrence.id.description }
    }

    private struct GroupKey: Hashable {
        let declaration: ScoreSourceMeasureID
        let ordinal: Int
        let staff: Int
        let pattern: Int
    }

    static func prepare(_ projection: ScoreNotationProjection) -> Prepared {
        guard !projection.measureStyleSpans.isEmpty else { return .init() }
        let metrics = GrandStaffEngravingMetrics(printLayout: projection.printLayout)
        let sources = Dictionary(uniqueKeysWithValues: projection.sourceNotes.map { ($0.id, $0) })
        let members = projection.performedOccurrences.compactMap { occurrence -> Member? in
            sources[occurrence.sourceNoteID].map { Member(source: $0, occurrence: occurrence) }
        }
        let byScope = Dictionary(grouping: members) {
            Scope(part: $0.source.id.partID, measure: $0.source.id.sourceMeasureIndex,
                  staff: $0.source.staff)
        }
        func affected(_ span: ScoreMeasureStyleSpan) -> [Member] {
            // Measure occurrence indices and note occurrence indices are distinct
            // identities. Source measure and performed time determine membership.
            let scope = Scope(part: span.measure.partID, measure: span.measure.sourceMeasureIndex,
                staff: span.staff)
            return (byScope[scope] ?? []).filter {
                span.startTick <= $0.occurrence.writtenOnTick
                    && $0.occurrence.writtenOnTick < span.endTick
                    && !span.excludedVoices.contains($0.source.voiceToken ?? String($0.source.voice))
            }
        }
        func eventIDs(_ members: [Member]) -> Set<ScorePerformanceNoteEventID> {
            Set(members.flatMap { $0.occurrence.performanceEventIDs })
        }
        func eventHands(_ members: [Member]) -> [ScorePerformanceNoteEventID: ScoreHand] {
            Dictionary(members.flatMap { member in
                member.occurrence.performanceEventIDs.map { ($0, member.occurrence.handAssignment.hand) }
            }, uniquingKeysWith: { a, b in a == b ? a : .unknown })
        }
        var result = Prepared()
        var centeredGroups: [GroupKey: [ScoreMeasureStyleSpan]] = [:]
        for span in projection.measureStyleSpans {
            let count: Int
            switch span.kind {
            case let .multipleRest(n, _), let .measureRepeat(n, _): count = n
            default: continue
            }
            guard count > 0, span.startTick < span.endTick else { continue }
            let key = GroupKey(declaration: span.declarationMeasureID, ordinal: span.declarationOrdinal,
                staff: span.staff, pattern: span.groupOffset / count)
            centeredGroups[key, default: []].append(span)
        }

        func appendCentered(_ group: [ScoreMeasureStyleSpan]) {
            guard let first = group.first, let last = group.last else { return }
            let affectedMembers = group.flatMap(affected)
            let path: Path
            switch first.kind {
            case let .multipleRest(_, useSymbols):
                // An inconsistent source must not conceal playable pitches.
                guard affectedMembers.allSatisfy({ $0.source.isRest }) else { return }
                path = multipleRestInk(count: group.count, useSymbols: useSymbols, attributes: first.style, metrics: metrics)
                for span in group.dropFirst() {
                    result.hiddenBarlineStaffs[span.startTick, default: []].insert(span.staff)
                }
            case let .measureRepeat(count, slashes):
                guard let ink = repeatInk(slashes: slashes, dots: true, attributes: first.style, metrics: metrics) else { return }
                path = numbered(ink, number: count == 1 ? nil : count, attributes: first.style, metrics: metrics)
            default: return
            }
            result.hiddenIDs.formUnion(affectedMembers.map(\.id))
            let start = first.startTick, end = last.endTick
            result.symbols.append(.init(spans: group, startTick: start, endTick: end,
                anchorTick: start + (end - start) / 2, isMeasureCentered: true,
                path: path, eventHands: eventHands(affectedMembers),
                argb: first.style.color))
        }
        for spans in centeredGroups.values {
            var group: [ScoreMeasureStyleSpan] = []
            for span in spans.sorted(by: { $0.startTick < $1.startTick }) {
                if let previous = group.last,
                   previous.endTick != span.startTick || previous.groupOffset + 1 != span.groupOffset {
                    appendCentered(group)
                    group.removeAll(keepingCapacity: true)
                }
                group.append(span)
            }
            appendCentered(group)
        }

        for span in projection.measureStyleSpans {
            let eligible = affected(span).filter { !result.hiddenIDs.contains($0.id) }
            switch span.kind {
            case .multipleRest, .measureRepeat: continue
            case .slash(true, _, _):
                // A rhythmic slash is one written head per chord and staff. It
                // shares the normal chord/stem/beam pipeline and all member events.
                let notes = eligible.filter {
                    !$0.source.isRest && $0.source.isPrintObjectVisible
                        && $0.source.writtenRhythm?.resolvedNoteType != nil
                }
                let chords = Dictionary(grouping: notes) {
                    ScoreNoteOccurrenceID(sourceID: $0.source.chordID,
                        occurrenceIndex: $0.occurrence.id.occurrenceIndex)
                }
                for chord in chords.values {
                    let ordered = chord.sorted { $0.source.id.sourceOrdinal < $1.source.id.sourceOrdinal }
                    guard let first = ordered.first else { continue }
                    result.rhythmicSlashes[first.id] = span
                    result.extraEvents[first.id] = eventIDs(ordered)
                    result.hiddenIDs.formUnion(ordered.dropFirst().map(\.id))
                }
            case let .beatRepeat(slashes, useDots, rhythm):
                guard let ink = repeatInk(slashes: slashes, dots: useDots, attributes: span.style, metrics: metrics),
                      let beats = beatPattern(span.meter, explicit: rhythm) else { continue }
                result.hiddenIDs.formUnion(eligible.map(\.id))
                for beat in beatSlices(span, pattern: beats, explicit: rhythm != nil) {
                    result.symbols.append(.init(spans: [span], startTick: beat.start, endTick: beat.end,
                        anchorTick: beat.start, isMeasureCentered: false, path: ink,
                        eventHands: eventHands(eligible.filter { beat.start <= $0.occurrence.writtenOnTick && $0.occurrence.writtenOnTick < beat.end }),
                        argb: span.style.color))
                }
            case let .slash(false, useDots, rhythm):
                guard let beats = beatPattern(span.meter, explicit: rhythm) else { continue }
                result.hiddenIDs.formUnion(eligible.map(\.id))
                for beat in beatSlices(span, pattern: beats, explicit: rhythm != nil) {
                    var path = slashInk(type: beat.unit.type, attributes: span.style, metrics: metrics).path
                    if useDots && beat.unit.dots > 0 {
                        let dot = glyph(GrandStaffGlyphToken.augmentationDot.glyph, attributes: span.style, metrics: metrics)
                        var x = path.boundingRect.maxX + 0.35 - dot.boundingRect.minX
                        for _ in 0..<beat.unit.dots {
                            path.addPath(dot, transform: .init(translationX: x, y: 0.5))
                            x += dot.boundingRect.width + 0.35
                        }
                    }
                    result.symbols.append(.init(spans: [span], startTick: beat.start, endTick: beat.end,
                        anchorTick: beat.start, isMeasureCentered: false, path: path,
                        eventHands: eventHands(eligible.filter { beat.start <= $0.occurrence.writtenOnTick && $0.occurrence.writtenOnTick < beat.end }),
                        argb: span.style.color))
                }
            }
        }
        result.symbols.sort {
            if $0.anchorTick != $1.anchorTick { return $0.anchorTick < $1.anchorTick }
            if $0.staffNumber != $1.staffNumber { return $0.staffNumber < $1.staffNumber }
            if $0.style.measure.partID != $1.style.measure.partID { return $0.style.measure.partID < $1.style.measure.partID }
            if $0.style.declarationMeasureID.sourceMeasureIndex != $1.style.declarationMeasureID.sourceMeasureIndex {
                return $0.style.declarationMeasureID.sourceMeasureIndex < $1.style.declarationMeasureID.sourceMeasureIndex
            }
            return $0.style.declarationOrdinal < $1.style.declarationOrdinal
        }
        return result
    }

    static func visible(_ symbols: [Symbol], spacing: GrandStaffHorizontalSpacingService.Layout,
                        scrollPosition: Double, capacity: Double, overlay: ScoreNotationProjection.Overlay) -> [Placement] {
        symbols.compactMap { symbol in
            if let selected = overlay.activeMeasureOccurrences {
                guard symbol.spans.contains(where: { selected.contains($0.measure.occurrenceID) }) else { return nil }
            } else if let range = overlay.activeTickRange,
                      symbol.endTick <= range.lowerBound || symbol.startTick >= range.upperBound { return nil }
            func boundary(_ tick: Int, _ source: ScoreSourceLocation,
                          _ location: ScoreWrittenBarline.Location) -> Double {
                spacing.barlinePosition(atTick: tick, atSource: source, location: location)
                    ?? spacing.rhythmicPosition(atTick: tick, atSource: source)
                    ?? spacing.position(at: Double(tick))
            }
            let anchor = symbol.isMeasureCentered
                ? (boundary(symbol.startTick, symbol.startSource, .left)
                    + boundary(symbol.endTick, symbol.endSource, .right)) / 2
                : spacing.rhythmicPosition(atTick: symbol.anchorTick, atSource: symbol.anchorSource)
                    ?? spacing.position(at: Double(symbol.anchorTick))
            let x = 0.5 + (anchor - scrollPosition) / capacity
            guard x + symbol.bounds.maxX / capacity >= -0.18,
                  x + symbol.bounds.minX / capacity <= 1.18 else { return nil }
            return .init(symbol: symbol, xPosition: x,
                highlightedHands: Set(symbol.eventHands.compactMap {
                    overlay.activeEventIDs.contains($0.key) ? $0.value : nil
                }))
        }
    }

    static func slashInk(type: ScoreNoteType, attributes: ScoreWrittenStyle, metrics: GrandStaffEngravingMetrics = .init()) -> (token: GrandStaffGlyphToken, path: Path) {
        let token = type.noteheadInk(written: .init(shape: .slash), filled: nil)?.glyphToken ?? .noteheadSlashVerticalEnds
        return (token, centered(glyph(token.glyph, attributes: attributes, metrics: metrics)))
    }

    private static func glyph(_ text: String, attributes: ScoreWrittenStyle, metrics: GrandStaffEngravingMetrics) -> Path {
        Path(GrandStaffWrittenTextInk.measure(text, attributes: attributes,
            musicFont: true, referenceEmStaffSpaces: 4, metrics: metrics).path)
    }

    private static func centered(_ path: Path) -> Path {
        path.applying(.init(translationX: -path.boundingRect.midX, y: 0))
    }

    /// SMuFL bar-repeat components (E500–E505) also support custom slash counts.
    private static func repeatInk(slashes: Int, dots: Bool, attributes: ScoreWrittenStyle, metrics: GrandStaffEngravingMetrics) -> Path? {
        guard slashes > 0, slashes <= 1024 else { return nil }
        if dots, let canonical = [1: GrandStaffGlyphToken.repeat1Bar.glyph, 2: GrandStaffGlyphToken.repeat2Bars.glyph, 4: GrandStaffGlyphToken.repeat4Bars.glyph][slashes] {
            return centered(glyph(canonical, attributes: attributes, metrics: metrics))
        }
        let slash = glyph(GrandStaffGlyphToken.repeatBarSlash.glyph, attributes: attributes, metrics: metrics)
        let scale = metrics.musicFontRatio(attributes.fontSize)
        var path = Path()
        for index in 0..<slashes {
            path.addPath(slash, transform: .init(translationX: Double(index) * 0.92 * scale, y: 0))
        }
        if dots {
            let upper = glyph(GrandStaffGlyphToken.repeatBarUpperDot.glyph, attributes: attributes, metrics: metrics)
            let lower = glyph(GrandStaffGlyphToken.repeatBarLowerDot.glyph, attributes: attributes, metrics: metrics)
            path.addPath(upper, transform: .init(translationX: path.boundingRect.minX - upper.boundingRect.minX, y: 0))
            path.addPath(lower, transform: .init(translationX: path.boundingRect.maxX - lower.boundingRect.maxX, y: 0))
        }
        return centered(path)
    }

    private static func numbered(_ path: Path, number: Int?, attributes: ScoreWrittenStyle, metrics: GrandStaffEngravingMetrics) -> Path {
        guard let number else { return path }
        var result = path
        var textAttributes = metrics.wordAttributes(attributes)
        if !textAttributes.declaredFields.contains(.fontWeight) { textAttributes.fontWeight = .bold }
        let label = centered(Path(GrandStaffWrittenTextInk.measure(String(number),
            attributes: textAttributes, referenceEmStaffSpaces: 1.8, metrics: metrics).path))
        let y = max(2.5, path.boundingRect.maxY + 0.5) - label.boundingRect.minY
        result.addPath(label, transform: .init(translationX: 0, y: y))
        return result
    }

    private static func multipleRestInk(count: Int, useSymbols: Bool, attributes: ScoreWrittenStyle, metrics: GrandStaffEngravingMetrics) -> Path {
        let scale = metrics.musicFontRatio(attributes.fontSize)
        var path = Path()
        if useSymbols {
            var x = 0.0
            let values: [(Int, GrandStaffGlyphToken, Double)] = [(4, .restLonga, 0),
                (2, .restDoubleWhole, 0), (1, .restWhole, 1)]
            var remaining = count
            for (value, token, y) in values {
                let mark = glyph(token.glyph, attributes: attributes, metrics: metrics)
                for _ in 0..<(remaining / value) {
                    path.addPath(mark, transform: .init(translationX: x - mark.boundingRect.minX, y: y))
                    x += mark.boundingRect.width + 0.65 * scale
                }
                remaining %= value
            }
        } else {
            // The H-bar is an extensible engraving primitive, not a stretched font.
            let width = 4.8 * scale, thickness = 0.7 * scale, cap = 0.14 * scale
            path.addRect(CGRect(x: 0, y: -thickness / 2, width: width, height: thickness))
            path.addRect(CGRect(x: 0, y: -scale, width: cap, height: 2 * scale))
            path.addRect(CGRect(x: width - cap, y: -scale, width: cap, height: 2 * scale))
        }
        return numbered(centered(path), number: count, attributes: attributes, metrics: metrics)
    }

    private struct BeatUnit {
        let ticks: Double
        let type: ScoreNoteType
        let dots: Int
    }

    private struct BeatRun {
        let unit: BeatUnit
        let count: Int
    }

    private static func beatPattern(_ meter: ScoreMeter?, explicit: ScoreWrittenRhythm?) -> [BeatRun]? {
        let quarter = Double(ScoreTimebase.ticksPerQuarter)
        if let type = explicit?.resolvedNoteType, let index = ScoreNoteType.allCases.firstIndex(of: type) {
            let dots = explicit?.dotCount ?? 0
            let ticks = quarter * pow(2, Double(index - 8)) * (2 - pow(0.5, Double(dots)))
            guard ticks.isFinite, ticks > 0 else { return nil }
            return [.init(unit: .init(ticks: ticks, type: type, dots: dots), count: 1)]
        }
        guard meter?.isSenzaMisura != true else { return nil }
        let components = meter?.components ?? [.init(beatGroups: [4], beatType: 4)]
        var result: [BeatRun] = []
        for component in components where component.beatType > 0 {
            let duration = quarter * 4 / Double(component.beatType)
            func unit(_ factor: Int) -> BeatUnit {
                let ticks = duration * Double(factor)
                let base = factor == 3 ? ticks / 1.5 : ticks
                let index = Int((log2(base / quarter)).rounded()) + 8
                let type = ScoreNoteType.allCases.indices.contains(index) ? ScoreNoteType.allCases[index] : .quarter
                return .init(ticks: ticks, type: type, dots: factor == 3 ? 1 : 0)
            }
            if component.beatGroups.count > 1 {
                for group in component.beatGroups where group > 0 {
                    result.append(.init(unit: unit(group), count: 1))
                }
            } else if let beats = component.beatGroups.first, beats > 0 {
                let factor = component.beatType >= 8 && beats > 3 && beats.isMultiple(of: 3) ? 3 : 1
                result.append(.init(unit: unit(factor), count: beats / factor))
            }
        }
        return result.isEmpty ? nil : result
    }

    private static func beatSlices(_ span: ScoreMeasureStyleSpan, pattern: [BeatRun],
                                   explicit: Bool) -> [(start: Int, end: Int, unit: BeatUnit)] {
        var result: [(start: Int, end: Int, unit: BeatUnit)] = []
        // An explicit slash rhythm starts at its declaration. An implicit
        // rhythm follows the meter's phase even if the abbreviation starts
        // partway through an additive or compound measure.
        let origin = explicit ? span.startTick : span.measure.startTick
        let cycle = pattern.reduce(0.0) { $0 + max(1, $1.unit.ticks) * Double($1.count) }
        guard cycle.isFinite, cycle > 0 else { return [] }
        let offset = Double(span.startTick - origin)
        var position = Double(origin) + floor(offset / cycle) * cycle
        var run = 0, used = 0
        while position < Double(span.endTick) {
            let beat = pattern[run].unit
            let endPosition = position + max(1, beat.ticks)
            guard endPosition > position else { break }
            if endPosition > Double(span.startTick) {
                let start = Int(exactly: max(Double(span.startTick), position.rounded())) ?? span.startTick
                let end = Int(exactly: min(Double(span.endTick), endPosition.rounded())) ?? span.endTick
                if start < end { result.append((start, end, beat)) }
            }
            position = endPosition
            used += 1
            if used == pattern[run].count {
                used = 0
                run = (run + 1) % pattern.count
            }
        }
        return result
    }
}
