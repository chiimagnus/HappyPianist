public struct MusicXMLExpressivityOptions: Equatable, Sendable {
    public var wedgeEnabled: Bool
    public var graceEnabled: Bool
    public var fermataEnabled: Bool
    public var arpeggiateEnabled: Bool
    public var wordsSemanticsEnabled: Bool

    public init(
        wedgeEnabled: Bool = false,
        graceEnabled: Bool = false,
        fermataEnabled: Bool = false,
        arpeggiateEnabled: Bool = false,
        wordsSemanticsEnabled: Bool = false
    ) {
        self.wedgeEnabled = wedgeEnabled
        self.graceEnabled = graceEnabled
        self.fermataEnabled = fermataEnabled
        self.arpeggiateEnabled = arpeggiateEnabled
        self.wordsSemanticsEnabled = wordsSemanticsEnabled
    }
}
