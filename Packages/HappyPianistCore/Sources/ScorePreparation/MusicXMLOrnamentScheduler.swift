import ScorePerformance
import MusicXML
import Foundation
import MusicCore

public struct MusicXMLOrnamentScheduleResult: Equatable {
    public let generatedNotes: [ScoreGeneratedNoteEvent]
    public let resolutions: [ScorePerformanceNotationResolution]
}

public struct MusicXMLOrnamentScheduler {
    public func schedule(
        sourceNotes: [MusicXMLNoteEvent],
        notes: [MusicXMLNoteEvent],
        timingEntries: [ScoreTimingEntry],
        makeTimeShift: (Int) -> Int,
        interpretationProfile: MusicXMLInterpretationProfile = .generic
    ) throws -> MusicXMLOrnamentScheduleResult {
        guard notes.count == timingEntries.count else {
            return MusicXMLOrnamentScheduleResult(generatedNotes: [], resolutions: [])
        }

        var generatedNotes: [ScoreGeneratedNoteEvent] = []
        var resolutions: [ScorePerformanceNotationResolution] = []
        var tremoloEndpoints: [PendingNotation] = []

        for noteIndex in notes.indices where !notes[noteIndex].isCue {
            for notation in notes[noteIndex].soundingPerformanceNotations {
                switch notation.kind {
                case .trillMark, .mordent, .invertedMordent, .turn, .invertedTurn:
                    let result = scheduleSingleNoteOrnament(
                        notation: notation,
                        noteIndex: noteIndex,
                        notes: notes,
                        timingEntries: timingEntries,
                        profile: interpretationProfile
                    )
                    generatedNotes.append(contentsOf: result.generatedNotes)
                    resolutions.append(result.resolution)
                case .tremolo:
                    let type = notation.playbackRole
                    if type == .single || type == .unmeasured {
                        let result = scheduleSingleNoteTremolo(
                            notation: notation,
                            noteIndex: noteIndex,
                            notes: notes,
                            timingEntries: timingEntries,
                            profile: interpretationProfile
                        )
                        generatedNotes.append(contentsOf: result.generatedNotes)
                        resolutions.append(result.resolution)
                    } else if (type == .start || type == .stop) && notes[noteIndex].isSoundingNote {
                        tremoloEndpoints.append(PendingNotation(noteIndex: noteIndex, notation: notation))
                    }
                default:
                    continue
                }
            }
        }

        let tremoloPairs = try scheduleTwoNoteTremolos(
            endpoints: tremoloEndpoints,
            sourceNotes: sourceNotes,
            notes: notes,
            timingEntries: timingEntries,
            makeTimeShift: makeTimeShift,
            profile: interpretationProfile
        )
        generatedNotes.append(contentsOf: tremoloPairs.generatedNotes)
        resolutions.append(contentsOf: tremoloPairs.resolutions)

        let glissandi = scheduleGlissandi(
            notes: notes,
            timingEntries: timingEntries,
            profile: interpretationProfile
        )
        generatedNotes.append(contentsOf: glissandi.generatedNotes)
        resolutions.append(contentsOf: glissandi.resolutions)

        return MusicXMLOrnamentScheduleResult(
            generatedNotes: generatedNotes.sorted(by: generatedNoteOrder),
            resolutions: resolutions.sorted(by: resolutionOrder)
        )
    }
}

private extension MusicXMLOrnamentScheduler {
    struct Lane: Hashable {
        let partID: String
        let staff: Int
        let voice: Int
    }

    struct PairKey: Hashable {
        let lane: Lane
        let numberToken: String
    }

    struct PendingNotation {
        let noteIndex: Int
        let notation: MusicXMLPerformanceNotation
    }

    enum PitchResolution {
        case pitch(Int)
        case unsupported(String)
    }

    enum PitchSequenceResolution {
        case pitches([Int])
        case unsupported(String)
    }

    struct SingleResult {
        let generatedNotes: [ScoreGeneratedNoteEvent]
        let resolution: ScorePerformanceNotationResolution
    }

    struct BatchResult {
        let generatedNotes: [ScoreGeneratedNoteEvent]
        let resolutions: [ScorePerformanceNotationResolution]
    }

