/// Written chord analysis. The source declaration retains every original XML token.
public struct MusicXMLHarmony: Equatable, Sendable {
    public enum Arrangement: String, CaseIterable, Sendable { case horizontal, vertical, diagonal }
    public enum AnalysisType: String, CaseIterable, Sendable { case explicit, implied, alternate }
    public enum Kind: String, CaseIterable, Sendable {
        case major, minor, augmented, diminished, dominant
        case majorSeventh = "major-seventh", minorSeventh = "minor-seventh"
        case diminishedSeventh = "diminished-seventh", augmentedSeventh = "augmented-seventh"
        case halfDiminished = "half-diminished", majorMinor = "major-minor"
        case majorSixth = "major-sixth", minorSixth = "minor-sixth"
        case dominantNinth = "dominant-ninth", majorNinth = "major-ninth", minorNinth = "minor-ninth"
        case dominant11th = "dominant-11th", major11th = "major-11th", minor11th = "minor-11th"
        case dominant13th = "dominant-13th", major13th = "major-13th", minor13th = "minor-13th"
        case suspendedSecond = "suspended-second", suspendedFourth = "suspended-fourth"
        case neapolitan = "Neapolitan", italian = "Italian", french = "French", german = "German"
        case pedal, power, tristan = "Tristan", other, none
    }
    public enum Symbol: String, CaseIterable, Sendable {
        case major, minor, augmented, diminished, halfDiminished = "half-diminished"
    }
    public enum DegreeType: String, CaseIterable, Sendable { case add, alter, subtract }
    public enum AlterationLocation: String, Sendable { case left, right }
    public enum Mode: String, Sendable {
        case major, minor, naturalMinor = "natural minor", melodicMinor = "melodic minor", harmonicMinor = "harmonic minor"
    }

    public struct Text: Equatable, Sendable {
        public let text: String
        public let style: MusicXMLStyle
        public init(_ text: String, style: MusicXMLStyle = .init()) { self.text = text; self.style = style }
        init(element: MusicXMLWrittenElement) { self.init(element.text, style: .init(attributes: element.attributes)) }
    }

    public struct Alteration: Equatable, Sendable {
        public let semitones: Double?
        public let location: AlterationLocation?
        public let isPrintObjectVisible: Bool?
        public let style: MusicXMLStyle
        public let hasUnsupportedDeclaration: Bool
        public init(semitones: Double?, location: AlterationLocation? = nil, isPrintObjectVisible: Bool? = nil,
                    style: MusicXMLStyle = .init(), hasUnsupportedDeclaration: Bool = false) {
            self.semitones = semitones; self.location = location
            self.isPrintObjectVisible = isPrintObjectVisible; self.style = style
            self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
        }
        init(element: MusicXMLWrittenElement) {
            let value = MusicXMLLexical.finiteNumber(element.text)
            let location = MusicXMLLexical.xmlToken(element.attributes["location"]).flatMap(AlterationLocation.init(rawValue:))
            let visible = MusicXMLLexical.yesNo(element.attributes["print-object"])
            self.init(semitones: value, location: location, isPrintObjectVisible: visible,
                style: .init(attributes: element.attributes), hasUnsupportedDeclaration:
                    value == nil || (element.attributes["location"] != nil && location == nil)
                    || (element.attributes["print-object"] != nil && visible == nil))
        }
    }

    public struct Pitch: Equatable, Sendable {
        public let step: MusicXMLPitch.Step?
        public let text: String?
        public let style: MusicXMLStyle
        public let alteration: Alteration?
        public var hasUnsupportedDeclaration: Bool { step == nil || alteration?.hasUnsupportedDeclaration == true }
        public init(step: MusicXMLPitch.Step?, text: String? = nil, style: MusicXMLStyle = .init(), alteration: Alteration? = nil) {
            self.step = step; self.text = text; self.style = style; self.alteration = alteration
        }
        init(element: MusicXMLWrittenElement, prefix: String) {
            let step = element.children.first { $0.name == prefix + "-step" }
            self.init(step: step.flatMap { MusicXMLPitch.Step(rawValue: $0.text) },
                text: MusicXMLLexical.xmlToken(step?.attributes["text"]),
                style: .init(attributes: step?.attributes ?? [:]),
                alteration: element.children.first { $0.name == prefix + "-alter" }.map(Alteration.init(element:)))
        }
    }

