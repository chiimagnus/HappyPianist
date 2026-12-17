import ScorePerformance
import MusicXML
import Foundation
import MusicCore

public struct ScoreTimingScheduleBuilder {
    public init() {}

    static func checkedTick(
        _ tick: Int128, field: String, noteIndex: Int, performedNoteID: ScoreNoteOccurrenceID?
    ) throws -> Int {
        guard let value = Int(exactly: tick) else {
            let source = performedNoteID?.description ?? "unknown"
            throw ScorePreparationError.unexpected(
                stage: "timingSchedule",
                reason: "\(field)-out-of-range:note-index=\(noteIndex):\(source):\(tick)"
            )
        }
        return value
    }

    /// The same notes in original document order are also the performance.
    /// For expanded or reordered playback, pass the original source notes separately.
    public func build(
        notes: [MusicXMLNoteEvent],
        performanceTimingEnabled: Bool = false,
        graceEnabled: Bool = true,
        logicalInstruments: [MusicXMLLogicalInstrument] = [],
        arpeggiateEnabled: Bool = false,
        interpretationProfile: MusicXMLInterpretationProfile = .generic
    ) throws -> ScoreTimingSchedule {
        try build(sourceNotes: notes, notes: notes, performanceTimingEnabled: performanceTimingEnabled,
              graceEnabled: graceEnabled, logicalInstruments: logicalInstruments,
              arpeggiateEnabled: arpeggiateEnabled, interpretationProfile: interpretationProfile)
    }

    public func build(
        sourceNotes: [MusicXMLNoteEvent],
        notes: [MusicXMLNoteEvent],
        performanceTimingEnabled: Bool = false,
        graceEnabled: Bool = true,
        logicalInstruments: [MusicXMLLogicalInstrument] = [],
        arpeggiateEnabled: Bool = false,
        interpretationProfile: MusicXMLInterpretationProfile = .generic
    ) throws -> ScoreTimingSchedule {
        var entries = notes.enumerated().map { index, note in
            MutableEntry(noteIndex: index, note: note, performanceTimingEnabled: performanceTimingEnabled)
        }
        let graceGroups = graceEnabled ? makeGraceGroups(notes: notes) : []

        let makeTimeShift = try applyMakeTime(
            groups: graceGroups,
            notes: notes,
            entries: &entries
        )
        applyStealTime(
            groups: graceGroups,
            notes: notes,
            entries: &entries
        )
        if arpeggiateEnabled {
            applyArpeggio(
                notes: notes,
                logicalInstruments: logicalInstruments,
                entries: &entries
            )
        }
        applyArticulation(
            notes: notes,
            profile: interpretationProfile,
            entries: &entries
        )
        applySlurs(
            sourceNotes: sourceNotes, notes: notes,
            profile: interpretationProfile,
            entries: &entries
        )
        let directives = try applyPhraseBreaks(
            notes: notes,
            profile: interpretationProfile,
            entries: &entries
        )
        // 延长记号保持为单一下游暂停指令；时序条目不会再次拉长它。
        // Validate the whole schedule before generating any ornament events.
        let entryValues = try entries.map { try $0.value() }
        let ornamentSchedule = try MusicXMLOrnamentScheduler().schedule(
            sourceNotes: sourceNotes,
            notes: notes,
            timingEntries: entryValues,
            makeTimeShift: makeTimeShift,
            interpretationProfile: interpretationProfile
        )

        return ScoreTimingSchedule(
            entries: entryValues,
            directives: directives,
            generatedNotes: ornamentSchedule.generatedNotes,
            notationResolutions: ornamentSchedule.resolutions
        )
    }
}

private extension ScoreTimingScheduleBuilder {
    struct GraceLane: Hashable {
        let partID: String
        let staff: Int
        let voice: Int
    }

    struct GraceGroupKey: Hashable {
        let lane: GraceLane
        let tick: Int
    }

    struct GraceGroup {
        let key: GraceGroupKey
        let noteIndices: [Int]
    }

    struct MakeTimeGroup {
        let group: GraceGroup
        let durationTicks: Int128
    }

    struct ArpeggioGroupKey: Hashable {
        let logicalInstrumentID: String
        let onsetTick: Int128
        let numberToken: String
        let sourceMeasureIndex: Int
        let sourceTick: Int
        let occurrenceIndex: Int
    }

    struct ArpeggioCandidate {
        let noteIndex: Int
        let midiNote: Int
        let durationTicks: Int128
        let arpeggiate: MusicXMLArpeggiate
    }

