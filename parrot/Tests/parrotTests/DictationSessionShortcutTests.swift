import XCTest
@testable import SyrinxClient

@MainActor
final class DictationSessionShortcutTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var menuBar: MenuBarController!

    override func setUp() {
        super.setUp()
        suiteName = "SyrinxSessionShortcutTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testIdleStartedSessionAppliesAndPersistsShortcutChoice() async throws {
        let factory = FakeHotkeyFactory()
        let preferences = AppPreferences(defaults: defaults)
        let session = makeSession(factory: factory, preferences: preferences)

        try await session.prepare()
        try session.start()

        let original = try XCTUnwrap(factory.monitors.first)
        XCTAssertTrue(original.isRunning)

        XCTAssertTrue(session.setHotkeyChoice(.rightOption))

        let replacement = try XCTUnwrap(factory.monitors.last)
        XCTAssertEqual(replacement.choice, .rightOption)
        XCTAssertFalse(original.isRunning)
        XCTAssertTrue(replacement.isRunning)
        XCTAssertEqual(preferences.hotkeyChoice, .rightOption)
        XCTAssertEqual(session.settingsState.hotkeyChoice, .rightOption)
    }

    func testFailedShortcutReplacementRollsBackToRunningPreviousChoice() async throws {
        let factory = FakeHotkeyFactory(failingChoices: [.rightCommand])
        let preferences = AppPreferences(defaults: defaults)
        let session = makeSession(factory: factory, preferences: preferences)

        try await session.prepare()
        try session.start()

        let original = try XCTUnwrap(factory.monitors.first)
        XCTAssertTrue(original.isRunning)

        XCTAssertFalse(session.setHotkeyChoice(.rightCommand))

        let restored = try XCTUnwrap(factory.monitors.last)
        XCTAssertEqual(restored.choice, .fnOrGlobe)
        XCTAssertFalse(original.isRunning)
        XCTAssertTrue(restored.isRunning)
        XCTAssertEqual(preferences.hotkeyChoice, .fnOrGlobe)
        XCTAssertEqual(session.settingsState.hotkeyChoice, .fnOrGlobe)
        XCTAssertEqual(
            session.settingsState.shortcutError,
            "macOS wouldn’t let Syrinx use Right ⌘, so the shortcut is still fn. Try a different one."
        )

        session.stop()
        XCTAssertFalse(restored.isRunning)
        XCTAssertEqual(restored.stopCount, 1)
    }

    func testInitialSelectedShortcutFailureFallsBackToLastWorkingChoice() async throws {
        let factory = FakeHotkeyFactory(failingChoices: [.rightCommand])
        let preferences = AppPreferences(defaults: defaults)
        preferences.hotkeyChoice = .rightOption
        let session = makeSession(factory: factory, preferences: preferences)

        XCTAssertTrue(session.setHotkeyChoice(.rightCommand))
        try await session.prepare()
        XCTAssertNoThrow(try session.start())

        let selected = try XCTUnwrap(factory.monitors[1])
        let fallback = try XCTUnwrap(factory.monitors.last)
        XCTAssertEqual(selected.choice, .rightCommand)
        XCTAssertFalse(selected.isRunning)
        XCTAssertEqual(fallback.choice, .rightOption)
        XCTAssertTrue(fallback.isRunning)
        XCTAssertEqual(preferences.hotkeyChoice, .rightOption)
        XCTAssertEqual(session.settingsState.hotkeyChoice, .rightOption)
        XCTAssertTrue(
            session.settingsState.shortcutError?.contains(
                HotkeyChoice.rightCommand.displayName
            ) ?? false
        )

        session.stop()
        XCTAssertFalse(fallback.isRunning)
    }

    func testInitialSelectedAndFallbackFailureLeavesSessionNotStarted() async throws {
        let factory = FakeHotkeyFactory(failingChoices: [.rightCommand, .rightOption])
        let preferences = AppPreferences(defaults: defaults)
        preferences.hotkeyChoice = .rightOption
        let session = makeSession(factory: factory, preferences: preferences)

        XCTAssertTrue(session.setHotkeyChoice(.rightCommand))
        try await session.prepare()

        XCTAssertThrowsError(try session.start()) { error in
            guard case DictationSession.SessionError.shortcutRegistrationFailed = error else {
                return XCTFail("Expected shortcut registration failure")
            }
        }

        XCTAssertTrue(factory.monitors.allSatisfy { !$0.isRunning })
        XCTAssertEqual(preferences.hotkeyChoice, .rightOption)
        XCTAssertEqual(session.settingsState.hotkeyChoice, .rightOption)
        XCTAssertEqual(
            session.settingsState.shortcutError,
            "Syrinx can’t use Right ⌘ or Right ⌥ right now. Choose another shortcut, or quit and reopen Syrinx."
        )
    }

    func testRuntimeReplacementAndRollbackFailureLeavesSessionNotStarted() async throws {
        let factory = FakeHotkeyFactory(startFailurePlan: [false, true, true])
        let preferences = AppPreferences(defaults: defaults)
        let session = makeSession(factory: factory, preferences: preferences)

        try await session.prepare()
        try session.start()
        XCTAssertFalse(session.setHotkeyChoice(.rightOption))

        let failedReplacement = try XCTUnwrap(factory.monitors[1])
        let failedRestoration = try XCTUnwrap(factory.monitors[2])
        XCTAssertFalse(failedReplacement.isRunning)
        XCTAssertFalse(failedRestoration.isRunning)
        XCTAssertEqual(preferences.hotkeyChoice, .fnOrGlobe)
        XCTAssertEqual(session.settingsState.hotkeyChoice, .fnOrGlobe)
        XCTAssertEqual(
            session.settingsState.shortcutError,
            "Syrinx can’t use Right ⌥ or fn right now. Choose another shortcut, or quit and reopen Syrinx."
        )

        XCTAssertNoThrow(try session.start())
        let retried = try XCTUnwrap(factory.monitors.last)
        XCTAssertTrue(retried.isRunning)
        session.stop()
    }

    func testSuccessfulShortcutReplacementClearsMonitoringFailure() async throws {
        let factory = FakeHotkeyFactory()
        let session = makeSession(factory: factory, preferences: AppPreferences(defaults: defaults))

        try await session.prepare()
        try session.start()
        let original = try XCTUnwrap(factory.monitors.first)
        original.emit(.monitoringFailed)
        XCTAssertEqual(menuBar.statusTitleForTesting, "The shortcut stopped working")

        XCTAssertTrue(session.setHotkeyChoice(.rightOption))

        XCTAssertEqual(
            menuBar.statusTitleForTesting,
            "Hold \(HotkeyChoice.rightOption.displayName) to dictate"
        )
    }

    func testChoosingTheSameShortcutAgainRestoresItAfterMonitoringFailure() async throws {
        let factory = FakeHotkeyFactory()
        let session = makeSession(factory: factory, preferences: AppPreferences(defaults: defaults))

        try await session.prepare()
        try session.start()
        let original = try XCTUnwrap(factory.monitors.first)
        original.emit(.monitoringFailed)

        XCTAssertTrue(session.setHotkeyChoice(.fnOrGlobe))

        let replacement = try XCTUnwrap(factory.monitors.last)
        XCTAssertFalse(replacement === original)
        XCTAssertTrue(replacement.isRunning)
        XCTAssertNil(session.settingsState.shortcutError)
        XCTAssertEqual(menuBar.statusTitleForTesting, "Hold fn to dictate")
    }

    func testChoosingAnotherShortcutStartsListeningAfterNoneWorked() async throws {
        let factory = FakeHotkeyFactory(startFailurePlan: [false, true, true, false])
        let session = makeSession(factory: factory, preferences: AppPreferences(defaults: defaults))

        try await session.prepare()
        try session.start()
        XCTAssertFalse(session.setHotkeyChoice(.rightOption))

        XCTAssertTrue(session.setHotkeyChoice(.rightCommand))

        XCTAssertTrue(try XCTUnwrap(factory.monitors.last).isRunning)
        XCTAssertNil(session.settingsState.shortcutError)
        XCTAssertEqual(menuBar.statusTitleForTesting, "Hold Right ⌘ to dictate")
    }

    func testCurrentShortcutDoesNotStartDictationWhileRecorderIsActive() async throws {
        let factory = FakeHotkeyFactory()
        let session = makeSession(
            factory: factory,
            preferences: AppPreferences(defaults: defaults)
        )

        try await session.prepare()
        try session.start()
        session.settingsState.setShortcutRecordingActive(true)

        let monitor = try XCTUnwrap(factory.monitors.first)
        monitor.emit(.pressed)
        monitor.emit(.released)

        XCTAssertEqual(session.phase, .idle)
    }

    func testFailedShortcutReplacementAndRestorationKeepMonitoringFailureVisible() async throws {
        let factory = FakeHotkeyFactory(startFailurePlan: [false, true, true])
        let session = makeSession(factory: factory, preferences: AppPreferences(defaults: defaults))

        try await session.prepare()
        try session.start()
        let original = try XCTUnwrap(factory.monitors.first)
        original.emit(.monitoringFailed)

        XCTAssertFalse(session.setHotkeyChoice(.rightOption))

        XCTAssertEqual(menuBar.statusTitleForTesting, "The shortcut stopped working")
    }

    func testMonitoringFailureRemainsVisibleAfterTranscriptionAndPersistsShortcutError() async throws {
        let factory = FakeHotkeyFactory()
        let preferences = AppPreferences(defaults: defaults)
        let session = makeSession(
            factory: factory,
            preferences: preferences,
            capture: FakeAudioCapture(samples: [Float](repeating: 0.25, count: 4_800))
        )

        try await session.prepare()
        try session.start()
        let monitor = try XCTUnwrap(factory.monitors.first)
        let transcriptionFinished = expectation(description: "transcription finishes")
        var recordingWasStarted = false
        var transcriptionWasFinished = false
        session.settingsState.addObserver {
            if !session.settingsState.hotkeyChangeAllowed {
                recordingWasStarted = true
            } else if recordingWasStarted && !transcriptionWasFinished {
                transcriptionWasFinished = true
                transcriptionFinished.fulfill()
            }
        }

        monitor.emit(.pressed)
        monitor.emit(.released)
        monitor.emit(.monitoringFailed)
        await fulfillment(of: [transcriptionFinished], timeout: 1)

        XCTAssertEqual(menuBar.statusTitleForTesting, "The shortcut stopped working")
        XCTAssertEqual(
            session.settingsState.shortcutError,
            "The shortcut stopped working. Choose it again, or quit and reopen Syrinx."
        )
    }

    func testMenuBarFailureLatchSurvivesRendersAndClearsOnRecoveryActions() {
        let menuBar = MenuBarController(modelID: "test-model")
        let state = SettingsState(model: TestModel.model, preferences: preferencesForTest())
        menuBar.bind(to: state)
        state.setModelState(.ready)
        menuBar.setStarted(true)
        menuBar.setFailure("shortcut unavailable")

        state.setHotkeyChangeAllowed(false)
        state.setHotkeyChangeAllowed(true)
        menuBar.setRecording(false)
        XCTAssertEqual(menuBar.statusTitleForTesting, "shortcut unavailable")

        menuBar.setHotkeyChoice(.rightOption)
        XCTAssertEqual(menuBar.statusTitleForTesting, "shortcut unavailable")

        menuBar.setStarted(false)
        menuBar.setStarted(true)
        XCTAssertEqual(
            menuBar.statusTitleForTesting,
            "Hold \(HotkeyChoice.rightOption.displayName) to dictate"
        )

        menuBar.setFailure("shortcut unavailable")
        menuBar.setRecording(true)
        menuBar.setRecording(false)
        XCTAssertEqual(
            menuBar.statusTitleForTesting,
            "Hold \(HotkeyChoice.rightOption.displayName) to dictate"
        )
    }

    private func preferencesForTest() -> AppPreferences {
        AppPreferences(defaults: defaults)
    }

    private func makeSession(
        factory: FakeHotkeyFactory,
        preferences: AppPreferences,
        capture: any DictationAudioCapture = AudioCapture()
    ) -> DictationSession {
        let service = FakeLoginItemService()
        let loginItemController = LoginItemController(service: service)
        menuBar = MenuBarController(modelID: "test-model")
        return DictationSession(
            model: TestModel.model,
            transcriber: TestTranscriber(),
            monitorFactory: { choice in factory.make(choice: choice) },
            capture: capture,
            preferences: preferences,
            loginItemController: loginItemController,
            menuBar: menuBar
        )
    }
}