    func scheduleSingleNoteOrnament(
        notation: MusicXMLPerformanceNotation,
        noteIndex: Int,
        notes: [MusicXMLNoteEvent],
        timingEntries: [ScoreTimingEntry],
        profile: MusicXMLInterpretationProfile
    ) -> SingleResult {
        let note = notes[noteIndex]
        let entry = timingEntries[noteIndex]
        guard let mainPitch = note.pianoMIDINote else {
            return unsupported(
                notation: notation,
                noteIndices: [noteIndex],
                reason: "ornament-source-pitch-unavailable",
                profile: profile
            )
        }

        let pitchesResult: PitchSequenceResolution
        switch notation.kind {
        case .trillMark:
            switch auxiliaryPitch(for: note, direction: .upper, requiresPlacement: false) {
            case let .pitch(upper):
                let duration = entry.performedOffTick - entry.performedOnTick
                let subdivision = max(1, profile.ornamentSubdivisionTicks)
                var count = max(3, duration / subdivision)
                if count.isMultiple(of: 2) {
                    count += 1
                }
                count = min(max(3, count), max(3, duration))
                pitchesResult = .pitches((0 ..< count).map { $0.isMultiple(of: 2) ? mainPitch : upper })
            case let .unsupported(reason):
                pitchesResult = .unsupported(reason)
            }
        case .mordent:
            pitchesResult = ornamentSequence(
                mainPitch: mainPitch,
                neighbor: auxiliaryPitch(for: note, direction: .lower, requiresPlacement: false)
            )
        case .invertedMordent:
            pitchesResult = ornamentSequence(
                mainPitch: mainPitch,
                neighbor: auxiliaryPitch(for: note, direction: .upper, requiresPlacement: false)
            )
        case .turn, .invertedTurn:
            let upper = auxiliaryPitch(for: note, direction: .upper, requiresPlacement: true)
            let lower = auxiliaryPitch(for: note, direction: .lower, requiresPlacement: true)
            switch (upper, lower) {
            case let (.pitch(upperPitch), .pitch(lowerPitch)):
                pitchesResult = .pitches(
                    notation.kind == .invertedTurn
                        ? [lowerPitch, mainPitch, upperPitch, mainPitch]
                        : [upperPitch, mainPitch, lowerPitch, mainPitch]
                )
            case let (.unsupported(reason), _), let (_, .unsupported(reason)):
                pitchesResult = .unsupported(reason)
            }
        default:
            pitchesResult = .unsupported("unsupported-ornament-kind")
        }

        switch pitchesResult {
        case let .unsupported(reason):
            return unsupported(
                notation: notation,
                noteIndices: [noteIndex],
                reason: reason,
                profile: profile
            )
        case let .pitches(pitches):
            guard entry.performedOffTick - entry.performedOnTick >= pitches.count else {
                return unsupported(
                    notation: notation,
                    noteIndices: [noteIndex],
                    reason: "ornament-insufficient-duration",
                    profile: profile
                )
            }
            let events = generatedEvents(
                pitches: pitches,
                sourceNoteIndices: [noteIndex],
                notation: notation,
                purpose: .ornament,
                onTick: entry.performedOnTick,
                offTick: entry.performedOffTick,
                profile: profile
            )
            return SingleResult(
                generatedNotes: events,
                resolution: generatedResolution(
                    notation: notation,
                    noteIndices: [noteIndex],
                    replaces: [noteIndex],
                    profile: profile
                )
            )
        }
    }