    struct MutableEntry {
        let noteIndex: Int
        let sourceNoteID: ScoreSourceNoteID?
        let performedNoteID: ScoreNoteOccurrenceID?
        let writtenOnTick: Int
        let writtenOffTick: Int128
        let hasExplicitRelease: Bool
        // All transformations compose on the signed interval. Even an attack
        // before zero can become playable after borrowing or rolling a chord.
        var onsetOffsetTicks: Int128
        var releaseOffsetTicks: Int128
        var intendedOnTick: Int128 { Int128(writtenOnTick) + onsetOffsetTicks }
        var intendedOffTick: Int128 { writtenOffTick + releaseOffsetTicks }
        var intendedDuration: Int128 { max(0, intendedOffTick - intendedOnTick) }

        // Bound the output and rules that must leave an audible interval.
        var playableOnTick: Int128 { max(0, intendedOnTick) }
        var playableOffTick: Int128 { max(playableOnTick, intendedOffTick) }
        var releasePolicy: ScoreTimingReleasePolicy
        var provenance: [ScoreTimingProvenance]

        init(noteIndex: Int, note: MusicXMLNoteEvent, performanceTimingEnabled: Bool) {
            let writtenOnTick = max(0, note.tick)
            let writtenOffTick = Int128(writtenOnTick) + Int128(max(0, note.durationTicks))
            let onsetOffsetTicks = performanceTimingEnabled ? (note.attackTicks ?? 0) : 0
            let releaseOffsetTicks = performanceTimingEnabled ? (note.releaseTicks ?? 0) : 0
            let hasExplicitRelease = performanceTimingEnabled && note.releaseTicks != nil
            let usesPerformanceOffsets = onsetOffsetTicks != 0 || releaseOffsetTicks != 0 || hasExplicitRelease

            self.noteIndex = noteIndex
            sourceNoteID = note.sourceID.map(MusicXMLCoreMapping.noteID)
            performedNoteID = note.performedID.map(MusicXMLCoreMapping.noteOccurrence)
            self.writtenOnTick = writtenOnTick
            self.writtenOffTick = writtenOffTick
            self.hasExplicitRelease = hasExplicitRelease
            self.onsetOffsetTicks = Int128(onsetOffsetTicks)
            self.releaseOffsetTicks = Int128(releaseOffsetTicks)
            releasePolicy = usesPerformanceOffsets ? .performanceOffsets : .writtenDuration
            provenance = usesPerformanceOffsets ? [.score, .performanceOffset] : [.score]
        }

        func checked(_ tick: Int128, field: String) throws -> Int {
            try ScoreTimingScheduleBuilder.checkedTick(tick, field: field, noteIndex: noteIndex,
                                                       performedNoteID: performedNoteID)
        }

        func value() throws -> ScoreTimingEntry {
            try ScoreTimingEntry(
                noteIndex: noteIndex,
                sourceNoteID: sourceNoteID,
                performedNoteID: performedNoteID,
                writtenOnTick: writtenOnTick,
                writtenOffTick: checked(writtenOffTick, field: "written-release"),
                performedOnTick: checked(playableOnTick, field: "onset"),
                performedOffTick: checked(playableOffTick, field: "release"),
                onsetOffsetTicks: checked(onsetOffsetTicks, field: "onset-offset"),
                releaseOffsetTicks: checked(releaseOffsetTicks, field: "release-offset"),
                releasePolicy: releasePolicy,
                provenance: provenance
            )
        }

        mutating func shift(by ticks: Int, provenance timingProvenance: ScoreTimingProvenance) {
            guard ticks != 0 else { return }
            // Translation changes the clock, not the member's release rule.
            onsetOffsetTicks += Int128(ticks)
            releaseOffsetTicks += Int128(ticks)
            appendProvenance(timingProvenance)
        }

        mutating func setInterval(
            onTick: Int128? = nil,
            offTick: Int128,
            policy: ScoreTimingReleasePolicy,
            timingProvenance: ScoreTimingProvenance
        ) {
            if let onTick { onsetOffsetTicks = onTick - Int128(writtenOnTick) }
            releaseOffsetTicks = offTick - writtenOffTick
            releasePolicy = policy
            appendProvenance(timingProvenance)
        }

        mutating func delayOnset(
            by ticks: Int,
            policy: ScoreTimingReleasePolicy,
            timingProvenance: ScoreTimingProvenance
        ) {
            guard ticks > 0 else { return }
            onsetOffsetTicks += min(Int128(ticks), intendedDuration)
            releasePolicy = policy
            appendProvenance(timingProvenance)
        }

        mutating func shortenRelease(
            by ticks: Int,
            policy: ScoreTimingReleasePolicy,
            timingProvenance: ScoreTimingProvenance
        ) {
            guard ticks > 0 else { return }
            releaseOffsetTicks -= min(Int128(ticks), intendedDuration)
            releasePolicy = policy
            appendProvenance(timingProvenance)
        }

