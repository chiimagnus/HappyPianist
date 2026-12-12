extension PianoModeReadinessContext {
    @MainActor
    init(practiceSetupState: PracticeSetupState) {
        self.init(
            isCalibrationCompleted: practiceSetupState.isCalibrationCompleted,
            bluetoothMIDISourceCount: practiceSetupState.bluetoothMIDISourceCount
        )
    }
}
