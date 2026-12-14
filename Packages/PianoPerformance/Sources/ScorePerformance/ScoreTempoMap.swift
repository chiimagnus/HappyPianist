import Foundation
import MusicCore

/// Deterministic tempo integration on the common score timebase.
public struct ScoreTempoMap: Sendable {
    private struct Segment: Sendable {
        let startTick: Int
        let endTick: Int
        let startQuarterBPM: Double
        let endQuarterBPM: Double
        let secondsAtStart: TimeInterval
    }

    private let segments: [Segment]
    private let canonicalPerformanceEvents: [ScorePerformanceTempoEvent]

    /// Reconstructs an archived performance. A ramp supplies a fixed endpoint
    /// when the plan has no explicit fixed tempo at that tick.
    public init(performanceEvents: [ScorePerformanceTempoEvent], defaultQuarterBPM: Double = 120) {
        let fixedEvents = performanceEvents.filter { $0.endTick == nil || $0.endQuarterBPM == nil }
        let explicitTicks = Set(fixedEvents.map(\.tick))
        var points = fixedEvents
        var ramps: [ScorePerformanceTempoEvent] = []
        for event in performanceEvents {
            guard let endTick = event.endTick, let endQuarterBPM = event.endQuarterBPM else { continue }
            ramps.append(event)
            if explicitTicks.contains(event.tick) == false {
                points.append(ScorePerformanceTempoEvent(
                    sourceDirectionID: event.sourceDirectionID,
                    performedOccurrenceIndex: event.performedOccurrenceIndex,
                    tick: event.tick, quarterBPM: event.quarterBPM, endTick: nil, endQuarterBPM: nil
                ))
            }
            if explicitTicks.contains(endTick) == false {
                points.append(ScorePerformanceTempoEvent(
                    sourceDirectionID: event.sourceDirectionID,
                    performedOccurrenceIndex: event.performedOccurrenceIndex,
                    tick: endTick, quarterBPM: endQuarterBPM, endTick: nil, endQuarterBPM: nil
                ))
            }
        }
        self.init(explicitTempoEvents: points, tempoRamps: ramps, defaultQuarterBPM: defaultQuarterBPM)
    }