        mutating func appendProvenance(_ timingProvenance: ScoreTimingProvenance) {
            if provenance.contains(timingProvenance) == false {
                provenance.append(timingProvenance)
            }
        }
    }

    func makeGraceGroups(notes: [MusicXMLNoteEvent]) -> [GraceGroup] {
        var indicesByKey: [GraceGroupKey: [Int]] = [:]
        for (index, note) in notes.enumerated() where note.isGrace && note.isSoundingNote {
            let key = GraceGroupKey(
                lane: GraceLane(
                    partID: note.partID,
                    staff: note.staff ?? 1,
                    voice: note.voice ?? 1
                ),
                tick: note.tick
            )
            indicesByKey[key, default: []].append(index)
        }

        return indicesByKey.map { key, indices in
            GraceGroup(key: key, noteIndices: indices.sorted())
        }.sorted { lhs, rhs in
            if lhs.key.tick != rhs.key.tick { return lhs.key.tick < rhs.key.tick }
            return (lhs.noteIndices.first ?? 0) < (rhs.noteIndices.first ?? 0)
        }
    }

    func applyMakeTime(
        groups: [GraceGroup],
        notes: [MusicXMLNoteEvent],
        entries: inout [MutableEntry]
    ) throws -> (Int) -> Int {
        let makeTimeGroups = groups.compactMap { group -> MakeTimeGroup? in
            let explicitDurations = group.noteIndices.compactMap { notes[$0].pianoGraceMakeTimeTicks }.filter { $0 > 0 }
            guard explicitDurations.isEmpty == false else { return nil }

            let requestedDuration: Int128 = if explicitDurations.count == group.noteIndices.count {
                explicitDurations.reduce(Int128.zero) { $0 + Int128($1) }
            } else {
                Int128(explicitDurations[0])
            }
            return MakeTimeGroup(
                group: group,
                durationTicks: max(Int128(group.noteIndices.count), requestedDuration)
            )
        }
        guard !makeTimeGroups.isEmpty else { return { _ in 0 } }

        var insertionByTick: [Int: MakeTimeGroup] = [:]
        for item in makeTimeGroups {
            let tick = item.group.key.tick
            if item.durationTicks > (insertionByTick[tick]?.durationTicks ?? 0) {
                insertionByTick[tick] = item
            }
        }
        // A generated attack can fall on either side of a grace insertion,
        // independently of the written note that owns it.
        var elapsed = 0
        let insertions = try insertionByTick.sorted { $0.key < $1.key }.map { tick, item in
            let owner = entries[item.group.noteIndices[0]]
            elapsed = try owner.checked(Int128(elapsed) + item.durationTicks, field: "make-time-shift")
            return (tick: tick, shift: elapsed)
        }
        func shift(at tick: Int, includingCurrent: Bool = true) -> Int {
            var lower = 0, upper = insertions.count
            while lower < upper {
                let middle = lower + (upper - lower) / 2
                let position = insertions[middle].tick
                if position < tick || (includingCurrent && position == tick) {
                    lower = middle + 1
                } else {
                    upper = middle
                }
            }
            return lower == 0 ? 0 : insertions[lower - 1].shift
        }
        for index in notes.indices {
            let note = notes[index]
            entries[index].shift(by: shift(at: note.tick, includingCurrent: !note.isGrace),
                                 provenance: .grace(kind: .makeTime))
        }

        for item in makeTimeGroups {
            let tick = item.group.key.tick
            let startTick = Int128(tick) + Int128(shift(at: tick, includingCurrent: false))
            setGraceIntervals(
                noteIndices: item.group.noteIndices,
                startTick: startTick,
                durationTicks: item.durationTicks,
                policy: .graceMakeTime,
                provenance: .grace(kind: .makeTime),
                notes: notes,
                entries: &entries
            )
        }
        return { shift(at: $0) }
    }

