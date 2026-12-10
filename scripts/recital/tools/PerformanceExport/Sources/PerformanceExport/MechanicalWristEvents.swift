import Foundation

struct MechanicalWristConstraints: Decodable {
    struct Event: Decodable, Hashable {
        let kind: String
        let occurrenceID: String
    }
    struct Contact: Decodable {
        let id: String
        let midi: Int
        let finger: Int
        let depth: Double
    }
    struct Sample: Decodable {
        let time: Double
        let events: [Event]
        let occupiedIDs: [String]
        let contactIDs: [String]
        let position: [Double]
        let rotation: [Double]
        let fingerParameters: [Double]
        let contacts: [Contact]
    }
    struct Track: Decodable {
        let hand: String
        let samples: [Sample]
    }
    let schemaVersion: Int
    let evidenceKind: String
    let motionContract: WristMotionContract
    let performanceSource: WristConstraints.PerformanceSource
    let sourceReportSHA256: String
    let hashes: [String: String]
    let inputPaths: [String: String]
    let tracks: [Track]
}

/// Independent native recheck of the browser's actual, per-note event witnesses.
enum MechanicalWristEvents {
    static let kinds = ["attack-start", "attack-end", "release-start", "release-end"]
    static let requiredSources = [
        "src/scene/motion.ts", "src/scene/handContact.ts", "src/scene/handSelfContact.ts", "src/scene/handSurfaces.ts", "src/scene/expression.ts",
        "src/scene/pianoCollision.ts", "tools/r1-assets/review-motion.ts",
        "tools/r1-assets/hand-frame-review.ts", "tools/r1-assets/piano-surface-review.ts",
        "tools/r1-assets/glb-for-review.ts"
    ]
    static let assetPaths = ["public/assets/r1/performer.glb", "public/assets/r1/performer-rig.json",
                             "public/assets/r1/piano.glb", "public/assets/r1/piano-geometry.json"]
    private struct Expected {
        let events: Set<MechanicalWristConstraints.Event>
        let occupiedIDs: Set<String>
        let contactIDs: Set<String>
    }

