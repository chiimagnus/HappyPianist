import Foundation
import MusicCore
@testable import PianoNotation
import Testing

@Test func doubleTremoloGeometryRetainsCountsDirectionsAndFullSpanClipping() throws {
    let service = GrandStaffNotationLayoutService()
    let metrics = GrandStaffEngravingMetrics()
    for count in 0...8 {
        for type in [ScoreNoteType.half, .whole, .eighth] {
            for stem in [ScoreStem.up, .down, .none] {
                for staff in [1, 2] {
                    let notes = (0...1).map { index in
                        let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: index,
                            sourceMeasureNumberToken: String(index + 1), staff: index == 0 ? 1 : staff, voice: 1, sourceOrdinal: 0)
                        return ScoreNotationProjection.SourceNote(id: id, chordID: id,
                            writtenOnTick: index * 960, writtenDurationTicks: 960,
                            writtenPitch: .init(step: "C", octave: index == 0 ? 4 : 3), writtenRhythm: .init(noteType: type),
                            staff: index == 0 ? 1 : staff, stem: stem,
                            performanceNotations: [.init(sourceID: .init(sourceNoteID: id, sourceOrdinal: 0), kind: .tremolo,
                                lineAppearance: .init(style: .init(placement: stem == .down ? .below : .above)),
                                isDoubleTremoloEndpoint: true, writtenTremoloStrokeCount: count)])
                    }
                    let span = ScoreDoubleTremoloPairing.Span(startChordID: notes[0].id, stopChordID: notes[1].id,
                        startTick: 0, stopTick: 960, strokes: count,
                        startEndpoints: [.init(sourceNoteID: notes[0].id, notation: notes[0].performanceNotations[0])],
                        stopEndpoints: [.init(sourceNoteID: notes[1].id, notation: notes[1].performanceNotations[0])])
                    let projection = ScoreNotationProjection(sourceNotes: notes, doubleTremoloSpans: [span])
                    let prepared = service.prepare(input: .init(projection: projection, measureSpans: []))
                    let full = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 100, scrollTick: 480)
                    #expect(full.doubleTremolos.count == (count == 0 ? 0 : 1))
                    if count == 0 { continue }
                    let segment = try #require(full.doubleTremolos.first)
                    #expect(segment.strokes == count && segment.end.x > segment.start.x)
                    #expect(segment.start.y.isFinite && segment.end.y.isFinite)
                    let first = try #require(full.items.first { $0.tick == 0 })
                    let last = try #require(full.items.first { $0.tick == 960 })
                    let leftInkEdge = first.xPosition * 100 + first.horizontalInkExtents(metrics: metrics).right
                    let rightInkEdge = last.xPosition * 100 - last.horizontalInkExtents(metrics: metrics).left
                    let strokeRadius = metrics.beamThickness * segment.scale / 2
                    #expect(segment.start.x - strokeRadius > leftInkEdge)
                    #expect(segment.end.x + strokeRadius < rightInkEdge)
                    #expect((segment.start.staffAnchor.staffNumbers == segment.end.staffAnchor.staffNumbers) == (staff == 1))
                    #expect(full.chords.allSatisfy { $0.doubleTremoloStrokes == count })
                    #expect(full.chords.allSatisfy { $0.tremoloStemLength(beamed: false, metrics: metrics)
                        >= GrandStaffDoubleTremoloLayout.stackHeight(strokes: count, metrics: metrics) })
                    let narrow = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 1, scrollTick: 480)
                    let clipped = try #require(narrow.doubleTremolos.first)
                    #expect(clipped.occurrence == segment.occurrence)
                    let range = try #require(clipped.visibleXRange)
                    #expect(range.upperBound - range.lowerBound <= 1.000001)
                    let endpointOnly = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 1, scrollTick: 0)
                    let retained = try #require(endpointOnly.doubleTremolos.first)
                    #expect(retained.visibleXRange == nil)
                    for distance in [8.0, 12.0, 20.0] {
                        let geometry = segment.geometry(topY: { anchor in Double(anchor.y { $0.staff == 1 ? 0 : CGFloat(distance) }) })
                        let cropped = clipped.geometry(topY: { anchor in Double(anchor.y { $0.staff == 1 ? 0 : CGFloat(distance) }) })
                        let endpointGeometry = retained.geometry(topY: { anchor in Double(anchor.y { $0.staff == 1 ? 0 : CGFloat(distance) }) })
                        #expect(abs(geometry.slope) <= 0.35000001)
                        #expect(abs(geometry.slope - cropped.slope) < 1e-8)
                        #expect(abs(geometry.startStemExtension - cropped.startStemExtension) < 1e-8)
                        #expect(abs(geometry.endStemExtension - cropped.endStemExtension) < 1e-8)
                        #expect(abs(geometry.startStemExtension - endpointGeometry.startStemExtension) < 1e-8)
                        let gap = metrics.beamSpacing * segment.scale / sqrt(1 + geometry.slope * geometry.slope)
                            - metrics.beamThickness * segment.scale
                        #expect(gap > 0)
                        let a = Double(segment.start.staffAnchor.y { $0.staff == 1 ? 0 : CGFloat(distance) }) + segment.start.y
                        let b = Double(segment.end.staffAnchor.y { $0.staff == 1 ? 0 : CGFloat(distance) }) + segment.end.y
                        #expect(segment.start.isAbove ? geometry.startY <= a + 1e-8 : geometry.startY >= a - 1e-8)
                        #expect(segment.end.isAbove ? geometry.endY <= b + 1e-8 : geometry.endY >= b - 1e-8)
                    }
                }
            }
        }
    }
}

