import UniformTypeIdentifiers

extension UTType {
    public static var musicXML: UTType {
        UTType(importedAs: "com.recordare.musicxml")
    }

    public static var compressedMusicXML: UTType {
        UTType(importedAs: "com.recordare.musicxml.mxl")
    }
}
