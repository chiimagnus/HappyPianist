extension MIDIPianoVoices {
    struct Placement {
        let staff: Staff
        let evidence: StaffEvidence
    }

    private static func separatedStreams(_ attacks: [Attack]) throws -> [StreamID: Staff] {
        var registers: [StreamID: [Int]] = [:]
        for attack in attacks {
            try Task.checkCancellation()
            registers[attack.stream, default: []].append(attack.key)
        }
        guard registers.count > 1 else { return [:] }
        var ranges: [(id: StreamID, low: Int, center: Int, high: Int)] = []
        for (id, pitches) in registers where pitches.count >= 4 {
            let keys = try pitches.sorted { left, right in
                try Task.checkCancellation()
                return left < right
            }
            ranges.append((id, keys[keys.count / 4], keys[keys.count / 2], keys[3 * keys.count / 4]))
        }
        try ranges.sort {
            try Task.checkCancellation()
            return $0.center < $1.center
        }
        var lowFrom = [Int](repeating: Int.max, count: ranges.count)
        var low = Int.max
        for index in ranges.indices.reversed() {
            try Task.checkCancellation()
            low = min(ranges[index].low, low)
            lowFrom[index] = low
        }
        var firstSplit = ranges.startIndex
        var lastSplit = ranges.endIndex
        var bestGap = 11
        var high = Int.min
        for index in ranges.indices.dropFirst() {
            try Task.checkCancellation()
            high = max(high, ranges[index - 1].high)
            let gap = ranges[index].center - ranges[index - 1].center
            guard gap >= 12, high < lowFrom[index], gap >= bestGap else { continue }
            if gap > bestGap {
                firstSplit = index
                bestGap = gap
            }
            lastSplit = index
        }
        var result: [StreamID: Staff] = [:]
        for item in ranges[..<firstSplit] { result[item.id] = .lower }
        for item in ranges[lastSplit...] { result[item.id] = .upper }
        return result
    }

    private static func label(_ names: Set<String>) throws -> Staff? {
        var result: Staff?
        for name in names {
            try Task.checkCancellation()
            let staff: Staff
            switch name {
            case "upper staff", "treble staff", "上谱表": staff = .upper
            case "lower staff", "bass staff", "下谱表": staff = .lower
            default: continue
            }
            if let result, result != staff { return nil }
            result = staff
        }
        return result
    }

    static func place(_ attacks: [Attack], order: [Int], timeline: MIDIPianoTimeline,
                      configuration: Configuration) throws -> [Placement] {
        let separated = try separatedStreams(attacks)
        let labels = try timeline.trackNames.compactMapValues(label)
        var placements = [Placement](repeating: .init(staff: .upper, evidence: .context), count: attacks.count)
        var upper = 69
        var lower = 48
        var cursor = 0
        while cursor < order.count {
            try Task.checkCancellation()
            let start = cursor
            let onset = attacks[order[start]].start
            var free: [Int] = []
            var assignedUpper: [Int] = []
            var assignedLower: [Int] = []
            while cursor < order.count, attacks[order[cursor]].start == onset {
                try Task.checkCancellation()
                let index = order[cursor]
                let attack = attacks[index]
                if let staff = attack.correction?.staff ?? configuration.staves[attack.stream] {
                    placements[index] = .init(staff: staff, evidence: .confirmed)
                } else if let staff = labels[attack.stream] {
                    placements[index] = .init(staff: staff, evidence: .staffLabel)
                } else if let staff = separated[attack.stream] {
                    placements[index] = .init(staff: staff, evidence: .separatedStreams)
                } else {
                    free.append(index)
                    cursor += 1
                    continue
                }
                if placements[index].staff == .upper { assignedUpper.append(attack.key) }
                else { assignedLower.append(attack.key) }
                cursor += 1
            }
            func updatedCenter(_ center: Int, _ pitches: [Int]) throws -> Int {
                guard !pitches.isEmpty else { return center }
                let sorted = try pitches.sorted {
                    try Task.checkCancellation()
                    return $0 > $1
                }
                return (center + sorted[sorted.count / 2]) / 2
            }
            let contextualUpper = max(60, try updatedCenter(upper, assignedUpper))
            let contextualLower = min(59, try updatedCenter(lower, assignedLower))
            if free.contains(where: { attacks[$0].correction?.voice != nil }) {
                try free.sort {
                    try Task.checkCancellation()
                    return attacks[$0].key > attacks[$1].key
                }
            }
            var best = 0
            var bestCost = 0
            var cost = 0
            for (position, index) in free.enumerated() {
                try Task.checkCancellation()
                let pitch = attacks[index].key
                cost += abs(pitch - contextualUpper) - abs(pitch - contextualLower)
                let split = position + 1
                let penalty = split == free.count ? 0 : max(0, 7 - (pitch - attacks[free[split]].key)) * 2
                if cost + penalty < bestCost || (cost + penalty == bestCost && pitch >= 60) {
                    best = split
                    bestCost = cost + penalty
                }
            }
            for index in free.prefix(best) { assignedUpper.append(attacks[index].key) }
            for index in free.dropFirst(best) {
                placements[index] = .init(staff: .lower, evidence: .context)
                assignedLower.append(attacks[index].key)
            }
            upper = max(60, try updatedCenter(upper, assignedUpper))
            lower = min(59, try updatedCenter(lower, assignedLower))
        }
        return placements
    }
}