    static func validate(_ geometry: MechanicalWristConstraints, notes: [ExportNote]) throws -> Int {
        guard geometry.schemaVersion == 4, geometry.motionContract == .mechanical,
              geometry.evidenceKind == "endpoints",
              geometry.tracks.count == 2, Set(geometry.tracks.map(\.hand)) == Set(["left", "right"]),
              !notes.isEmpty, Set(notes.map(\.id)).count == notes.count,
              notes.allSatisfy({ $0.id == $0.occurrenceID && ["left", "right"].contains($0.hand)
                  && $0.hasExplicitMechanicalGates && $0.validMechanicalGates
                  && $0.finger.map({ (1...5).contains($0) }) == true && (21...108).contains($0.midi) }) else {
            throw failure("Schema 4 requires complete paired tracks, explicit positive gates and resolved fingers")
        }
        let notesByID = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        var resources: [String: [ExportNote]] = [:]
        for note in notes {
            resources["key:\(note.midi)", default: []].append(note)
            resources["finger:\(note.hand):\(note.finger!)", default: []].append(note)
        }
        for (resource, members) in resources {
            let ordered = members.sorted { $0.mechanicalStart != $1.mechanicalStart
                ? $0.mechanicalStart < $1.mechanicalStart : $0.id < $1.id }
            for (before, after) in zip(ordered, ordered.dropFirst()) {
                guard before.mechanicalEnd <= after.mechanicalStart else {
                    throw failure("Mechanical finger/key occupancy overlaps")
                }
                if resource.hasPrefix("finger:"), before.mechanicalEnd == after.mechanicalStart, before.midi != after.midi {
                    throw failure("A finger cannot relocate to another key in zero time")
                }
            }
        }
        var sampleCount = 0
        for track in geometry.tracks {
            let own = notes.filter { $0.hand == track.hand }
            var events: [Double: [MechanicalWristConstraints.Event]] = [:]
            for note in own {
                for (kind, time) in zip(kinds, [note.attackStart!, note.time, note.release, note.releaseEnd!]) {
                    events[time, default: []].append(.init(kind: kind, occurrenceID: note.id))
                }
            }
            if events.isEmpty { events[0] = [] }
            var expected: [Double: Expected] = [:], occupied = Set<String>()
            for time in events.keys.sorted() {
                let eventSet = Set(events[time]!)
                let releasing = Set(eventSet.filter { $0.kind == "release-end" }.map(\.occurrenceID))
                occupied.subtract(releasing)
                occupied.formUnion(eventSet.filter { $0.kind == "attack-start" }.map(\.occurrenceID))
                guard occupied.count <= 5 else { throw failure("Mechanical occupancy exceeds five fingers") }
                expected[time] = .init(events: eventSet, occupiedIDs: occupied, contactIDs: occupied.union(releasing))
            }
            guard track.samples.count == expected.count else {
                throw failure("Mechanical tracks must include every independent attack and release event")
            }
            var previousTime = -Double.infinity
            for sample in track.samples {
                guard sample.time.isFinite, sample.time > previousTime, let event = expected[sample.time],
                      sample.events.allSatisfy({ kinds.contains($0.kind) }),
                      Set(sample.events).count == sample.events.count, Set(sample.events) == event.events,
                      exactIDs(sample.occupiedIDs, event.occupiedIDs), exactIDs(sample.contactIDs, event.contactIDs),
                      vector(sample.position, count: 3), quaternion(sample.rotation),
                      vector(sample.fingerParameters, count: 25),
                      sample.contacts.count == event.contactIDs.count,
                      exactIDs(sample.contacts.map(\.id), event.contactIDs) else {
                    throw failure("Invalid, incomplete or mismatched mechanical event geometry")
                }
                var fingers: [Int: [MechanicalWristConstraints.Contact]] = [:]
                for contact in sample.contacts {
                    let note = notesByID[contact.id]!
                    guard contact.midi == note.midi, contact.finger == note.finger,
                          contact.depth.isFinite, (0...1).contains(contact.depth),
                          abs(contact.depth - depth(note, at: sample.time)) <= 1e-8 else {
                        throw failure("Mechanical contact MIDI/finger/depth differs from the exact key gate")
                    }
                    fingers[contact.finger, default: []].append(contact)
                }
                for members in fingers.values where members.count > 1 {
                    guard members.count == 2, Set(members.map(\.midi)).count == 1,
                          members.allSatisfy({ depth(notesByID[$0.id]!, at: sample.time) == 0 }),
                          members.filter({ event.events.contains(.init(kind: "release-end", occurrenceID: $0.id)) }).count == 1,
                          members.filter({ event.events.contains(.init(kind: "attack-start", occurrenceID: $0.id)) }).count == 1 else {
                        throw failure("Only a same-finger same-key zero-depth boundary may share a geometric witness")
                    }
                }
                previousTime = sample.time
                sampleCount += 1
            }
            for (before, after) in zip(track.samples, track.samples.dropFirst()) {
                try validateSegment(before, after, hand: track.hand, contract: geometry.motionContract)
            }
        }
        return sampleCount
    }

    private static func validateSegment(_ before: MechanicalWristConstraints.Sample,
                                        _ after: MechanicalWristConstraints.Sample,
                                        hand: String, contract: WristMotionContract) throws {
        let delta = zip(before.position, after.position).map { $1 - $0 }
        let distance = sqrt(delta.reduce(0) { $0 + $1 * $1 })
        let lift = before.occupiedIDs.isEmpty ? min(0.028, 0.15 * distance) : 0
        let linear = hypot(hypot(delta[0], delta[2]), abs(delta[1]) + Double.pi * lift)
        let angular = angularTravel(before.rotation, after.rotation)
        var fingers = 0.0
        for index in 0..<5 {
            let offset = index * 5
            let first = Array(before.fingerParameters[offset..<offset + 5])
            let last = Array(after.fingerParameters[offset..<offset + 5])
            fingers = max(fingers, fingerBounds(number: index + 1, left: hand == "left", first, last).max()!)
        }
        let scale = contract.quinticPeakFactor * contract.maximumPlaybackRate / (after.time - before.time)
        guard linear.isFinite, angular.isFinite, fingers.isFinite,
              linear * scale <= contract.maximumLinearMetersPerSecond + 1e-8,
              angular * scale <= contract.maximumAngularRadiansPerSecond + 1e-8,
              fingers * scale <= contract.maximumFingerAngularRadiansPerSecond! + 1e-8 else {
            throw failure("Measured mechanical event segment exceeds wrist/finger wall-speed limits: \(hand) \(before.time)–\(after.time)")
        }
    }