    func applyStealTime(
        groups: [GraceGroup],
        notes: [MusicXMLNoteEvent],
        entries: inout [MutableEntry]
    ) {
        for group in groups {
            let hasMakeTime = group.noteIndices.contains { notes[$0].pianoGraceMakeTimeTicks != nil }
            if hasMakeTime {
                let hasStealTime = group.noteIndices.contains {
                    notes[$0].pianoGraceStealPrevious != nil || notes[$0].pianoGraceStealFollowing != nil
                }
                if hasStealTime {
                    for index in group.noteIndices {
                        entries[index].appendProvenance(.approximation(reason: "grace-make-time-overrides-steal-time"))
                    }
                }
                continue
            }

            let previousFraction = group.noteIndices.compactMap { notes[$0].pianoGraceStealPrevious }.first
            var followingFraction = group.noteIndices.compactMap { notes[$0].pianoGraceStealFollowing }.first
            var usedDefaultFollowing = false
            if previousFraction == nil, followingFraction == nil {
                followingFraction = 0.25
                usedDefaultFollowing = true
            }

            let previousIndices = previousRegularNoteIndices(before: group, notes: notes)
            let followingIndices = followingRegularNoteIndices(after: group, notes: notes)

            let previousTicks = stolenTicks(
                fraction: previousFraction,
                referenceDuration: previousIndices.first.map { notes[$0].durationTicks }
            )
            let followingTicks = stolenTicks(
                fraction: followingFraction,
                referenceDuration: followingIndices.first.map { notes[$0].durationTicks }
            )

            if previousFraction != nil, previousTicks == 0 {
                markApproximation(
                    "grace-steal-previous-missing-anchor",
                    noteIndices: group.noteIndices,
                    entries: &entries
                )
            }
            if followingFraction != nil, followingTicks == 0 {
                markApproximation(
                    "grace-steal-following-missing-anchor",
                    noteIndices: group.noteIndices,
                    entries: &entries
                )
            }

            if usedDefaultFollowing {
                markApproximation(
                    "grace-default-steal-following-25-percent",
                    noteIndices: group.noteIndices,
                    entries: &entries
                )
            }

            let totalTicks = Int128(previousTicks) + Int128(followingTicks)
            guard totalTicks > 0 else {
                for index in group.noteIndices where notes[index].graceSlash {
                    entries[index].appendProvenance(.approximation(reason: "grace-slash-does-not-define-duration"))
                }
                continue
            }

            let kind: ScoreGraceTimingKind
            let policy: ScoreTimingReleasePolicy
            if previousTicks > 0, followingTicks > 0 {
                kind = .stealPreviousAndFollowing
                policy = .graceStealPreviousAndFollowing
            } else if previousTicks > 0 {
                kind = .stealPrevious
                policy = .graceStealPrevious
            } else {
                kind = .stealFollowing
                policy = .graceStealFollowing
            }
            let timingProvenance = ScoreTimingProvenance.grace(kind: kind)

            for index in previousIndices {
                entries[index].shortenRelease(
                    by: previousTicks,
                    policy: .graceStealPrevious,
                    timingProvenance: .grace(kind: .stealPrevious)
                )
            }
            for index in followingIndices {
                entries[index].delayOnset(
                    by: followingTicks,
                    policy: .graceStealFollowing,
                    timingProvenance: .grace(kind: .stealFollowing)
                )
            }

            let anchorTick = group.noteIndices.first.map { entries[$0].intendedOnTick } ?? Int128(group.key.tick)
            setGraceIntervals(
                noteIndices: group.noteIndices,
                startTick: anchorTick - Int128(previousTicks),
                durationTicks: totalTicks,
                policy: policy,
                provenance: timingProvenance,
                notes: notes,
                entries: &entries
            )
        }
    }

