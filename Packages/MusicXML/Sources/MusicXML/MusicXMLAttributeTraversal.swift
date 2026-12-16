
/// Persistent attributes follow the written position, not the previously played
/// measure. The performed stream may need to reassert inherited source values
/// when it enters a non-contiguous measure; the original score is unchanged.
enum MusicXMLAttributeTraversal {
    static func append<Event: Equatable>(
        source: [Event],
        output: inout [Event],
        partIDs: [String],
        sourceRange: (String) -> Range<Int>,
        outputTick: Int,
        discontinuous: Bool,
        tick: KeyPath<Event, Int>,
        scope: KeyPath<Event, MusicXMLScope>,
        staff: (Event) -> Int?,
        persists: (Event) -> Bool = { _ in true },
        includesEvent: ((Event) -> Bool)? = nil,
        sourceAtEntry: ((Event) -> Bool)? = nil,
        restore: ((Event, Int) -> Event)? = nil,
        precedes: ((Event, Event) -> Bool)? = nil,
        clear: ((String, Int) -> Event)? = nil,
        retime: (Event, Int) -> Event
    ) throws {
        func earlier(_ lhs: Event, than rhs: Event) -> Bool {
            precedes?(lhs, rhs) ?? (lhs[keyPath: tick] < rhs[keyPath: tick])
        }

        func snapshot(_ events: [Event], partID: String, at boundary: Int) -> [Int?: Event] {
            var latest: [Int?: Event] = [:]
            for event in events where persists(event) && event[keyPath: scope].partID == partID
                && event[keyPath: tick] <= boundary {
                let key = staff(event)
                if let previous = latest[key], earlier(event, than: previous) {
                    continue
                }
                latest[key] = event
            }
            if let global = latest[nil] {
                latest = latest.filter { key, event in
                    key == nil || !earlier(event, than: global)
                }
            }
            return latest
        }

        func restored(_ event: Event, at tick: Int) -> Event {
            restore?(event, tick) ?? retime(event, tick)
        }

        func matches(_ expected: Event, _ actual: Event?) -> Bool {
            actual.map { restored($0, at: 0) == restored(expected, at: 0) } ?? false
        }

        let selectedParts = Set(partIDs)
        let local = source.filter {
            selectedParts.contains($0[keyPath: scope].partID)
                && (includesEvent?($0) ?? sourceRange($0[keyPath: scope].partID).contains($0[keyPath: tick]))
        }
        if discontinuous {
            for partID in partIDs {
                let sourceTick = sourceRange(partID).lowerBound
                let desired = snapshot(source.filter { sourceAtEntry?($0) ?? true }, partID: partID, at: sourceTick)
                // Exact boundary declarations will be copied by the caller. Include
                // them in the comparison so no synthetic duplicate is emitted.
                let explicit = local.filter {
                    $0[keyPath: scope].partID == partID && $0[keyPath: tick] == sourceTick
                        && (sourceAtEntry?($0) ?? true)
                }.map { retime($0, outputTick) }
                var current = snapshot(output + explicit, partID: partID, at: outputTick)

                if desired[nil] == nil, current.keys.contains(where: { desired[$0] == nil }), let clear {
                    output.append(clear(partID, outputTick))
                    current = snapshot(explicit, partID: partID, at: outputTick)
                }

                if let global = desired[nil] {
                    // Reasserting a part-wide value also clears stale staff
                    // overrides inherited from the abandoned traversal.
                    let staleOverride = current.contains { key, _ in key != nil && desired[key] == nil }
                    if !matches(global, current[nil]) || staleOverride {
                        let restoredEvent = restored(global, at: outputTick)
                        output.append(restoredEvent)
                        current = current.filter { key, event in
                            key != nil && !earlier(event, than: restoredEvent)
                        }
                        current[nil] = restoredEvent
                    }
                }

                for key in desired.keys.compactMap({ $0 }).sorted() {
                    guard let expected = desired[key] else { continue }
                    let actual = current[key] ?? current[nil]
                    if !matches(expected, actual) {
                        output.append(restored(expected, at: outputTick))
                    }
                }
            }
        }
        output += try local.map { retime($0, try MusicXMLTickPosition.retimed($0[keyPath: tick],
            from: sourceRange($0[keyPath: scope].partID).lowerBound, to: outputTick)) }
    }
}
