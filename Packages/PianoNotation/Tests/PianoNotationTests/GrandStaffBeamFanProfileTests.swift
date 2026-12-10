import MusicCore
@testable import PianoNotation
import Testing

@Test
func fanProfileUsesCompletePhysicalSpanAndRetainsContinuity() throws {
    let p = [0.0, 1, 3, 5]
    #expect(GrandStaffBeamFanProfile.spacingFactors(positions: p, changes: [:]).isEmpty)
    #expect(GrandStaffBeamFanProfile.spacingFactors(positions: p, changes: [0: ScoreBeamFan.none]).isEmpty)
    #expect(GrandStaffBeamFanProfile.spacingFactors(positions: p, changes: [0: .accel]) == [0, 0.2, 0.6, 1])
    let rit = GrandStaffBeamFanProfile.spacingFactors(positions: p, changes: [0: .rit])
    #expect(zip(rit, [1.0, 0.8, 0.4, 0]).allSatisfy { abs($0.0 - $0.1) < 1e-12 })
    #expect(GrandStaffBeamFanProfile.spacingFactors(positions: [0, 0], changes: [0: .accel]) == [0, 1])
    #expect(GrandStaffBeamFanProfile.spacingFactors(positions: [0], changes: [0: .accel]).isEmpty)
    #expect(GrandStaffBeamFanProfile.spacingFactors(positions: p, changes: [0: .accel, 1: .accel]) == [0, 0.2, 0.6, 1])
    let positions = [0.0, 1, 2, 4, 5, 7, 9]
    for first in ScoreBeamFan.allCases {
        for second in ScoreBeamFan.allCases {
            for third in ScoreBeamFan.allCases {
                let modes = [first, second, third]
                let factors = GrandStaffBeamFanProfile.spacingFactors(positions: positions,
                    changes: [0: first, 2: second, 4: third])
                if modes.allSatisfy({ $0 == .none }) {
                    #expect(factors.isEmpty)
                    continue
                }
                try #require(factors.count == positions.count)
                #expect(factors.allSatisfy { $0.isFinite && (0...2).contains($0) })
                for (index, mode) in modes.enumerated() {
                    let range = (index * 2)...(index * 2 + 2)
                    let section = Array(factors[range])
                    let start = try #require(section.first)
                    let end = try #require(section.last)
                    switch mode {
                    case .accel: #expect(end > start)
                    case .rit: #expect(end < start)
                    case .none:
                        #expect(start == end)
                        #expect(start >= 1)
                    }
                }
            }
        }
    }
}
