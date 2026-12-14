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
