import Foundation

public struct MusicXMLMeter: Equatable, Sendable {
    public enum Symbol: String, Sendable { case normal, common, cut, singleNumber = "single-number", note, dottedNote = "dotted-note" }
    public enum Separator: String, Sendable { case none, horizontal, diagonal, vertical, adjacent }
    public enum Relation: String, Sendable { case parentheses, bracket, equals, slash, space, hyphen }
    public struct Component: Equatable, Sendable {
        public let beatGroups: [Int]
        public let beatType: Int
        public init(beatGroups: [Int], beatType: Int) { self.beatGroups = beatGroups; self.beatType = beatType }
    }
    public struct Interchangeable: Equatable, Sendable {
        public let components: [Component]
        public let symbol: Symbol?
        public let separator: Separator?
        public let relation: Relation?
        public let symbolToken: String?
        public let separatorToken: String?
        public let relationToken: String?
        public init(components: [Component], symbol: Symbol? = nil, separator: Separator? = nil, relation: Relation? = nil) {
            self.components = components; self.symbol = symbol; self.separator = separator; self.relation = relation
            symbolToken = nil; separatorToken = nil; relationToken = nil
        }
        init(components: [Component], symbolToken: String?, separatorToken: String?, relationToken: String?) {
            self.components = components; self.symbolToken = symbolToken
            self.separatorToken = separatorToken; self.relationToken = relationToken
            symbol = MusicXMLLexical.xmlToken(symbolToken).flatMap(Symbol.init(rawValue:))
            separator = MusicXMLLexical.xmlToken(separatorToken).flatMap(Separator.init(rawValue:))
            relation = relationToken.flatMap(Relation.init(rawValue:))
        }
    }
    public let components: [Component]
    public let symbol: Symbol?
    public let isSenzaMisura: Bool
    public let approximation: String?
    public let separator: Separator?
    public let isPrintObjectVisible: Bool
    public let senzaMisuraText: String?
    public let interchangeable: Interchangeable?
    public let style: MusicXMLStyle
    public let editorial: MusicXMLEditorial?
    public let symbolToken: String?
    public let separatorToken: String?
    public let printObjectToken: String?
    public init(components: [Component], symbol: Symbol? = nil, isSenzaMisura: Bool = false,
                approximation: String? = nil, separator: Separator? = nil, isPrintObjectVisible: Bool = true,
                senzaMisuraText: String? = nil, interchangeable: Interchangeable? = nil,
                style: MusicXMLStyle = .init(), editorial: MusicXMLEditorial? = nil) {
        self.components = components; self.symbol = symbol; self.isSenzaMisura = isSenzaMisura
        self.approximation = approximation; self.separator = separator; self.isPrintObjectVisible = isPrintObjectVisible
        self.senzaMisuraText = senzaMisuraText; self.interchangeable = interchangeable
        self.style = style; self.editorial = editorial; symbolToken = nil; separatorToken = nil; printObjectToken = nil
    }
    init(components: [Component], symbolToken: String?, isSenzaMisura: Bool, approximation: String?,
         separatorToken: String? = nil, printObjectToken: String? = nil, senzaMisuraText: String? = nil,
         interchangeable: Interchangeable? = nil, attributes: [String:String] = [:], editorial: MusicXMLEditorial? = nil) {
        self.components = components; self.symbolToken = symbolToken; self.separatorToken = separatorToken
        self.printObjectToken = printObjectToken; self.isSenzaMisura = isSenzaMisura; self.approximation = approximation
        self.senzaMisuraText = senzaMisuraText; self.interchangeable = interchangeable; self.editorial = editorial
        symbol = MusicXMLLexical.xmlToken(symbolToken).flatMap(Symbol.init(rawValue:))
        separator = MusicXMLLexical.xmlToken(separatorToken).flatMap(Separator.init(rawValue:))
        isPrintObjectVisible = MusicXMLLexical.yesNo(printObjectToken) != false; style = .init(attributes: attributes)
    }
}
public struct MusicXMLTimeSignatureEvent: Equatable, Sendable {
    public let tick: Int
    public let meter: MusicXMLMeter
    public let scope: MusicXMLScope
    public let measureOccurrenceID: MusicXMLMeasureOccurrenceID?
    public let sourceReference: MusicXMLSourceReference?
    public init(tick: Int, meter: MusicXMLMeter, scope: MusicXMLScope,
                measureOccurrenceID: MusicXMLMeasureOccurrenceID? = nil, sourceReference: MusicXMLSourceReference? = nil) {
        self.tick = tick; self.meter = meter; self.scope = scope
        self.measureOccurrenceID = measureOccurrenceID; self.sourceReference = sourceReference
    }
}

