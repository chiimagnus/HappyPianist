import Foundation

struct MusicXMLCanonicalNote {
    let inputIndex: Int
    let id: MusicXMLNoteID
    let chordID: MusicXMLNoteID
}
enum MusicXMLSourceNotes {
    static func canonical(_ notes: [MusicXMLNoteEvent]) -> [MusicXMLCanonicalNote] {
        var roots: [String:MusicXMLNoteID] = [:]
        var seen = Set<MusicXMLNoteID>()
        var result: [MusicXMLCanonicalNote] = []
        for (inputIndex, note) in notes.enumerated() {
            guard let id = note.sourceID else { continue }
            let chordID: MusicXMLNoteID
            if note.isChord, let root = roots[note.partID] { chordID = root }
            else { chordID = id; roots[note.partID] = id }
            guard seen.insert(id).inserted else { continue }
            result.append(.init(inputIndex: inputIndex, id: id, chordID: chordID))
        }
        return result
    }
}
public struct MusicXMLChordAssociation: Equatable, Sendable {
    public let chordIDs: [MusicXMLNoteID:MusicXMLNoteID]
    public let sourceIndices: [Int]
    public init(notes: [MusicXMLNoteEvent]) {
        self.init(sources: MusicXMLSourceNotes.canonical(notes))
    }

    init(sources: [MusicXMLCanonicalNote]) {
        chordIDs = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0.chordID) })
        sourceIndices = sources.map(\.inputIndex)
    }
}
