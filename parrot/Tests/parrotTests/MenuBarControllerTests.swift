import XCTest
@testable import SyrinxClient

@MainActor
final class MenuBarControllerTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var state: SettingsState!
    private var menuBar: MenuBarController!

    override func setUp() async throws {
        _ = NSApplication.shared
        suiteName = "SyrinxMenuTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        state = SettingsState(
            model: ModelRegistry.find("whisper-base.en")!,
            preferences: AppPreferences(defaults: defaults),
            modelState: .ready,
            permissionState: .granted
        )
        menuBar = MenuBarController(modelID: "whisper-base.en")
        menuBar.bind(to: state)
        menuBar.setStarted(true)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testMenuSaysWhatIsHappening() {
        XCTAssertEqual(menuBar.statusTitleForTesting, "Hold fn to dictate")
        menuBar.setRecording(true)
        XCTAssertEqual(menuBar.statusTitleForTesting, "Recording…")
        menuBar.setTranscribing()
        XCTAssertEqual(menuBar.statusTitleForTesting, "Transcribing…")
        menuBar.setRecording(false)
        state.setModelState(.downloading(progress: 0.42))
        XCTAssertEqual(menuBar.statusTitleForTesting, "Downloading Whisper Base… 42%")
    }

    func testEachProblemOpensThePlaceThatFixesIt() {
        var destinations: [MenuDestination] = []
        menuBar.setDestinationAction { destinations.append($0) }

        state.setPermissionState(.init(microphone: .denied, accessibility: .granted))
        XCTAssertEqual(menuBar.statusTitleForTesting, "Microphone access is off")
        menuBar.chooseStatusItemForTesting()

        state.setPermissionState(.init(microphone: .denied, accessibility: .denied))
        XCTAssertEqual(menuBar.statusTitleForTesting, "Microphone and Accessibility are off")
        menuBar.chooseStatusItemForTesting()

        state.setPermissionState(.granted)
        state.setModelState(.failed("offline"))
        XCTAssertEqual(menuBar.statusTitleForTesting, "Whisper Base didn’t download")
        menuBar.chooseStatusItemForTesting()

        menuBar.setSetupPending(true)
        XCTAssertEqual(menuBar.statusTitleForTesting, "Finish Setting Up Syrinx…")
        menuBar.chooseStatusItemForTesting()

        XCTAssertEqual(destinations, [
            .permission(.microphone), .settings(.general), .settings(.model), .setup,
        ])
    }

    func testDictationProblemStaysUntilTheNextRecording() {
        menuBar.setDictationProblem(.transcriptionFailed)
        menuBar.setRecording(false)
        XCTAssertEqual(menuBar.statusTitleForTesting, "The last dictation didn’t work")

        menuBar.setRecording(true)
        menuBar.setRecording(false)
        XCTAssertEqual(menuBar.statusTitleForTesting, "Hold fn to dictate")
    }
}