public struct MusicXMLKeyOctave: Equatable, Sendable {
    public let number: Int
    public let octave: Int
    public let cancellation: Bool
    public let cancelToken: String?
    public init(number: Int, octave: Int, cancellation: Bool = false) {
        self.number = number; self.octave = octave; self.cancellation = cancellation; cancelToken = nil
    }
    init(number: Int, octave: Int, cancelToken: String?) {
        self.number = number; self.octave = octave; self.cancelToken = cancelToken; cancellation = MusicXMLLexical.yesNo(cancelToken) == true
    }
}
public struct MusicXMLKeyAlteration: Equatable, Sendable {
    public let step: String
    public let alter: Double
    public let accidental: MusicXMLAccidental
    public let accidentalToken: String?
    public let smuflName: String?
    public init(step: String, alter: Double, accidental: MusicXMLAccidental = .init(kind: nil, isExplicit: false)) {
        self.step = step; self.alter = alter; self.accidental = accidental; accidentalToken = nil; smuflName = accidental.smuflName
    }
    init(step: String, alter: Double, accidentalToken: String?, smuflName: String?) {
        self.step = step; self.alter = alter; self.accidentalToken = accidentalToken; self.smuflName = MusicXMLLexical.xmlToken(smuflName)
        accidental = .init(token: accidentalToken, attributes: smuflName.map { ["smufl":$0] } ?? [:])
    }
}
public struct MusicXMLKeySignature: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case traditional(fifths: Int, modeToken: String?)
        case nonTraditional([MusicXMLKeyAlteration])
    }
    public let content: Content
    public let style: MusicXMLStyle
    public let isPrintObjectVisible: Bool
    public let octaves: [MusicXMLKeyOctave]
    public let editorial: MusicXMLEditorial?
    public init(content: Content, style: MusicXMLStyle = .init(), isPrintObjectVisible: Bool = true,
                octaves: [MusicXMLKeyOctave] = [], editorial: MusicXMLEditorial? = nil) {
        self.content = content; self.style = style; self.isPrintObjectVisible = isPrintObjectVisible
        self.octaves = octaves; self.editorial = editorial
    }
    init(fifths: Int, modeToken: String? = nil, attributes: [String:String] = [:],
         octaves: [MusicXMLKeyOctave] = [], editorial: MusicXMLEditorial? = nil) {
        self.init(content: .traditional(fifths: fifths, modeToken: modeToken), style: .init(attributes: attributes),
                  isPrintObjectVisible: MusicXMLLexical.yesNo(attributes["print-object"]) != false, octaves: octaves, editorial: editorial)
    }
    init(alterations: [MusicXMLKeyAlteration], attributes: [String:String] = [:],
         octaves: [MusicXMLKeyOctave] = [], editorial: MusicXMLEditorial? = nil) {
        self.init(content: .nonTraditional(alterations), style: .init(attributes: attributes),
                  isPrintObjectVisible: MusicXMLLexical.yesNo(attributes["print-object"]) != false, octaves: octaves, editorial: editorial)
    }
    public var fifths: Int? { if case let .traditional(value, _) = content { value } else { nil } }
    public var modeToken: String? { if case let .traditional(_, value) = content { value } else { nil } }
    /// Ordered non-traditional declarations. Traditional key inference belongs to the music model.
    public var alterations: [MusicXMLKeyAlteration] { if case let .nonTraditional(values) = content { values } else { [] } }
}
public struct MusicXMLKeyCancellation: Equatable, Sendable {
    public enum Location: String, Sendable { case beforeBarline = "before-barline", before = "left", after = "right" }
    public let fifths: Int
    public let location: Location?
    public let octaves: [MusicXMLKeyOctave]
    public let locationToken: String?
    public init(fifths: Int, location: Location? = nil, octaves: [MusicXMLKeyOctave] = []) {
        self.fifths = fifths; self.location = location; self.octaves = octaves; locationToken = nil
    }
    init(fifths: Int, locationToken: String?, octaves: [MusicXMLKeyOctave] = []) {
        self.fifths = fifths; self.locationToken = locationToken; self.octaves = octaves
        location = locationToken.flatMap(Location.init(rawValue:))
    }
}
public struct MusicXMLKeySignatureEvent: Equatable, Sendable {
    public let tick: Int
    public let signature: MusicXMLKeySignature
    public let cancellation: MusicXMLKeyCancellation?
    public let scope: MusicXMLScope
    public var fifths: Int? { signature.fifths }
    public var modeToken: String? { signature.modeToken }
    public let measureOccurrenceID: MusicXMLMeasureOccurrenceID?
    public let sourceReference: MusicXMLSourceReference?
    public init(tick: Int, signature: MusicXMLKeySignature, cancellation: MusicXMLKeyCancellation? = nil, scope: MusicXMLScope,
                measureOccurrenceID: MusicXMLMeasureOccurrenceID? = nil, sourceReference: MusicXMLSourceReference? = nil) {
        self.tick = tick; self.signature = signature; self.cancellation = cancellation; self.scope = scope
        self.measureOccurrenceID = measureOccurrenceID; self.sourceReference = sourceReference
    }
}
public struct MusicXMLClef: Equatable, Sendable {
    public enum Sign: String, Sendable { case g = "G", f = "F", c = "C", percussion, tab = "TAB", jianpu, none }
    public let sign: Sign?
    public let signToken: String?
    public let line: Int?
    public let octaveChange: Int?
    public let staffNumber: Int
    public let numberToken: String?
    public let isAdditional: Bool
    public let isAfterBarline: Bool
    public let isPrintObjectVisible: Bool
    public let style: MusicXMLStyle
    public let editorial: MusicXMLEditorial?
    public init(sign: Sign?, line: Int?, octaveChange: Int? = nil, staffNumber: Int = 1,
                isAdditional: Bool = false, isAfterBarline: Bool = false, isPrintObjectVisible: Bool = true,
                style: MusicXMLStyle = .init(), editorial: MusicXMLEditorial? = nil) {
        self.sign = sign; signToken = nil; self.line = line; self.octaveChange = octaveChange
        self.staffNumber = staffNumber; numberToken = nil; self.isAdditional = isAdditional
        self.isAfterBarline = isAfterBarline
        self.isPrintObjectVisible = isPrintObjectVisible; self.style = style; self.editorial = editorial
    }
    init(signToken: String?, line: Int?, octaveChange: Int?, numberToken: String?,
         attributes: [String:String] = [:], editorial: MusicXMLEditorial? = nil) {
        self.signToken = signToken; self.line = line; self.octaveChange = octaveChange; self.numberToken = numberToken
        sign = signToken.flatMap(Sign.init(rawValue:)); staffNumber = MusicXMLLexical.xmlToken(numberToken).flatMap(Int.init) ?? 1
        isAdditional = MusicXMLLexical.yesNo(attributes["additional"]) == true
        isAfterBarline = MusicXMLLexical.yesNo(attributes["after-barline"]) == true
        isPrintObjectVisible = MusicXMLLexical.yesNo(attributes["print-object"]) != false && signToken != "none"
        style = .init(attributes: attributes); self.editorial = editorial
    }
}
extension MusicXMLClef {
    /// MusicXML ignores a declared line on an additional clef. Staff geometry still validates ordinary lines.
    public var effectiveDisplayLine: Int? { isAdditional ? nil : line }
}
public struct MusicXMLClefEvent: Equatable, Sendable {
    public let tick: Int
    public let clef: MusicXMLClef
    public let scope: MusicXMLScope
    public var signToken: String? { clef.signToken ?? clef.sign?.rawValue }
    /// Historical instrument classification only; written clefs consume the exact `clef.sign`.
    public var playbackSignToken: String? { MusicXMLLexical.nonempty(signToken)?.uppercased() }
    public var line: Int? { clef.line }
    public var octaveChange: Int? { clef.octaveChange }
    public var numberToken: String? { clef.numberToken }
    public let measureOccurrenceID: MusicXMLMeasureOccurrenceID?
    public let sourceReference: MusicXMLSourceReference?
    public init(tick: Int, clef: MusicXMLClef, scope: MusicXMLScope,
                measureOccurrenceID: MusicXMLMeasureOccurrenceID? = nil, sourceReference: MusicXMLSourceReference? = nil) {
        self.tick = tick; self.clef = clef; self.scope = scope
        self.measureOccurrenceID = measureOccurrenceID; self.sourceReference = sourceReference
    }
    init(tick: Int, signToken: String?, line: Int?, octaveChange: Int?, numberToken: String?,
         scope: MusicXMLScope, attributes: [String:String] = [:], editorial: MusicXMLEditorial? = nil,
         measureOccurrenceID: MusicXMLMeasureOccurrenceID? = nil, sourceReference: MusicXMLSourceReference? = nil) {
        self.init(tick: tick, clef: .init(signToken: signToken, line: line, octaveChange: octaveChange,
            numberToken: numberToken, attributes: attributes, editorial: editorial), scope: scope,
            measureOccurrenceID: measureOccurrenceID, sourceReference: sourceReference)
    }
}

