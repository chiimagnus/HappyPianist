import MusicCore

extension MIDIPianoVoices {
    private static let letters = ["C", "D", "E", "F", "G", "A", "B"]
    private static let semitones = [0, 2, 4, 5, 7, 9, 11]
    private static let spellings: [[ScoreWrittenPitch]] = (0...127).map { key in
        var options: [ScoreWrittenPitch] = []
        for index in letters.indices {
            let distance = (key - semitones[index] + 12) % 12
            let alter = distance > 6 ? distance - 12 : distance
            if abs(alter) <= 2 {
                let octave = (key - semitones[index] - alter) / 12 - 1
                options.append(.init(step: letters[index], octave: octave, alter: Double(alter)))
            }
        }
        return options
    }

    static func spell(_ attack: Attack, timeline: MIDIPianoTimeline) throws
        -> (pitch: ScoreWrittenPitch, other: ScoreWrittenPitch?) {
        let options = spellings[attack.key]
        if let pitch = attack.correction?.pitch {
            guard options.contains(pitch) else { throw Problem.invalidPitch(attack.id) }
            return (pitch, nil)
        }
        let signature: ScoreKeySignature? = attack.change.flatMap { index in
            if case let .key(signature) = timeline.changes[index].value { return signature }
            return nil
        }
        let fifths = signature?.fifths ?? 0
        let leadingTone = signature?.modeToken == "minor" && (8 + 7 * fifths + 60) % 12 == attack.key % 12
        let flat = fifths < 0 || (fifths == 0 && [3, 10].contains(attack.key % 12))
        func cost(_ pitch: ScoreWrittenPitch) -> Int {
            let alteration = Int(pitch.alter)
            let difference = alteration - Int(signature?.alteration(forStep: pitch.step) ?? 0)
            if difference == 0 { return 0 }
            if leadingTone && difference == 1 { return 1 }
            return 2 + 4 * abs(difference) + 2 * abs(alteration) + ((alteration < 0) == flat ? 0 : 1)
        }
        let ranked = options.sorted { cost($0) < cost($1) }
        return (ranked[0], ranked.dropFirst().first { abs($0.alter) < 2 })
    }
}