    func scheduleSingleNoteTremolo(
        notation: MusicXMLPerformanceNotation,
        noteIndex: Int,
        notes: [MusicXMLNoteEvent],
        timingEntries: [ScoreTimingEntry],
        profile: MusicXMLInterpretationProfile
    ) -> SingleResult {
        guard let pitch = notes[noteIndex].pianoMIDINote else {
            return unsupported(
                notation: notation,
                noteIndices: [noteIndex],
                reason: "tremolo-source-pitch-unavailable",
                profile: profile
            )
        }
        let entry = timingEntries[noteIndex]
        let duration = entry.performedOffTick - entry.performedOnTick
        let type = notation.playbackRole
        let subdivision: Int
        if type == .unmeasured {
            subdivision = max(1, profile.unmeasuredTremoloSubdivisionTicks)
        } else {
            guard let marks = notation.playbackTremoloMarks, (1 ... 8).contains(marks) else {
                return unsupported(
                    notation: notation,
                    noteIndices: [noteIndex],
                    reason: "measured-tremolo-marks-missing-or-invalid",
                    profile: profile
                )
            }
            subdivision = max(1, ScoreTimebase.ticksPerQuarter / (1 << marks))
        }
        let count = max(2, duration / subdivision)
        guard duration >= count else {
            return unsupported(
                notation: notation,
                noteIndices: [noteIndex],
                reason: "tremolo-insufficient-duration",
                profile: profile
            )
        }
        let events = generatedEvents(
            pitches: Array(repeating: pitch, count: count),
            sourceNoteIndices: [noteIndex],
            notation: notation,
            purpose: .tremolo,
            onTick: entry.performedOnTick,
            offTick: entry.performedOffTick,
            profile: profile
        )
        return SingleResult(
            generatedNotes: events,
            resolution: generatedResolution(
                notation: notation,
                noteIndices: [noteIndex],
                replaces: [noteIndex],
                profile: profile
            )
        )
    }

