import MusicXML
import Foundation


public struct MusicXMLPianoInstrumentClassifier {
    public init() {}

    public func classify(in score: MusicXMLScore) -> [MusicXMLLogicalInstrument] {
        classify(in: score, includingWrittenOnlyNotes: false)
    }

    func classifyWritten(in score: MusicXMLScore) -> [MusicXMLLogicalInstrument] {
        classify(in: score, includingWrittenOnlyNotes: true)
    }

    private func classify(in score: MusicXMLScore, includingWrittenOnlyNotes: Bool) -> [MusicXMLLogicalInstrument] {
        let partIDs = allPartIDs(in: score)
        let metadataByPartID = Dictionary(uniqueKeysWithValues: score.partMetadata.map { ($0.partID, $0) })
        let explicitPianoPartIDs = partIDs.filter { partID in
            metadataByPartID[partID].map(isExplicitPiano) == true
        }

        var consumed = Set<String>()
        var output: [MusicXMLLogicalInstrument] = []

        if let splitPair = splitKeyboardPair(
            partIDs: explicitPianoPartIDs,
            metadataByPartID: metadataByPartID,
            score: score, includingWrittenOnlyNotes: includingWrittenOnlyNotes
        ) {
            let members = [splitPair.upper, splitPair.lower].sorted()
            output.append(MusicXMLLogicalInstrument(
                id: logicalInstrumentID(classification: .piano, partIDs: members),
                memberPartIDs: members,
                classification: .piano,
                evidence: [
                    MusicXMLLogicalInstrumentEvidence(
                        kind: .explicitPianoMetadata,
                        partIDs: members
                    ),
                    MusicXMLLogicalInstrumentEvidence(
                        kind: splitPair.evidenceKind,
                        partIDs: members
                    ),
                ],
                grandStaffPartAssignments: [
                    MusicXMLGrandStaffPartAssignment(partID: splitPair.upper, role: .upper),
                    MusicXMLGrandStaffPartAssignment(partID: splitPair.lower, role: .lower),
                ]
            ))
            consumed.formUnion(members)
        }

        for partID in partIDs where consumed.contains(partID) == false {
            let metadata = metadataByPartID[partID]
            let classification: MusicXMLLogicalInstrumentClassification = if metadata.map(isExplicitPiano) == true {
                .piano
            } else if metadata == nil {
                .unknown
            } else {
                .other
            }
            let evidenceKind: MusicXMLLogicalInstrumentEvidenceKind = switch classification {
            case .piano:
                .explicitPianoMetadata
            case .other:
                .singlePlayablePart
            case .unknown:
                .unresolvedMetadata
            }
            output.append(MusicXMLLogicalInstrument(
                id: logicalInstrumentID(classification: classification, partIDs: [partID]),
                memberPartIDs: [partID],
                classification: classification,
                evidence: [MusicXMLLogicalInstrumentEvidence(kind: evidenceKind, partIDs: [partID])]
            ))
        }

        return output.sorted { $0.id < $1.id }
    }

    private func allPartIDs(in score: MusicXMLScore) -> [String] {
        var ids = Set(score.partMetadata.map(\.partID))
        ids.formUnion(score.notes.map(\.partID))
        ids.formUnion(score.measures.map(\.partID))
        ids.formUnion(score.tempoEvents.map(\.scope.partID))
        ids.formUnion(score.soundDirectives.map(\.partID))
        ids.formUnion(score.pedalEvents.map(\.partID))
        ids.formUnion(score.dynamicEvents.map(\.scope.partID))
        ids.formUnion(score.wedgeEvents.map(\.scope.partID))
        ids.formUnion(score.fermataEvents.map(\.scope.partID))
        ids.formUnion(score.timeSignatureEvents.map(\.scope.partID))
        ids.formUnion(score.keySignatureEvents.map(\.scope.partID))
        ids.formUnion(score.clefEvents.map(\.scope.partID))
        ids.formUnion(score.transposeEvents.map(\.scope.partID))
        ids.formUnion(score.octaveShiftEvents.map(\.scope.partID))
        ids.formUnion(score.wordsEvents.map(\.scope.partID))
        return ids.sorted()
    }

    private func isExplicitPiano(_ metadata: MusicXMLPartMetadata) -> Bool {
        let tokens = [metadata.name, metadata.abbreviation]
            + metadata.scoreInstruments.map(\.name)
        return tokens.compactMap(\.self).contains { normalizedToken($0).contains("piano") }
    }