    /// Integrates already selected declarations without inventing fixed ramp
    /// endpoints. Selection of source part/staff and declaration scope belongs
    /// to the format adapter.
    public init(
        explicitTempoEvents: [ScorePerformanceTempoEvent],
        tempoRamps: [ScorePerformanceTempoEvent],
        defaultQuarterBPM: Double = 120
    ) {
        let validatedDefault = (defaultQuarterBPM.isFinite && defaultQuarterBPM > 0) ? defaultQuarterBPM : 120
        var bestByTick: [Int: ScorePerformanceTempoEvent] = [:]
        for event in explicitTempoEvents where event.tick >= 0 && event.quarterBPM.isFinite && event.quarterBPM > 0 {
            if let existing = bestByTick[event.tick] {
                if Self.prefersTempoEvent(event, over: existing) { bestByTick[event.tick] = event }
            } else {
                bestByTick[event.tick] = event
            }
        }
        var bpmByTick = Dictionary(uniqueKeysWithValues: bestByTick.map { ($0.key, $0.value.quarterBPM) })
        if bpmByTick[0] == nil {
            let firstTick = bpmByTick.keys.min()
            bpmByTick[0] = firstTick.flatMap { bpmByTick[$0] } ?? validatedDefault
        }
        let validatedRamps = tempoRamps.filter { ramp in
            guard let endTick = ramp.endTick, let endQuarterBPM = ramp.endQuarterBPM else { return false }
            return ramp.tick >= 0 && endTick > ramp.tick
                && ramp.quarterBPM.isFinite && endQuarterBPM.isFinite
                && ramp.quarterBPM > 0 && endQuarterBPM > 0
        }.map { ramp in
            ScorePerformanceTempoEvent(
                sourceDirectionID: ramp.sourceDirectionID,
                performedOccurrenceIndex: max(0, ramp.performedOccurrenceIndex),
                tick: ramp.tick, quarterBPM: ramp.quarterBPM,
                endTick: ramp.endTick, endQuarterBPM: ramp.endQuarterBPM
            )
        }.sorted { lhs, rhs in
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            if lhs.endTick != rhs.endTick { return lhs.endTick! < rhs.endTick! }
            let lhsSource = lhs.sourceDirectionID?.description ?? ""
            let rhsSource = rhs.sourceDirectionID?.description ?? ""
            if lhsSource != rhsSource { return lhsSource < rhsSource }
            return lhs.performedOccurrenceIndex < rhs.performedOccurrenceIndex
        }
        var performanceEvents = bestByTick.values.map { event in
            ScorePerformanceTempoEvent(
                sourceDirectionID: event.sourceDirectionID,
                performedOccurrenceIndex: event.performedOccurrenceIndex,
                tick: event.tick, quarterBPM: event.quarterBPM, endTick: nil, endQuarterBPM: nil
            )
        }
        if bestByTick[0] == nil {
            performanceEvents.append(ScorePerformanceTempoEvent(
                sourceDirectionID: nil, performedOccurrenceIndex: 0,
                tick: 0, quarterBPM: bpmByTick[0] ?? validatedDefault, endTick: nil, endQuarterBPM: nil
            ))
        }
        performanceEvents.append(contentsOf: validatedRamps)
        canonicalPerformanceEvents = performanceEvents.sorted(by: Self.performanceEventOrder)

        let breakpoints = Self.makeBreakpoints(bpmByTick: bpmByTick, ramps: validatedRamps)
        let sortedTempoTicks = bpmByTick.keys.sorted()
        let baselineBPMAtTick: (Int) -> Double = { tick in
            let clamped = max(0, tick)
            guard sortedTempoTicks.isEmpty == false else { return validatedDefault }

            var low = 0
            var high = sortedTempoTicks.count - 1
            var bestIndex = -1

            while low <= high {
                let mid = (low + high) / 2
                if sortedTempoTicks[mid] <= clamped {
                    bestIndex = mid
                    low = mid + 1
                } else {
                    high = mid - 1
                }
            }

            guard bestIndex >= 0 else { return validatedDefault }
            return bpmByTick[sortedTempoTicks[bestIndex]] ?? validatedDefault
        }

        var built: [Segment] = []
        built.reserveCapacity(max(1, breakpoints.count))

        var seconds: TimeInterval = 0
        for i in 0 ..< max(0, breakpoints.count - 1) {
            let startTick = breakpoints[i]
            let endTick = breakpoints[i + 1]
            guard endTick > startTick else { continue }

            if let activeRamp = Self.activeRamp(atTick: startTick, ramps: validatedRamps) {
                let startBPM = Self.interpolateBPM(startTick: activeRamp.tick, endTick: activeRamp.endTick!,
                    startQuarterBPM: activeRamp.quarterBPM, endQuarterBPM: activeRamp.endQuarterBPM!, tick: startTick)
                let endBPM = Self.interpolateBPM(startTick: activeRamp.tick, endTick: activeRamp.endTick!,
                    startQuarterBPM: activeRamp.quarterBPM, endQuarterBPM: activeRamp.endQuarterBPM!, tick: endTick)
                built.append(
                    Segment(
                        startTick: startTick,
                        endTick: endTick,
                        startQuarterBPM: startBPM,
                        endQuarterBPM: endBPM,
                        secondsAtStart: seconds
                    )
                )
                seconds += Self.secondsForLinearTempoSegment(
                    startTick: startTick,
                    endTick: endTick,
                    startQuarterBPM: startBPM,
                    endQuarterBPM: endBPM
                )
            } else {
                let bpm = baselineBPMAtTick(startTick)
                built.append(
                    Segment(
                        startTick: startTick,
                        endTick: endTick,
                        startQuarterBPM: bpm,
                        endQuarterBPM: bpm,
                        secondsAtStart: seconds
                    )
                )
                seconds += Self.secondsForLinearTempoSegment(
                    startTick: startTick,
                    endTick: endTick,
                    startQuarterBPM: bpm,
                    endQuarterBPM: bpm
                )
            }
        }

        let lastTick = breakpoints.last ?? 0
        let lastBPM = baselineBPMAtTick(lastTick)
        built.append(
            Segment(
                startTick: lastTick,
                endTick: Int.max,
                startQuarterBPM: lastBPM,
                endQuarterBPM: lastBPM,
                secondsAtStart: seconds
            )
        )

        segments = built
    }

