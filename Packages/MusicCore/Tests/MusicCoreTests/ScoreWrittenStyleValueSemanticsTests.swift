import MusicCore
import Testing

struct ScoreWrittenStyleValueSemanticsTests {
    @Test func everySingleFieldConstructorKeepsItsTypedValue() {
        let cases: [(String, ScoreWrittenStyle, ScoreWrittenStyle.Field?, (ScoreWrittenStyle) -> Bool)] = [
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
            ("symbolSize", .init(symbolSize: .full), .symbolSize, { $0.symbolSize == .full })
        ]
        for (name, value, field, readsExpectedValue) in cases {
            let expectedFields: Set<ScoreWrittenStyle.Field> = field.map { Set([$0]) } ?? []
            #expect(value != ScoreWrittenStyle(), "\(name)")
            #expect(value.declaredFields == expectedFields, "\(name)")
            #expect(readsExpectedValue(value), "\(name)")
        }
    }

    @Test func defaultValuesAndDeclaredNilKeepTheirSemantics() {
        let empty = ScoreWrittenStyle()
        let explicitDefaults = ScoreWrittenStyle(position: .init(), declaredFields: [])
        #expect(explicitDefaults == empty)
        #expect(empty.declaredFields.isEmpty && explicitDefaults.declaredFields.isEmpty)
        var materialized = empty
        materialized.color = nil
        materialized.position.relativeX = nil
        materialized.declaredFields = []
        #expect(materialized == empty)
        #expect(materialized.hashValue == empty.hashValue)
        #expect(Set([empty, explicitDefaults, materialized]).count == 1)
        for field in Self.allFields {
            let reset = ScoreWrittenStyle(declaredFields: [field])
            #expect(reset != empty)
            #expect(reset.declaredFields == [field])
            var cleared = reset
            cleared.declaredFields = []
            #expect(cleared == empty)
            #expect(cleared.hashValue == empty.hashValue)
            #expect(reset.declaredFields == [field])
        }
        var implicit = ScoreWrittenStyle(color: 7)
        var explicit = ScoreWrittenStyle(color: 7, declaredFields: [.color])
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
        #expect(empty.isEmpty && !explicit.isEmpty)
    }

    @Test func copiesSupportIndependentNestedAndKeyPathMutation() {
        let original = Self.fullStyle()
        var copy = original
        copy.position.defaultY = 25
        copy.position.relativeX = nil
        copy[keyPath: \ScoreWrittenStyle.position.relativeY] = 33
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

    }

    @Test func floatingPointBitsAndValueEqualitySurviveStorageSharing() {
        let patterns: [UInt64] = [
            0, 0x8000000000000000, 0x3ff0000000000000, 0x7ff0000000000000,
            0xfff0000000000000, 0x7ff8000000000042, 0x0000000000000001
        ]
        for bits in patterns {
            let number = Double(bitPattern: bits)
            var value = ScoreWrittenStyle(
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
        let positiveZero = ScoreWrittenStyle(position: .init(defaultX: 0.0))
        let negativeZero = ScoreWrittenStyle(position: .init(defaultX: -0.0))
        #expect(positiveZero == negativeZero)
        #expect(positiveZero.hashValue == negativeZero.hashValue)
        #expect(positiveZero.position.defaultX?.bitPattern == 0)
        #expect(negativeZero.position.defaultX?.bitPattern == 0x8000000000000000)
    }

    @Test func sendableCopiesMutateIndependently() async {
        let original = Self.fullStyle()
        await withTaskGroup(of: ScoreWrittenStyle.self) { group in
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

    @Test func mergingKeepsEveryDeclaredReset() {
        let base = Self.fullStyle()
        let cases: [(ScoreWrittenStyle.Field, (inout ScoreWrittenStyle) -> Void)] = [
            (.defaultX, { $0.position.defaultX = nil }),
            (.defaultY, { $0.position.defaultY = nil }),
            (.relativeX, { $0.position.relativeX = nil }),
            (.relativeY, { $0.position.relativeY = nil }),
            (.color, { $0.color = nil }),
            (.placement, { $0.placement = nil }),
            (.fontFamilies, { $0.fontFamilies = nil }),
            (.fontSize, { $0.fontSize = nil }),
            (.fontStyle, { $0.fontStyle = nil }),
            (.fontWeight, { $0.fontWeight = nil }),
            (.justification, { $0.justification = nil }),
            (.horizontalAlignment, { $0.horizontalAlignment = nil }),
            (.verticalAlignment, { $0.verticalAlignment = nil }),
            (.enclosure, { $0.enclosure = nil }),
            (.letterSpacing, { $0.letterSpacing = nil }),
            (.lineHeight, { $0.lineHeight = nil }),
            (.rotation, { $0.rotation = nil }),
            (.underline, { $0.underline = nil }),
            (.overline, { $0.overline = nil }),
            (.lineThrough, { $0.lineThrough = nil }),
            (.preservesWhitespace, { $0.preservesWhitespace = nil }),
            (.language, { $0.language = nil }),
            (.textDirection, { $0.textDirection = nil }),
            (.smuflName, { $0.smuflName = nil }),
            (.symbolSize, { $0.symbolSize = nil })
        ]
        #expect(base.merging(.init()) == base)
        for (field, clear) in cases {
            let reset = ScoreWrittenStyle(declaredFields: [field])
            let merged = base.merging(reset)
            var expected = base
            clear(&expected)
            expected.declaredFields = base.declaredFields.union([field])
            #expect(merged == expected)
            #expect(merged.hashValue == expected.hashValue)
            #expect(merged.declaredFields.contains(field))
            #expect(base == Self.fullStyle())
        }
        let declaredEmpty = ScoreWrittenStyle(fontFamilies: [])
        #expect(base.merging(declaredEmpty).fontFamilies == [])
        #expect(base.merging(.init(declaredFields: [.fontFamilies])).fontFamilies == nil)
    }

    private static var allFields: [ScoreWrittenStyle.Field] {
        [.defaultX, .defaultY, .relativeX, .relativeY, .color, .placement, .fontFamilies, .fontSize, .fontStyle, .fontWeight, .justification, .horizontalAlignment, .verticalAlignment, .enclosure, .letterSpacing, .lineHeight, .rotation, .underline, .overline, .lineThrough, .preservesWhitespace, .language, .textDirection, .smuflName, .symbolSize]
    }

    private static func fullStyle() -> ScoreWrittenStyle {
        .init(position: .init(defaultX: -0.0, defaultY: 12.5, relativeX: 0.25, relativeY: -2.5),
              color: 0x80112233, placement: .unsupported(" BELOW "), fontFamilies: ["First"],
              fontSize: .points(13.25), fontStyle: .italic, fontWeight: .bold,
              justification: .center, horizontalAlignment: .right, verticalAlignment: .baseline,
              enclosure: .rectangle, letterSpacing: 0.5, lineHeight: 14, rotation: -15,
              underline: 2, overline: 0, lineThrough: 1, preservesWhitespace: false,
              language: "zh-Hant", textDirection: .rightToLeft,
              symbolSize: .graceCue, smuflName: "noteheadDiamondWhite",
              declaredFields: [.color, .rotation])
    }
}
