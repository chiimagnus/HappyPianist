import Foundation

public struct MusicXMLStructureExpander {
    private let maxOutputMeasures: Int
    private let maxJumps: Int

    public init(maxOutputMeasures: Int = 10000, maxJumps: Int = 64) {
        self.maxOutputMeasures = max(0, maxOutputMeasures)
        self.maxJumps = max(0, maxJumps)
    }

    public func expandStructureIfPossible(
        score: MusicXMLScore,
        primaryPartID: String = "P1",
        includedPartIDs: Set<String>? = nil
    ) -> MusicXMLStructureExpansionResult {
        expand(score: score, primaryPartID: primaryPartID, includedPartIDs: includedPartIDs,
               includeRepeats: true, includeJumps: true)
    }

    public func expandRepeatAndEndingIfPossible(
        score: MusicXMLScore,
        primaryPartID: String = "P1",
        includedPartIDs: Set<String>? = nil
    ) -> MusicXMLScore {
        expand(score: score, primaryPartID: primaryPartID, includedPartIDs: includedPartIDs,
               includeRepeats: true, includeJumps: false).score
    }

    public func expandSoundJumpsIfPossible(
        score: MusicXMLScore,
        primaryPartID: String = "P1",
        includedPartIDs: Set<String>? = nil
    ) -> MusicXMLStructureExpansionResult {
        expand(score: score, primaryPartID: primaryPartID, includedPartIDs: includedPartIDs,
               includeRepeats: false, includeJumps: true)
    }

    private func expand(
        score: MusicXMLScore,
        primaryPartID: String,
        includedPartIDs: Set<String>?,
        includeRepeats: Bool,
        includeJumps: Bool
    ) -> MusicXMLStructureExpansionResult {
        let repeats = includeRepeats ? score.repeatDirectives.filter { $0.partID == primaryPartID } : []
        let endings = includeRepeats ? score.endingDirectives.filter { $0.partID == primaryPartID } : []
        let primaryMeasures = score.measures
            .filter { $0.partID == primaryPartID }
            .sorted { $0.startTick < $1.startTick }
        guard !primaryMeasures.isEmpty else {
            return MusicXMLStructureExpansionResult(score: score,
                approximationReason: repeats.isEmpty && endings.isEmpty ? nil : "structure-expansion-invalid-repeat-ending")
        }

        let navigation = MusicXMLNavigationPlan(score: score, measures: primaryMeasures,
            partID: primaryPartID, includeJumps: includeJumps, includeRepeats: includeRepeats)
        guard !navigation.invalidImpliedRepeat else {
            return repeatExpansionFallback(score: score, reason: "structure-expansion-interior-navigation")
        }
        guard !repeats.isEmpty || !endings.isEmpty || !navigation.impliedRepeatStarts.isEmpty
                || navigation.hasInstructions else {
            return MusicXMLStructureExpansionResult(score: score, approximationReason: nil)
        }

        let measureIndexByNumber = Dictionary(primaryMeasures.enumerated().map {
            ($0.element.measureNumber, $0.offset)
        }, uniquingKeysWith: { first, _ in first })
        let indexedRepeats = repeats.compactMap { directive -> (Int, MusicXMLRepeatDirective)? in
            guard let index = measureIndexByNumber[directive.measureNumber] else { return nil }
            return (index, directive)
        }
        guard indexedRepeats.count == repeats.count,
              let endingSpans = resolveEndingSpans(directives: endings, measureIndexByNumber: measureIndexByNumber)
        else {
            return repeatExpansionFallback(score: score, reason: "structure-expansion-invalid-repeat-ending")
        }
        var directivesByMeasure = Dictionary(grouping: indexedRepeats, by: \.0)
            .mapValues { $0.map(\.1) }
        for index in navigation.impliedRepeatStarts {
            if directivesByMeasure[index, default: []].contains(where: { $0.direction == .forward }) == false {
                directivesByMeasure[index, default: []].append(MusicXMLRepeatDirective(
                    partID: primaryPartID, measureNumber: primaryMeasures[index].measureNumber, direction: .forward))
            }
        }
        let expansion = traversalSequence(measureCount: primaryMeasures.count,
            directivesByMeasure: directivesByMeasure, endingSpans: endingSpans, navigation: navigation)
        guard let sequence = expansion.sequence else {
            return repeatExpansionFallback(score: score,
                reason: expansion.approximationReason ?? "structure-expansion-invalid-repeat-ending")
        }

        do {
            return MusicXMLStructureExpansionResult(
                score: try materializeExpandedScore(original: score, primaryPartID: primaryPartID,
                    primaryMeasures: primaryMeasures, sequence: sequence,
                    includeSoundDirectives: !navigation.hasInstructions, includedPartIDs: includedPartIDs),
                approximationReason: nil, didExpand: true
            )
        } catch {
            return repeatExpansionFallback(score: score,
                reason: "structure-expansion-invalid-measure-position")
        }
    }

    private struct MeasureVisit {
        let index: Int
        let repeatPass: Int?
    }

    private struct RepeatFrame {
        let startIndex: Int
        var pass: Int
        var totalPasses: Int?
    }

    private struct RepeatSequenceResult {
        let sequence: [MeasureVisit]?
        let approximationReason: String?
    }

