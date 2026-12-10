/// Only compatible explicit cluster declarations in one written chord and
/// staff share a body. Incomplete named assemblies retain their own glyphs.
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
                defer { run.removeAll(keepingCapacity: true) }
                guard let first = run.first, let last = run.last,
                      canShareBody(run.map { items[$0] }) else { return }
                let span = GrandStaffNoteheadInk.ClusterSpan(
                    ownerID: items[first].occurrenceID,
                    minimumStaffStep: items[first].staffStep,
                    maximumStaffStep: items[last].staffStep
                )
                for index in run {
                    switch items[index].noteheadInk {
                    case let .cluster(filled, _): result[index].noteheadInk = .cluster(filled: filled, span: span)
                    case let .namedCluster(name, _): result[index].noteheadInk = .namedCluster(name, span: span)
                    default: break
                    }
                }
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
        guard lhs.voice == rhs.voice && lhs.noteSize == rhs.noteSize &&
              lhs.noteheadARGB == rhs.noteheadARGB && lhs.noteheadParenthesized == rhs.noteheadParenthesized &&
              lhs.noteType == rhs.noteType && lhs.durationTicks == rhs.durationTicks &&
              lhs.dotCount == rhs.dotCount && lhs.isGrace == rhs.isGrace else { return false }
        if case let .namedCluster(left, _)? = lhs.noteheadInk,
           case let .namedCluster(right, _)? = rhs.noteheadInk,
           case let .component(a, leftRole) = left.kind, case let .component(b, rightRole) = right.kind {
            return a == b && leftRole != .top && rightRole != .bottom
        }
        return lhs.noteheadInk == rhs.noteheadInk
    }

    private static func canShareBody(_ items: [GrandStaffNotationItem]) -> Bool {
        guard let first = items.first, let last = items.last, let ink = first.noteheadInk else { return false }
        switch ink {
        case .cluster: return true
        case let .namedCluster(name, _):
            let steps = last.staffStep - first.staffStep
            switch name.kind {
            case .primitive: return true
            case let .fixed(expected): return steps == expected
            case let .component(_, role):
                guard role == .bottom, steps > 2,
                      case let .namedCluster(lastName, _)? = last.noteheadInk,
                      case .component(_, .top) = lastName.kind else { return false }
                return zip(items, items.dropFirst()).allSatisfy { $0.staffStep < $1.staffStep } &&
                    items.dropFirst().dropLast().allSatisfy {
                        guard case let .namedCluster(middle, _)? = $0.noteheadInk,
                              case .component(_, .middle) = middle.kind else { return false }
                        return true
                    }
            }
        default: return false
        }
    }
}
