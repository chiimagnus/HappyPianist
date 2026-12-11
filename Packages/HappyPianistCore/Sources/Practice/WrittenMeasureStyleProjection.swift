import MusicCore
import MusicXML

/// Resolves start/stop declarations in written order before mapping each
/// interval onto actual measure visits. A repeat or jump cannot leak state.
enum WrittenMeasureStyleProjection {
    private struct Active {
        let declaration: MusicXMLWrittenAttribute
        let kind: ScoreMeasureStyleSpan.Kind
        let excludedVoices: Set<String>
        let measureIndex: Int
    }

    static func spans(source: MusicXMLScore, performed: MusicXMLScore,
                      timeline: ScoreAttributeTimeline,
                      displayStaff: (String, Int) -> Int) -> [ScoreMeasureStyleSpan] {
        let measureStyles = source.writtenAttributes.filter { $0.element.name == "measure-style" }
        guard !measureStyles.isEmpty else { return [] }
        let declarations = Dictionary(grouping: measureStyles, by: \.sourceMeasureID)
        let visits = Dictionary(grouping: performed.measures, by: \.sourceMeasureID)
        let notesByPart = Dictionary(grouping: source.notes, by: \.partID)
        var result: [ScoreMeasureStyleSpan] = []
        let measuresByPart = Dictionary(grouping: source.measures, by: \.partID)
        for partID in measuresByPart.keys.sorted() {
            let measures = (measuresByPart[partID] ?? []).sorted {
                $0.sourceMeasureIndex < $1.sourceMeasureIndex
            }
            let partDeclarations = measureStyles.filter { $0.sourceMeasureID.partID == partID }
            guard !partDeclarations.isEmpty else { continue }
            let staves = Set((notesByPart[partID] ?? []).map { $0.staff ?? 1 })
                .union(source.clefEvents.filter { $0.scope.partID == partID }.compactMap { $0.scope.staff })
                .union(partDeclarations.compactMap { $0.element.attributes["number"].flatMap(Int.init) })
                .union(partDeclarations.contains { ($0.declaredStaffCount ?? 0) >= 2 } ? [2] : [])
            for staff in staves.union([1]).sorted() where staff > 0 {
                var active: [String: Active] = [:]
                for (index, measure) in measures.enumerated() {
                    let length = measure.endTick - measure.startTick
                    guard length > 0 else { continue }
                    if let rest = active["multiple-rest"], case let .multipleRest(count, _) = rest.kind,
                       index - rest.measureIndex >= count {
                        active.removeValue(forKey: "multiple-rest")
                    }
                    let events = (declarations[measure.sourceMeasureID] ?? []).filter {
                        guard let number = $0.element.attributes["number"] else {
                            return $0.declaredStaffCount.map { staff <= $0 } ?? true
                        }
                        return Int(number) == staff
                    }.sorted {
                        if $0.offsetTicks != $1.offsetTicks { return $0.offsetTicks < $1.offsetTicks }
                        return $0.sourceOrdinal < $1.sourceOrdinal
                    }
                    func emit(_ style: Active, from start: Int, to end: Int) {
                        guard start < end else { return }
                        for visit in visits[measure.sourceMeasureID] ?? [] {
                            let duration = visit.endTick - visit.startTick
                            let upper = min(end, duration)
                            guard start < upper else { continue }
                            result.append(.init(declarationMeasureID: style.declaration.sourceMeasureID,
                                declarationOrdinal: style.declaration.sourceOrdinal,
                                measure: visit, staff: displayStaff(partID, staff),
                                startTick: visit.startTick + start, endTick: visit.startTick + upper,
                                groupOffset: index - style.measureIndex, kind: style.kind,
                                excludedVoices: style.excludedVoices, attributes: style.declaration.element.attributes,
                                meter: timeline.meter(atTick: measure.startTick + start,
                                                      partID: partID, staffNumber: staff)))
                        }
                    }
                    // Only declarations of the same family delimit that interval.
                    // This prevents an unrelated staff/style change from splitting a symbol.
                    var beginnings = Dictionary(uniqueKeysWithValues: active.keys.map { ($0, 0) })
                    for event in events {
                        guard let element = event.element.children.first else { continue }
                        let offset = min(length, max(0, event.offsetTicks))
                        let name = element.name
                        let stopping = element.attributes["type"] == "stop"
                        let kind = decode(element)
                        guard stopping || kind != nil else { continue }
                        if let previous = active.removeValue(forKey: name) {
                            emit(previous, from: beginnings.removeValue(forKey: name) ?? 0, to: offset)
                        }
                        if let kind, !stopping {
                            let excluded = Set(element.children.filter { $0.name == "except-voice" }
                                .map(\.text))
                            active[name] = Active(declaration: event, kind: kind,
                                                  excludedVoices: excluded, measureIndex: index)
                            beginnings[name] = offset
                        }
                    }
                    for name in active.keys.sorted() {
                        if let style = active[name] {
                            emit(style, from: beginnings[name] ?? 0, to: length)
                        }
                    }
                }
            }
        }
        return result.sorted {
            if $0.startTick != $1.startTick { return $0.startTick < $1.startTick }
            if $0.staff != $1.staff { return $0.staff < $1.staff }
            if $0.measure.partID != $1.measure.partID { return $0.measure.partID < $1.measure.partID }
            return $0.declarationOrdinal < $1.declarationOrdinal
        }
    }

    private static func decode(_ element: MusicXMLWrittenElement) -> ScoreMeasureStyleSpan.Kind? {
        let attributes = element.attributes
        let dots = attributes["use-dots"] == "yes"
        let rhythm = element.children.first(where: { $0.name == "slash-type" })
            .flatMap { ScoreNoteType(rawValue: $0.text) }
            .map { ScoreWrittenRhythm(noteType: $0,
                dotCount: element.children.filter { $0.name == "slash-dot" }.count) }
        if element.name == "multiple-rest" {
            guard let count = Int(element.text), count > 0 else { return nil }
            return .multipleRest(count: count, useSymbols: attributes["use-symbols"] == "yes")
        }
        guard attributes["type"] == "start" else { return nil }
        switch element.name {
        case "measure-repeat", "beat-repeat":
            guard let slashes = Int(attributes["slashes"] ?? "1"), slashes > 0 else { return nil }
            if element.name == "beat-repeat" {
                return .beatRepeat(slashes: slashes, useDots: dots, rhythm: rhythm)
            }
            guard let count = Int(element.text), count > 0 else { return nil }
            return .measureRepeat(count: count, slashes: slashes)
        case "slash":
            return .slash(useStems: attributes["use-stems"] == "yes", useDots: dots, rhythm: rhythm)
        default:
            return nil
        }
    }
}