    private func traversalSequence(
        measureCount: Int,
        directivesByMeasure: [Int: [MusicXMLRepeatDirective]],
        endingSpans: [EndingSpan],
        navigation: MusicXMLNavigationPlan
    ) -> RepeatSequenceResult {
        guard !directivesByMeasure.isEmpty || endingSpans.isEmpty else {
            return RepeatSequenceResult(
                sequence: nil,
                approximationReason: "structure-expansion-invalid-repeat-ending"
            )
        }

        var endingPassesByMeasure: [Int: Set<Int>] = [:]
        for span in endingSpans {
            for index in span.startIndex ... span.endIndex {
                endingPassesByMeasure[index, default: []].formUnion(span.passes)
            }
        }

        var sequence: [MeasureVisit] = []
        var frames: [RepeatFrame] = []
        var currentIndex = 0
        var implicitRepeatStart = 0
        var trailingCompletedPass: Int?
        var transitionCount = 0
        var navigationState = MusicXMLNavigationPlan.State()
        let transitionLimit = max(1024, min(maxOutputMeasures, 100_000) * 4 + min(measureCount, 100_000) * 4)

        func apply(_ action: MusicXMLNavigationPlan.Action) -> RepeatSequenceResult? {
            switch action {
            case .advance:
                return nil
            case let .jump(destination, isReturn):
                guard navigationState.jumps < maxJumps else {
                    return RepeatSequenceResult(sequence: nil, approximationReason: "structure-expansion-jump-limit")
                }
                navigationState.jumps += 1
                if isReturn { navigationState.returned = true }
                currentIndex = destination
                implicitRepeatStart = destination
                frames.removeAll()
                trailingCompletedPass = nil
                return nil
            case .finish:
                return RepeatSequenceResult(sequence: sequence, approximationReason: nil)
            case let .failure(reason):
                return RepeatSequenceResult(sequence: nil, approximationReason: reason)
            }
        }

        while currentIndex < measureCount {
            transitionCount += 1
            guard transitionCount <= transitionLimit else {
                return RepeatSequenceResult(
                    sequence: nil,
                    approximationReason: "structure-expansion-output-measure-limit"
                )
            }

            let directives = directivesByMeasure[currentIndex] ?? []
            let forwards = directives.filter { $0.direction == .forward }
            let backwards = directives.filter { $0.direction == .backward }
            guard forwards.count <= 1, backwards.count <= 1 else {
                return RepeatSequenceResult(
                    sequence: nil,
                    approximationReason: "structure-expansion-invalid-repeat-ending"
                )
            }

            if forwards.isEmpty == false {
                if let activeIndex = frames.lastIndex(where: { $0.startIndex == currentIndex }) {
                    guard activeIndex == frames.indices.last else {
                        return RepeatSequenceResult(
                            sequence: nil,
                            approximationReason: "structure-expansion-invalid-repeat-ending"
                        )
                    }
                } else {
                    frames.append(RepeatFrame(startIndex: currentIndex, pass: 1, totalPasses: nil))
                }
            }

            let endingPasses = endingPassesByMeasure[currentIndex]
            if endingPasses == nil, frames.isEmpty {
                trailingCompletedPass = nil
            }
            let currentPass = frames.last?.pass ?? trailingCompletedPass ?? 1
            if endingPasses?.contains(currentPass) != false {
                guard sequence.count < maxOutputMeasures else {
                    return RepeatSequenceResult(
                        sequence: nil,
                        approximationReason: "structure-expansion-output-measure-limit"
                    )
                }
                let before = navigation.action(at: currentIndex, afterMeasure: false, state: &navigationState)
                if before != .advance {
                    if let result = apply(before) { return result }
                    continue
                }

                let pass = frames.last?.pass ?? trailingCompletedPass
                sequence.append(MeasureVisit(index: currentIndex, repeatPass: pass))

                let after = navigation.action(at: currentIndex, afterMeasure: true, state: &navigationState)
                if after != .advance {
                    if let result = apply(after) { return result }
                    continue
                }
            }

            guard let backward = backwards.first else {
                currentIndex += 1
                continue
            }

            if frames.isEmpty {
                frames.append(RepeatFrame(startIndex: implicitRepeatStart, pass: 1, totalPasses: nil))
            }
            guard var frame = frames.popLast(), frame.startIndex <= currentIndex else {
                return RepeatSequenceResult(
                    sequence: nil,
                    approximationReason: "structure-expansion-invalid-repeat-ending"
                )
            }

            let totalPasses = max(1, backward.times ?? frame.totalPasses ?? 2)
            if let configuredTotal = frame.totalPasses, configuredTotal != totalPasses {
                return RepeatSequenceResult(
                    sequence: nil,
                    approximationReason: "structure-expansion-invalid-repeat-ending"
                )
            }
            frame.totalPasses = totalPasses

            let skipAfterReturn = navigationState.returned && backward.afterJump == false
            if frame.pass < totalPasses && !skipAfterReturn {
                frame.pass += 1
                frames.append(frame)
                trailingCompletedPass = nil
                currentIndex = frame.startIndex
            } else {
                if frames.isEmpty {
                    implicitRepeatStart = currentIndex + 1
                    trailingCompletedPass = frame.pass
                }
                currentIndex += 1
            }
        }

        guard frames.isEmpty else {
            return RepeatSequenceResult(
                sequence: nil,
                approximationReason: "structure-expansion-invalid-repeat-ending"
            )
        }
        return RepeatSequenceResult(sequence: sequence, approximationReason: nil)
    }

    private struct EndingSpan {
        let startIndex: Int
        let endIndex: Int
        let passes: Set<Int>
    }

    private func resolveEndingSpans(
        directives: [MusicXMLEndingDirective],
        measureIndexByNumber: [Int: Int]
    ) -> [EndingSpan]? {
        let indexedDirectives = directives.enumerated().compactMap { sourceIndex, directive -> (Int, Int, MusicXMLEndingDirective)? in
            guard let index = measureIndexByNumber[directive.measureNumber] else { return nil }
            return (index, sourceIndex, directive)
        }
        .sorted { lhs, rhs in
            lhs.0 == rhs.0 ? lhs.1 < rhs.1 : lhs.0 < rhs.0
        }
        guard indexedDirectives.count == directives.count else { return nil }

        var activeStartByPass: [Int: Int] = [:]
        var spans: [EndingSpan] = []

        for (measureIndex, _, directive) in indexedDirectives {
            let passes = Set(directive.number
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .compactMap(Int.init)
                .filter { $0 > 0 })
            guard passes.isEmpty == false else { return nil }

            if directive.type == .start {
                for pass in passes {
                    guard activeStartByPass[pass] == nil else { return nil }
                    activeStartByPass[pass] = measureIndex
                }
                continue
            }

            if directive.type == .stop || directive.type == .discontinue {
                for pass in passes {
                    guard let start = activeStartByPass.removeValue(forKey: pass), start <= measureIndex else {
                        return nil
                    }
                    spans.append(EndingSpan(startIndex: start, endIndex: measureIndex, passes: [pass]))
                }
            }
        }

        guard activeStartByPass.isEmpty else { return nil }
        return spans
    }

