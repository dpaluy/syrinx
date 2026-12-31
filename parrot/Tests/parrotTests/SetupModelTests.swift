import XCTest
@testable import SyrinxClient

@MainActor
final class SetupModelTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var state: SettingsState!
    private var fnKeyDoesNothing = false
    private var calls: [String] = []

    override func setUp() async throws {
        _ = NSApplication.shared
        suiteName = "SyrinxSetupTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        state = SettingsState(
            model: ModelRegistry.find("whisper-base.en")!,
            preferences: AppPreferences(defaults: defaults),
            modelState: .downloading(progress: 0.1),
            permissionState: SyrinxPermissionState(microphone: .notDetermined, accessibility: .denied)
        )
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testNewUserGoesFromNothingToAFirstDictation() {
        let model = makeModel()
        XCTAssertEqual(model.stepState(.key), .todo(button: "Open Keyboard Settings…"))
        XCTAssertEqual(model.stepState(.microphone), .todo(button: "Allow…"))
        XCTAssertEqual(model.stepState(.accessibility), .todo(button: "Allow…"))
        XCTAssertEqual(model.stepState(.model), .working(progress: 0.1))
        XCTAssertEqual(model.nextStep, .key)

        model.perform(.key)
        fnKeyDoesNothing = true
        model.recheck()
        XCTAssertEqual(model.stepState(.key), .done)
        XCTAssertEqual(model.nextStep, .microphone)

        model.perform(.microphone)
        state.setPermissionState(.init(microphone: .granted, accessibility: .denied))
        model.onGuideAccessibility = { [unowned self] in calls.append("guide") }
        model.perform(.accessibility)
        XCTAssertEqual(calls, ["keyboard", "microphone", "guide", "accessibility list"])

        state.setPermissionState(.granted)
        model.continueToTrial()
        XCTAssertEqual(model.page, .checklist, "The model is still downloading")

        state.setModelState(.ready)
        XCTAssertTrue(model.isReady)
        model.continueToTrial()
        XCTAssertEqual(model.page, .tryIt(.waiting))

        model.dictationFinished(.heardNothing)
        XCTAssertEqual(model.page, .tryIt(.heardNothing))
        model.dictationFinished(.inserted)
        XCTAssertEqual(model.page, .tryIt(.heardNothing), "The words have not reached the box")
        model.practiceText = "Let’s meet on Thursday."
        XCTAssertEqual(model.page, .tryIt(.worked))
    }

    func testTypingByHandDoesNotCountAsDictation() {
        fnKeyDoesNothing = true
        state.setPermissionState(.granted)
        state.setModelState(.ready)
        let model = makeModel()
        model.continueToTrial()

        model.practiceText = "typed"

        XCTAssertEqual(model.page, .tryIt(.waiting))
    }

    func testProblemsSayWhatToDo() {
        state.setPermissionState(.init(microphone: .denied, accessibility: .granted))
        state.setModelState(.failed("offline"))
        let model = makeModel()

        XCTAssertEqual(model.stepState(.microphone), .problem(
            "Microphone access is off. Turn on Syrinx in System Settings.",
            button: "Open System Settings…"
        ))
        XCTAssertEqual(model.stepState(.model), .problem(
            "The download stopped. Check your internet connection.",
            button: "Try again"
        ))
        model.perform(.model)
        XCTAssertEqual(calls, ["retry"])
    }

    func testAnotherKeyNeedsNoKeyboardSetting() {
        let model = makeModel()

        model.chooseAnotherKey()
        XCTAssertEqual(model.stepState(.key), .recordingShortcut)
        XCTAssertTrue(state.shortcutRecordingActive)
        model.shortcutButton.handleFlagsChanged(keyCode: 61, modifierFlags: [.option])
        model.shortcutButton.handleFlagsChanged(keyCode: 61, modifierFlags: [])

        XCTAssertEqual(state.hotkeyChoice, .rightOption)
        XCTAssertEqual(model.stepState(.key), .done)
        XCTAssertFalse(state.shortcutRecordingActive)

        model.useFnKey()
        XCTAssertEqual(model.stepState(.key), .todo(button: "Open Keyboard Settings…"))
    }

    func testSetupReturnsForEachStepFinishedOutsideSyrinxButNotForTheModel() {
        let model = makeModel()
        XCTAssertFalse(model.noticeFinishedOutsideStep())

        // Out of order: the key step is still open.
        state.setPermissionState(.init(microphone: .granted, accessibility: .denied))
        XCTAssertTrue(model.noticeFinishedOutsideStep())
        XCTAssertFalse(model.noticeFinishedOutsideStep())

        state.setModelState(.ready)
        XCTAssertFalse(model.noticeFinishedOutsideStep())

        fnKeyDoesNothing = true
        model.recheck()
        XCTAssertTrue(model.noticeFinishedOutsideStep())

        state.setPermissionState(.granted)
        XCTAssertTrue(model.noticeFinishedOutsideStep())
    }

    func testGuideSitsInsideTheBottomRightOfTheSettingsWindow() {
        let frame = AccessibilityGuide.frame(
            onWindow: CGRect(x: 100, y: 50, width: 740, height: 625),
            primaryScreenHeight: 982
        )
        XCTAssertEqual(frame.maxX, 830)
        XCTAssertEqual(frame.minY, 317)
    }

    private func makeModel() -> SetupModel {
        SetupModel(
            state: state,
            system: SetupSystem(
                fnKeyDoesNothing: { [unowned self] in fnKeyDoesNothing },
                openKeyboardSettings: { [unowned self] in calls.append("keyboard") },
                openAccessibilityList: { [unowned self] in calls.append("accessibility list") },
                requestMicrophone: { [unowned self] in calls.append("microphone") },
                recheckPermissions: {}
            ),
            onHotkeyChoiceChanged: { [unowned self] choice in
                state.setHotkeyChoice(choice)
                return true
            },
            onRetryModel: { [unowned self] in calls.append("retry") }
        )
    }
}