    public struct Key: Equatable, Sendable {
        public let fifths: Int?
        public let mode: Mode?
        public let isPrintObjectVisible: Bool?
        public let hasUnsupportedDeclaration: Bool
        public init(fifths: Int?, mode: Mode?, isPrintObjectVisible: Bool? = nil, hasUnsupportedDeclaration: Bool = false) {
            self.fifths = fifths; self.mode = mode; self.isPrintObjectVisible = isPrintObjectVisible
            self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
        }
        init(element: MusicXMLWrittenElement) {
            let fifths = MusicXMLLexical.xmlToken(element.children.first { $0.name == "numeral-fifths" }?.text).flatMap(Int.init)
            let mode = element.children.first { $0.name == "numeral-mode" }.flatMap { Mode(rawValue: $0.text) }
            let visible = MusicXMLLexical.yesNo(element.attributes["print-object"])
            self.init(fifths: fifths, mode: mode, isPrintObjectVisible: visible,
                hasUnsupportedDeclaration: fifths == nil || mode == nil
                    || (element.attributes["print-object"] != nil && visible == nil))
        }
    }

    public struct Numeral: Equatable, Sendable {
        public let value: Int?
        public let text: String?
        public let style: MusicXMLStyle
        public let alteration: Alteration?
        public let key: Key?
        public var hasUnsupportedDeclaration: Bool {
            value == nil || alteration?.hasUnsupportedDeclaration == true || key?.hasUnsupportedDeclaration == true
        }
        public init(value: Int?, text: String? = nil, style: MusicXMLStyle = .init(),
                    alteration: Alteration? = nil, key: Key? = nil) {
            self.value = value; self.text = text; self.style = style; self.alteration = alteration; self.key = key
        }
        init(element: MusicXMLWrittenElement) {
            let root = element.children.first { $0.name == "numeral-root" }
            self.init(value: MusicXMLLexical.xmlToken(root?.text).flatMap(Int.init).flatMap { (1...7).contains($0) ? $0 : nil },
                text: MusicXMLLexical.xmlToken(root?.attributes["text"]), style: .init(attributes: root?.attributes ?? [:]),
                alteration: element.children.first { $0.name == "numeral-alter" }.map(Alteration.init(element:)),
                key: element.children.first { $0.name == "numeral-key" }.map(Key.init(element:)))
        }
    }

    public enum Base: Equatable, Sendable {
        case root(Pitch), numeral(Numeral), function(Text)
        var hasUnsupportedDeclaration: Bool {
            switch self { case let .root(value): value.hasUnsupportedDeclaration
            case let .numeral(value): value.hasUnsupportedDeclaration; case .function: false }
        }
    }

    public struct Inversion: Equatable, Sendable {
        public let value: Int?
        public let text: String?
        public let style: MusicXMLStyle
        public init(value: Int?, text: String? = nil, style: MusicXMLStyle = .init()) {
            self.value = value; self.text = text; self.style = style
        }
        init(element: MusicXMLWrittenElement) {
            self.init(value: MusicXMLLexical.xmlToken(element.text).flatMap(Int.init).flatMap { $0 >= 0 ? $0 : nil },
                text: MusicXMLLexical.xmlToken(element.attributes["text"]), style: .init(attributes: element.attributes))
        }
    }

    public struct Bass: Equatable, Sendable {
        public let pitch: Pitch
        public let separator: Text?
        public let arrangement: Arrangement?
        public let hasUnsupportedDeclaration: Bool
        public init(pitch: Pitch, separator: Text? = nil, arrangement: Arrangement? = nil,
                    hasUnsupportedDeclaration: Bool = false) {
            self.pitch = pitch; self.separator = separator; self.arrangement = arrangement
            self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
        }
        init(element: MusicXMLWrittenElement) {
            let arrangement = MusicXMLLexical.xmlToken(element.attributes["arrangement"]).flatMap(Arrangement.init(rawValue:))
            let pitch = Pitch(element: element, prefix: "bass")
            self.init(pitch: pitch,
                separator: element.children.first { $0.name == "bass-separator" }.map(Text.init(element:)),
                arrangement: arrangement, hasUnsupportedDeclaration: pitch.hasUnsupportedDeclaration
                    || (element.attributes["arrangement"] != nil && arrangement == nil))
        }
    }

