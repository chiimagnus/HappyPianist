import Foundation
import MusicXML
import Testing

struct MusicXMLStyleValueSemanticsTests {
    @Test func everySingleFieldConstructorKeepsItsTypedValue() {
        let cases: [(String, MusicXMLStyle, MusicXMLStyle.Field?, (MusicXMLStyle) -> Bool)] = [
            ("defaultX", .init(position: .init(defaultX: 0)), .defaultX, { $0.position.defaultX == 0 }),
            ("defaultY", .init(position: .init(defaultY: 0)), .defaultY, { $0.position.defaultY == 0 }),
            ("relativeX", .init(position: .init(relativeX: 0)), .relativeX, { $0.position.relativeX == 0 }),
            ("relativeY", .init(position: .init(relativeY: 0)), .relativeY, { $0.position.relativeY == 0 }),
            ("color", .init(color: 0), .color, { $0.color == 0 }),
            ("placement", .init(placement: .unsupported(" unknown ")), .placement, { $0.placement == .unsupported(" unknown ") }),
            ("fontFamilies", .init(fontFamilies: []), .fontFamilies, { $0.fontFamilies == [] }),
            ("fontSize", .init(fontSize: .points(0)), .fontSize, { $0.fontSize == .points(0) }),
            ("fontStyle", .init(fontStyle: .normal), .fontStyle, { $0.fontStyle == .normal }),
            ("fontWeight", .init(fontWeight: .normal), .fontWeight, { $0.fontWeight == .normal }),
            ("justification", .init(justification: .left), .justification, { $0.justification == .left }),
            ("horizontalAlignment", .init(horizontalAlignment: .left), .horizontalAlignment, { $0.horizontalAlignment == .left }),
            ("verticalAlignment", .init(verticalAlignment: .baseline), .verticalAlignment, { $0.verticalAlignment == .baseline }),
            ("enclosure", .init(enclosure: .some(.none)), .enclosure, { $0.enclosure == .some(.none) }),
            ("letterSpacing", .init(letterSpacing: 0), .letterSpacing, { $0.letterSpacing == 0 }),
            ("lineHeight", .init(lineHeight: 0), .lineHeight, { $0.lineHeight == 0 }),
            ("rotation", .init(rotation: 0), .rotation, { $0.rotation == 0 }),
            ("underline", .init(underline: 0), .underline, { $0.underline == 0 }),
            ("overline", .init(overline: 0), .overline, { $0.overline == 0 }),
            ("lineThrough", .init(lineThrough: 0), .lineThrough, { $0.lineThrough == 0 }),
            ("preservesWhitespace", .init(preservesWhitespace: false), .preservesWhitespace, { $0.preservesWhitespace == false }),
            ("language", .init(language: ""), .language, { $0.language == "" }),
            ("textDirection", .init(textDirection: .leftToRight), .textDirection, { $0.textDirection == .leftToRight }),
            ("smuflName", .init(smuflName: ""), .smuflName, { $0.smuflName == "" }),
            ("symbolSize", .init(symbolSize: .full), .symbolSize, { $0.symbolSize == .full }),
            ("sourceAttributes", .init(sourceAttributes: .init(["future": ""])), nil, { $0.sourceAttributes.sourceValue(for: "future") == "" })
        ]
        for (name, value, field, readsExpectedValue) in cases {
            let expectedFields: Set<MusicXMLStyle.Field> = field.map { Set([$0]) } ?? []
            #expect(value != MusicXMLStyle(), "\(name)")
            #expect(value.declaredFields == expectedFields, "\(name)")
            #expect(readsExpectedValue(value), "\(name)")
        }
    }