    func applyArpeggio(
        notes: [MusicXMLNoteEvent],
        logicalInstruments: [MusicXMLLogicalInstrument],
        entries: inout [MutableEntry]
    ) {
        let instrumentIDByPartID = logicalInstruments.reduce(into: [String: String]()) { result, instrument in
            for partID in instrument.memberPartIDs where result[partID] == nil {
                result[partID] = instrument.id
            }
        }
        var candidatesByGroup: [ArpeggioGroupKey: [ArpeggioCandidate]] = [:]

        for index in notes.indices {
            let note = notes[index]
            guard note.isSoundingNote,
                  note.isGrace == false,
                  let midiNote = note.pianoMIDINote,
                  let arpeggiate = note.soundingArpeggiates.last
            else {
                continue
            }

            // Overlapping declarations are retained in written facts. A sounding note
            // has one onset; retain the existing last declaration policy and diagnose
            // conflicting groups rather than delaying the same note twice.
            if Set(note.soundingArpeggiates.map(\.normalizedNumberToken)).count > 1 {
                entries[index].appendProvenance(.approximation(reason: "arpeggio-multiple-groups-last-declaration"))
            }
            let key = ArpeggioGroupKey(
                logicalInstrumentID: instrumentIDByPartID[note.partID] ?? "part:\(note.partID)",
                onsetTick: entries[index].intendedOnTick,
                numberToken: arpeggiate.normalizedNumberToken,
                sourceMeasureIndex: note.sourceID?.sourceMeasureIndex ?? note.measureNumber,
                sourceTick: note.tick,
                occurrenceIndex: note.performedOccurrenceIndex
            )
            candidatesByGroup[key, default: []].append(
                ArpeggioCandidate(
                    noteIndex: index,
                    midiNote: midiNote,
                    durationTicks: entries[index].intendedDuration,
                    arpeggiate: arpeggiate
                )
            )
        }

        for (key, candidates) in candidatesByGroup {
            guard candidates.isEmpty == false else { continue }
            let explicitDirections = Set(candidates.compactMap(\.arpeggiate.direction))
            let direction = explicitDirections.sorted { $0.rawValue < $1.rawValue }.first ?? .up
            let provenance = ScoreTimingProvenance.arpeggio(
                numberToken: key.numberToken,
                direction: direction == .up ? .up : .down
            )

            if explicitDirections.count > 1 {
                for candidate in candidates {
                    entries[candidate.noteIndex].appendProvenance(
                        .approximation(reason: "arpeggio-conflicting-directions-defaulted-\(direction.rawValue)")
                    )
                }
            }
            for candidate in candidates where candidate.arpeggiate.directionToken != nil && candidate.arpeggiate.direction == nil {
                entries[candidate.noteIndex].appendProvenance(
                    .approximation(reason: "arpeggio-unsupported-direction-defaulted-up")
                )
            }

            let ordered = candidates.sorted { lhs, rhs in
                if lhs.midiNote != rhs.midiNote {
                    return direction == .down ? lhs.midiNote > rhs.midiNote : lhs.midiNote < rhs.midiNote
                }
                return lhs.noteIndex < rhs.noteIndex
            }
            guard ordered.count > 1 else {
                entries[ordered[0].noteIndex].appendProvenance(provenance)
                continue
            }

            let shortestDuration = ordered.map(\.durationTicks).filter { $0 > 0 }.min() ?? 0
            guard shortestDuration > 1 else {
                for candidate in ordered {
                    entries[candidate.noteIndex].appendProvenance(
                        .approximation(reason: "arpeggio-insufficient-duration")
                    )
                }
                continue
            }

            let limit = Int128(ScoreTimebase.ticksPerQuarter / 16)
            let totalSpreadTicks = Int(max(1, min(limit, shortestDuration / 4)))
            let stepTicks = max(1, totalSpreadTicks / (ordered.count - 1))
            var offsetTicks = 0
            for (position, candidate) in ordered.enumerated() {
                entries[candidate.noteIndex].delayOnset(
                    by: offsetTicks,
                    policy: .arpeggio,
                    timingProvenance: provenance
                )
                if position < ordered.count - 1 {
                    offsetTicks = min(totalSpreadTicks, offsetTicks + stepTicks)
                }
            }
        }
    }

    func applyArticulation(
        notes: [MusicXMLNoteEvent],
        profile: MusicXMLInterpretationProfile,
        entries: inout [MutableEntry]
    ) {
        for index in notes.indices where !notes[index].isCue && !notes[index].isGrace {
            let articulations = Set(notes[index].articulations.map(MusicXMLCoreMapping.articulation))
            guard profile.hasDurationRule(for: articulations) else { continue }
            let multiplier = profile.durationMultiplier(for: articulations)
            let entry = entries[index]
            guard entry.playableOffTick > entry.playableOnTick else { continue }
            let duration = scaledTicks(entry.intendedDuration, by: multiplier)
            let release = entry.intendedOnTick + min(entry.intendedDuration, duration)
            entries[index].setInterval(
                offTick: max(entry.playableOnTick + 1, release),
                policy: .interpretationProfile,
                timingProvenance: .interpretationProfile(id: profile.id)
            )
        }
    }

