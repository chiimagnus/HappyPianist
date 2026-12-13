import MusicXML
import Foundation
import MusicCore

public struct MusicXMLFermataTimeline: Equatable, Sendable {
    public struct Hold: Equatable, Sendable {
        public let tick: Int
        public let performedOccurrenceIndex: Int
        public let extraTicks: Int
        public let sourceDirectionID: ScoreDirectionSourceID?
        public let contributingPerformedNoteIDs: [ScoreNoteOccurrenceID]
        public let provenanceSourceIdentities: [String]
    }

    public let holds: [Hold]
    public let interpretationProfileID: String

    public init(
        fermataEvents: [MusicXMLFermataEvent],
        notes: [MusicXMLNoteEvent],
        interpretationProfile: MusicXMLInterpretationProfile = .generic
    ) {
        interpretationProfileID = interpretationProfile.id
        let cueSourceIDs = Set(notes.filter(\.isCue).compactMap(\.sourceID))
        let soundingFermatas = fermataEvents.filter { event in
            event.sourceNoteID.map { !cueSourceIDs.contains($0) } ?? true
        }
        let groups = Dictionary(grouping: soundingFermatas) {
            EventKey(tick: $0.tick, performedOccurrenceIndex: $0.performedOccurrenceIndex)
        }
        holds = groups.compactMap { key, events -> Hold? in
            let matchingNotes = notes.filter { note in
                note.isSoundingNote
                    && note.tick == key.tick
                    && note.performedOccurrenceIndex == key.performedOccurrenceIndex
                    && events.contains { event in
                        event.scope.partID == note.partID
                            && (event.scope.staff == nil || event.scope.staff == note.staff)
                            && (event.scope.voice == nil || event.scope.voice == note.voice)
                    }
            }
            let performedNoteIDs = matchingNotes.compactMap(\.performedID).sorted {
                $0.description < $1.description
            }
            guard performedNoteIDs.isEmpty == false else { return nil }

            let baseDuration = max(1, matchingNotes.map(\.durationTicks).max() ?? 0)
            let sourceDirectionID = events.compactMap(\.sourceID).sorted {
                $0.description < $1.description
            }.first
            let provenanceSourceIdentities = Set(
                events.compactMap { $0.performedID?.description } + performedNoteIDs.map(\.description)
            ).sorted()
            return Hold(
                tick: key.tick,
                performedOccurrenceIndex: key.performedOccurrenceIndex,
                extraTicks: interpretationProfile.fermataExtraTicks(forBaseDurationTicks: baseDuration),
                sourceDirectionID: sourceDirectionID.map(MusicXMLCoreMapping.directionID),
                contributingPerformedNoteIDs: performedNoteIDs.map(MusicXMLCoreMapping.noteOccurrence),
                provenanceSourceIdentities: provenanceSourceIdentities
            )
        }.sorted { lhs, rhs in
            if lhs.tick != rhs.tick { return lhs.tick < rhs.tick }
            if lhs.performedOccurrenceIndex != rhs.performedOccurrenceIndex {
                return lhs.performedOccurrenceIndex < rhs.performedOccurrenceIndex
            }
            return lhs.provenanceSourceIdentities.lexicographicallyPrecedes(rhs.provenanceSourceIdentities)
        }
    }
}

private extension MusicXMLFermataTimeline {
    struct EventKey: Hashable {
        let tick: Int
        let performedOccurrenceIndex: Int
    }
}