    @Test func defaultValuesAndDeclaredNilKeepTheirSemantics() {
        let empty = MusicXMLStyle()
        #expect(empty.declaredFields.isEmpty)
        var materialized = empty
        materialized.color = nil
        materialized.position.relativeX = nil
        materialized.declaredFields = []
        #expect(materialized.declaredFields.isEmpty)
        #expect(materialized == empty)
        #expect(materialized.hashValue == empty.hashValue)
        #expect(Set([empty, materialized]).count == 1)
        for field in Self.allFields {
            let reset = MusicXMLStyle(declaredFields: [field])
            #expect(reset != empty)
            #expect(reset.declaredFields == [field])
            var cleared = reset
            cleared.declaredFields = []
            #expect(cleared.declaredFields.isEmpty)
            #expect(cleared == empty)
            #expect(cleared.hashValue == empty.hashValue)
            #expect(reset.declaredFields == [field])
        }
        var implicit = MusicXMLStyle(color: 7)
        var explicit = MusicXMLStyle(color: 7, declaredFields: [.color])
        #expect(implicit == explicit)
        #expect(implicit.hashValue == explicit.hashValue)
        implicit.color = nil
        explicit.color = nil
        #expect(implicit == empty)
        #expect(explicit != empty)
        #expect(explicit.declaredFields == [.color])
        var collection = empty
        collection.fontFamilies = []
        #expect(collection != empty)
        #expect(collection.declaredFields == [.fontFamilies])
        collection.fontFamilies = nil
        #expect(collection == empty)

    }

    @Test func copiesSupportIndependentNestedAndKeyPathMutation() {
        let original = Self.fullStyle()
        var copy = original
        copy.position.defaultY = 25
        copy.position.relativeX = nil
        copy[keyPath: \MusicXMLStyle.position.relativeY] = 33
        copy.fontFamilies!.append("Second")
        copy.color = nil
        copy.declaredFields.insert(.fontSize)
        #expect(original == Self.fullStyle())
        #expect(original.position.defaultY == 12.5)
        #expect(original.position.relativeX == 0.25)
        #expect(original.fontFamilies == ["First"])
        #expect(copy.position.defaultY == 25)
        #expect(copy.position.relativeX == nil)
        #expect(copy.position.relativeY == 33)
        #expect(copy.fontFamilies == ["First", "Second"])
        #expect(copy.color == nil)
        #expect(copy.declaredFields.contains(.color))
        var siblings = [original, original]
        siblings[0].position.defaultX = 17
        #expect(siblings[1] == original)
        #expect(siblings[0].position.defaultX == 17)
        var detached = original.position
        detached.defaultX = 19
        #expect(original.position.defaultX?.bitPattern == Double(-0.0).bitPattern)
        copy.sourceAttributes = .init(["future": "changed"])
        #expect(original.sourceAttributes.sourceValue(for: "future") == " original ")
        #expect(copy.sourceAttributes.sourceValue(for: "future") == "changed")
    }

    @Test func floatingPointBitsAndValueEqualitySurviveStorageSharing() {
        let patterns: [UInt64] = [
            0, 0x8000000000000000, 0x3ff0000000000000, 0x7ff0000000000000,
            0xfff0000000000000, 0x7ff8000000000042, 0x0000000000000001
        ]
        for bits in patterns {
            let number = Double(bitPattern: bits)
            var value = MusicXMLStyle(
                position: .init(defaultX: number, defaultY: number, relativeX: number, relativeY: number),
                fontSize: .points(number), letterSpacing: number, lineHeight: number, rotation: number)
            let copy = value
            #expect(copy.position.defaultX?.bitPattern == bits)
            #expect(copy.position.defaultY?.bitPattern == bits)
            #expect(copy.position.relativeX?.bitPattern == bits)
            #expect(copy.position.relativeY?.bitPattern == bits)
            #expect(copy.letterSpacing?.bitPattern == bits)
            #expect(copy.lineHeight?.bitPattern == bits)
            #expect(copy.rotation?.bitPattern == bits)
            if case let .points(size)? = copy.fontSize {
                #expect(size.bitPattern == bits)
            } else {
                Issue.record("The points case must retain its original Double")
            }
            if number.isNaN {
                // Array identity must not replace the original field-wise equality.
                #expect(value != value)
                #expect(value != copy)
            } else {
                #expect(value == copy)
                #expect(value.hashValue == copy.hashValue)
            }
            value.rotation = nil
            #expect(copy.rotation?.bitPattern == bits)
        }
        let positiveZero = MusicXMLStyle(position: .init(defaultX: 0.0))
        let negativeZero = MusicXMLStyle(position: .init(defaultX: -0.0))
        #expect(positiveZero == negativeZero)
        #expect(positiveZero.hashValue == negativeZero.hashValue)
        #expect(positiveZero.position.defaultX?.bitPattern == 0)
        #expect(negativeZero.position.defaultX?.bitPattern == 0x8000000000000000)
    }