    func applySlurs(
        sourceNotes: [MusicXMLNoteEvent], notes: [MusicXMLNoteEvent],
        profile: MusicXMLInterpretationProfile, entries: inout [MutableEntry]
    ) {
        let written = MusicXMLCurvePairing(notes: sourceNotes, slurAssociation: .playback)
        let spans = written.spans.filter {
            $0.kind == .slur && $0.endpoints.allSatisfy { !$0.isEditorialReference }
        }
        struct UnresolvedSlurGroup: Hashable {
            let partID: String
            let voice: String?
            let number: String
        }
        let missing = written.invalidEndpoints.filter { !$0.isEditorialReference && $0.kind == .slur }
        let missingSources = Set(missing.map(\.sourceNoteID))
        let sourceVoices = Dictionary(grouping: sourceNotes.compactMap { note -> (MusicXMLNoteID, String)? in
            guard let id = note.sourceID, missingSources.contains(id) else { return nil }
            return (id, MusicXMLCurvePairing.slurPlaybackVoiceToken(for: note))
        }, by: { $0.0 }).mapValues { Set($0.map(\.1)) }
        let unresolved = missing.compactMap { endpoint -> (MusicXMLCurvePairing.Endpoint, UnresolvedSlurGroup)? in
            guard let number = endpoint.playbackSlurMatchingNumber else { return nil }
            let voices = sourceVoices[endpoint.sourceNoteID] ?? []
            let voice = voices.count == 1 ? voices.first : nil
            return (endpoint, .init(partID: endpoint.sourceNoteID.partID, voice: voice, number: number))
        }
        var roles: [UnresolvedSlurGroup: Set<String>] = [:]
        for (endpoint, group) in unresolved {
            if let role = endpoint.role { roles[group, default: []].insert(role.rawValue) }
        }
        var reasons: [ScoreSourceNoteID: [String]] = [:]
        for (endpoint, group) in unresolved {
            let groupRoles = roles[group] ?? []
            let reason: String
            switch endpoint.role {
            case .start where group.voice != nil && !groupRoles.contains(MusicXMLCurveRole.stop.rawValue):
                reason = "slur-start-without-stop-\(group.number)"
            case .stop where group.voice != nil && !groupRoles.contains(MusicXMLCurveRole.start.rawValue):
                reason = "slur-stop-without-start-\(group.number)"
            case nil:
                reason = "slur-missing-or-unsupported-type"
            default:
                // Both roles exist but the real association remains unknown.
                reason = "slur-unresolved-written-endpoint"
            }
            reasons[MusicXMLCoreMapping.noteID(endpoint.sourceNoteID), default: []].append(reason)
        }
        for i in notes.indices {
            guard let source = entries[i].sourceNoteID else { continue }
            for reason in reasons[source] ?? [] {
                entries[i].appendProvenance(.approximation(reason: reason))
            }
        }
        guard !spans.isEmpty else { return }
        // The existing neutral binder uses source-relative tick arithmetic.
        // Nonnegative parser ticks fit this checked combined range.
        let maxSourceTick = spans.flatMap(\.endpoints).map(\.tick).max() ?? 0
        let maxPerformedTick = notes.map(\.tick).max() ?? 0
        guard maxSourceTick >= 0, maxPerformedTick >= 0,
              !maxSourceTick.addingReportingOverflow(maxPerformedTick).overflow else { return }
        let visits: [ScoreNotationProjection.PerformedOccurrence] = notes.indices.compactMap { i in
            guard let id = entries[i].performedNoteID, let source = entries[i].sourceNoteID else { return nil }
            return .init(id: id, sourceNoteID: source, performanceEventIDs: [],
                         writtenOnTick: entries[i].writtenOnTick, handAssignment: .unknown)
        }
        let pairs = ScoreCurvePairing(sourceSpans: spans.map(MusicXMLCoreMapping.curveSpan),
                                      performedOccurrences: visits)
        let indexed = Dictionary(grouping: notes.indices.compactMap { i in
            entries[i].performedNoteID.map { ($0, i) }
        }, by: { $0.0 }).compactMapValues { $0.count == 1 ? $0.first?.1 : nil }
        struct Voice: Hashable {
            let part: String
            let token: String
            init(_ note: MusicXMLNoteEvent) {
                part = note.partID
                token = MusicXMLCurvePairing.slurPlaybackVoiceToken(for: note)
            }
        }
        let voices = Dictionary(grouping: notes.indices.filter {
            notes[$0].isSoundingNote && !notes[$0].isGrace
        }, by: { Voice(notes[$0]) }).mapValues { indices in
            indices.sorted { a, b in
                if notes[a].tick != notes[b].tick { return notes[a].tick < notes[b].tick }
                return a < b
            }
        }
        // A <chord> spans one source attack, not independent overlaps. Use
        // the SDK's chord owner with the actual visit and position.
        let chords = MusicXMLChordAssociation(notes: sourceNotes).chordIDs
        struct WrittenAttack: Hashable {
            let voice: Voice
            let root: MusicXMLNoteID
            let visit: Int
            let tick: Int
        }
        var ends: [WrittenAttack: Int128] = [:]
        for note in notes {
            guard !note.isGrace, !note.isCue, note.appearance.editorial?.isReference != true,
                  note.staffTypeToken != "alternate", note.isRest || note.isSoundingNote,
                  let id = note.sourceID else { continue }
            let attack = WrittenAttack(voice: Voice(note), root: chords[id] ?? id,
                                       visit: note.performedOccurrenceIndex, tick: note.tick)
            let end = Int128(note.tick) + Int128(note.durationTicks)
            ends[attack] = max(ends[attack] ?? end, end)
        }
        let lineHeads = Dictionary(grouping: ends, by: { $0.key.voice }).mapValues { rows in
            rows.sorted { $0.key.tick == $1.key.tick ? $0.value < $1.value : $0.key.tick < $1.key.tick }
        }
        func uniqueWrittenLine(_ voice: Voice, from start: Int, through stop: Int) -> Bool {
            let boundary = Int128(start)
            var end = boundary
            for (attack, off) in lineHeads[voice] ?? [] {
                let on = Int128(attack.tick)
                guard on <= Int128(stop) else { break }
                guard off > boundary else { continue }
                if max(boundary, on) < end { return false }
                end = off
            }
            return true
        }
        for pair in pairs.occurrences {
            guard let start = pair.visits.first.flatMap({ indexed[$0.noteID] }),
                  let stop = pair.visits.last.flatMap({ indexed[$0.noteID] }),
                  let voice = voices[Voice(notes[start])],
                  Voice(notes[start]) == Voice(notes[stop]),
                  notes[start].tick < notes[stop].tick else { continue }
            let startTick = notes[start].tick, stopTick = notes[stop].tick
            guard uniqueWrittenLine(Voice(notes[start]), from: startTick, through: stopTick) else {
                entries[start].appendProvenance(.approximation(reason: "slur-ambiguous-written-voice"))
                continue
            }
            // The source endpoints identify particular notes. A sibling in
            // either boundary attack is not an endpoint just by its ordering.
            let middle = voice.filter { startTick < notes[$0].tick && notes[$0].tick < stopTick }
            connectSlur(noteIndices: [start] + middle + [stop],
                sourceID: pair.span.endpoints.first?.sourceID ?? pair.span.endpoints.last?.sourceID,
                profile: profile, notes: notes, entries: &entries)
        }
    }

