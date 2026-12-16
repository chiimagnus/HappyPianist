extension MIDIPianoVoices {
    private struct Lane {
        let end: Int
        var members: [Int]
    }

    static func separate(_ attacks: [Attack], order: [Int], placements: [Placement],
                         rhythm: MIDIPianoRhythm) throws -> [Int?] {
        var reservations: [Int: [Int]] = [:]
        for index in order.reversed() {
            try Task.checkCancellation()
            let attack = attacks[index]
            if let voice = attack.correction?.voice {
                guard (1...128).contains(voice), attack.end != nil else { throw Problem.invalidVoice(attack.id) }
                reservations[voice, default: []].append(attack.start)
            }
        }
        var voices = [Int?](repeating: nil, count: attacks.count)
        var lanes: [Int: Lane] = [:]
        for index in order {
            try Task.checkCancellation()
            let attack = attacks[index]
            guard let end = attack.end else { continue }
            let confirmed = attack.correction?.voice
            if let confirmed { reservations[confirmed]?.removeLast() }
            var best: (voice: Int, cost: Int)?
            var chord: Int?
            for (voice, lane) in lanes {
                if let confirmed, voice != confirmed { continue }
                let first = lane.members[0]
                let prior = attacks[first]
                let sameStaff = lane.members.filter { placements[$0].staff == placements[index].staff }
                if lane.end > attack.start {
                    let compatible = prior.start == attack.start && lane.end == end
                        && !lane.members.contains { attacks[$0].key == attack.key }
                        && rhythm.notes[first].fragments == rhythm.notes[index].fragments
                    if compatible && (confirmed != nil || sameStaff.contains { attacks[$0].stream == attack.stream }) {
                        chord = min(chord ?? voice, voice)
                    } else if confirmed != nil {
                        throw Problem.voiceConflict(prior.id, attack.id)
                    }
                    continue
                }
                guard (reservations[voice]?.last ?? Int.max) >= end,
                      let distance = sameStaff.map({
                          let member = attacks[$0]
                          return abs(member.key - attack.key) + (member.stream == attack.stream ? 0 : 6)
                      }).min() else { continue }
                let gap = min(12, (attack.start - lane.end) / (MIDIPianoRhythm.ticksPerQuarter / 4))
                let cost = distance + gap
                if let best, (best.cost, best.voice) <= (cost, voice) { continue }
                best = (voice, cost)
            }
            if let chord {
                lanes[chord]?.members.append(index)
                voices[index] = chord
                continue
            }
            guard let voice = confirmed ?? best?.voice ?? (1...128).first(where: {
                lanes[$0] == nil && (reservations[$0]?.last ?? Int.max) >= end
            }) else { throw Problem.voiceLimit(attack.id) }
            lanes[voice] = Lane(end: end, members: [index])
            voices[index] = voice
        }
        return voices
    }
}
