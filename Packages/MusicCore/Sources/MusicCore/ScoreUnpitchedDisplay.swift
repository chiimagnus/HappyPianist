/// Display coordinates for a note that has no definite pitch. These facts never
/// imply MIDI pitch, accidental state, or performance eligibility.
public enum ScoreUnpitchedDisplay: Equatable, Sendable {
    case staffMiddle
    case display(step: String, octave: Int)
    case unsupported
}
