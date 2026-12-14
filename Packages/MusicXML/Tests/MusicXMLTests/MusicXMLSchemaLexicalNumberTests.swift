@testable import MusicXML
import Testing

@Test(arguments: [" ", "\t", "\r", "\n", " \t\r\n "])
func schemaLexicalTextDecorationCountsUseTheirSchemaInteger(padding: String) {
    for count in 0...3 {
        let raw = padding + String(count) + padding
        let style = MusicXMLStyle(attributes: ["underline": raw, "overline": raw, "line-through": raw])
        #expect(style.underline == count && style.overline == count && style.lineThrough == count)
        #expect(style.declaredFields == [.underline, .overline, .lineThrough])
        #expect(style.sourceAttributes.sourceValue(for: "underline") == raw)
    }
    for raw in ["", "-1", "4", "1.0", "1e0", "1 2", "\u{00A0}2\u{00A0}", "\u{3000}2\u{3000}", "２"] {
        let style = MusicXMLStyle(attributes: ["underline": raw, "overline": raw, "line-through": raw])
        #expect(style.underline == nil && style.overline == nil && style.lineThrough == nil)
        #expect(style.declaredFields == [.underline, .overline, .lineThrough])
        #expect(style.sourceAttributes.sourceValue(for: "line-through") == raw)
    }
}

@Test func schemaLexicalFormattingDecimalsRejectNonSchemaNumericSpellings() {
    for raw in ["1e2", "1E2", "0x1p2", "NaN", "inf", "1 2", "\u{00A0}12\u{00A0}"] {
        let style = MusicXMLStyle(attributes: ["font-size": raw, "letter-spacing": raw, "line-height": raw, "rotation": raw])
        #expect(style.fontSize == nil && style.letterSpacing == nil && style.lineHeight == nil && style.rotation == nil)
        #expect(style.declaredFields == [.fontSize, .letterSpacing, .lineHeight, .rotation])
        #expect(style.sourceAttributes.sourceValue(for: "font-size") == raw)
    }
    for (raw, value) in [(" \t12.5\r\n ", 12.5), ("+2.", 2.0), (".5", 0.5), ("001.25", 1.25)] {
        let style = MusicXMLStyle(attributes: ["font-size": raw, "letter-spacing": raw, "line-height": raw, "rotation": raw])
        #expect(style.fontSize == .points(value) && style.letterSpacing == value && style.lineHeight == value && style.rotation == value)
    }
}
