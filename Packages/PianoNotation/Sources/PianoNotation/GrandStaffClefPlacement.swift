/// One diatonic coordinate system for written notes and traditional key signatures.
struct GrandStaffClefPlacement: Equatable, Sendable {
    let bottomLineDiatonicIndex: Int

    init(signToken: String?, line: Int?, staffNumber: Int) {
        let reference: (index: Int, defaultLine: Int)
        switch signToken?.uppercased() {
        case "G": reference = (32, 2)
        case "F": reference = (24, 4)
        case "C": reference = (28, 3)
        default:
            bottomLineDiatonicIndex = staffNumber >= 2 ? 18 : 30
            return
        }
        let resolvedLine = line.flatMap { (1 ... 5).contains($0) ? $0 : nil } ?? reference.defaultLine
        bottomLineDiatonicIndex = reference.index - (resolvedLine - 1) * 2
    }

    func staffStep(step: String, octave: Int) -> Int {
        let stepIndex = ["C": 0, "D": 1, "E": 2, "F": 3, "G": 4, "A": 5, "B": 6][step.uppercased()] ?? 0
        return octave * 7 + stepIndex - bottomLineDiatonicIndex
    }

    /// Conventional octave placement by bottom-line pitch class, not staff identity.
    /// Equivalent pitch classes use the same compact arrangement even in rare clefs.
    func traditionalKeySteps(sharps: Bool) -> [Int] {
        switch (bottomLineDiatonicIndex % 7, sharps) {
        case (0, true): [3, 0, 4, 1, 5, 2, 6]
        case (0, false): [6, 2, 5, 1, 4, 0, 3]
        case (1, true): [2, 6, 3, 7, 4, 8, 5]
        case (1, false): [5, 8, 4, 7, 3, 6, 2]
        case (2, true): [8, 5, 9, 6, 3, 7, 4]
        case (2, false): [4, 7, 3, 6, 2, 5, 1]
        case (3, true): [7, 4, 8, 5, 2, 6, 3]
        case (3, false): [3, 6, 2, 5, 1, 4, 0]
        case (4, true): [6, 3, 7, 4, 1, 5, 2]
        case (4, false): [2, 5, 1, 4, 0, 3, -1]
        case (5, true): [5, 2, 6, 3, 7, 4, 8]
        case (5, false): [1, 4, 0, 3, 6, 2, 5]
        case (6, true): [4, 1, 5, 2, 6, 3, 7]
        default: [7, 3, 6, 2, 5, 1, 4]
        }
    }
}