    private static func exactIDs(_ ids: [String], _ expected: Set<String>) -> Bool {
        ids.count == expected.count && Set(ids) == expected
    }
    private static func vector(_ values: [Double], count: Int) -> Bool {
        values.count == count && values.allSatisfy(\.isFinite)
    }
    private static func quaternion(_ values: [Double]) -> Bool {
        vector(values, count: 4) && abs(values.reduce(0) { $0 + $1 * $1 } - 1) <= 1e-5
    }
    private static func depth(_ note: ExportNote, at time: Double) -> Double {
        if time < note.attackStart! || time >= note.releaseEnd! { return 0 }
        func smooth(_ value: Double) -> Double { value * value * value * (value * (value * 6 - 15) + 10) }
        if time < note.time { return smooth((time - note.attackStart!) / (note.time - note.attackStart!)) }
        if time <= note.release { return 1 }
        return 1 - smooth((time - note.release) / (note.releaseEnd! - note.release))
    }

    // Mirrors actual Three interpolation, including nlerp and tolerated non-unit inputs.
    private static func angularTravel(_ first: [Double], _ last: [Double]) -> Double {
        let a = first.reduce(0) { $0 + $1 * $1 }, b = last.reduce(0) { $0 + $1 * $1 }
        let dot = abs(zip(first, last).reduce(0) { $0 + $1.0 * $1.1 })
        let f = first.map { $0 / sqrt(a) }, t = last.map { $0 / sqrt(b) }
        let dx = -f[0] * t[3] + f[3] * t[0] - f[1] * t[2] + f[2] * t[1]
        let dy = -f[1] * t[3] + f[3] * t[1] - f[2] * t[0] + f[0] * t[2]
        let dz = -f[2] * t[3] + f[3] * t[2] - f[0] * t[1] + f[1] * t[0]
        let dw = f[3] * t[3] + f[0] * t[0] + f[1] * t[1] + f[2] * t[2]
        let angle = 2 * atan2(hypot(hypot(dx, dy), dz), abs(dw))
        if dot >= 0.9995 {
            let d = a + b - 2 * dot
            let u = d > 0 ? max(0, min(1, (a - dot) / d)) : 0
            let minimum = a * pow(1 - u, 2) + 2 * dot * u * (1 - u) + b * u * u
            return 2 * sqrt(a * b) * sin(angle / 2) / minimum
        }
        let theta = acos(dot), sine = sin(theta)
        let c = (b + dot * dot * (a - 2)) / (sine * sine)
        let cross = dot * (1 - a) / sine
        let uAngle = (atan2(2 * cross, a - c) + Double.pi) / 2
        var minimum = min(a, b)
        if uAngle <= theta { minimum = min(minimum, (a + c - hypot(a - c, 2 * cross)) / 2) }
        return 2 * theta * sqrt(a * b) * sin(angle / 2) / (sine * minimum)
    }

