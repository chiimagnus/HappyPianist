import MusicXML
import Foundation

public struct MusicXMLScorePartSelector {
    public init() {}

    public func select(from score: MusicXMLScore, instruments: [MusicXMLLogicalInstrument]) -> MusicXMLPartSelection {
        let playable = instruments.filter { instrument in
            score.notes.contains { note in
                instrument.memberPartIDs.contains(note.partID) && note.isSoundingNote && note.pianoMIDINote != nil
            }
        }
        return selection(from: playable, ambiguityReason: "multiple-playable-instruments-without-piano-evidence")
    }

    func selectWritten(from score: MusicXMLScore, instruments: [MusicXMLLogicalInstrument]) -> MusicXMLPartSelection {
        let written = instruments.filter { instrument in
            score.measures.contains { instrument.memberPartIDs.contains($0.partID) }
                || score.notes.contains { instrument.memberPartIDs.contains($0.partID) }
        }
        return selection(from: written, ambiguityReason: "multiple-written-instruments-without-piano-evidence")
    }

    private func selection(from candidates: [MusicXMLLogicalInstrument], ambiguityReason: String) -> MusicXMLPartSelection {
        let explicitPianos = candidates.filter { $0.classification == .piano }
        if explicitPianos.count == 1, let piano = explicitPianos.first {
            return .selected(piano)
        }
        if explicitPianos.count > 1 {
            return .ambiguous(MusicXMLPartSelectionAmbiguity(
                candidateInstrumentIDs: explicitPianos.map(\.id).sorted(),
                reason: "multiple-explicit-piano-instruments"))
        }
        if candidates.count == 1, let only = candidates.first {
            return .selected(only)
        }
        if candidates.isEmpty { return .unavailable }
        return .ambiguous(MusicXMLPartSelectionAmbiguity(
            candidateInstrumentIDs: candidates.map(\.id).sorted(), reason: ambiguityReason))
    }

    public func structuralPartID(for instrument: MusicXMLLogicalInstrument, in score: MusicXMLScore) -> String? {
        let memberIDs = Set(instrument.memberPartIDs)
        guard memberIDs.isEmpty == false else { return nil }
        let sourceOrder = score.partMetadata.map(\.partID) + instrument.memberPartIDs
        let orderedMembers = sourceOrder.reduce(into: [String]()) { result, partID in
            guard memberIDs.contains(partID), result.contains(partID) == false else { return }
            result.append(partID)
        }
        let structureCounts = Dictionary(uniqueKeysWithValues: orderedMembers.map { partID in
            let count = score.repeatDirectives.count { $0.partID == partID }
                + score.endingDirectives.count { $0.partID == partID }
                + score.soundDirectives.count { directive in
                    directive.partID == partID && (
                        directive.segno != nil || directive.coda != nil || directive.tocoda != nil
                            || directive.dalsegno != nil || directive.dacapo != nil)
                }
            return (partID, count)
        })
        let highestCount = structureCounts.values.max() ?? 0
        if highestCount > 0 {
            return orderedMembers.first { structureCounts[$0] == highestCount }
        }
        return orderedMembers.first { partID in score.measures.contains { $0.partID == partID } }
    }
}
