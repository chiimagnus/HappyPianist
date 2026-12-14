/// One diatonic coordinate system for written notes and traditional key signatures.
struct GrandStaffClefPlacement: Equatable, Sendable {
    let bottomLineDiatonicIndex: Int

    init?(signToken: String?, line: Int?, staffNumber: Int, octaveChange: Int? = nil, lineCount: Int = 5) {
        let reference: (index: Int, defaultLine: Int)
        switch signToken?.uppercased() {
        case "G": reference = (32, 2)
        case "F": reference = (24, 4)
        case "C": reference = (28, 3)
        case "NONE":
            bottomLineDiatonicIndex = 30
            return
        default:
            bottomLineDiatonicIndex = staffNumber >= 2 ? 18 : 30
            return
        }
        let resolvedLine = line.flatMap { (1 ... max(1, lineCount)).contains($0) ? $0 : nil } ?? reference.defaultLine
        guard let index = Int(exactly: Double(reference.index) - Double(resolvedLine - 1) * 2
            + 7 * Double(Self.displayOctaveChange(octaveChange))) else { return nil }
        bottomLineDiatonicIndex = index
    }

    /// Keep imported integer facts intact; only octave shifts within the written piano pitch domain are drawable.
    static func displayOctaveChange(_ value: Int?) -> Int {
        guard let value, (-9...9).contains(value) else { return 0 }
        return value
    }

    static func glyphToken(signToken: String?, octaveChange: Int?) -> GrandStaffGlyphToken? {
        switch (signToken?.uppercased(), displayOctaveChange(octaveChange)) {
        case ("G", -2): .gClef15mb
        case ("G", -1): .gClef8vb
        case ("G", 1): .gClef8va
        case ("G", 2): .gClef15ma
        case ("F", -2): .fClef15mb
        case ("F", -1): .fClef8vb
        case ("F", 1): .fClef8va
        case ("F", 2): .fClef15ma
        case ("C", -1): .cClef8vb
        case ("G", _): .gClef
        case ("F", _): .fClef
        case ("C", _): .cClef
        default: nil
        }
    }

    /// For transpositions without a dedicated SMuFL clef, the numeral belongs to the clef.
    static func supplementalOctaveNumber(signToken: String?, octaveChange: Int?) -> String? {
        let shift = displayOctaveChange(octaveChange)
        guard shift != 0, let token = glyphToken(signToken: signToken, octaveChange: shift),
              token == .gClef || token == .fClef || token == .cClef else { return nil }
        return String(7 * abs(shift) + 1)
    }

    static func defaultLine(signToken: String?) -> Int {
        switch signToken?.uppercased() {
        case "G": 2
        case "F": 4
        default: 3
        }
    }

    func staffStep(step: String, octave: Int) -> Int? {
        let stepIndex = ["C": 0, "D": 1, "E": 2, "F": 3, "G": 4, "A": 5, "B": 6][step.uppercased()] ?? 0
        return Int(exactly: Double(octave) * 7 + Double(stepIndex) - Double(bottomLineDiatonicIndex))
    }

    /// Conventional octave placement by bottom-line pitch class, not staff identity.
    /// Equivalent pitch classes use the same compact arrangement even in rare clefs.
    func traditionalKeySteps(sharps: Bool) -> [Int] {
        switch ((bottomLineDiatonicIndex % 7 + 7) % 7, sharps) {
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
