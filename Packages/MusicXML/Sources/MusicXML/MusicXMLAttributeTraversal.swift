import MusicCore

/// Persistent attributes follow the written position, not the previously played
/// measure. The performed stream may need to reassert inherited source values
/// when it enters a non-contiguous measure; the original score is unchanged.
enum MusicXMLAttributeTraversal {
    static func append<Event: Equatable>(
        source: [Event],
        output: inout [Event],
        partIDs: [String],
        sourceRange: Range<Int>,
        outputTick: Int,
        discontinuous: Bool,
        tick: KeyPath<Event, Int>,
        scope: KeyPath<Event, ScoreEventScope>,
        staff: (Event) -> Int?,
        retime: (Event, Int) -> Event
    ) {
        func snapshot(_ events: [Event], partID: String, at boundary: Int) -> [Int?: Event] {
            var latest: [Int?: Event] = [:]
            for event in events where event[keyPath: scope].partID == partID
                && event[keyPath: tick] <= boundary {
                let key = staff(event)
                if let previous = latest[key], previous[keyPath: tick] > event[keyPath: tick] {
                    continue
                }
                latest[key] = event
            }
            if let global = latest[nil] {
                latest = latest.filter { key, event in
                    key == nil || event[keyPath: tick] >= global[keyPath: tick]
                }
            }
            return latest
        }

        func matches(_ expected: Event, _ actual: Event?) -> Bool {
            actual.map { retime($0, 0) == retime(expected, 0) } ?? false
        }

        let selectedParts = Set(partIDs)
        let sourceTick = sourceRange.lowerBound
        let local = source.filter {
            selectedParts.contains($0[keyPath: scope].partID) && sourceRange.contains($0[keyPath: tick])
        }
        if discontinuous {
            for partID in partIDs {
                let desired = snapshot(source, partID: partID, at: sourceTick)
                // Exact boundary declarations will be copied by the caller. Include
                // them in the comparison so no synthetic duplicate is emitted.
                let explicit = local.filter {
                    $0[keyPath: scope].partID == partID && $0[keyPath: tick] == sourceTick
                }.map { retime($0, outputTick) }
                var current = snapshot(output + explicit, partID: partID, at: outputTick)

                if let global = desired[nil] {
                    // Reasserting a part-wide value also clears stale staff
                    // overrides inherited from the abandoned traversal.
                    let staleOverride = current.contains { key, _ in key != nil && desired[key] == nil }
                    if !matches(global, current[nil]) || staleOverride {
                        let restored = retime(global, outputTick)
                        output.append(restored)
                        current = current.filter { key, event in
                            key != nil && event[keyPath: tick] == outputTick
                        }
                        current[nil] = restored
                    }
                }

                for key in desired.keys.compactMap({ $0 }).sorted() {
                    guard let expected = desired[key] else { continue }
                    let actual = current[key] ?? current[nil]
                    if !matches(expected, actual) {
                        output.append(retime(expected, outputTick))
                    }
                }
            }
        }
        output += local.map { retime($0, outputTick + ($0[keyPath: tick] - sourceTick)) }
    }
}