    private func repeatExpansionFallback(score: MusicXMLScore, reason: String) -> MusicXMLStructureExpansionResult {
        MusicXMLStructureExpansionResult(score: score, approximationReason: reason)
    }

    private func materializeExpandedScore(
        original: MusicXMLScore,
        primaryPartID: String,
        primaryMeasures: [MusicXMLMeasure],
        sequence: [MeasureVisit],
        includeSoundDirectives: Bool,
        includedPartIDs: Set<String>?
    ) throws -> MusicXMLScore {
        let selectedPartIDs = includedPartIDs ?? [primaryPartID]
        var outputNotes: [MusicXMLNoteEvent] = []
        var outputTempoEvents: [MusicXMLTempoEvent] = []
        var outputSoundDirectives: [MusicXMLSoundDirective] = []
        var outputPedalEvents: [MusicXMLPedalEvent] = []
        var outputDynamicEvents: [MusicXMLDynamicEvent] = []
        var outputWedgeEvents: [MusicXMLWedgeEvent] = []
        var outputFermataEvents: [MusicXMLFermataEvent] = []
        var outputTimeSignatureEvents: [MusicXMLTimeSignatureEvent] = []
        var outputKeySignatureEvents: [MusicXMLKeySignatureEvent] = []
        var outputClefEvents: [MusicXMLClefEvent] = []
        var outputTransposeEvents: [MusicXMLTransposeEvent] = []
        var outputOctaveShiftEvents: [MusicXMLOctaveShiftEvent] = []
        var outputWordsEvents: [MusicXMLWordsEvent] = []
        var outputWrittenDirections: [MusicXMLWrittenDirection] = []
        var outputWrittenBarlines: [MusicXMLWrittenBarline] = []
        var outputMeasures: [MusicXMLMeasure] = []

        outputNotes.reserveCapacity(original.notes.count)
        outputTempoEvents.reserveCapacity(original.tempoEvents.count)
        outputSoundDirectives.reserveCapacity(original.soundDirectives.count)
        outputPedalEvents.reserveCapacity(original.pedalEvents.count)
        outputDynamicEvents.reserveCapacity(original.dynamicEvents.count)
        outputWedgeEvents.reserveCapacity(original.wedgeEvents.count)
        outputFermataEvents.reserveCapacity(original.fermataEvents.count)
        outputTimeSignatureEvents.reserveCapacity(original.timeSignatureEvents.count)
        outputKeySignatureEvents.reserveCapacity(original.keySignatureEvents.count)
        outputClefEvents.reserveCapacity(original.clefEvents.count)
        outputTransposeEvents.reserveCapacity(original.transposeEvents.count)
        outputOctaveShiftEvents.reserveCapacity(original.octaveShiftEvents.count)
        outputWordsEvents.reserveCapacity(original.wordsEvents.count)
        outputWrittenDirections.reserveCapacity(original.writtenDirections.count)
        outputWrittenBarlines.reserveCapacity(original.writtenBarlines.count)
        outputMeasures.reserveCapacity(sequence.count * selectedPartIDs.count)

        let orderedSelectedPartIDs = orderedPartIDs(
            selectedPartIDs,
            partMetadata: original.partMetadata
        )

        let sourceMeasuresByID = Dictionary(grouping: original.measures, by: \.sourceMeasureID)
        func sourceMeasure(_ id: MusicXMLMeasureID?, occurrence: Int) -> MusicXMLMeasure? {
            guard let id, let visits = sourceMeasuresByID[id] else { return nil }
            return visits.count == 1 ? visits.first : visits.first { $0.occurrenceIndex == occurrence }
        }
        func pointMeasure(_ id: MusicXMLMeasureID?, occurrence: Int, tick: Int) -> MusicXMLMeasure? {
            guard let measure = sourceMeasure(id, occurrence: occurrence),
                  measure.containsSourcePoint(tick), tick == measure.endTick else { return nil }
            return measure
        }
        let writtenBarlinesByMeasure = Dictionary(grouping: original.writtenBarlines, by: \.measureOccurrenceID)
        let writtenDirectionsByMeasure = Dictionary(grouping: original.writtenDirections) { event in
            MusicXMLMeasureID(partID: event.sourceID.partID,
                sourceMeasureIndex: event.sourceID.sourceMeasureIndex,
                sourceNumberToken: event.sourceID.sourceMeasureNumberToken)
        }

        // A direction belongs to its source measure even when its offset
        // moves the endpoint across a barline or to the final boundary.
        let writtenWedges = original.writtenWedgeEvents
        let wedgeInputMeasureStarts = writtenWedges.map { event -> Int in
            guard let id = event.sourceID,
                  let candidates = sourceMeasuresByID[MusicXMLMeasureID(
                    partID: id.partID,
                    sourceMeasureIndex: id.sourceMeasureIndex,
                    sourceNumberToken: id.sourceMeasureNumberToken
                  )]
            else { return event.tick }
            let inputMeasure = candidates.count == 1
                ? candidates.first
                : candidates.first { $0.occurrenceIndex == event.performedOccurrenceIndex }
            return inputMeasure?.startTick ?? event.tick
        }
        // Establish source associations before visiting measures. An interior
        // repeat may revisit continuations without revisiting either boundary.
        // A jump across a boundary must start a different association.
        let directionOffsetResolver = MusicXMLDirectionOffsetResolver(ticksPerQuarter: original.ticksPerQuarter)
        var wedgeSourceGroups = Array(writtenWedges.indices)
        var wedgeBoundaryMeasures: [Int: ClosedRange<Int>] = [:]
        for wedge in MusicXMLWedgePairing(events: writtenWedges).spans {
            let first = wedgeInputMeasureStarts[wedge.startIndex]
            let last = wedgeInputMeasureStarts[wedge.stopIndex]
            wedgeBoundaryMeasures[wedge.startIndex] = min(first, last)...max(first, last)
            for index in [wedge.startIndex] + wedge.continuationIndices + [wedge.stopIndex] {
                wedgeSourceGroups[index] = wedge.startIndex
            }
        }
        var wedgeGroupsInTraversal: [Int: Int] = [:]
        var nextWedgeGroup = 0
        var previousVisitIndex: Int?

        // A zero-duration note on a measure's right edge belongs to that
        // current visit, including a wholly zero-length measure. Keep it out
        // of the following half-open tick range before traversing visits.
        var pointNotesByMeasure: [MusicXMLMeasureOccurrenceID: [Int]] = [:]
        for inputIndex in original.notes.indices {
            let note = original.notes[inputIndex]
            guard selectedPartIDs.contains(note.partID), note.durationTicks == 0,
                  let owner = note.currentMeasure(in: original.measures), note.tick == owner.endTick
            else { continue }
            pointNotesByMeasure[owner.occurrenceID, default: []].append(inputIndex)
        }
        let pointNoteIndices = Set(pointNotesByMeasure.values.flatMap { $0 })
        let notePositions = original.notes.indices.compactMap { inputIndex -> (tick: Int, inputIndex: Int)? in
            guard selectedPartIDs.contains(original.notes[inputIndex].partID),
                  !pointNoteIndices.contains(inputIndex) else { return nil }
            return (original.notes[inputIndex].tick, inputIndex)
        }.sorted {
            $0.tick == $1.tick ? $0.inputIndex < $1.inputIndex : $0.tick < $1.tick
        }
        func notePositionLowerBound(_ tick: Int) -> Int {
            var lower = 0
            var upper = notePositions.count
            while lower < upper {
                let middle = lower + (upper - lower) / 2
                if notePositions[middle].tick < tick {
                    lower = middle + 1
                } else {
                    upper = middle
                }
            }
            return lower
        }
        func noteIndices(in measure: MusicXMLMeasure, visits: [String: MusicXMLMeasure]) -> [Int] {
            guard measure.startTick <= measure.endTick else { return [] }
            // Each selected Part contributes its current local measure range.
            // A locally empty/grace measure must not pull the following normal
            // notes merely because the structural Part advances at this visit.
            // Current typed tick edits still determine half-open membership.
            var indices: [Int] = []
            for (part, visit) in visits where visit.startTick <= visit.endTick {
                indices += pointNotesByMeasure[visit.occurrenceID] ?? []
                let lower = notePositionLowerBound(visit.startTick)
                let upper = notePositionLowerBound(visit.endTick)
                indices += notePositions[lower..<upper].compactMap {
                    original.notes[$0.inputIndex].partID == part ? $0.inputIndex : nil
                }
            }
            return indices.sorted()
        }

        var outputTick = 0
        var outputMeasureNumber = 1
        var passBySourceMeasureID: [MusicXMLMeasureID: Int] = [:]

        for (occurrenceIndex, visit) in sequence.enumerated() {
            let index = visit.index
            guard primaryMeasures.indices.contains(index) else { continue }
            let span = primaryMeasures[index]
            let sourceVisits = Dictionary(uniqueKeysWithValues: orderedSelectedPartIDs.compactMap { part in
                sourceMeasureSpan(for: part, matching: span, in: original.measures).map { (part, $0) }
            })
            let visitedPartIDs = orderedSelectedPartIDs.filter { sourceVisits[$0] != nil }
            func sourceRange(_ part: String) -> Range<Int> {
                guard let visit = sourceVisits[part] else { return span.startTick..<span.startTick }
                return visit.startTick..<max(visit.startTick, visit.endTick)
            }
            func includes(_ id: MusicXMLMeasureID?, part: String, occurrence: Int, tick: Int,
                          usesMeasureOrigin: Bool = false) -> Bool {
                guard sourceVisits[part] != nil else { return false }
                if usesMeasureOrigin, let owner = sourceMeasure(id, occurrence: occurrence) {
                    return sourceVisits[owner.partID]?.occurrenceID == owner.occurrenceID
                }
                if let point = pointMeasure(id, occurrence: occurrence, tick: tick) {
                    return sourceVisits[point.partID]?.occurrenceID == point.occurrenceID
                }
                // Current typed positions keep the existing half-open membership.
                return sourceRange(part).contains(tick)
            }
            func inputStart(_ part: String) -> Int { sourceRange(part).lowerBound }
            func attributeAtEntry(_ id: MusicXMLMeasureOccurrenceID?, part: String, tick: Int) -> Bool {
                guard tick == inputStart(part), let id,
                      let owner = sourceMeasure(id.sourceMeasureID, occurrence: id.occurrenceIndex),
                      owner.startTick == tick, let current = sourceVisits[owner.partID] else { return true }
                return owner.occurrenceIndex <= current.occurrenceIndex
            }
            func attributeOwner(_ id: MusicXMLMeasureOccurrenceID?, _ scope: MusicXMLScope) -> MusicXMLMeasureOccurrenceID? {
                guard id != nil else { return nil }
                return sourceVisits[scope.partID].map {
                    .init(sourceMeasureID: $0.sourceMeasureID, occurrenceIndex: occurrenceIndex)
                }
            }
            if let previousVisitIndex, index <= previousVisitIndex {
                let previousMeasureStart = primaryMeasures[previousVisitIndex].startTick
                wedgeGroupsInTraversal = wedgeGroupsInTraversal.filter { group in
                    guard let boundaries = wedgeBoundaryMeasures[group.key] else { return false }
                    return boundaries.lowerBound < span.startTick
                        && previousMeasureStart < boundaries.upperBound
                }
            }
            let discontinuous = previousVisitIndex.map { index != $0 + 1 } ?? (index != 0)
            previousVisitIndex = index
            let duration = max(0, try MusicXMLTickPosition.difference(span.endTick, span.startTick))
            let nextOutputTick = try MusicXMLTickPosition.adding(outputTick, duration)
            let currentMeasureStartTick = outputTick
            let sourceMeasureID = span.sourceMeasureID
            let sourceOccurrencePass = (passBySourceMeasureID[sourceMeasureID] ?? 0) + 1
            passBySourceMeasureID[sourceMeasureID] = sourceOccurrencePass
            let pass = visit.repeatPass ?? sourceOccurrencePass

            var firstTransposeQueryAtEntry: [String: MusicXMLSourceReference] = [:]
            for noteIndex in noteIndices(in: span, visits: sourceVisits) {
                let note = original.notes[noteIndex]
                guard let localMeasure = sourceVisits[note.partID] else { continue }
                if discontinuous, !original.transposeEvents.isEmpty, note.tick == localMeasure.startTick,
                   note.sourceID?.measureID == localMeasure.sourceMeasureID, let reference = note.sourceReference {
                    if firstTransposeQueryAtEntry[note.partID].map({
                        reference.partwiseElementPath.lexicographicallyPrecedes($0.partwiseElementPath)
                    }) ?? true {
                        firstTransposeQueryAtEntry[note.partID] = reference
                    }
                }
                let shiftedTick = try MusicXMLTickPosition.retimed(note.tick,
                    from: localMeasure.startTick, to: currentMeasureStartTick)
                outputNotes.append(
                    MusicXMLNoteEvent(
                        sourceID: note.sourceID,
                        performedOccurrenceIndex: occurrenceIndex,
                        partID: note.partID,
                        measureNumber: outputMeasureNumber,
                        tick: shiftedTick,
                        durationTicks: note.durationTicks,
                        hasExplicitDuration: note.hasExplicitDuration,
                        writtenPitch: note.writtenPitch,
                        unpitched: note.unpitched,
                        writtenRhythm: note.writtenRhythm,
                        noteheadToken: note.noteheadToken,
                        appearance: note.appearance,
                        sourceReference: note.sourceReference,
                        performance: note.performance,
                        isRest: note.isRest,
                        isMeasureRest: note.isMeasureRest,
                        isPrintObjectVisible: note.isPrintObjectVisible,
                        isChord: note.isChord,
                        isGrace: note.isGrace,
                        isCue: note.isCue,
                        staffTypeToken: note.staffTypeToken,
                        ties: note.ties,
                        slurs: note.slurs,
                        tuplets: note.tuplets,
                        stem: note.stem,
                        beams: note.beams,
                        staff: note.staff,
                        voice: note.voice,
                        voiceToken: note.voiceToken,
                        articulations: note.articulations,
                        arpeggiates: note.arpeggiates,
                        performanceNotations: note.performanceNotations,
                        fingerings: note.fingerings
                    )
                )
            }

            for event in original.tempoEvents
                where selectedPartIDs.contains(event.scope.partID)
                    && includes(event.sourceID?.measureID, part: event.scope.partID, occurrence: event.performedOccurrenceIndex, tick: event.tick)
            {
                outputTempoEvents.append(MusicXMLTempoEvent(
                    sourceID: event.sourceID,
                    performedOccurrenceIndex: occurrenceIndex,
                    tick: try MusicXMLTickPosition.retimed(event.tick,
                        from: inputStart(event.scope.partID),
                        to: currentMeasureStartTick),
                    quarterBPM: event.quarterBPM,
                    scope: shiftedScope(event.scope),
                    placementToken: event.placementToken,
                    notationBeatUnits: event.notationBeatUnits,
                    notationPerMinute: event.notationPerMinute,
                    source: event.source, sourceDeclarations: event.sourceDeclarations
                ))
            }

            if includeSoundDirectives {
                let soundsInMeasure = original.soundDirectives.filter { event in
                    sourceVisits[event.partID]?.measureNumber == event.measureNumber
                }
                for event in soundsInMeasure {
                    if let timeOnlyPasses = event.timeOnlyPasses, timeOnlyPasses.contains(pass) == false {
                        continue
                    }
                    var copied = event
                    copied.performedOccurrenceIndex = occurrenceIndex
                    copied.measureNumber = outputMeasureNumber
                    copied.tick = try MusicXMLTickPosition.retimed(event.tick, from: inputStart(event.partID), to: currentMeasureStartTick)
                    outputSoundDirectives.append(copied)
                }
            }

            let pedalsInMeasure = original.pedalEvents.filter { event in
                sourceVisits[event.partID]?.measureNumber == event.measureNumber
            }
            for event in pedalsInMeasure {
                if let timeOnlyPasses = event.timeOnlyPasses, timeOnlyPasses.contains(pass) == false {
                    continue
                }
                outputPedalEvents.append(MusicXMLPedalEvent(
                    sourceID: event.sourceID,
                    performedOccurrenceIndex: occurrenceIndex,
                    partID: event.partID,
                    measureNumber: outputMeasureNumber,
                    tick: try MusicXMLTickPosition.retimed(event.tick,
                        from: inputStart(event.partID),
                        to: currentMeasureStartTick),
                    kind: event.kind,
                    controller: event.controller,
                    value: event.value,
                    timeOnlyPasses: event.timeOnlyPasses,
                    staff: event.staff,
                    placementToken: event.placementToken
                ))
            }

            for event in original.dynamicEvents
                where selectedPartIDs.contains(event.scope.partID)
                    && includes(event.sourceID?.measureID, part: event.scope.partID, occurrence: event.performedOccurrenceIndex, tick: event.tick)
            {
                outputDynamicEvents.append(MusicXMLDynamicEvent(
                    sourceID: event.sourceID,
                    performedOccurrenceIndex: occurrenceIndex,
                    tick: try MusicXMLTickPosition.retimed(event.tick,
                        from: inputStart(event.scope.partID),
                        to: currentMeasureStartTick),
                    value: event.value,
                    scope: shiftedScope(event.scope),
                    source: event.source,
                    markToken: event.markToken,
                    placementToken: event.placementToken
                ))
            }
            for (index, event) in writtenWedges.enumerated()
                where selectedPartIDs.contains(event.scope.partID)
                    && includes(event.sourceID?.measureID, part: event.scope.partID, occurrence: event.performedOccurrenceIndex,
                        tick: wedgeInputMeasureStarts[index], usesMeasureOrigin: true)
            {
                let sourceStart = sourceMeasure(event.sourceID?.measureID,
                    occurrence: event.performedOccurrenceIndex)?.startTick ?? inputStart(event.scope.partID)
                let sourceGroup = wedgeSourceGroups[index]
                let performedGroup: Int
                if let existing = wedgeGroupsInTraversal[sourceGroup] {
                    performedGroup = existing
                } else {
                    performedGroup = nextWedgeGroup
                    nextWedgeGroup += 1
                    wedgeGroupsInTraversal[sourceGroup] = performedGroup
                }
                outputWedgeEvents.append(MusicXMLWedgeEvent(
                    sourceID: event.sourceID,
                    performedOccurrenceIndex: occurrenceIndex,
                    sourceElementOrdinal: event.sourceElementOrdinal,
                    performedSpanGroup: performedGroup,
                    tick: directionOffsetResolver.absoluteTick(
                        directionStartTick: currentMeasureStartTick, offsetTicks: try MusicXMLTickPosition.difference(event.tick, sourceStart)
                    ),
                    writtenTick: directionOffsetResolver.absoluteTick(
                        directionStartTick: currentMeasureStartTick, offsetTicks: try MusicXMLTickPosition.difference(event.writtenTick, sourceStart)
                    ),
                    kind: event.kind,
                    numberToken: event.numberToken,
                    scope: shiftedScope(event.scope),
                    voiceToken: event.voiceToken,
                    appearance: event.appearance, editorial: event.editorial,
                    sourceReference: event.sourceReference
                ))
            }
            for event in original.writtenFermataEvents
                where selectedPartIDs.contains(event.scope.partID)
                    && includes(event.sourceNoteID?.measureID ?? event.sourceID?.measureID, part: event.scope.partID,
                        occurrence: event.performedOccurrenceIndex, tick: event.tick)
            {
                outputFermataEvents.append(MusicXMLFermataEvent(
                    sourceID: event.sourceID,
                    performedOccurrenceIndex: occurrenceIndex,
                    tick: try MusicXMLTickPosition.retimed(event.tick,
                        from: inputStart(event.scope.partID),
                        to: currentMeasureStartTick),
                    scope: shiftedScope(event.scope),
                    source: event.source,
                    placementToken: event.placementToken,
                    sourceNoteID: event.sourceNoteID,
                    sourceElementOrdinal: event.sourceElementOrdinal,
                    appearance: event.appearance, editorial: event.editorial
                ))
            }
            try MusicXMLAttributeTraversal.append(source: original.timeSignatureEvents,
                output: &outputTimeSignatureEvents, partIDs: visitedPartIDs,
                sourceRange: sourceRange, outputTick: currentMeasureStartTick, discontinuous: discontinuous,
                tick: \.tick, scope: \.scope, staff: { $0.scope.staff },
                includesEvent: { includes($0.measureOccurrenceID?.sourceMeasureID, part: $0.scope.partID,
                    occurrence: $0.measureOccurrenceID?.occurrenceIndex ?? 0, tick: $0.tick) },
                sourceAtEntry: { attributeAtEntry($0.measureOccurrenceID, part: $0.scope.partID, tick: $0.tick) },
                restore: { .init(tick: $1, meter: $0.meter, scope: $0.scope,
                    measureOccurrenceID: attributeOwner($0.measureOccurrenceID, $0.scope)) }) {
                    MusicXMLTimeSignatureEvent(tick: $1, meter: $0.meter, scope: $0.scope,
                        measureOccurrenceID: attributeOwner($0.measureOccurrenceID, $0.scope),
                        sourceReference: $0.sourceReference)
                }
            try MusicXMLAttributeTraversal.append(source: original.keySignatureEvents,
                output: &outputKeySignatureEvents, partIDs: visitedPartIDs,
                sourceRange: sourceRange, outputTick: currentMeasureStartTick, discontinuous: discontinuous,
                tick: \.tick, scope: \.scope, staff: { $0.scope.staff },
                includesEvent: { includes($0.measureOccurrenceID?.sourceMeasureID, part: $0.scope.partID,
                    occurrence: $0.measureOccurrenceID?.occurrenceIndex ?? 0, tick: $0.tick) },
                sourceAtEntry: { attributeAtEntry($0.measureOccurrenceID, part: $0.scope.partID, tick: $0.tick) },
                restore: { .init(tick: $1, signature: $0.signature, scope: $0.scope,
                    measureOccurrenceID: attributeOwner($0.measureOccurrenceID, $0.scope)) }) {
                    MusicXMLKeySignatureEvent(tick: $1, signature: $0.signature, cancellation: $0.cancellation, scope: $0.scope,
                        measureOccurrenceID: attributeOwner($0.measureOccurrenceID, $0.scope),
                        sourceReference: $0.sourceReference)
                }
            try MusicXMLAttributeTraversal.append(source: original.clefEvents,
                output: &outputClefEvents, partIDs: visitedPartIDs,
                sourceRange: sourceRange, outputTick: currentMeasureStartTick, discontinuous: discontinuous,
                tick: \.tick, scope: \.scope, staff: { $0.scope.staff ?? $0.clef.staffNumber },
                persists: { !$0.clef.isAdditional },
                includesEvent: { includes($0.measureOccurrenceID?.sourceMeasureID, part: $0.scope.partID,
                    occurrence: $0.measureOccurrenceID?.occurrenceIndex ?? 0, tick: $0.tick) },
                sourceAtEntry: { attributeAtEntry($0.measureOccurrenceID, part: $0.scope.partID, tick: $0.tick) },
                restore: { .init(tick: $1, clef: $0.clef, scope: $0.scope,
                    measureOccurrenceID: attributeOwner($0.measureOccurrenceID, $0.scope)) }) {
                    MusicXMLClefEvent(tick: $1, clef: $0.clef, scope: $0.scope,
                        measureOccurrenceID: attributeOwner($0.measureOccurrenceID, $0.scope),
                        sourceReference: $0.sourceReference)
                }
            try MusicXMLAttributeTraversal.append(source: original.transposeEvents,
                output: &outputTransposeEvents, partIDs: visitedPartIDs,
                sourceRange: sourceRange, outputTick: currentMeasureStartTick, discontinuous: discontinuous,
                tick: \.tick, scope: \.scope, staff: { $0.scope.staff },
                includesEvent: { includes($0.measureOccurrenceID?.sourceMeasureID, part: $0.scope.partID,
                    occurrence: $0.measureOccurrenceID?.occurrenceIndex ?? 0, tick: $0.tick) },
                sourceAtEntry: { event in
                    let partID = event.scope.partID
                    guard attributeAtEntry(event.measureOccurrenceID, part: partID, tick: event.tick) else { return false }
                    guard event.measureOccurrenceID == sourceVisits[partID]?.occurrenceID,
                          event.tick == inputStart(partID), let first = firstTransposeQueryAtEntry[partID],
                          let declaration = event.sourceReference else { return true }
                    return !first.partwiseElementPath.lexicographicallyPrecedes(declaration.partwiseElementPath)
                },
                restore: { $0.retimed(to: $1, owner: attributeOwner($0.measureOccurrenceID, $0.scope), keepingSource: false) },
                precedes: { $0.precedes($1) },
                clear: { partID, tick in
                    let owner = sourceVisits[partID].map {
                        MusicXMLMeasureOccurrenceID(sourceMeasureID: $0.sourceMeasureID, occurrenceIndex: occurrenceIndex)
                    }
                    var reset = MusicXMLTransposeEvent(tick: tick, chromatic: 0,
                        scope: .init(partID: partID), measureOccurrenceID: owner)
                    reset.clearsTraversalState = true
                    return reset
                }) {
                    $0.retimed(to: $1, owner: attributeOwner($0.measureOccurrenceID, $0.scope), keepingSource: true)
                }
            for event in original.octaveShiftEvents
                where selectedPartIDs.contains(event.scope.partID)
                    && includes(event.sourceID?.measureID, part: event.scope.partID, occurrence: event.performedOccurrenceIndex, tick: event.tick)
            {
                outputOctaveShiftEvents.append(MusicXMLOctaveShiftEvent(
                    sourceID: event.sourceID,
                    performedOccurrenceIndex: occurrenceIndex,
                    tick: try MusicXMLTickPosition.retimed(event.tick,
                        from: inputStart(event.scope.partID),
                        to: currentMeasureStartTick),
                    kind: event.kind,
                    size: event.size,
                    numberToken: event.numberToken,
                    scope: shiftedScope(event.scope)
                ))
            }
            for event in original.wordsEvents
                where selectedPartIDs.contains(event.scope.partID)
                    && includes(event.sourceID?.measureID, part: event.scope.partID, occurrence: event.performedOccurrenceIndex, tick: event.tick)
            {
                outputWordsEvents.append(MusicXMLWordsEvent(
                    sourceID: event.sourceID,
                    performedOccurrenceIndex: occurrenceIndex,
                    tick: try MusicXMLTickPosition.retimed(event.tick,
                        from: inputStart(event.scope.partID),
                        to: currentMeasureStartTick),
                    text: event.text,
                    scope: shiftedScope(event.scope),
                    placementToken: event.placementToken
                ))
            }

            for partID in orderedSelectedPartIDs {
                guard let sourceSpan = sourceVisits[partID] else { continue }
                for event in writtenDirectionsByMeasure[sourceSpan.sourceMeasureID] ?? []
                    where sourceMeasuresByID[sourceSpan.sourceMeasureID]?.count == 1
                        || event.performedOccurrenceIndex == sourceSpan.occurrenceIndex {

                    var shifted = event
                    shifted.performedOccurrenceIndex = occurrenceIndex
                    shifted.measureStartTick = currentMeasureStartTick
                    shifted.tick = directionOffsetResolver.absoluteTick(
                        directionStartTick: currentMeasureStartTick,
                        offsetTicks: try MusicXMLTickPosition.difference(event.tick, event.measureStartTick))
                    outputWrittenDirections.append(shifted)
                }
                for event in writtenBarlinesByMeasure[sourceSpan.occurrenceID] ?? [] {
                    var shifted = event
                    shifted.measureOccurrenceID = .init(sourceMeasureID: event.sourceMeasureID,
                                                        occurrenceIndex: occurrenceIndex)
                    switch event.content.location {
                    case .left: shifted.tick = currentMeasureStartTick
                    case .middle: shifted.tick = try MusicXMLTickPosition.retimed(event.tick, from: sourceSpan.startTick, to: currentMeasureStartTick)
                    default: shifted.tick = nextOutputTick
                    }
                    outputWrittenBarlines.append(shifted)
                }
                outputMeasures.append(MusicXMLMeasure(
                    partID: partID,
                    measureNumber: outputMeasureNumber,
                    sourceMeasureIndex: sourceSpan.sourceMeasureIndex,
                    sourceMeasureNumberToken: sourceSpan.sourceMeasureNumberToken,
                    occurrenceIndex: occurrenceIndex,
                    startTick: currentMeasureStartTick,
                    endTick: nextOutputTick,
                    repeatPass: pass,
                    sourceReference: sourceSpan.sourceReference
                ))
            }

            outputTick = nextOutputTick
            outputMeasureNumber += 1
        }

        outputNotes.sort { $0.tick < $1.tick }
        outputTempoEvents.sort { $0.tick < $1.tick }
        outputSoundDirectives.sort { $0.tick < $1.tick }
        outputPedalEvents.sort { lhs, rhs in
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            if lhs.controller != rhs.controller { return lhs.controller.rawValue < rhs.controller.rawValue }
            let lhsKey = lhs.value.map { Int($0.midiValue) } ?? 128
            let rhsKey = rhs.value.map { Int($0.midiValue) } ?? 128
            return lhsKey < rhsKey
        }
        outputDynamicEvents.sort { $0.tick < $1.tick }
        outputWedgeEvents.sort { $0.tick < $1.tick }
        outputFermataEvents.sort { $0.tick < $1.tick }
        outputTimeSignatureEvents.sort { $0.tick < $1.tick }
        outputKeySignatureEvents.sort { $0.tick < $1.tick }
        outputClefEvents.sort { $0.tick < $1.tick }
        outputTransposeEvents.sort { $0.tick < $1.tick }
        outputOctaveShiftEvents.sort { $0.tick < $1.tick }
        outputWordsEvents.sort { $0.tick < $1.tick }

        return MusicXMLScore(
            ticksPerQuarter: original.ticksPerQuarter,
            timeDeclarations: original.timeDeclarations.filter { selectedPartIDs.contains($0.partID) },
            source: original.source,
            scoreVersion: original.scoreVersion,
            workTitle: original.workTitle,
            movementTitle: original.movementTitle,
            composers: original.composers,
            partMetadata: original.partMetadata.filter { selectedPartIDs.contains($0.partID) },
            partGroupDeclarations: original.partGroupDeclarations,
            partGroups: original.partGroups,
            notes: outputNotes,
            tempoEvents: outputTempoEvents,
            soundDirectives: outputSoundDirectives,
            pedalEvents: outputPedalEvents,
            dynamicEvents: outputDynamicEvents,
            wedgeEvents: outputWedgeEvents.filter { $0.editorial?.isReference != true },
            fermataEvents: outputFermataEvents.filter { $0.editorial?.isReference != true },
            timeSignatureEvents: outputTimeSignatureEvents,
            keySignatureEvents: outputKeySignatureEvents,
            clefEvents: outputClefEvents,
            transposeEvents: outputTransposeEvents,
            octaveShiftEvents: outputOctaveShiftEvents,
            wordsEvents: outputWordsEvents,
            writtenDirections: outputWrittenDirections,
            harmonicNotations: original.harmonicNotations.filter { selectedPartIDs.contains($0.sourceMeasureID.partID) },
            writtenBarlines: outputWrittenBarlines,
            writtenAttributes: original.writtenAttributes.filter { selectedPartIDs.contains($0.sourceMeasureID.partID) },
            layoutDefaults: original.layoutDefaults,
            measureLayouts: original.measureLayouts.filter { selectedPartIDs.contains($0.key.partID) },
            partNames: original.partNames.filter { selectedPartIDs.contains($0.partID) },
            sourceDefaults: original.sourceDefaults,
            sourceMeasureAttributes: original.sourceMeasureAttributes.filter { selectedPartIDs.contains($0.key.partID) },
            measures: outputMeasures,
            repeatDirectives: [],
            endingDirectives: [],
            editorialRecords: original.editorialRecords.filter { $0.sourceMeasureID.map { selectedPartIDs.contains($0.partID) } ?? true },
            referenceAttributes: original.referenceAttributes.filter { selectedPartIDs.contains($0.sourceMeasureID.partID) },
            referenceWedgeEvents: outputWedgeEvents.filter { $0.editorial?.isReference == true },
            referenceFermataEvents: outputFermataEvents.filter { $0.editorial?.isReference == true }
        )
    }