    private func splitKeyboardPair(
        partIDs: [String],
        metadataByPartID: [String: MusicXMLPartMetadata],
        score: MusicXMLScore,
        includingWrittenOnlyNotes: Bool
    ) -> SplitKeyboardPair? {
        let roles = partIDs.compactMap { partID -> (String, KeyboardRole, String)? in
            guard let name = metadataByPartID[partID]?.name,
                  let role = keyboardRole(in: name)
            else { return nil }
            return (partID, role, keyboardBaseName(name))
        }
        guard roles.count == 2,
              let upper = roles.first(where: { $0.1 == .upper }),
              let lower = roles.first(where: { $0.1 == .lower }),
              upper.2.isEmpty == false,
              upper.2 == lower.2
        else {
            return splitKeyboardPairByClef(
                partIDs: partIDs,
                metadataByPartID: metadataByPartID,
                score: score, includingWrittenOnlyNotes: includingWrittenOnlyNotes
            )
        }
        return SplitKeyboardPair(
            upper: upper.0,
            lower: lower.0,
            evidenceKind: .splitKeyboardPartNames
        )
    }

    private func splitKeyboardPairByClef(
        partIDs: [String],
        metadataByPartID: [String: MusicXMLPartMetadata],
        score: MusicXMLScore,
        includingWrittenOnlyNotes: Bool
    ) -> SplitKeyboardPair? {
        // ponytail: keep same-name piano parts ambiguous unless single-staff G/F clefs supply both display roles.
        guard partIDs.count == 2,
              let firstName = metadataByPartID[partIDs[0]]?.name.map(normalizedToken),
              let secondName = metadataByPartID[partIDs[1]]?.name.map(normalizedToken),
              firstName.isEmpty == false,
              firstName == secondName,
              partIDs.allSatisfy({ isSingleStaffPart($0, in: score, includingWrittenOnlyNotes: includingWrittenOnlyNotes) })
        else { return nil }

        let roles = partIDs.compactMap { partID -> (String, KeyboardRole)? in
            guard let role = initialClefRole(partID: partID, in: score) else { return nil }
            return (partID, role)
        }
        guard roles.count == 2,
              let upper = roles.first(where: { $0.1 == .upper }),
              let lower = roles.first(where: { $0.1 == .lower })
        else { return nil }
        return SplitKeyboardPair(
            upper: upper.0,
            lower: lower.0,
            evidenceKind: .complementarySingleStaffClefs
        )
    }

    private func isSingleStaffPart(_ partID: String, in score: MusicXMLScore, includingWrittenOnlyNotes: Bool) -> Bool {
        let notes = score.notes.filter { $0.partID == partID }
        let hasContent = includingWrittenOnlyNotes
            ? !notes.isEmpty || score.measures.contains { $0.partID == partID }
            : notes.contains { $0.isRest || $0.pianoMIDINote != nil }
        return hasContent
            && notes.allSatisfy { ($0.staff ?? 1) == 1 }
            && score.clefEvents.filter { $0.scope.partID == partID }.allSatisfy {
                ($0.scope.staff ?? $0.clef.staffNumber) == 1
            }
            && score.writtenAttributes.allSatisfy {
                guard $0.sourceMeasureID.partID == partID, case let .staves(count) = $0.content else { return true }
                // Silent staves and later declarations still belong to this part.
                return count == 1
            }
    }

    private func initialClefRole(partID: String, in score: MusicXMLScore) -> KeyboardRole? {
        let sign = score.clefEvents
            .filter { $0.scope.partID == partID && $0.playbackSignToken != nil }
            .min { $0.tick < $1.tick }?
            .playbackSignToken
        return switch sign {
        case "G": .upper
        case "F": .lower
        default: nil
        }
    }

    private struct SplitKeyboardPair {
        let upper: String
        let lower: String
        let evidenceKind: MusicXMLLogicalInstrumentEvidenceKind
    }

    private enum KeyboardRole {
        case upper
        case lower
    }

    private func keyboardRole(in value: String) -> KeyboardRole? {
        let words = normalizedToken(value).split(separator: " ").map(String.init)
        if words.contains(where: { ["rh", "right", "upper", "treble"].contains($0) }) {
            return .upper
        }
        if words.contains(where: { ["lh", "left", "lower", "bass"].contains($0) }) {
            return .lower
        }
        return nil
    }

    private func keyboardBaseName(_ value: String) -> String {
        let roleWords = Set(["rh", "right", "upper", "treble", "lh", "left", "lower", "bass"])
        return normalizedToken(value)
            .split(separator: " ")
            .map(String.init)
            .filter { roleWords.contains($0) == false }
            .joined(separator: " ")
    }

    private func normalizedToken(_ value: String) -> String {
        value
            .lowercased()
            .map { $0.isLetter || $0.isNumber ? $0 : " " }
            .reduce(into: "") { result, character in
                if character == " ", result.last == " " { return }
                result.append(character)
            }
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func logicalInstrumentID(
        classification: MusicXMLLogicalInstrumentClassification,
        partIDs: [String]
    ) -> String {
        "\(classification.rawValue):\(partIDs.sorted().joined(separator: "+"))"
    }
}