    // The actual Rz·Ry·Rx angular derivative, split at thumb abduction-clamp transitions.
    private static func fingerBounds(number: Int, left: Bool, _ first: [Double], _ last: [Double]) -> [Double] {
        let dc = last[0] - first[0], dz = last[1] - first[1], db = last[2] - first[2]
        guard dc.isFinite, dz.isFinite, db.isFinite, (dc * dc + dz * dz + db * db).isFinite else {
            return [.infinity, .infinity, .infinity]
        }
        var cuts = [0.0, 1.0]
        func limits(_ u: Double) -> (low: Double, high: Double, lowSlope: Double, highSlope: Double) {
            let b = first[2] + db * u, sign = left ? -1.0 : 1.0
            let opening = 0.5 - 0.5 * max(0, sign * b), slope = sign * b > 0 ? -0.5 * sign * db : 0
            return (left ? -opening : -0.4, left ? 0.4 : opening, left ? -slope : 0, left ? 0 : slope)
        }
        if number == 1, db != 0 {
            let zero = -first[2] / db
            if zero > 0, zero < 1 { cuts.append(zero) }
        }
        cuts.sort()
        if number == 1 {
            let initialCuts = cuts
            for (begin, end) in zip(initialCuts, initialCuts.dropFirst()) {
                let middle = (begin + end) / 2, value = limits(middle)
                for (limit, slope) in [(value.low, value.lowSlope), (value.high, value.highSlope)] where dz != slope {
                    let crossing = (limit - slope * middle - first[1]) / (dz - slope)
                    if crossing > begin + 1e-12, crossing < end - 1e-12 { cuts.append(crossing) }
                }
            }
        }
        cuts = Array(Set(cuts)).sorted()
        var maximum = 0.0
        for (begin, end) in zip(cuts, cuts.dropFirst()) {
            let middle = (begin + end) / 2, value = limits(middle), z = first[1] + dz * middle
            let da = number != 1 ? dz : z < value.low ? value.lowSlope : z > value.high ? value.highSlope : dz
            let low = min(first[2] + db * begin, first[2] + db * end)
            let high = max(first[2] + db * begin, first[2] + db * end)
            var sines = [sin(low), sin(high)]
            for (extremum, sine) in [(Double.pi / 2, 1.0), (-Double.pi / 2, -1.0)] {
                let k = ceil((low - extremum) / (2 * Double.pi))
                if extremum + 2 * Double.pi * k <= high { sines.append(sine) }
            }
            let squared = da * da + db * db + dc * dc, coupling = 2 * da * dc
            guard squared.isFinite, coupling.isFinite else { return [.infinity, .infinity, .infinity] }
            for sine in sines {
                maximum = max(maximum, sqrt(max(0, squared - coupling * sine)))
            }
        }
        return [maximum, abs(last[3] - first[3]), abs(last[4] - first[4])]
    }