    private func orderedPartIDs(
        _ selectedPartIDs: Set<String>,
        partMetadata: [MusicXMLPartMetadata]
    ) -> [String] {
        let sourceOrder = partMetadata.map(\.partID) + selectedPartIDs.sorted()
        return sourceOrder.reduce(into: [String]()) { result, partID in
            guard selectedPartIDs.contains(partID), result.contains(partID) == false else { return }
            result.append(partID)
        }
    }

    private func sourceMeasureSpan(
        for partID: String,
        matching primarySpan: MusicXMLMeasure,
        in measures: [MusicXMLMeasure]
    ) -> MusicXMLMeasure? {
        if partID == primarySpan.partID { return primarySpan }
        let partMeasures = measures.filter { $0.partID == partID }
        return partMeasures.first {
            $0.sourceMeasureIndex == primarySpan.sourceMeasureIndex && $0.occurrenceIndex == primarySpan.occurrenceIndex
        } ?? partMeasures.first { $0.sourceMeasureIndex == primarySpan.sourceMeasureIndex }
            ?? partMeasures.first {
                $0.sourceMeasureNumberToken != nil
                    && $0.sourceMeasureNumberToken == primarySpan.sourceMeasureNumberToken
            }
            ?? partMeasures.first { $0.measureNumber == primarySpan.measureNumber }
    }

    private func shiftedScope(_ scope: MusicXMLScope) -> MusicXMLScope {
        scope
    }
}
