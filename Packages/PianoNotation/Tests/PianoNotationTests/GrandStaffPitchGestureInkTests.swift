import MusicCore
@testable import PianoNotation
import Testing

@Test func pitchGestureRejectsOverflowBeforeNativePathConstruction() {
    let appearance = ScoreArticulationAppearance(writtenArticulation: .doit,
        style: .init(fontSize: .points(.greatestFiniteMagnitude)),
        editorial: .init(level: .init(text: "Edition", display: .init(size: .cue))),
        pitchGesture: .init(lineType: .wavy))
    let metrics = GrandStaffEngravingMetrics(defaults: .init(noteSizes: [.cue: .greatestFiniteMagnitude]))
    #expect(GrandStaffPitchGestureInk(appearance: appearance, metrics: metrics) == nil)
    #expect(appearance.pitchGesture?.lineType == .wavy)
    #expect(appearance.style.fontSize == .points(.greatestFiniteMagnitude))
}

@Test func pitchGestureUnrepresentableGeometryKeepsItsDeclarationWithoutInventingInk() {
    let metrics = GrandStaffEngravingMetrics()
    for points in [1e-300, 1e300] {
        for type: ScoreWrittenLineType in [.solid, .dashed, .dotted, .wavy] {
            let appearance = ScoreArticulationAppearance(writtenArticulation: .falloff,
                style: .init(fontSize: .points(points)),
                pitchGesture: .init(lineType: type, dashLength: 5, spaceLength: 3))
            let ink = GrandStaffPitchGestureInk(appearance: appearance, metrics: metrics)
            #expect(ink == nil || ink.map { $0.bounds.width.isFinite && $0.bounds.height.isFinite } == true)
            if points == 1e300 { #expect(ink == nil) }
            #expect(appearance.pitchGesture?.lineType == type && appearance.style.fontSize == .points(points))
        }
    }
    let dense = ScoreArticulationAppearance(writtenArticulation: .doit,
        pitchGesture: .init(lineType: .dashed, dashLength: 1e-100, spaceLength: 1e-100))
    #expect(GrandStaffPitchGestureInk(appearance: dense, metrics: metrics) == nil)
    let hidden = GrandStaffStaffGeometry.Dimensions(.init(notationSizePercent: 0))
    #expect(GrandStaffPitchGestureInk(appearance: .init(writtenArticulation: .scoop), metrics: metrics, dimensions: hidden) == nil)
}

@Test func pitchGestureExplicitInvalidDashDistancesNeverBecomeOmittedDefaults() {
    for value: Double in [0, -1, .nan, .infinity, .leastNonzeroMagnitude] {
        let dashed = ScoreArticulationAppearance(writtenArticulation: .plop,
            pitchGesture: .init(lineType: .dashed, dashLength: value, spaceLength: 3))
        #expect(GrandStaffPitchGestureInk(appearance: dashed, metrics: .init()) == nil)
        for type: ScoreWrittenLineType in [.solid, .dotted, .wavy] {
            let ignored = ScoreArticulationAppearance(writtenArticulation: .plop,
                pitchGesture: .init(lineType: type, dashLength: value, spaceLength: value))
            #expect(GrandStaffPitchGestureInk(appearance: ignored, metrics: .init()) != nil)
        }
    }
}

@Test func pitchGestureLargeRepresentableSizesDoNotInventAProductCap() throws {
    let appearance = ScoreArticulationAppearance(writtenArticulation: .doit,
        style: .init(fontSize: .points(900)), pitchGesture: .init(length: .long, lineType: .wavy))
    let ink = try #require(GrandStaffPitchGestureInk(appearance: appearance, metrics: .init()))
    #expect(ink.bounds.width > 200 && ink.bounds.width.isFinite && ink.bounds.height.isFinite)
}
