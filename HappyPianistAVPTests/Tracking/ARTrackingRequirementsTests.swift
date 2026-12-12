@testable import HappyPianistAVP
import Testing

@Test
func trackingRequirementsFollowPhysicalCalibrationOrVirtualHands() {
    #expect(ARTrackingRequirements.calibration == [.hand, .world])
    #expect(RealAudioPianoMode().practiceTrackingRequirements == [.hand, .world])
    #expect(VirtualPianoMode().practiceTrackingRequirements == [.hand])
}

@Test
func bluetoothMidiModeDoesNotRequestHandOrPlaneTracking() throws {
    let mode = try #require(
        PianoModeCatalogService.makeDefaultModes().first(where: { $0.id == PianoModeID.bluetoothMIDI.rawValue })
    )

    #expect(mode.practiceTrackingRequirements == [.world])
}