@Test func doubleTremoloStyleAndEndpointsSurviveClipping() throws {
    let metrics = GrandStaffEngravingMetrics()
    let service = GrandStaffNotationLayoutService()
    func prepare(_ first: ScoreWrittenStyle, _ last: ScoreWrittenStyle, strokes: Int = 8,
                 staff: Int = 1) -> GrandStaffNotationLayoutService.Prepared {
        let notes = [first, last].enumerated().map { index, style in
            let id = ScoreSourceNoteID(partID: "P1", sourceMeasureIndex: 0,
                sourceMeasureNumberToken: "1", staff: index == 0 ? 1 : staff, voice: 1, sourceOrdinal: index)
            return ScoreNotationProjection.SourceNote(id: id, chordID: id,
                writtenOnTick: index * 960, writtenDurationTicks: 960, writtenPitch: .init(step: "E", octave: 4),
                writtenRhythm: .init(noteType: .half), staff: index == 0 ? 1 : staff, stem: .up,
                performanceNotations: [.init(sourceID: .init(sourceNoteID: id, sourceOrdinal: 0), kind: .tremolo,
                    lineAppearance: .init(style: style), isDoubleTremoloEndpoint: true, writtenTremoloStrokeCount: strokes)])
        }
        let span = ScoreDoubleTremoloPairing.Span(startChordID: notes[0].id, stopChordID: notes[1].id,
            startTick: 0, stopTick: 960, strokes: strokes,
            startEndpoints: [.init(sourceNoteID: notes[0].id, notation: notes[0].performanceNotations[0])],
            stopEndpoints: [.init(sourceNoteID: notes[1].id, notation: notes[1].performanceNotations[0])])
        return service.prepare(input: .init(projection: .init(sourceNotes: notes, doubleTremoloSpans: [span]), measureSpans: []))
    }
    for size in [0.0, 4.5, 9, 18, 45] {
        for staff in [1, 2] {
            let style = ScoreWrittenStyle(color: 0x80FF0000, fontSize: .points(size))
            let conflict = ScoreWrittenStyle(color: 0xFF0000FF, fontSize: .points(12))
            let invalid = ScoreWrittenStyle(fontSize: .points(-1))
            for (first, last) in [(style, conflict), (invalid, style), (style, style), (.init(), style)] {
                let prepared = prepare(first, last, staff: staff)
                let full = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 100, scrollTick: 480)
                if size == 0 {
                    #expect(full.doubleTremolos.isEmpty)
                    #expect(full.chords.allSatisfy { $0.doubleTremoloStrokes == 0 })
                    continue
                }
                let segment = try #require(full.doubleTremolos.first)
                #expect(segment.argb == 0x80FF0000 && segment.scale == size / 9)
                let height = GrandStaffDoubleTremoloLayout.stackHeight(strokes: 8, metrics: metrics) * size / 9
                #expect(full.chords.allSatisfy { $0.tremoloStemLength(beamed: true, metrics: metrics) >= height })
                let crop = service.makeLayout(prepared: prepared, viewportWidthStaffSpaces: 1, scrollTick: 480)
                let clipped = try #require(crop.doubleTremolos.first)
                #expect(clipped.visibleXRange != nil && clipped.scale == segment.scale)
                #expect(clipped.occurrence == segment.occurrence)
            }
        }
    }
    let plain = prepare(.init(), .init())
    let shifted = prepare(.init(position: .init(relativeX: 10, relativeY: 20)),
        .init(position: .init(defaultY: 0, relativeX: -5, relativeY: -10)))
    let a = try #require(plain.doubleTremolos.first)
    let b = try #require(shifted.doubleTremolos.first)
    let g = b.geometry { _ in 0 }
    #expect(abs(g.startY - (a.geometry { _ in 0 }.startY - 2)) < 1e-8)
    #expect(g.endY == 1)
    #expect(abs(b.start.x - a.start.x - 1) < 1e-8)
    // The first offset widens the rhythmic column. Check the second offset
    // against the actual stop chord, independently of the revised spacing.
    let base = service.makeLayout(prepared: plain, viewportWidthStaffSpaces: 100, scrollTick: 0)
    let moved = service.makeLayout(prepared: shifted, viewportWidthStaffSpaces: 100, scrollTick: 0)
    let baseStop = try #require(base.items.first { $0.tick == 960 })
    let movedStop = try #require(moved.items.first { $0.tick == 960 })
    let spacingDelta = (movedStop.xPosition - baseStop.xPosition) * 100
    #expect(spacingDelta > 0)
    #expect(abs(b.end.x - a.end.x - spacingDelta + 0.5) < 1e-8)
    // The same cross-staff stack may be steep, vertical or reversed after
    // explicit X/Y positions. Its center and perpendicular spacing must survive.
    for width in [-2.0, 0, 2] {
        var start = b.start, end = b.end
        start.x = 0
        end.x = width
        let drawn = GrandStaffDoubleTremoloSegment(occurrence: b.occurrence,
            start: start, end: end, visibleXRange: -10...10, scale: b.scale,
            hands: b.hands, transverseExtent: b.transverseExtent)
        let geometry = drawn.geometry { _ in 0 }
        let center = try #require(geometry.stroke(offset: 0))
        let neighbor = try #require(geometry.stroke(offset: metrics.beamSpacing))
        #expect(center.start.x == 0 && center.end.x == width)
        #expect(center.start.y == g.startY && center.end.y == g.endY)
        let dx = neighbor.start.x - center.start.x, dy = neighbor.start.y - center.start.y
        #expect(abs(hypot(dx, dy) - metrics.beamSpacing) < 1e-8)
        #expect(abs(dx * width + dy * (center.end.y - center.start.y)) < 1e-8)
    }
    let huge = prepare(.init(fontSize: .points(1e100)), .init())
    #expect(huge.doubleTremolos.isEmpty)
    let overflow = prepare(.init(position: .init(defaultX: 1e100)), .init(position: .init(defaultY: 1e100)))
    #expect(overflow.doubleTremolos.isEmpty)
}