    public func performanceEvents() -> [ScorePerformanceTempoEvent] {
        canonicalPerformanceEvents
    }

    public func timeSeconds(atTick tick: Int) -> TimeInterval {
        let clampedTick = max(0, tick)
        guard let index = segmentIndex(atOrBeforeTick: clampedTick) else { return 0 }

        let segment = segments[index]
        let endTick = min(clampedTick, segment.endTick)
        return segment.secondsAtStart + Self.secondsForLinearTempoSegment(
            startTick: segment.startTick,
            endTick: endTick,
            startQuarterBPM: segment.startQuarterBPM,
            endQuarterBPM: Self.interpolateBPM(startTick: segment.startTick, endTick: segment.endTick,
                startQuarterBPM: segment.startQuarterBPM, endQuarterBPM: segment.endQuarterBPM, tick: endTick)
        )
    }

    public func quarterBPM(atTick tick: Int) -> Double {
        let clampedTick = max(0, tick)
        guard let index = segmentIndex(atOrBeforeTick: clampedTick) else { return 120 }
        let segment = segments[index]
        return Self.interpolateBPM(startTick: segment.startTick, endTick: segment.endTick,
            startQuarterBPM: segment.startQuarterBPM, endQuarterBPM: segment.endQuarterBPM, tick: clampedTick)
    }

    public func durationSeconds(fromTick: Int, toTick: Int) -> TimeInterval {
        let start = max(0, fromTick)
        let end = max(0, toTick)
        guard end > start, let index = segmentIndex(atOrBeforeTick: start) else { return 0 }
        var seconds: TimeInterval = 0
        for segment in segments[index...] {
            if segment.startTick >= end { break }
            let sliceStart = max(start, segment.startTick)
            let sliceEnd = min(end, segment.endTick)
            seconds += Self.secondsForLinearTempoSegment(
                startTick: sliceStart, endTick: sliceEnd,
                startQuarterBPM: Self.interpolateBPM(startTick: segment.startTick, endTick: segment.endTick,
                    startQuarterBPM: segment.startQuarterBPM, endQuarterBPM: segment.endQuarterBPM, tick: sliceStart),
                endQuarterBPM: Self.interpolateBPM(startTick: segment.startTick, endTick: segment.endTick,
                    startQuarterBPM: segment.startQuarterBPM, endQuarterBPM: segment.endQuarterBPM, tick: sliceEnd)
            )
        }
        return seconds
    }

