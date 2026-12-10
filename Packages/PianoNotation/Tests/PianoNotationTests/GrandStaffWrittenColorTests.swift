import Testing
@testable import PianoNotation

@Test func writtenColorParsesOnlyMusicXMLRGBAndARGB() {
    let valid: [(String, UInt32)] = [
        ("#000000", 0xFF000000), ("#FFFFFF", 0xFFFFFFFF),
        ("#123ABC", 0xFF123ABC), ("#FF123ABC", 0xFF123ABC),
        ("#00123ABC", 0x00123ABC), ("#01123ABC", 0x01123ABC),
        ("#80123ABC", 0x80123ABC), ("#FE123ABC", 0xFE123ABC),
        (" #123ABC ", 0xFF123ABC)
    ]
    for (source, expected) in valid {
        #expect(GrandStaffWrittenColor.argb(source) == expected)
    }
    for source: String? in [nil, "", "#", "123ABC", "#123", "#12345", "#1234567",
                           "#123456789", "#abcdef", "#ABCDEF\n00", "#G00000", "#１２３ＡＢＣ"] {
        #expect(GrandStaffWrittenColor.argb(source) == nil)
    }
}
