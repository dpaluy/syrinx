import AppKit
import XCTest
@testable import SyrinxClient

@MainActor
final class SettingsWindowControllerTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "SyrinxSettingsWindowTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        _ = NSApplication.shared
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        suiteName = nil
        defaults = nil
        super.tearDown()
    }

    func testSettingsGroupsControlsIntoNamedPanes() throws {
        let controller = makeController()
        let tabs = try XCTUnwrap(controller.window?.contentViewController as? NSTabViewController)

        XCTAssertEqual(tabs.tabViewItems.map(\.label), ["General", "Text", "Model", "Playground"])
        for pane in SettingsPane.allCases {
            controller.showSettings(pane)
            XCTAssertEqual(tabs.selectedTabViewItemIndex, pane.rawValue)
        }
    }

    func testEveryPaneKeepsItsControlsInsideAWindowThatFitsASmallScreen() throws {
        let model = TranscriptionModel(
            id: "a-model-identifier-that-is-long-enough-to-exercise-the-window-width",
            displayName: "A transcription model with a long descriptive display name",
            engine: .whisperKit,
            whisperKitID: "long-model",
            sizeMB: 1_620,
            languages: ["en"],
            recommended: false
        )
        let state = SettingsState(
            model: model,
            selectableModels: ModelRegistry.inProcessModels + [model],
            preferences: AppPreferences(defaults: defaults),
            modelState: .failed(String(repeating: "Permission was denied. ", count: 12)),
            loginItemOperationError: String(repeating: "Approval is required. ", count: 8),
            permissionState: SyrinxPermissionState(microphone: .denied, accessibility: .denied)
        )
        state.setShortcutError(String(repeating: "Choose another shortcut. ", count: 6))
        let report = DictationReport(
            outcome: .inserted,
            modelName: model.displayName,
            recordingSeconds: 60,
            waitSeconds: 1.5,
            heard: String(repeating: "a long dictation comma ", count: 60),
            typed: String(repeating: "a long dictation, ", count: 60)
        )
        let controller = SettingsWindowController(
            state: state,
            loginItemController: LoginItemController(service: FakeLoginItemService()),
            onHotkeyChoiceChanged: { _ in true }
        )

        for pane in SettingsPane.allCases {
            controller.showSettings(pane)
            settle()
            state.setDictationReport(report)
            settle()
            let window = try XCTUnwrap(controller.window)
            let contentView = try XCTUnwrap(window.contentView)
            contentView.layoutSubtreeIfNeeded()
            let controls = interactiveControls(in: contentView)

            // The visible height of a 13-inch MacBook Air set to larger text.
            XCTAssertLessThanOrEqual(window.frame.height, 610, "\(pane)")
            XCTAssertFalse(controls.isEmpty, "\(pane)")
            for control in controls {
                let frame = control.convert(control.bounds, to: contentView)
                XCTAssertGreaterThan(frame.width, 0, "Expected usable width for \(control)")
                XCTAssertGreaterThan(frame.height, 0, "Expected usable height for \(control)")
                XCTAssertTrue(
                    contentView.bounds.contains(frame),
                    "Expected \(control) frame \(frame) inside \(contentView.bounds)"
                )
            }
        }
    }

    func testShowSettingsCentersWindowInsideActiveScreenVisibleFrame() throws {
        let visibleFrame = NSRect(x: 1_200, y: 80, width: 1_000, height: 800)
        let controller = makeController(activeScreenVisibleFrame: { visibleFrame })

        controller.showSettings()

        let windowFrame = try XCTUnwrap(controller.window?.frame)
        XCTAssertEqual(windowFrame.midX, visibleFrame.midX, accuracy: 0.5)
        XCTAssertEqual(windowFrame.midY, visibleFrame.midY, accuracy: 0.5)
        XCTAssertTrue(visibleFrame.contains(windowFrame))
    }

    func testShowSettingsAgainMovesExistingWindowToNewActiveScreen() throws {
        var visibleFrame = NSRect(x: 0, y: 40, width: 1_000, height: 800)
        let controller = makeController(activeScreenVisibleFrame: { visibleFrame })
        controller.showSettings()

        visibleFrame = NSRect(x: 1_200, y: 80, width: 1_000, height: 800)
        controller.showSettings()

        let windowFrame = try XCTUnwrap(controller.window?.frame)
        XCTAssertEqual(windowFrame.midX, visibleFrame.midX, accuracy: 0.5)
        XCTAssertEqual(windowFrame.midY, visibleFrame.midY, accuracy: 0.5)
        XCTAssertTrue(visibleFrame.contains(windowFrame))
    }

    func testShowSettingsAgainPreservesActiveReplacementDraftAndSelection() throws {
        let preferences = AppPreferences(defaults: defaults)
        preferences.literalReplacements = [
            LiteralReplacement(match: "hello", replacement: "hi"),
        ]
        let controller = makeController(preferences: preferences)
        controller.showSettings(.text)
        settle()
        let editor = try beginEditing(controller, row: 0, column: 1)

        type("hi there", into: editor)
        let selection = NSRange(location: 3, length: 5)
        editor.setSelectedRange(selection)

        controller.showSettings()
        settle()

        XCTAssertTrue(controller.window?.firstResponder === editor)
        XCTAssertEqual(editor.string, "hi there")
        XCTAssertEqual(editor.selectedRange(), selection)
    }

    func testPlaygroundTakesTheKeyboardEachTimeItOpens() throws {
        let controller = makeController()
        let window = try XCTUnwrap(controller.window)
        controller.showSettings(.playground)
        settle()
        let box = try XCTUnwrap(window.firstResponder as? PracticeTextView)
        box.insertText("hello", replacementRange: box.selectedRange())
        XCTAssertEqual(controller.model.playgroundText, "hello")

        controller.showSettings(.general)
        settle()
        controller.showSettings(.playground)
        settle()
        XCTAssertTrue(window.firstResponder is PracticeTextView)

        controller.model.clearPlayground()
        settle()
        XCTAssertEqual((window.firstResponder as? PracticeTextView)?.string, "")
    }

    func testTypingInTheReplacementsTablePersistsConfiguredRules() throws {
        let preferences = AppPreferences(defaults: defaults)
        let controller = makeController(preferences: preferences)
        controller.showSettings(.text)
        settle()

        controller.model.replacements.addRow()
        settle()
        type("syrinks", into: try beginEditing(controller, row: 0, column: 0))
        type("Syrinx", into: try beginEditing(controller, row: 0, column: 1))

        XCTAssertEqual(preferences.literalReplacements, [
            LiteralReplacement(match: "syrinks", replacement: "Syrinx"),
        ])
    }

    func testUnrelatedStateRefreshDoesNotClobberActiveReplacementEditor() throws {
        let preferences = AppPreferences(defaults: defaults)
        preferences.literalReplacements = [
            LiteralReplacement(match: "hello", replacement: "hi"),
        ]
        let controller = makeController(preferences: preferences)
        controller.showSettings(.text)
        settle()
        let editor = try beginEditing(controller, row: 0, column: 0)
        type("hello wor", into: editor)
        let selection = NSRange(location: 6, length: 3)
        editor.setSelectedRange(selection)

        controller.model.state.setHotkeyChangeAllowed(false)
        settle()

        XCTAssertTrue(controller.window?.firstResponder === editor)
        XCTAssertEqual(editor.string, "hello wor")
        XCTAssertEqual(editor.selectedRange(), selection)
    }

    func testShortcutButtonRecordsNextKeyChordAndUpdatesState() {
        let preferences = AppPreferences(defaults: defaults)
        let state = SettingsState(model: TestModel.model, preferences: preferences)
        var received: HotkeyChoice?
        let controller = SettingsWindowController(
            state: state,
            loginItemController: LoginItemController(service: FakeLoginItemService()),
            onHotkeyChoiceChanged: {
                received = $0
                return true
            }
        )

        controller.beginShortcutRecordingForTesting()
        XCTAssertEqual(controller.shortcutButtonTitleForTesting, "Press keys…")
        controller.handleShortcutKeyDownForTesting(
            keyCode: 0,
            modifierFlags: [.shift, .command],
            charactersIgnoringModifiers: "a"
        )

        let choice = HotkeyChoice(
            keyCode: 0,
            requiredFlags: [.maskShift, .maskCommand],
            keyLabel: "A"
        )
        XCTAssertEqual(received, choice)
        XCTAssertEqual(state.hotkeyChoice, choice)
        XCTAssertEqual(preferences.hotkeyChoice, choice)
        XCTAssertEqual(controller.shortcutButtonTitleForTesting, "⇧⌘A")
    }

    func testEscapeCancelsShortcutRecordingWithoutChangingSavedShortcut() {
        let preferences = AppPreferences(defaults: defaults)
        preferences.hotkeyChoice = .rightOption
        let state = SettingsState(model: TestModel.model, preferences: preferences)
        var changeCount = 0
        let controller = SettingsWindowController(
            state: state,
            loginItemController: LoginItemController(service: FakeLoginItemService()),
            onHotkeyChoiceChanged: { _ in
                changeCount += 1
                return true
            }
        )

        controller.beginShortcutRecordingForTesting()
        XCTAssertTrue(state.shortcutRecordingActive)
        controller.handleShortcutKeyDownForTesting(
            keyCode: 53,
            modifierFlags: [],
            charactersIgnoringModifiers: nil
        )

        XCTAssertEqual(changeCount, 0)
        XCTAssertFalse(state.shortcutRecordingActive)
        XCTAssertEqual(preferences.hotkeyChoice, .rightOption)
        XCTAssertEqual(state.hotkeyChoice, .rightOption)
        XCTAssertEqual(
            controller.shortcutButtonTitleForTesting,
            HotkeyChoice.rightOption.displayName
        )
    }

    func testModifierOnlyShortcutRecordsAfterModifierRelease() {
        let preferences = AppPreferences(defaults: defaults)
        let state = SettingsState(model: TestModel.model, preferences: preferences)
        var received: HotkeyChoice?
        let controller = SettingsWindowController(
            state: state,
            loginItemController: LoginItemController(service: FakeLoginItemService()),
            onHotkeyChoiceChanged: {
                received = $0
                return true
            }
        )

        controller.beginShortcutRecordingForTesting()
        controller.handleShortcutFlagsChangedForTesting(
            keyCode: 54,
            modifierFlags: [.command]
        )
        XCTAssertNil(received)
        controller.handleShortcutFlagsChangedForTesting(keyCode: 54, modifierFlags: [])

        XCTAssertEqual(received, .rightCommand)
        XCTAssertEqual(
            controller.shortcutButtonTitleForTesting,
            HotkeyChoice.rightCommand.displayName
        )
    }

    func testFunctionKeyRecordsAsStandaloneWhenMacOSAddsFunctionFlag() {
        let preferences = AppPreferences(defaults: defaults)
        let state = SettingsState(model: TestModel.model, preferences: preferences)
        var received: HotkeyChoice?
        let controller = SettingsWindowController(
            state: state,
            loginItemController: LoginItemController(service: FakeLoginItemService()),
            onHotkeyChoiceChanged: {
                received = $0
                return true
            }
        )

        controller.beginShortcutRecordingForTesting()
        controller.handleShortcutKeyDownForTesting(
            keyCode: 96,
            modifierFlags: [.function],
            charactersIgnoringModifiers: nil
        )

        XCTAssertEqual(
            received,
            HotkeyChoice(keyCode: 96, requiredFlags: [], keyLabel: "F5")
        )
        XCTAssertEqual(controller.shortcutButtonTitleForTesting, "F5")
    }

    func testClosingSettingsCancelsShortcutRecording() {
        let preferences = AppPreferences(defaults: defaults)
        let state = SettingsState(model: TestModel.model, preferences: preferences)
        let controller = SettingsWindowController(
            state: state,
            loginItemController: LoginItemController(service: FakeLoginItemService()),
            onHotkeyChoiceChanged: { _ in true }
        )

        controller.beginShortcutRecordingForTesting()
        controller.window?.close()

        XCTAssertEqual(
            controller.shortcutButtonTitleForTesting,
            HotkeyChoice.defaultChoice.displayName
        )
    }

    /// SwiftUI measures a row with a copy of its views, which must not take the button.
    func testShortcutButtonIsInTheWindowThatShowsIt() throws {
        let settings = makeController()
        settings.showSettings(.general)
        settle()
        XCTAssertTrue(settings.model.shortcutButton.window === settings.window)

        let setup = SetupWindowController(
            state: SettingsState(model: TestModel.model, preferences: AppPreferences(defaults: defaults)),
            system: SetupSystem(
                fnKeyDoesNothing: { false },
                openKeyboardSettings: {},
                openAccessibilityList: {},
                requestMicrophone: {},
                recheckPermissions: {}
            ),
            onHotkeyChoiceChanged: { _ in true },
            onRetryModel: {},
            onReady: {}
        )
        setup.showSetup()
        defer { setup.close() }
        settle()
        setup.model.chooseAnotherKey()
        settle()
        XCTAssertTrue(setup.model.shortcutButton.window === setup.window)
    }

    func testPermissionRowsShowCurrentStateAndInvokeRecovery() throws {
        let state = SettingsState(
            model: TestModel.model,
            preferences: AppPreferences(defaults: defaults),
            permissionState: SyrinxPermissionState(
                microphone: .denied,
                accessibility: .granted
            )
        )
        var recoveredPane: SyrinxPermissionPane?
        var recheckCount = 0
        let controller = SettingsWindowController(
            state: state,
            loginItemController: LoginItemController(service: FakeLoginItemService()),
            onHotkeyChoiceChanged: { _ in true },
            onPermissionRecovery: { recoveredPane = $0 },
            onPermissionRecheck: { recheckCount += 1 }
        )
        controller.showSettings(.general)

        XCTAssertEqual(state.permissionState.microphone.displayText, "Off")
        XCTAssertEqual(state.permissionState.accessibility.displayText, "Allowed")
        XCTAssertEqual(state.permissionState.recoveryTitle(for: .microphone), "Open System Settings…")
        XCTAssertNil(state.permissionState.recoveryTitle(for: .accessibility))
        controller.model.recover(.microphone)
        XCTAssertEqual(recoveredPane, .microphone)
        XCTAssertEqual(recheckCount, 1)
    }

    private func interactiveControls(in view: NSView) -> [NSView] {
        var controls: [NSView] = []
        if !view.isHidden,
           view is NSButton || view is NSSwitch
               || (view as? NSTextField)?.isEditable == true
               || (view as? NSTextView)?.isEditable == true {
            controls.append(view)
        }
        for subview in view.subviews {
            controls.append(contentsOf: interactiveControls(in: subview))
        }
        return controls
    }

    private func firstSubview<View: NSView>(of type: View.Type, in view: NSView) -> View? {
        if let match = view as? View {
            return match
        }
        for subview in view.subviews {
            if let match = firstSubview(of: type, in: subview) {
                return match
            }
        }
        return nil
    }

    /// Lets SwiftUI and the tab view finish the changes a test just made.
    private func settle() {
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    }

    private func beginEditing(
        _ controller: SettingsWindowController,
        row: Int,
        column: Int
    ) throws -> NSTextView {
        let window = try XCTUnwrap(controller.window)
        let table = try XCTUnwrap(
            firstSubview(of: NSTableView.self, in: try XCTUnwrap(window.contentView))
        )
        let cell = try XCTUnwrap(
            table.view(atColumn: column, row: row, makeIfNecessary: true) as? ReplacementCellView
        )
        XCTAssertTrue(window.makeFirstResponder(cell.field))
        return try XCTUnwrap(cell.field.currentEditor() as? NSTextView)
    }

    private func type(_ text: String, into editor: NSTextView) {
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: editor.selectedRange())
    }

    private func makeController(
        preferences: AppPreferences? = nil,
        activeScreenVisibleFrame: @escaping () -> NSRect? = {
            NSRect(x: 0, y: 0, width: 1_440, height: 900)
        }
    ) -> SettingsWindowController {
        let preferences = preferences ?? AppPreferences(defaults: defaults)
        let state = SettingsState(model: TestModel.model, preferences: preferences)
        return SettingsWindowController(
            state: state,
            loginItemController: LoginItemController(service: FakeLoginItemService()),
            onHotkeyChoiceChanged: { _ in true },
            activeScreenVisibleFrame: activeScreenVisibleFrame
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

private final class FakeLoginItemService: LoginItemServiceAdapter {
    var status: LoginItemStatus = .disabled

    func register() throws {
        status = .enabled
    }

    func unregister() throws {
        status = .disabled
    }
}
