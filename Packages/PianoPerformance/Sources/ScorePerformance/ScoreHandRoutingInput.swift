import MusicCore

/// The caller selects eligible sounding notes and supplies MIDI pitches in 0...127.
public struct ScoreHandRoutingInput: Equatable, Sendable {
    public struct Note: Equatable, Sendable {
        public let sourceID: ScoreSourceNoteID?
        public let partID: String
        public let midiNote: Int
        public let staff: Int?
        /// Only left and right count as explicit hand evidence.
        public let explicitHands: Set<ScoreHand>

        public init(
            sourceID: ScoreSourceNoteID?,
            partID: String,
            midiNote: Int,
            staff: Int?,
            explicitHands: Set<ScoreHand>
        ) {
            self.sourceID = sourceID
            self.partID = partID
            self.midiNote = midiNote
            self.staff = staff
            self.explicitHands = explicitHands
        }
    }

    public let notes: [Note]
    /// When single-staff routing reaches part defaults, every present entry, including unknown,
    /// excludes that part from register inference.
    public let defaultHandsByPartID: [String: ScoreHand]

    public init(notes: [Note], defaultHandsByPartID: [String: ScoreHand] = [:]) {
        self.notes = notes
        self.defaultHandsByPartID = defaultHandsByPartID
    }
}
