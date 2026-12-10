import CoreGraphics
import MusicCore

struct GrandStaffNotationPresentation {
    let notationLayout: GrandStaffNotationLayout
    let viewportLayout: GrandStaffNotationViewportLayoutService.Layout
    let focusedHand: ScoreHand?
    let chordsByID: [String: GrandStaffNotationChord]
    let itemsByChordID: [String: [GrandStaffNotationItem]]
    let beamedChordIDs: Set<String>
    let defaultScrollAnchorY: CGFloat
}