    private func segmentIndex(atOrBeforeTick tick: Int) -> Int? {
        guard segments.isEmpty == false else { return nil }

        var low = 0
        var high = segments.count - 1
        var best = -1

        while low <= high {
            let mid = (low + high) / 2
            if segments[mid].startTick <= tick {
                best = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }

        return best >= 0 ? best : nil
    }

    private static func secondsForLinearTempoSegment(
        startTick: Int,
        endTick: Int,
        startQuarterBPM: Double,
        endQuarterBPM: Double
    ) -> TimeInterval {
        let start = max(0, startTick)
        let end = max(start, endTick)
        let deltaTicks = end - start
        guard deltaTicks > 0 else { return 0 }

        let durationScale = Double(deltaTicks) * (60.0 / Double(ScoreTimebase.ticksPerQuarter))
        let highBPM = max(startQuarterBPM, endQuarterBPM)
        let lowBPM = min(startQuarterBPM, endQuarterBPM)
        let difference = highBPM - lowBPM
        guard difference > 0 else { return durationScale / highBPM }

        // Integrate using the logarithmic mean of positive endpoint tempos.
        // log1p preserves nearly equal endpoints; separate logs avoid ratio overflow.
        let relativeDifference = difference / lowBPM
        let logRatio = relativeDifference.isFinite
            ? log1p(relativeDifference) : log(highBPM) - log(lowBPM)
        return (durationScale / highBPM) * (logRatio / (difference / highBPM))
    }

    private static func makeBreakpoints(bpmByTick: [Int: Double], ramps: [ScorePerformanceTempoEvent]) -> [Int] {
        var ticks = Set(bpmByTick.keys.map { max(0, $0) })
        ticks.insert(0)
        for ramp in ramps {
            ticks.insert(max(0, ramp.tick))
            ticks.insert(max(0, ramp.endTick!))
        }
        let sorted = ticks.sorted()
        return sorted.isEmpty ? [0] : sorted
    }

    private static func activeRamp(atTick tick: Int, ramps: [ScorePerformanceTempoEvent]) -> ScorePerformanceTempoEvent? {
        ramps
            .filter { $0.tick <= tick && tick < $0.endTick! }
            .max { lhs, rhs in
                if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
                return lhs.endTick! < rhs.endTick!
            }
    }

    private static func interpolateBPM(startTick: Int, endTick: Int,
                                       startQuarterBPM: Double, endQuarterBPM: Double, tick: Int) -> Double {
        guard endTick > startTick, startQuarterBPM != endQuarterBPM else { return startQuarterBPM }
        let boundedTick = min(max(tick, startTick), endTick)
        let elapsed = boundedTick - startTick
        let remaining = endTick - boundedTick
        let duration = Double(endTick - startTick)
        // Local integer distances retain short intervals at large tick origins.
        // Evaluate from the nearer endpoint to avoid subtracting almost equal large BPMs.
        if elapsed <= remaining {
            return startQuarterBPM + (endQuarterBPM - startQuarterBPM) * (Double(elapsed) / duration)
        }
        return endQuarterBPM + (startQuarterBPM - endQuarterBPM) * (Double(remaining) / duration)
    }

    private static func prefersTempoEvent(_ candidate: ScorePerformanceTempoEvent, over existing: ScorePerformanceTempoEvent) -> Bool {
        if (candidate.sourceDirectionID == nil) != (existing.sourceDirectionID == nil) {
            return candidate.sourceDirectionID != nil
        }
        let candidateSource = candidate.sourceDirectionID?.description ?? ""
        let existingSource = existing.sourceDirectionID?.description ?? ""
        if candidateSource != existingSource { return candidateSource < existingSource }
        if candidate.performedOccurrenceIndex != existing.performedOccurrenceIndex {
            return candidate.performedOccurrenceIndex < existing.performedOccurrenceIndex
        }
        return candidate.quarterBPM < existing.quarterBPM
    }

    private static func performanceEventOrder(_ lhs: ScorePerformanceTempoEvent, _ rhs: ScorePerformanceTempoEvent) -> Bool {
        if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
        if (lhs.endTick == nil) != (rhs.endTick == nil) { return lhs.endTick == nil }
        if lhs.quarterBPM != rhs.quarterBPM { return lhs.quarterBPM < rhs.quarterBPM }
        let lhsSource = lhs.sourceDirectionID?.description ?? ""
        let rhsSource = rhs.sourceDirectionID?.description ?? ""
        if lhsSource != rhsSource { return lhsSource < rhsSource }
        return lhs.performedOccurrenceIndex < rhs.performedOccurrenceIndex
    }
}