    func scheduleTwoNoteTremolos(
        endpoints: [PendingNotation],
        sourceNotes: [MusicXMLNoteEvent],
        notes: [MusicXMLNoteEvent],
        timingEntries: [ScoreTimingEntry],
        makeTimeShift: (Int) -> Int,
        profile: MusicXMLInterpretationProfile
    ) throws -> BatchResult {
        guard !endpoints.isEmpty else { return BatchResult(generatedNotes: [], resolutions: []) }

        // The expanded notes may have been sorted by pitch. Bind chord membership and
        // the two endpoints just once in written order, before looking at repeat visits.
        let spans = MusicXMLDoubleTremoloPairing(notes: sourceNotes).spans
            .filter { $0.startEndpoints.first?.isEditorialReference == false }
            .map(MusicXMLCoreMapping.doubleTremoloSpan)
        let roots = Set(spans.flatMap { [$0.startChordID, $0.stopChordID] })
        let chords = MusicXMLChordAssociation(notes: sourceNotes)
        var chordByNote: [MusicXMLNoteID: ScoreSourceNoteID] = [:]
        var sizes: [ScoreSourceNoteID: Int] = [:]
        for index in chords.sourceIndices where sourceNotes[index].isSoundingNote {
            guard let id = sourceNotes[index].sourceID, let root = chords.chordIDs[id].map(MusicXMLCoreMapping.noteID),
                  roots.contains(root) else { continue }
            chordByNote[id] = root
            sizes[root, default: 0] += 1
        }

        var members: [ScoreNoteOccurrenceID: [Int]] = [:]
        for index in notes.indices where notes[index].isSoundingNote {
            guard let id = notes[index].sourceID, let root = chordByNote[id] else { continue }
            let visit = ScoreNoteOccurrenceID(sourceID: root, occurrenceIndex: notes[index].performedOccurrenceIndex)
            members[visit, default: []].append(index)
        }
        let visits: [(ScoreNoteOccurrenceID, Int)] = members.compactMap { visit, indices in
            guard let first = indices.first, sizes[visit.sourceID] == indices.count,
                  Set(indices.compactMap { notes[$0].sourceID }).count == indices.count,
                  indices.allSatisfy({ notes[$0].tick == notes[first].tick }) else { return nil }
            return (visit, notes[first].tick)
        }
        let pairing = ScoreDoubleTremoloPairing(sourceSpans: spans, performedChordVisits: visits)
        let marks = Dictionary(grouping: endpoints, by: \.noteIndex)
        var generated: [ScoreGeneratedNoteEvent] = []
        var resolutions: [ScorePerformanceNotationResolution] = []
        var consumed = Set<Int>()
        pairs: for pair in pairing.occurrences {
            guard let start = members[pair.startChordID], let stop = members[pair.stopChordID] else { continue }
            let indices = start + stop
            let declarations = indices.flatMap { marks[$0] ?? [] }
            guard declarations.count == pair.span.startEndpoints.count + pair.span.stopEndpoints.count else { continue }
            consumed.formUnion(indices)
            func reject(_ reason: String) {
                resolutions += declarations.map {
                    unsupportedResolution(notation: $0.notation, noteIndices: indices, reason: reason, profile: profile)
                }
            }
            guard (1...8).contains(pair.span.strokes) else {
                reject("two-note-tremolo-marks-missing-or-invalid")
                continue
            }
            guard indices.allSatisfy({ notes[$0].pianoMIDINote != nil }) else {
                reject("two-note-tremolo-pitch-unavailable")
                continue
            }
            // A chord member may legally be shorter. Expanding it across
            // the entire span would silently add time and attacks.
            let memberDuration = pair.stopTick - pair.startTick
            guard indices.allSatisfy({ notes[$0].durationTicks == memberDuration }) else {
                reject("two-note-tremolo-mixed-durations")
                continue
            }
            // The written span fixes the pulse grid. An individual attack or
            // release changes only that member's first or last pulse.
            let onTick = pair.startTick
            let offTick = pair.stopTick + memberDuration
            let duration = offTick - onTick
            let subdivision = max(1, ScoreTimebase.ticksPerQuarter / (1 << pair.span.strokes))
            var count = max(2, duration / subdivision)
            if !count.isMultiple(of: 2) { count += 1 }
            guard duration >= count else {
                reject("two-note-tremolo-insufficient-duration")
                continue
            }

            let intervals = partition(onTick: onTick, offTick: offTick, count: count)
            var pulses: [ScoreGeneratedNoteEvent] = []
            for (ordinal, interval) in intervals.enumerated() {
                let first = ordinal.isMultiple(of: 2)
                let fallback = (first ? pair.span.startEndpoints : pair.span.stopEndpoints).first?.notation.sourceID
                let shift = Int128(makeTimeShift(interval.onTick))
                for owner in first ? start : stop {
                    let entry = timingEntries[owner]
                    var startTick = Int128(interval.onTick) + shift
                    var endTick = Int128(interval.offTick) + shift
                    if ordinal < 2 || ordinal >= count - 2 {
                        let inserted = Int128(makeTimeShift(entry.writtenOnTick))
                        if ordinal < 2 { startTick += Int128(entry.onsetOffsetTicks) - inserted }
                        if ordinal >= count - 2 { endTick += Int128(entry.releaseOffsetTicks) - inserted }
                    }
                    let onset = try ScoreTimingScheduleBuilder.checkedTick(
                        startTick, field: "tremolo-onset", noteIndex: owner, performedNoteID: entry.performedNoteID)
                    let release = try ScoreTimingScheduleBuilder.checkedTick(
                        endTick, field: "tremolo-release", noteIndex: owner, performedNoteID: entry.performedNoteID)
                    guard onset >= 0, release > onset else {
                        reject(onset < 0 ? "two-note-tremolo-offset-before-origin" : "two-note-tremolo-offset-erases-pulse")
                        continue pairs
                    }
                    pulses.append(ScoreGeneratedNoteEvent(
                        sourceNoteIndices: [owner] + indices.filter { $0 != owner },
                        sourceNotationID: marks[owner]?.first?.notation.sourceID.map(MusicXMLCoreMapping.notationID) ?? fallback,
                        notationKind: .tremolo, purpose: .tremolo, ordinal: ordinal,
                        midiNote: notes[owner].pianoMIDINote!, onTick: onset, offTick: release,
                        interpretationProfileID: profile.id
                    ))
                }
            }
            generated += pulses
            resolutions += declarations.map {
                generatedResolution(notation: $0.notation, noteIndices: indices, replaces: indices, profile: profile)
            }
        }
        for endpoint in endpoints where !consumed.contains(endpoint.noteIndex) {
            let hasSourceSpan = notes[endpoint.noteIndex].sourceID.flatMap { chordByNote[$0] } != nil
            let orphan = endpoint.notation.playbackRole == .start ? "tremolo-start-without-stop" : "tremolo-stop-without-start"
            resolutions.append(unsupportedResolution(
                notation: endpoint.notation, noteIndices: [endpoint.noteIndex],
                reason: hasSourceSpan ? orphan : "two-note-tremolo-marks-missing-or-invalid", profile: profile
            ))
        }
        return BatchResult(generatedNotes: generated, resolutions: resolutions)
    }