private enum TestModel {
    static let model = TranscriptionModel(
        id: "test-model",
        displayName: "Test model",
        engine: .whisperKit,
        whisperKitID: "test-model",
        sizeMB: 1,
        languages: ["en"],
        recommended: false
    )
}

private struct TestTranscriber: Transcriber {
    let modelID = "test-model"

    func prepare() async throws {}

    func transcribe(_ audio: [Float]) async throws -> String {
        ""
    }
}

private enum FakeHotkeyError: Error {
    case registrationFailed
}

@MainActor
private final class FakeHotkeyFactory {
    private let failingChoices: Set<HotkeyChoice>
    private var startFailurePlan: [Bool]
    private(set) var monitors: [FakeHotkeyMonitor] = []

    init(failingChoices: Set<HotkeyChoice> = [], startFailurePlan: [Bool] = []) {
        self.failingChoices = failingChoices
        self.startFailurePlan = startFailurePlan
    }

    func make(choice: HotkeyChoice) -> FakeHotkeyMonitor {
        let shouldFailStart: Bool
        if startFailurePlan.isEmpty {
            shouldFailStart = failingChoices.contains(choice)
        } else {
            shouldFailStart = startFailurePlan.removeFirst()
        }
        let monitor = FakeHotkeyMonitor(
            choice: choice,
            shouldFailStart: shouldFailStart
        )
        monitors.append(monitor)
        return monitor
    }
}