public struct MusicXMLStaffLine: Equatable, Sendable {
    public let appearance: MusicXMLLineStyle
    public let isVisible: Bool
    public let width: Double?
    public let hasWidth: Bool
    public init(appearance: MusicXMLLineStyle = .init(), isVisible: Bool = true,
                width: Double? = nil, hasWidth: Bool = false) {
        self.appearance = appearance; self.isVisible = isVisible; self.width = width
        self.hasWidth = hasWidth || width != nil
    }
}
public struct MusicXMLStaffDefinition: Equatable, Sendable {
    public enum Kind: String, Sendable { case regular, cue, ossia, editorial, alternate }
    public var isPresent: Bool
    public var isVisible: Bool
    public var reservesSpace: Bool
    public var lineCount: Int
    public var lineStyles: [Int:MusicXMLStaffLine]
    public var kind: Kind?
    public var staffSizePercent: Double?
    public var notationSizePercent: Double?
    public var typeToken: String? { kind?.rawValue }
    public init(isPresent: Bool = true, isVisible: Bool = true, reservesSpace: Bool = true,
                lineCount: Int = 5, lineStyles: [Int:MusicXMLStaffLine] = [:], kind: Kind? = nil,
                staffSizePercent: Double? = nil, notationSizePercent: Double? = nil) {
        self.isPresent = isPresent; self.isVisible = isVisible; self.reservesSpace = reservesSpace
        self.lineCount = lineCount; self.lineStyles = lineStyles; self.kind = kind
        self.staffSizePercent = staffSizePercent; self.notationSizePercent = notationSizePercent
    }
}
public struct MusicXMLPartSymbol: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case none, brace, line, bracket, square }
    public let kind: Kind
    public let topStaff: Int?
    public let bottomStaff: Int?
    public let hasTopStaff: Bool
    public let hasBottomStaff: Bool
    public let style: MusicXMLStyle
    public init(kind: Kind, topStaff: Int? = nil, bottomStaff: Int? = nil,
                hasTopStaff: Bool = false, hasBottomStaff: Bool = false, style: MusicXMLStyle = .init()) {
        self.kind = kind; self.topStaff = topStaff; self.bottomStaff = bottomStaff; self.style = style
        self.hasTopStaff = hasTopStaff || topStaff != nil; self.hasBottomStaff = hasBottomStaff || bottomStaff != nil
    }
    public func resolvedRange(staffCount: Int) -> ClosedRange<Int>? {
        guard let top = hasTopStaff ? topStaff : 1,
              let bottom = hasBottomStaff ? bottomStaff : staffCount,
              top > 0, top <= bottom, bottom <= staffCount else { return nil }
        return top...bottom
    }
    init?(element: MusicXMLWrittenElement) {
        guard let kind = Kind(rawValue: element.text) else { return nil }
        self.init(kind: kind, topStaff: MusicXMLLexical.xmlToken(element.attributes["top-staff"]).flatMap(Int.init),
            bottomStaff: MusicXMLLexical.xmlToken(element.attributes["bottom-staff"]).flatMap(Int.init),
            hasTopStaff: element.attributes["top-staff"] != nil, hasBottomStaff: element.attributes["bottom-staff"] != nil,
            style: .init(attributes: element.attributes))
    }
}