    func scheduleGlissandi(
        notes: [MusicXMLNoteEvent],
        timingEntries: [ScoreTimingEntry],
        profile: MusicXMLInterpretationProfile
    ) -> BatchResult {
        var activeByKey: [PairKey: PendingNotation] = [:]
        var generatedNotes: [ScoreGeneratedNoteEvent] = []
        var resolutions: [ScorePerformanceNotationResolution] = []

        let ordered = notes.indices.sorted { lhs, rhs in
            if timingEntries[lhs].performedOnTick != timingEntries[rhs].performedOnTick {
                return timingEntries[lhs].performedOnTick < timingEntries[rhs].performedOnTick
            }
            return lhs < rhs
        }
        for noteIndex in ordered where !notes[noteIndex].isCue {
            for notation in notes[noteIndex].soundingPerformanceNotations where notation.kind == .glissando {
                let key = PairKey(
                    lane: lane(for: notes[noteIndex]),
                    numberToken: notation.playbackMatchingNumber
                )
                switch notation.playbackRole {
                case .start:
                    if let previous = activeByKey.updateValue(
                        PendingNotation(noteIndex: noteIndex, notation: notation),
                        forKey: key
                    ) {
                        resolutions.append(unsupportedResolution(
                            notation: previous.notation,
                            noteIndices: [previous.noteIndex],
                            reason: "glissando-start-replaced-before-stop",
                            profile: profile
                        ))
                    }
                case .stop:
                    guard let start = activeByKey.removeValue(forKey: key) else {
                        resolutions.append(unsupportedResolution(
                            notation: notation,
                            noteIndices: [noteIndex],
                            reason: "glissando-stop-without-start",
                            profile: profile
                        ))
                        continue
                    }
                    let pair = scheduleGlissandoPair(
                        start: start,
                        stop: PendingNotation(noteIndex: noteIndex, notation: notation),
                        notes: notes,
                        timingEntries: timingEntries,
                        profile: profile
                    )
                    generatedNotes.append(contentsOf: pair.generatedNotes)
                    resolutions.append(contentsOf: pair.resolutions)
                default:
                    resolutions.append(unsupportedResolution(
                        notation: notation,
                        noteIndices: [noteIndex],
                        reason: "glissando-missing-or-unsupported-type",
                        profile: profile
                    ))
                }
            }
        }

        for pending in activeByKey.values {
            resolutions.append(unsupportedResolution(
                notation: pending.notation,
                noteIndices: [pending.noteIndex],
                reason: "glissando-start-without-stop",
                profile: profile
            ))
        }
        return BatchResult(generatedNotes: generatedNotes, resolutions: resolutions)
    }

