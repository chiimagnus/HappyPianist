public enum ScorePitchNeighborDirection {
    case upper
    case lower
}

public extension ScoreWrittenPitch {
    /// Applies alter in semitones to the neighboring pitch, independently of the source alteration.
    /// Octave and alteration must keep the MIDI arithmetic representable as Int.
    /// Unsupported steps and results outside 0...127 return nil.
    func neighboringMIDIPitch(direction: ScorePitchNeighborDirection, alter: Int) -> Int? {
        let steps = ["C", "D", "E", "F", "G", "A", "B"]
        guard let sourceIndex = steps.firstIndex(of: step.uppercased()) else { return nil }
        let targetIndex: Int
        let targetOctave: Int
        switch direction {
        case .upper:
            targetIndex = (sourceIndex + 1) % steps.count
            targetOctave = octave + (sourceIndex == steps.count - 1 ? 1 : 0)
        case .lower:
            targetIndex = (sourceIndex - 1 + steps.count) % steps.count
            targetOctave = octave - (sourceIndex == 0 ? 1 : 0)
        }
        let semitoneByStep = [0, 2, 4, 5, 7, 9, 11]
        let midi = (targetOctave + 1) * 12 + semitoneByStep[targetIndex] + alter
        return (0 ... 127).contains(midi) ? midi : nil
    }
}