    public struct Degree: Equatable, Sendable {
        public let value: Int?
        public let valueText: String?
        public let symbol: Symbol?
        public let valueStyle: MusicXMLStyle
        public let alteration: Double?
        public let plusMinus: Bool?
        public let alterationStyle: MusicXMLStyle
        public let type: DegreeType?
        public let typeText: String?
        public let typeStyle: MusicXMLStyle
        public let isPrintObjectVisible: Bool?
        public let hasUnsupportedDeclaration: Bool
        public init(value: Int?, valueText: String? = nil, symbol: Symbol? = nil,
                    valueStyle: MusicXMLStyle = .init(), alteration: Double?, plusMinus: Bool? = nil,
                    alterationStyle: MusicXMLStyle = .init(), type: DegreeType?, typeText: String? = nil,
                    typeStyle: MusicXMLStyle = .init(), isPrintObjectVisible: Bool? = nil,
                    hasUnsupportedDeclaration: Bool = false) {
            self.value = value; self.valueText = valueText; self.symbol = symbol; self.valueStyle = valueStyle
            self.alteration = alteration; self.plusMinus = plusMinus; self.alterationStyle = alterationStyle
            self.type = type; self.typeText = typeText; self.typeStyle = typeStyle
            self.isPrintObjectVisible = isPrintObjectVisible; self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
        }
        init(element: MusicXMLWrittenElement) {
            let value = element.children.first { $0.name == "degree-value" }
            let alteration = element.children.first { $0.name == "degree-alter" }
            let type = element.children.first { $0.name == "degree-type" }
            let number = MusicXMLLexical.xmlToken(value?.text).flatMap(Int.init).flatMap { $0 > 0 ? $0 : nil }
            let symbol = MusicXMLLexical.xmlToken(value?.attributes["symbol"]).flatMap(Symbol.init(rawValue:))
            let semitones = alteration.flatMap { MusicXMLLexical.finiteNumber($0.text) }
            let plusMinus = MusicXMLLexical.yesNo(alteration?.attributes["plus-minus"])
            let role = type.flatMap { DegreeType(rawValue: $0.text) }
            let visible = MusicXMLLexical.yesNo(element.attributes["print-object"])
            self.init(value: number, valueText: MusicXMLLexical.xmlToken(value?.attributes["text"]), symbol: symbol,
                valueStyle: .init(attributes: value?.attributes ?? [:]), alteration: semitones, plusMinus: plusMinus,
                alterationStyle: .init(attributes: alteration?.attributes ?? [:]), type: role,
                typeText: MusicXMLLexical.xmlToken(type?.attributes["text"]), typeStyle: .init(attributes: type?.attributes ?? [:]),
                isPrintObjectVisible: visible, hasUnsupportedDeclaration: number == nil || semitones == nil || role == nil
                    || (value?.attributes["symbol"] != nil && symbol == nil)
                    || (alteration?.attributes["plus-minus"] != nil && plusMinus == nil)
                    || (element.attributes["print-object"] != nil && visible == nil))
        }
    }