    @Test func sendableCopiesMutateIndependently() async {
        let original = Self.fullStyle()
        await withTaskGroup(of: MusicXMLStyle.self) { group in
            for index in 0..<16 {
                group.addTask {
                    var copy = original
                    copy.color = UInt32(index)
                    copy.position.defaultY = Double(index)
                    copy.fontFamilies!.append("copy-\(index)")
                    return copy
                }
            }
            var count = 0
            for await copy in group {
                #expect(copy.color != original.color)
                #expect(copy.position.defaultY == copy.color.map { Double($0) })
                #expect(copy.fontFamilies?.count == 2)
                count += 1
            }
            #expect(count == 16)
        }
        #expect(original == Self.fullStyle())
        #expect(original.fontFamilies == ["First"])
    }

    @Test func parsedDefaultAndOpaqueOnlyStylesKeepTheirSourceFacts() throws {
        func read(_ attributes: String) throws -> MusicXMLStyle {
            let xml = """
            <score-partwise><part id="P1"><measure number="1">
            <attributes><divisions>1</divisions></attributes>
            <note \(attributes)><pitch><step>C</step><octave>4</octave></pitch>
            <duration>1</duration><type>quarter</type></note>
            </measure></part></score-partwise>
            """
            let score = try MusicXMLParser(ticksPerQuarter: 3840).parse(data: Data(xml.utf8))
            return try #require(score.notes.first?.appearance.note)
        }
        let empty = try read("")
        #expect(empty == MusicXMLStyle())
        #expect(empty.declaredFields.isEmpty)
        let opaqueOnly = try read("future-field=\"\"")
        #expect(opaqueOnly != empty)
        #expect(opaqueOnly.declaredFields.isEmpty)
        #expect(opaqueOnly.sourceAttributes.sourceValue(for: "future-field") == "")
        let invalid = try read("color=\"invalid\" default-y=\"bad\" future-field=\" raw \"")
        #expect(invalid.color == nil && invalid.position.defaultY == nil)
        #expect(invalid.declaredFields == [.color, .defaultY])
        #expect(invalid.sourceAttributes.sourceValue(for: "color") == "invalid")
        #expect(invalid.sourceAttributes.sourceValue(for: "default-y") == "bad")
        #expect(invalid.sourceAttributes.sourceValue(for: "future-field") == " raw ")
        var copy = opaqueOnly
        copy.sourceAttributes = .init()
        #expect(copy == empty)
        #expect(copy.hashValue == empty.hashValue)
        #expect(opaqueOnly.sourceAttributes.sourceValue(for: "future-field") == "")
    }

    private static var allFields: [MusicXMLStyle.Field] {
        [.defaultX, .defaultY, .relativeX, .relativeY, .color, .placement, .fontFamilies, .fontSize, .fontStyle, .fontWeight, .justification, .horizontalAlignment, .verticalAlignment, .enclosure, .letterSpacing, .lineHeight, .rotation, .underline, .overline, .lineThrough, .preservesWhitespace, .language, .textDirection, .smuflName, .symbolSize]
    }

    private static func fullStyle() -> MusicXMLStyle {
        .init(position: .init(defaultX: -0.0, defaultY: 12.5, relativeX: 0.25, relativeY: -2.5),
              color: 0x80112233, placement: .unsupported(" BELOW "), fontFamilies: ["First"],
              fontSize: .points(13.25), fontStyle: .italic, fontWeight: .bold,
              justification: .center, horizontalAlignment: .right, verticalAlignment: .baseline,
              enclosure: .rectangle, letterSpacing: 0.5, lineHeight: 14, rotation: -15,
              underline: 2, overline: 0, lineThrough: 1, preservesWhitespace: false,
              language: "zh-Hant", textDirection: .rightToLeft,
              smuflName: "noteheadDiamondWhite", symbolSize: .graceCue,
              sourceAttributes: .init(["future": " original "]),
              declaredFields: [.color, .rotation])
    }
}
