import Foundation


public struct MusicXMLPartMetadata: Equatable, Sendable {
    public let partID: String
    public internal(set) var writtenNames: [MusicXMLWrittenElement]
    public var name: String? { normalizedName("part-name") }
    public var abbreviation: String? { normalizedName("part-abbreviation") }
    public var scoreInstruments: [MusicXMLScoreInstrumentMetadata]
    public var midiInstruments: [MusicXMLMIDIInstrumentMetadata]

    public init(
        partID: String,
        name: String? = nil,
        abbreviation: String? = nil,
        scoreInstruments: [MusicXMLScoreInstrumentMetadata] = [],
        midiInstruments: [MusicXMLMIDIInstrumentMetadata] = []
    ) {
        self.partID = partID
        self.writtenNames = [("part-name", name), ("part-abbreviation", abbreviation)].compactMap { element, text in
            text.map { MusicXMLWrittenElement(name: element, attributes: [:], text: $0) }
        }
        self.scoreInstruments = scoreInstruments
        self.midiInstruments = midiInstruments
    }

    private func normalizedName(_ element: String) -> String? {
        guard let text = writtenNames.first(where: { $0.name == element })?.text
            .trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

public struct MusicXMLScoreInstrumentMetadata: Equatable, Sendable {
    public let id: String
    public var name: String?
}

public struct MusicXMLMIDIInstrumentMetadata: Equatable, Sendable {
    public let id: String
    public var channel: Int?
    public var program: Int?
    public var bank: Int?
}