    func connectSlur(
        noteIndices: [Int],
        sourceID: ScoreNotationSourceID?,
        profile: MusicXMLInterpretationProfile,
        notes: [MusicXMLNoteEvent],
        entries: inout [MutableEntry]
    ) {
        guard noteIndices.count >= 2 else { return }
        let provenance = ScoreTimingProvenance.performanceNotation(
            kind: .slur,
            sourceID: sourceID,
            profileID: profile.id
        )

        for (offset, noteIndex) in noteIndices.dropLast().enumerated() {
            // Skip members of this attack; even if arpeggiated they are
            // not a new step of the written voice. For a genuine middle
            // chord receive its first actual attack, not its source order.
            // Two attacks clipped to zero still cannot connect.
            let currentOnTick = entries[noteIndex].playableOnTick
            guard let firstNext = noteIndices[(offset + 1)...].first(where: {
                notes[$0].tick > notes[noteIndex].tick && entries[$0].playableOnTick > currentOnTick
            }) else { continue }
            let nextIndex = noteIndices[(offset + 1)...].prefix {
                notes[$0].tick <= notes[firstNext].tick
            }.filter { notes[$0].tick == notes[firstNext].tick }.min {
                entries[$0].playableOnTick < entries[$1].playableOnTick
            } ?? firstNext
            let nextOnTick = entries[nextIndex].playableOnTick
            guard nextOnTick > currentOnTick else { continue }

            if notes[noteIndex].startsTie || notes[noteIndex].stopsTie {
                entries[noteIndex].appendProvenance(provenance)
                entries[noteIndex].appendProvenance(
                    .approximation(reason: "slur-release-deferred-to-tie")
                )
                continue
            }
            let shortArticulations: Set<MusicXMLArticulation> = [
                .staccatissimo, .staccato, .detachedLegato, .marcato,
            ]
            if notes[noteIndex].articulations.isDisjoint(with: shortArticulations) == false {
                entries[noteIndex].appendProvenance(provenance)
                entries[noteIndex].appendProvenance(
                    .approximation(reason: "slur-conflicts-with-short-articulation")
                )
                continue
            }

            if entries[noteIndex].hasExplicitRelease {
                entries[noteIndex].appendProvenance(provenance)
                continue
            }

            // A written gap (including an explicit rest or a forward)
            // is not filled by the graphical arc. Existing source release,
            // tie and short-articulation handling remains above.
            guard Int128(entries[nextIndex].writtenOnTick) <= entries[noteIndex].writtenOffTick else {
                entries[noteIndex].appendProvenance(provenance)
                continue
            }
            entries[noteIndex].setInterval(
                offTick: nextOnTick,
                policy: .slurLegato,
                timingProvenance: provenance
            )
        }
    }