    static func run(sourceURL: URL, performanceURL: URL, wristURL: URL, outputURL: URL?,
                    sourceBytes: Data, performanceBytes: Data, wristBytes: Data, keyboardBytes: Data,
                    policy: String) async throws {
        let geometry = try JSONDecoder().decode(MechanicalWristConstraints.self, from: wristBytes)
        guard geometry.schemaVersion == 4, geometry.motionContract == .mechanical,
              geometry.performanceSource.sha256 == PerformancePreparation.hash(performanceBytes),
              geometry.evidenceKind == "endpoints", geometry.sourceReportSHA256.count == 64,
              geometry.performanceSource.path.hasPrefix("/"),
              geometry.inputPaths.values.allSatisfy({ $0.hasPrefix("/") }),
              geometry.hashes.values.contains(geometry.performanceSource.sha256),
              geometry.hashes["public/assets/r1/recital-motion.json"] == nil,
              Set(geometry.inputPaths.keys) == Set(geometry.hashes.keys),
              (requiredSources + assetPaths).allSatisfy({ geometry.hashes[$0] != nil }) else {
            throw failure("Schema 4 evidence must identify the exact performance, solver and assets")
        }
        var snapshots: [URL: Data] = [:]
        for (url, bytes) in [(sourceURL, sourceBytes), (performanceURL, performanceBytes),
                             (wristURL, wristBytes), (exportKeyboardGeometryURL, keyboardBytes)] { snapshots[url] = bytes }
        for relative in geometry.hashes.keys.sorted() {
            let protected = (requiredSources + assetPaths).contains(relative)
            if protected, geometry.inputPaths[relative] == geometry.performanceSource.path {
                throw failure("Performance identity must not replace a captured solver or asset identity")
            }
            // Original paths are provenance only, including /tmp aliases and copied reports.
            if !protected, geometry.hashes[relative] == geometry.performanceSource.sha256 { continue }
            guard !relative.hasPrefix("/"), !relative.split(separator: "/").contains("..") else {
                throw failure("Captured source identity must stay within the current checkout")
            }
            let url = exportRecitalToolRoot.appendingPathComponent(relative).resolvingSymlinksInPath()
            guard url.path.hasPrefix(exportRecitalToolRoot.resolvingSymlinksInPath().path + "/") else {
                throw failure("Captured source identity escapes the current checkout")
            }
            let bytes = try Data(contentsOf: url)
            guard geometry.hashes[relative] == PerformancePreparation.hash(bytes) else {
                throw failure("Stale mechanical event source or asset: \(relative)")
            }
            snapshots[url] = bytes
        }
        let production = exportRecitalToolRoot.appendingPathComponent("src/data/satie-gymnopedie-1.json")
        guard outputURL.map({ output in (Array(snapshots.keys) + [production]).allSatisfy({ !PerformancePreparation.sameFile(output, $0) }) }) ?? true else {
            throw failure("Output must not replace the source, frozen performance, evidence, assets or production performance")
        }
        let prepared = try await PerformancePreparation.prepare(sourceURL: sourceURL, sourceBytes: sourceBytes,
            inputBytes: performanceBytes, keyboardBytes: keyboardBytes, policy: policy)
        guard prepared.piece.notes.allSatisfy({
            abs($0.release - ($0.nativeRelease + prepared.piece.leadInSeconds)) <= 1e-8
        }) else {
            throw failure("Schema 4 requires the unique native plan release; exporter-only physical shortening cannot be promoted")
        }
        guard prepared.valid, zip(prepared.measuredNotes, prepared.piece.notes).allSatisfy({ before, after in
            before.id == after.id && before.hand == after.hand && before.finger == after.finger
                && before.time == after.time && before.release == after.release
                && before.attackStart == after.attackStart && before.releaseEnd == after.releaseEnd
        }) else {
            throw failure("Measured mechanical hand/finger/gates changed during native reconstruction; remeasure the candidate")
        }
        let count = try validate(geometry, notes: prepared.piece.notes)
        guard try snapshots.allSatisfy({ try Data(contentsOf: $0.key) == $0.value }) else {
            throw failure("An input changed during mechanical event export; no output written")
        }
        guard let outputURL else {
            print("Mechanical fixed point verified: \(prepared.piece.notes.count) notes, \(count) independent event witnesses; no output written. Full actual motion and performance acceptance remain required.")
            return
        }
        var result = prepared.piece
        result.source.releaseInitialization = nil
        result.source.transferGeometry = .init(file: wristURL.lastPathComponent,
            sha256: PerformancePreparation.hash(wristBytes), sourceReportSHA256: geometry.sourceReportSHA256,
            baselineScoreSHA256: geometry.performanceSource.sha256,
            performerSHA256: geometry.hashes["public/assets/r1/performer.glb"]!,
            evidenceKind: geometry.evidenceKind, motionContract: geometry.motionContract,
            mechanicalEventCount: count)
        result.source.motionEvidenceInvalidation = .init(
            reason: "Independent per-note events and native musical/fingering facts are consistent; the output bytes require a fresh full actual-surface clip and performance review.",
            previousTransferSHA256: PerformancePreparation.hash(wristBytes), requiresFreshWristAndClip: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(result).write(to: outputURL, options: .atomic)
        print("Exported \(result.notes.count) notes with \(count) independent mechanical event witnesses; fresh matching full motion acceptance required.")
    }

    private static func failure(_ message: String) -> NSError { PerformancePreparation.failure(message) }
}