    func scheduleGlissandoPair(
        start: PendingNotation,
        stop: PendingNotation,
        notes: [MusicXMLNoteEvent],
        timingEntries: [ScoreTimingEntry],
        profile: MusicXMLInterpretationProfile
    ) -> BatchResult {
        let indices = [start.noteIndex, stop.noteIndex].sorted()
        guard let startPitch = notes[start.noteIndex].pianoMIDINote,
              let stopPitch = notes[stop.noteIndex].pianoMIDINote
        else {
            return unsupportedPair(
                start: start,
                stop: stop,
                reason: "glissando-endpoint-pitch-unavailable",
                profile: profile
            )
        }
        guard startPitch != stopPitch else {
            return unsupportedPair(
                start: start,
                stop: stop,
                reason: "glissando-identical-endpoints",
                profile: profile
            )
        }
        guard profile.glissandoPitchPolicy == .chromatic else {
            return unsupportedPair(
                start: start,
                stop: stop,
                reason: "glissando-scale-policy-unavailable",
                profile: profile
            )
        }
        let onTick = timingEntries[start.noteIndex].performedOnTick
        let offTick = timingEntries[stop.noteIndex].performedOnTick
        guard offTick > onTick else {
            return unsupportedPair(
                start: start,
                stop: stop,
                reason: "glissando-endpoint-order-invalid",
                profile: profile
            )
        }
        let step = stopPitch > startPitch ? 1 : -1
        let pitches = Array(stride(from: startPitch, to: stopPitch, by: step))
        guard pitches.isEmpty == false, offTick - onTick >= pitches.count else {
            return unsupportedPair(
                start: start,
                stop: stop,
                reason: "glissando-insufficient-duration",
                profile: profile
            )
        }
        let events = generatedEvents(
            pitches: pitches,
            sourceNoteIndices: indices,
            notation: start.notation,
            purpose: .glissando,
            onTick: onTick,
            offTick: offTick,
            profile: profile
        )
        let resolutions = [
            generatedResolution(
                notation: start.notation,
                noteIndices: indices,
                replaces: [start.noteIndex],
                profile: profile
            ),
            generatedResolution(
                notation: stop.notation,
                noteIndices: indices,
                replaces: [],
                profile: profile
            ),
        ]
        return BatchResult(generatedNotes: events, resolutions: resolutions)
    }

    func ornamentSequence(
        mainPitch: Int,
        neighbor: PitchResolution
    ) -> PitchSequenceResolution {
        switch neighbor {
        case let .pitch(neighborPitch):
            .pitches([mainPitch, neighborPitch, mainPitch])
        case let .unsupported(reason):
            .unsupported(reason)
        }
    }

    func auxiliaryPitch(
        for note: MusicXMLNoteEvent,
        direction: ScorePitchNeighborDirection,
        requiresPlacement: Bool
    ) -> PitchResolution {
        guard let writtenPitch = note.writtenPitch, let step = writtenPitch.playbackStep else {
            return .unsupported("ornament-written-pitch-unavailable")
        }
        let accidentalMarks = note.soundingPerformanceNotations.filter {
            $0.kind == .accidentalMark && $0.accidentalMarkAttachment != .note
        }
        let expectedPlacement: MusicXMLPlacement = direction == .upper ? .above : .below
        let selected: MusicXMLPerformanceNotation? = if let placed = accidentalMarks.first(where: {
            $0.playbackPlacement == expectedPlacement
        }) {
            placed
        } else if requiresPlacement == false, accidentalMarks.count == 1 {
            accidentalMarks[0]
        } else {
            nil
        }
        guard let selected else {
            return .unsupported("ornament-accidental-unavailable")
        }
        guard let alter = selected.playbackAccidentalAlter else {
            return .unsupported("ornament-accidental-unsupported")
        }
        let playbackPitch = ScoreWrittenPitch(step: step.rawValue, octave: writtenPitch.octave,
            alter: writtenPitch.alter, accidentalToken: writtenPitch.accidentalToken)
        guard let neighbor = playbackPitch.neighboringMIDIPitch(direction: direction, alter: alter) else {
            return .unsupported("ornament-auxiliary-pitch-out-of-range")
        }
        return .pitch(neighbor)
    }

    func generatedEvents(
        pitches: [Int],
        sourceNoteIndices: [Int],
        notation: MusicXMLPerformanceNotation,
        purpose: ScoreGeneratedNotePurpose,
        onTick: Int,
        offTick: Int,
        profile: MusicXMLInterpretationProfile
    ) -> [ScoreGeneratedNoteEvent] {
        let intervals = partition(onTick: onTick, offTick: offTick, count: pitches.count)
        return zip(pitches, intervals).enumerated().map { ordinal, pair in
            ScoreGeneratedNoteEvent(
                sourceNoteIndices: sourceNoteIndices.sorted(),
                sourceNotationID: notation.sourceID.map(MusicXMLCoreMapping.notationID),
                notationKind: MusicXMLCoreMapping.notationKind(notation.kind),
                purpose: purpose,
                ordinal: ordinal,
                midiNote: pair.0,
                onTick: pair.1.onTick,
                offTick: pair.1.offTick,
                interpretationProfileID: profile.id
            )
        }
    }

