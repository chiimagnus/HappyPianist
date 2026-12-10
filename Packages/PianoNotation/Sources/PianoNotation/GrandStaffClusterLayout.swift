/// Only explicitly marked cluster members in one written chord and staff
/// share a body. A change of appearance or an ordinary note starts a new run.
enum GrandStaffClusterLayout {
    static func resolving(_ items: [GrandStaffNotationItem]) -> [GrandStaffNotationItem] {
        guard items.contains(where: { $0.noteheadInk?.isCluster == true }) else { return items }
        var result = items
        for indices in Dictionary(grouping: items.indices, by: { items[$0].staffNumber }).values {
            let ordered = indices.sorted {
                let lhs = items[$0], rhs = items[$1]
                if lhs.staffStep != rhs.staffStep { return lhs.staffStep < rhs.staffStep }
                return lhs.occurrenceID < rhs.occurrenceID
            }
            var run: [Int] = []
            func finish() {
                guard let first = run.first, let last = run.last,
                      case let .cluster(filled, _)? = items[first].noteheadInk else { return }
                let span = GrandStaffNoteheadInk.ClusterSpan(
                    ownerID: items[first].occurrenceID,
                    minimumStaffStep: items[first].staffStep,
                    maximumStaffStep: items[last].staffStep
                )
                for index in run {
                    result[index].noteheadInk = .cluster(filled: filled, span: span)
                }
                run.removeAll(keepingCapacity: true)
            }
            for index in ordered {
                guard items[index].noteheadInk?.isCluster == true else {
                    finish()
                    continue
                }
                if let previous = run.last, !compatible(items[previous], items[index]) {
                    finish()
                }
                run.append(index)
            }
            finish()
        }
        return result
    }

    private static func compatible(_ lhs: GrandStaffNotationItem, _ rhs: GrandStaffNotationItem) -> Bool {
        lhs.noteheadInk == rhs.noteheadInk && lhs.voice == rhs.voice &&
            lhs.noteSize == rhs.noteSize && lhs.noteheadARGB == rhs.noteheadARGB &&
            lhs.noteheadParenthesized == rhs.noteheadParenthesized
    }
}

private extension GrandStaffNoteheadInk {
    var isCluster: Bool {
        if case .cluster = self { return true }
        return false
    }
}
