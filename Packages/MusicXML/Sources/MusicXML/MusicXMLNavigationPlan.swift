import Foundation

/// Resolves playback navigation against written measure boundaries, before
/// materializing any visits. No navigation is inferred from a glyph alone.
struct MusicXMLNavigationPlan {
    enum Action: Equatable {
        case advance
        case jump(destination: Int, isReturn: Bool)
        case finish
        case failure(String)
    }

    struct State {
        var visits: [Int: Int] = [:]
        var returned = false
        var jumps = 0
    }

    private enum Kind {
        case dacapo
        case dalsegno(String)
        case tocoda(String)
        case fine(String)
    }

    private struct Instruction {
        let id: Int
        let kind: Kind
        let passes: [Int]?
        let isInterior: Bool
    }

    private var before: [Int: [Instruction]] = [:]
    private var after: [Int: [Instruction]] = [:]
    private var segnos: [String: Set<Int>] = [:]
    private var codas: [String: Set<Int>] = [:]
    private var boundaries: [Int: Int] = [:]

    private(set) var impliedRepeatStarts: Set<Int> = []
    private(set) var invalidImpliedRepeat = false

    var hasInstructions: Bool { !before.isEmpty || !after.isEmpty }

    init(score: MusicXMLScore, measures: [MusicXMLMeasure], partID: String,
         includeJumps: Bool, includeRepeats: Bool) {
        let byNumber = Dictionary(measures.enumerated().map { ($0.element.measureNumber, $0.offset) },
                                  uniquingKeysWith: { first, _ in first })
        for (index, span) in measures.enumerated() {
            boundaries[span.startTick] = index
        }
        if let last = measures.last {
            boundaries[last.endTick] = measures.count
        }

        if includeJumps {
            for bar in score.writtenBarlines where bar.sourceMeasureID.partID == partID
                && bar.editorial?.isReference != true {
                if let name = MusicXMLLexical.xmlToken(bar.content.segno) {
                    segnos[name, default: []].insert(bar.tick)
                }
                if let name = MusicXMLLexical.xmlToken(bar.content.coda) {
                    codas[name, default: []].insert(bar.tick)
                }
            }
        }

        var nextID = 0
        for directive in score.soundDirectives where directive.partID == partID {
            if includeRepeats, MusicXMLLexical.yesNo(directive.forwardRepeatToken) == true {
                if let index = boundaries[directive.tick], index < measures.count {
                    impliedRepeatStarts.insert(index)
                } else {
                    invalidImpliedRepeat = true
                }
            }
            guard includeJumps else { continue }
            if let name = MusicXMLLexical.xmlToken(directive.segno) { segnos[name, default: []].insert(directive.tick) }
            if let name = MusicXMLLexical.xmlToken(directive.coda) { codas[name, default: []].insert(directive.tick) }

            var kinds: [Kind] = []
            if MusicXMLLexical.yesNo(directive.dacapo) == true { kinds.append(.dacapo) }
            if let name = MusicXMLLexical.xmlToken(directive.dalsegno) { kinds.append(.dalsegno(name)) }
            if let name = MusicXMLLexical.xmlToken(directive.tocoda) { kinds.append(.tocoda(name)) }
            if let fine = MusicXMLLexical.xmlToken(directive.fineToken) { kinds.append(.fine(fine)) }
            guard !kinds.isEmpty, let owner = byNumber[directive.measureNumber] else { continue }

            // A sound at its own measure's end executes after that measure,
            // even when its tick also equals the next measure's start.
            let atOwnerEnd = directive.tick == measures[owner].endTick
            let index = atOwnerEnd ? owner : boundaries[directive.tick] ?? owner
            let isInterior = !atOwnerEnd && boundaries[directive.tick] == nil
            let atEnd = atOwnerEnd || index == measures.count
            let attachedIndex = min(index, measures.count - 1)
            for kind in kinds {
                let instruction = Instruction(id: nextID, kind: kind, passes: directive.timeOnlyPasses,
                                              isInterior: isInterior)
                nextID += 1
                if atEnd {
                    after[attachedIndex, default: []].append(instruction)
                } else {
                    before[attachedIndex, default: []].append(instruction)
                }
            }
        }
    }

    func action(at index: Int, afterMeasure: Bool, state: inout State) -> Action {
        var selected: Action = .advance
        for instruction in (afterMeasure ? after[index] : before[index]) ?? [] {
            let visit = state.visits[instruction.id, default: 0] + 1
            state.visits[instruction.id] = visit
            let action: Action
            switch instruction.kind {
            case .dacapo:
                guard (instruction.passes ?? [1]).contains(visit) else { continue }
                action = .jump(destination: 0, isReturn: true)
            case let .dalsegno(name):
                guard (instruction.passes ?? [1]).contains(visit) else { continue }
                action = destination(named: name, in: segnos, isReturn: true,
                                     from: index, afterMeasure: afterMeasure)
            case let .tocoda(name):
                guard (instruction.passes ?? [2]).contains(visit) else { continue }
                action = destination(named: name, in: codas, isReturn: false,
                                     from: index, afterMeasure: afterMeasure)
            case let .fine(token):
                guard state.returned, instruction.passes?.contains(visit) != false else { continue }
                action = token == "yes" ? .finish : .failure("structure-expansion-unsupported-fine-duration")
            }
            if instruction.isInterior {
                return .failure("structure-expansion-interior-navigation")
            }
            if selected != .advance, selected != action {
                return .failure("structure-expansion-conflicting-navigation")
            }
            selected = action
        }
        return selected
    }

    private func destination(named name: String, in targets: [String: Set<Int>],
                             isReturn: Bool, from index: Int, afterMeasure: Bool) -> Action {
        guard let ticks = targets[name], ticks.count == 1, let tick = ticks.first else {
            return .failure("structure-expansion-unresolved-navigation-target")
        }
        guard let destination = boundaries[tick] else {
            return .failure("structure-expansion-interior-navigation")
        }
        let boundary = index + (afterMeasure ? 1 : 0)
        guard isReturn ? destination < boundary : destination > boundary else {
            return .failure("structure-expansion-invalid-navigation-direction")
        }
        return .jump(destination: destination, isReturn: isReturn)
    }
}