private final class FakeHotkeyMonitor: HotkeyMonitoring {
    let choice: HotkeyChoice
    let shouldFailStart: Bool
    private(set) var isRunning = false
    private(set) var stopCount = 0
    private var onEvent: ((HotkeyMonitor.Event) -> Void)?

    init(choice: HotkeyChoice, shouldFailStart: Bool) {
        self.choice = choice
        self.shouldFailStart = shouldFailStart
    }

    func start(onEvent: @escaping (HotkeyMonitor.Event) -> Void) throws {
        if shouldFailStart {
            throw FakeHotkeyError.registrationFailed
        }
        self.onEvent = onEvent
        isRunning = true
    }

    func emit(_ event: HotkeyMonitor.Event) {
        onEvent?(event)
    }

    func stop() {
        stopCount += 1
        isRunning = false
    }
}

private final class FakeAudioCapture: DictationAudioCapture {
    var onLevel: ((Float) -> Void)?
    var onSamples: (([Float]) -> Void)?
    private let samples: [Float]
    private var isRecording = false

    init(samples: [Float]) {
        self.samples = samples
    }

    func start() throws {
        isRecording = true
    }

    func stop() -> [Float] {
        guard isRecording else { return [] }
        isRecording = false
        return samples
    }
}

private final class FakeLoginItemService: LoginItemServiceAdapter {
    var status: LoginItemStatus = .disabled

    func register() throws {
        status = .enabled
    }

    func unregister() throws {
        status = .disabled
    }
}