    func partition(onTick: Int, offTick: Int, count: Int) -> [(onTick: Int, offTick: Int)] {
        guard count > 0, offTick > onTick else { return [] }
        let durations = ScoreTimebase.partitionTicks(duration: offTick - onTick, count: count)
        var cursor = onTick
        return durations.map { length in
            let interval = (onTick: cursor, offTick: cursor + length)
            cursor += length
            return interval
        }
    }

    func generatedResolution(
        notation: MusicXMLPerformanceNotation,
        noteIndices: [Int],
        replaces: [Int],
        profile: MusicXMLInterpretationProfile
    ) -> ScorePerformanceNotationResolution {
        ScorePerformanceNotationResolution(
            sourceNotationID: notation.sourceID.map(MusicXMLCoreMapping.notationID),
            notationKind: MusicXMLCoreMapping.notationKind(notation.kind),
            sourceNoteIndices: noteIndices.sorted(),
            replacesSourceNoteIndices: replaces.sorted(),
            status: .generated,
            interpretationProfileID: profile.id
        )
    }

    func unsupported(
        notation: MusicXMLPerformanceNotation,
        noteIndices: [Int],
        reason: String,
        profile: MusicXMLInterpretationProfile
    ) -> SingleResult {
        SingleResult(
            generatedNotes: [],
            resolution: unsupportedResolution(
                notation: notation,
                noteIndices: noteIndices,
                reason: reason,
                profile: profile
            )
        )
    }

    func unsupportedPair(
        start: PendingNotation,
        stop: PendingNotation,
        reason: String,
        profile: MusicXMLInterpretationProfile
    ) -> BatchResult {
        let indices = [start.noteIndex, stop.noteIndex].sorted()
        return BatchResult(
            generatedNotes: [],
            resolutions: [start.notation, stop.notation].map {
                unsupportedResolution(
                    notation: $0,
                    noteIndices: indices,
                    reason: reason,
                    profile: profile
                )
            }
        )
    }

    func unsupportedResolution(
        notation: MusicXMLPerformanceNotation,
        noteIndices: [Int],
        reason: String,
        profile: MusicXMLInterpretationProfile
    ) -> ScorePerformanceNotationResolution {
        ScorePerformanceNotationResolution(
            sourceNotationID: notation.sourceID.map(MusicXMLCoreMapping.notationID),
            notationKind: MusicXMLCoreMapping.notationKind(notation.kind),
            sourceNoteIndices: noteIndices.sorted(),
            replacesSourceNoteIndices: [],
            status: .unsupported(reason: reason),
            interpretationProfileID: profile.id
        )
    }

    func lane(for note: MusicXMLNoteEvent) -> Lane {
        Lane(partID: note.partID, staff: note.staff ?? 1, voice: note.voice ?? 1)
    }

    func generatedNoteOrder(_ lhs: ScoreGeneratedNoteEvent, _ rhs: ScoreGeneratedNoteEvent) -> Bool {
        if lhs.onTick != rhs.onTick { return lhs.onTick < rhs.onTick }
        if lhs.midiNote != rhs.midiNote { return lhs.midiNote < rhs.midiNote }
        if lhs.purpose.rawValue != rhs.purpose.rawValue { return lhs.purpose.rawValue < rhs.purpose.rawValue }
        return lhs.ordinal < rhs.ordinal
    }

    func resolutionOrder(
        _ lhs: ScorePerformanceNotationResolution,
        _ rhs: ScorePerformanceNotationResolution
    ) -> Bool {
        let lhsIndex = lhs.sourceNoteIndices.first ?? Int.max
        let rhsIndex = rhs.sourceNoteIndices.first ?? Int.max
        if lhsIndex != rhsIndex { return lhsIndex < rhsIndex }
        if lhs.notationKind.rawValue != rhs.notationKind.rawValue {
            return lhs.notationKind.rawValue < rhs.notationKind.rawValue
        }
        return (lhs.sourceNotationID?.sourceOrdinal ?? Int.max) < (rhs.sourceNotationID?.sourceOrdinal ?? Int.max)
    }
}