    func applyPhraseBreaks(
        notes: [MusicXMLNoteEvent],
        profile: MusicXMLInterpretationProfile,
        entries: inout [MutableEntry]
    ) throws -> [ScoreTimingDirective] {
        var caesuraByTick: [Int: ScoreTimingDirective] = [:]

        for index in notes.indices where notes[index].isSoundingNote && !notes[index].isGrace {
            for notation in notes[index].soundingPerformanceNotations {
                let provenance = ScoreTimingProvenance.performanceNotation(
                    kind: MusicXMLCoreMapping.notationKind(notation.kind),
                    sourceID: notation.sourceID.map(MusicXMLCoreMapping.notationID),
                    profileID: profile.id
                )
                switch notation.kind {
                case .breathMark:
                    // Reserve one playable tick even when the attack preceded zero.
                    let available = max(0, entries[index].playableOffTick - entries[index].playableOnTick - 1)
                    let gapTicks = Int(min(Int128(max(0, profile.breathGapTicks)), available))
                    if gapTicks > 0 {
                        entries[index].shortenRelease(
                            by: gapTicks,
                            policy: .breathGap,
                            timingProvenance: provenance
                        )
                    } else {
                        entries[index].appendProvenance(provenance)
                        entries[index].appendProvenance(
                            .approximation(reason: "breath-gap-insufficient-duration")
                        )
                    }
                case .caesura:
                    let tick = try entries[index].checked(entries[index].playableOffTick, field: "pause")
                    let directive = ScoreTimingDirective(
                        kind: .caesuraPause,
                        tick: tick,
                        durationTicks: max(1, profile.caesuraPauseTicks),
                        sourceNotationID: notation.sourceID.map(MusicXMLCoreMapping.notationID),
                        interpretationProfileID: profile.id
                    )
                    if caesuraByTick[tick] == nil {
                        caesuraByTick[tick] = directive
                    }
                    entries[index].appendProvenance(provenance)
                default:
                    continue
                }
            }
        }

        return caesuraByTick.values.sorted { lhs, rhs in
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            return lhs.kind.rawValue < rhs.kind.rawValue
        }
    }

    func previousRegularNoteIndices(
        before group: GraceGroup,
        notes: [MusicXMLNoteEvent]
    ) -> [Int] {
        let candidates = notes.indices.filter { index in
            let note = notes[index]
            return note.isSoundingNote
                && note.isGrace == false
                && lane(for: note) == group.key.lane
                && note.tick < group.key.tick
        }
        guard let onset = candidates.map({ notes[$0].tick }).max() else { return [] }
        return candidates.filter { notes[$0].tick == onset }
    }

    func followingRegularNoteIndices(
        after group: GraceGroup,
        notes: [MusicXMLNoteEvent]
    ) -> [Int] {
        let candidates = notes.indices.filter { index in
            let note = notes[index]
            return note.isSoundingNote
                && note.isGrace == false
                && lane(for: note) == group.key.lane
                && note.tick >= group.key.tick
        }
        guard let onset = candidates.map({ notes[$0].tick }).min() else { return [] }
        return candidates.filter { notes[$0].tick == onset }
    }

    func lane(for note: MusicXMLNoteEvent) -> GraceLane {
        GraceLane(partID: note.partID, staff: note.staff ?? 1, voice: note.voice ?? 1)
    }

    // Decompose the binary factor instead of rounding a wide tick count to Double.
    // The 53-bit significand times a tick span fits in Int128. Keep one extra
    // bit until the final shift to round positive half ticks upwards.
    func scaledTicks(_ duration: Int128, by fraction: Double) -> Int128 {
        guard fraction > 0 else { return 0 }
        guard fraction < 1 else { return duration }
        let bits = Double.significandBitCount
        // Preserve the existing rounding of decimal percentages at ordinary
        // lengths (for example 30% × 15 rounds 4.5 to 5).
        if duration <= (Int128(1) << (bits + 1)) {
            return Int128((Double(duration) * fraction).rounded())
        }
        let significand = Int128(fraction.significand * Double(1 << bits))
        let doubled = (duration * significand) >> (bits - fraction.exponent - 1)
        return (doubled + 1) >> 1
    }

    func stolenTicks(fraction: Double?, referenceDuration: Int?) -> Int {
        guard let fraction, fraction > 0,
              let referenceDuration, referenceDuration > 1
        else {
            return 0
        }
        let scaled = scaledTicks(Int128(referenceDuration), by: fraction)
        return Int(max(1, min(Int128(referenceDuration) - 1, scaled)))
    }

    func setGraceIntervals(
        noteIndices: [Int],
        startTick: Int128,
        durationTicks: Int128,
        policy: ScoreTimingReleasePolicy,
        provenance: ScoreTimingProvenance,
        notes: [MusicXMLNoteEvent],
        entries: inout [MutableEntry]
    ) {
        let durations = ScoreTimebase.partitionTicks(duration: max(Int128(noteIndices.count), durationTicks), count: noteIndices.count)
        var cursor = startTick
        for (offset, noteIndex) in noteIndices.enumerated() {
            let duration = durations[offset]
            entries[noteIndex].setInterval(
                onTick: cursor,
                offTick: cursor + duration,
                policy: policy,
                timingProvenance: provenance
            )
            if notes[noteIndex].graceSlash {
                entries[noteIndex].appendProvenance(.approximation(reason: "grace-slash-does-not-define-duration"))
            }
            cursor += duration
        }
    }

    func markApproximation(
        _ reason: String,
        noteIndices: [Int],
        entries: inout [MutableEntry]
    ) {
        for index in noteIndices {
            entries[index].appendProvenance(.approximation(reason: reason))
        }
    }
}
