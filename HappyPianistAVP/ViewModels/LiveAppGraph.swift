import Foundation
import Diagnostics
import Library
import MIDI
import MusicXML
import Practice

@MainActor
struct LiveAppGraph {
    let appState: AppState
    let pianoSetupCoordinator: PianoSetupCoordinator
    let arGuideViewModel: ARGuideViewModel
    let songLibraryViewModel: SongLibraryViewModel
    let practiceLaunchViewModel: PracticeLaunchViewModel
    let practiceSessionRecorder: PracticeSessionRecorder
    let diagnosticsViewModel: DiagnosticsViewModel
    let recitalSession: RecitalSession
    let songLibraryEntryResolver: any SongLibraryEntryResolving

    static func make() -> LiveAppGraph {
        let diagnosticsStore: any DiagnosticsStoreProtocol = FileDiagnosticsStore()
        let diagnosticsReporter: any DiagnosticsReporting = AppDiagnosticsReporter(
            exportStore: diagnosticsStore
        )
        let worldAnchorCalibrationStore = WorldAnchorCalibrationStore()
        let appState = AppState(
            arTrackingService: ARTrackingService(),
            calibrationCaptureService: CalibrationPointCaptureService(),
            calibrationRepository: CalibrationRepository(
                worldAnchorCalibrationStore: worldAnchorCalibrationStore,
                diagnosticsReporter: diagnosticsReporter
            ),
            keyGeometryService: PianoKeyGeometryService()
        )
        let parser: MusicXMLParserProtocol = MusicXMLParser()
        let stepBuilder: PracticeStepBuilderProtocol = PracticeStepBuilder()
        let practicePreparationService: PracticePreparationServiceProtocol =
            PracticePreparationService(
                diagnosticsReporter: diagnosticsReporter,
                parser: parser,
                stepBuilder: stepBuilder
            )
        let recitalRoot = Bundle.main.url(forResource: "R1Recitals", withExtension: "bundle")
        let recitalSession = RecitalSession(
            loader: RecitalArchiveLoader(
                rootURL: recitalRoot,
                preparation: practicePreparationService
            ),
            diagnostics: diagnosticsReporter
        )
        let songLibraryIndexStore = SongLibraryIndexStore()
        let songFileStore: SongFileStoreProtocol = SongFileStore()
        let audioImportService: AudioImportServiceProtocol = AudioImportService()
        let seedRoots = [
            recitalRoot?.appending(path: "SeedScores", directoryHint: .isDirectory),
            Bundle.main.resourceURL?.appending(path: "SeedScores", directoryHint: .isDirectory)
        ].compactMap { $0 }
        let bundledSongLibraryProvider: BundledSongLibraryProviderProtocol =
            BundledSongLibraryProvider(seedRootURLs: seedRoots)
        let songLibraryEntryResolver: any SongLibraryEntryResolving = SongLibraryEntryResolver(
            indexStore: songLibraryIndexStore,
            bundledProvider: bundledSongLibraryProvider,
            fileStore: songFileStore
        )
        let songAudioPlayer: SongAudioPlayerProtocol = SongAudioPlayer()
        let progressRepository = FilePracticeProgressRepository()
        let progressCoordinator = PracticeProgressCoordinator(
            repository: progressRepository,
            diagnosticsReporter: diagnosticsReporter
        )
        let diagnosticsExporter: any DiagnosticsArchiveExporting = DiagnosticsArchiveExporter(
            store: diagnosticsStore
        )
        let diagnosticsViewModel = DiagnosticsViewModel(
            store: diagnosticsStore,
            exporter: diagnosticsExporter
        )
        let performanceAnalyzer = PracticePerformanceAnalyzer(
            diagnosticsReporter: diagnosticsReporter
        )
        let practiceSessionRecorder = PracticeSessionRecorder(
            repository: progressRepository,
            diagnosticsReporter: diagnosticsReporter,
            performanceAnalyzer: performanceAnalyzer
        )
        let importTransactionService = SongLibraryImportTransactionService(
            indexStore: songLibraryIndexStore,
            diagnostics: diagnosticsReporter
        )

        let makeChordAttemptAccumulator: () -> ChordAttemptAccumulatorProtocol = {
            ChordAttemptAccumulator()
        }
        let makeSleeper: () -> SleeperProtocol = { TaskSleeper() }
        let makeLocalSamplerPlaybackService: () -> PracticeSequencerPlaybackServiceProtocol = {
            AVAudioSequencerPracticePlaybackService(
                soundFontResourceName: "SalC5Light2",
                diagnosticsReporter: diagnosticsReporter
            )
        }
        let aiPlaybackServiceFactory = DuetAIPlaybackServiceFactory(
            makeLocalSamplerPlaybackService: {
                AVAudioSequencerPracticePlaybackService(
                    soundFontResourceName: "SalC5Light2",
                    channel: 1,
                    diagnosticsReporter: diagnosticsReporter
                )
            },
            makeExternalMIDIPlaybackService: { destinationUniqueID in
                CoreMIDIPracticePlaybackService(
                    destinationUniqueID: destinationUniqueID,
                    diagnosticsReporter: diagnosticsReporter,
                    channel: 1
                )
            }
        )
        let makeAIPlaybackServiceFactory: @MainActor () -> DuetAIPlaybackServiceFactory = {
            aiPlaybackServiceFactory
        }
        let makeAudioStepAttemptAccumulator: () -> AudioStepAttemptAccumulator = {
            AudioStepAttemptAccumulator()
        }
        let makeHandPianoActivityGate: () -> HandPianoActivityGate = {
            HandPianoActivityGate()
        }
        let makeCoachingDecisionService: () -> CoachingDecisionService = {
            CoachingDecisionService(diagnosticsReporter: diagnosticsReporter)
        }
        let makeAudioRecognitionService: () -> PracticeAudioRecognitionServiceProtocol? = {
            #if targetEnvironment(simulator)
                nil
            #else
                PracticeAudioRecognitionService(diagnosticsReporter: diagnosticsReporter)
            #endif
        }
        let makeCoreMIDIEventSource: () -> any MIDIInputEventSource = {
            CoreMIDIInputEventSourceService(
                selection: .allCurrentSources,
                diagnosticsReporter: diagnosticsReporter
            )
        }

        let registry: PianoModeRegistryProtocol = PianoModeRegistryService(
            modes: PianoModeCatalogService.makeDefaultModes()
        )
        let makePracticeSessionViewModel: @MainActor (String?) -> PracticeSessionViewModel = {
            pianoModeID in
            let modeID = PianoModeID(rawValue: pianoModeID ?? "")
            let touchCalibration = modeID == .virtualPiano
                ? PianoModeTouchCalibrationService.conservativeDefault(for: .virtualPiano)
                : appState.storedCalibration?.touchCalibration
                ?? PianoModeTouchCalibrationService.conservativeDefault(for: .realAudio)
            switch modeID {
            case .bluetoothMIDI:
                let settingsProvider = UserDefaultsPracticeSessionSettingsProvider()
                let routing = settingsProvider.soundRoutingSettings
                let sequencerPlaybackService: PracticeSequencerPlaybackServiceProtocol =
                    switch routing.outputRoute {
                    case .localSampler:
                        makeLocalSamplerPlaybackService()
                    case .externalMIDIDestination:
                        if let destinationUniqueID = routing.midiDestinationUniqueID {
                            CoreMIDIPracticePlaybackService(
                                destinationUniqueID: destinationUniqueID,
                                diagnosticsReporter: diagnosticsReporter
                            )
                        } else {
                            makeLocalSamplerPlaybackService()
                        }
                    }

                return PracticeSessionViewModel(
                    chordAttemptAccumulator: makeChordAttemptAccumulator(),
                    sleeper: makeSleeper(),
                    sequencerPlaybackService: sequencerPlaybackService,
                    handObservationSourceKind: nil,
                    audioRecognitionService: nil,
                    practiceInputEventSource: makeCoreMIDIEventSource(),
                    audioStepAttemptAccumulator: makeAudioStepAttemptAccumulator(),
                    handPianoActivityGate: makeHandPianoActivityGate(),
                    settingsProvider: settingsProvider,
                    progressCoordinator: progressCoordinator,
                    sessionRecorder: practiceSessionRecorder,
                    coachingDecisionService: makeCoachingDecisionService(),
                    diagnosticsReporter: diagnosticsReporter
                )

            case .virtualPiano:
                return PracticeSessionViewModel(
                    chordAttemptAccumulator: makeChordAttemptAccumulator(),
                    sleeper: makeSleeper(),
                    sequencerPlaybackService: makeLocalSamplerPlaybackService(),
                    keyContactDetectionService: KeyContactDetectionService(calibration: touchCalibration),
                    handObservationSourceKind: .virtualPianoContact,
                    audioRecognitionService: nil,
                    practiceInputEventSource: nil,
                    audioStepAttemptAccumulator: makeAudioStepAttemptAccumulator(),
                    handPianoActivityGate: makeHandPianoActivityGate(),
                    progressCoordinator: progressCoordinator,
                    sessionRecorder: practiceSessionRecorder,
                    coachingDecisionService: makeCoachingDecisionService(),
                    diagnosticsReporter: diagnosticsReporter
                )

            default:
                return PracticeSessionViewModel(
                    chordAttemptAccumulator: makeChordAttemptAccumulator(),
                    sleeper: makeSleeper(),
                    sequencerPlaybackService: makeLocalSamplerPlaybackService(),
                    realPianoContactDetectionService: RealPianoContactDetectionService(
                        calibration: touchCalibration
                    ),
                    handObservationSourceKind: .realPianoContact,
                    audioRecognitionService: makeAudioRecognitionService(),
                    practiceInputEventSource: nil,
                    audioStepAttemptAccumulator: makeAudioStepAttemptAccumulator(),
                    handPianoActivityGate: makeHandPianoActivityGate(),
                    progressCoordinator: progressCoordinator,
                    sessionRecorder: practiceSessionRecorder,
                    coachingDecisionService: makeCoachingDecisionService(),
                    diagnosticsReporter: diagnosticsReporter
                )
            }
        }

        appState.loadStoredCalibrationIfPossible()
        let arGuideViewModel = ARGuideViewModel(
            appState: appState,
            practiceSetupState: appState.practiceSetupState,
            pianoModeRegistry: registry,
            makePracticeSessionViewModel: makePracticeSessionViewModel,
            aiPlaybackServiceFactory: makeAIPlaybackServiceFactory,
            diagnosticsReporter: diagnosticsReporter
        )
        let songLibraryViewModel = SongLibraryViewModel(
            indexStore: songLibraryIndexStore,
            importTransactionService: importTransactionService,
            fileStore: songFileStore,
            audioImportService: audioImportService,
            bundledProvider: bundledSongLibraryProvider,
            audioPlayer: songAudioPlayer,
            practiceProgressRepository: progressRepository,
            practiceProgressRecovery: progressRepository,
            diagnosticsReporter: diagnosticsReporter,
            snapshotBuilder: SongPracticeLibrarySnapshotBuilder(),
            bootstrapLoader: LiveSongLibraryBootstrapLoader(
                transactionRecovery: importTransactionService,
                indexStore: songLibraryIndexStore,
                bundledProvider: bundledSongLibraryProvider
            )
        )
        let practiceLaunchViewModel = PracticeLaunchViewModel(
            resolver: songLibraryEntryResolver,
            preparationService: practicePreparationService,
            applicator: arGuideViewModel,
            diagnosticsReporter: diagnosticsReporter,
            progressRepository: progressRepository,
            progressRecovery: progressRepository,
            sessionRecorder: practiceSessionRecorder
        )
        let pianoSetupCoordinator = PianoSetupCoordinator(
            practiceSetupState: appState.practiceSetupState,
            pianoModeRegistry: registry,
            storedTouchCalibration: { appState.storedCalibration?.touchCalibration }
        )

        Task {
            do {
                try await diagnosticsStore.cleanupExpiredLogs(referenceDate: .now)
            } catch {
                _ = await diagnosticsReporter.record(
                    DiagnosticEvent(
                        severity: .warning,
                        code: .diagnosticsRetentionCleanupFailed,
                        category: .diagnostics,
                        stage: "startupRetentionCleanup",
                        summary: "无法清理过期诊断日志",
                        reason: String(describing: error),
                        persistence: .systemOnly
                    )
                )
            }
        }

        return LiveAppGraph(
            appState: appState,
            pianoSetupCoordinator: pianoSetupCoordinator,
            arGuideViewModel: arGuideViewModel,
            songLibraryViewModel: songLibraryViewModel,
            practiceLaunchViewModel: practiceLaunchViewModel,
            practiceSessionRecorder: practiceSessionRecorder,
            diagnosticsViewModel: diagnosticsViewModel,
            recitalSession: recitalSession,
            songLibraryEntryResolver: songLibraryEntryResolver
        )
    }
}