    public struct Chord: Equatable, Sendable {
        public let base: Base?
        public let kind: Kind?
        public let kindText: String?
        public let kindStyle: MusicXMLStyle
        public let useSymbols: Bool?
        public let stackDegrees: Bool?
        public let parenthesesDegrees: Bool?
        public let bracketDegrees: Bool?
        public let inversion: Inversion?
        public let bass: Bass?
        public let degrees: [Degree]
        public let hasUnsupportedDeclaration: Bool
        public init(base: Base?, kind: Kind?, kindText: String? = nil, kindStyle: MusicXMLStyle = .init(),
                    useSymbols: Bool? = nil, stackDegrees: Bool? = nil, parenthesesDegrees: Bool? = nil,
                    bracketDegrees: Bool? = nil, inversion: Inversion? = nil, bass: Bass? = nil,
                    degrees: [Degree] = [], hasUnsupportedDeclaration: Bool = false) {
            self.base = base; self.kind = kind; self.kindText = kindText; self.kindStyle = kindStyle
            self.useSymbols = useSymbols; self.stackDegrees = stackDegrees
            self.parenthesesDegrees = parenthesesDegrees; self.bracketDegrees = bracketDegrees
            self.inversion = inversion; self.bass = bass; self.degrees = degrees
            self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
        }
        init(elements: [MusicXMLWrittenElement]) {
            let head = elements.first
            let base: Base?
            switch head?.name {
            case "root": base = head.map { .root(.init(element: $0, prefix: "root")) }
            case "numeral": base = head.map { .numeral(.init(element: $0)) }
            case "function": base = head.map { .function(.init(element: $0)) }
            default: base = nil
            }
            let kindElement = elements.first { $0.name == "kind" }
            let kind = kindElement.flatMap { Kind(rawValue: $0.text) }
            let attributes = kindElement?.attributes ?? [:]
            let symbols = MusicXMLLexical.yesNo(attributes["use-symbols"])
            let stacked = MusicXMLLexical.yesNo(attributes["stack-degrees"])
            let parentheses = MusicXMLLexical.yesNo(attributes["parentheses-degrees"])
            let brackets = MusicXMLLexical.yesNo(attributes["bracket-degrees"])
            let malformedFlags = ["use-symbols", "stack-degrees", "parentheses-degrees", "bracket-degrees"].contains {
                attributes[$0] != nil && MusicXMLLexical.yesNo(attributes[$0]) == nil
            }
            let inversion = elements.first { $0.name == "inversion" }.map(Inversion.init(element:))
            let bass = elements.first { $0.name == "bass" }.map(Bass.init(element:))
            let degrees = elements.filter { $0.name == "degree" }.map(Degree.init(element:))
            self.init(base: base, kind: kind, kindText: MusicXMLLexical.xmlToken(attributes["text"]),
                kindStyle: .init(attributes: attributes), useSymbols: symbols, stackDegrees: stacked,
                parenthesesDegrees: parentheses, bracketDegrees: brackets,
                inversion: inversion, bass: bass, degrees: degrees,
                hasUnsupportedDeclaration: base?.hasUnsupportedDeclaration != false || kind == nil || malformedFlags
                    || (inversion != nil && inversion?.value == nil) || bass?.hasUnsupportedDeclaration == true
                    || degrees.contains(where: \.hasUnsupportedDeclaration)
                    || elements.filter { $0.name == "kind" }.count != 1)
        }
    }

    public let chords: [Chord]
    public let arrangement: Arrangement?
    public let analysisType: AnalysisType?
    public let hasUnsupportedDeclaration: Bool
    public init(chords: [Chord], arrangement: Arrangement? = nil, analysisType: AnalysisType? = nil,
                hasUnsupportedDeclaration: Bool = false) {
        self.chords = chords; self.arrangement = arrangement; self.analysisType = analysisType
        self.hasUnsupportedDeclaration = hasUnsupportedDeclaration
    }

    init(element: MusicXMLWrittenElement) {
        var groups: [[MusicXMLWrittenElement]] = []
        for child in element.children {
            if ["root", "numeral", "function"].contains(child.name) {
                groups.append([child])
            } else if ["kind", "inversion", "bass", "degree"].contains(child.name) {
                if groups.isEmpty { groups.append([]) }
                groups[groups.count - 1].append(child)
            }
        }
        let arrangement = MusicXMLLexical.xmlToken(element.attributes["arrangement"]).flatMap(Arrangement.init(rawValue:))
        let analysisType = MusicXMLLexical.xmlToken(element.attributes["type"]).flatMap(AnalysisType.init(rawValue:))
        let chords = groups.map(Chord.init(elements:))
        self.init(chords: chords, arrangement: arrangement, analysisType: analysisType,
            hasUnsupportedDeclaration: groups.isEmpty || chords.contains(where: \.hasUnsupportedDeclaration)
                || (element.attributes["arrangement"] != nil && arrangement == nil)
                || (element.attributes["type"] != nil && analysisType == nil))
    }
}
