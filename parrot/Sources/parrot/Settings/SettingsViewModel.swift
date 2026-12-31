import AppKit
import Combine

/// Connects the Settings panes to `SettingsState` and the app's actions.
@MainActor
final class SettingsViewModel: ObservableObject {
    let state: SettingsState
    let shortcutButton = ShortcutRecorderButton()
    let replacements: ReplacementsModel
    @Published var playgroundText = ""

    private let loginItemController: LoginItemController
    private let onHotkeyChoiceChanged: (HotkeyChoice) -> Bool
    private let onModelChanged: (TranscriptionModel) -> Void
    private let onPermissionRecovery: (SyrinxPermissionPane) -> Void

    init(
        state: SettingsState,
        loginItemController: LoginItemController,
        onHotkeyChoiceChanged: @escaping (HotkeyChoice) -> Bool,
        onModelChanged: @escaping (TranscriptionModel) -> Void,
        onPermissionRecovery: @escaping (SyrinxPermissionPane) -> Void
    ) {
        self.state = state
        self.loginItemController = loginItemController
        self.onHotkeyChoiceChanged = onHotkeyChoiceChanged
        self.onModelChanged = onModelChanged
        self.onPermissionRecovery = onPermissionRecovery
        self.replacements = ReplacementsModel(preferences: state.preferences)
        connectShortcutButton()
        state.addObserver { [weak self] in
            self?.refresh()
        }
    }

    private func connectShortcutButton() {
        shortcutButton.onRecordingChanged = { [weak state] active in
            state?.setShortcutRecordingActive(active)
        }
        shortcutButton.onShortcutRecorded = { [weak self] choice in
            guard let self,
                  self.state.hotkeyChangeAllowed,
                  self.onHotkeyChoiceChanged(choice)
            else { return false }
            self.state.preferences.hotkeyChoice = choice
            self.state.setHotkeyChoice(choice)
            return true
        }
    }

    private func refresh() {
        shortcutButton.setShortcut(state.hotkeyChoice)
        if !state.hotkeyChangeAllowed {
            shortcutButton.cancelRecording()
        }
        shortcutButton.isEnabled = state.hotkeyChangeAllowed
        objectWillChange.send()
    }

    // MARK: Login item

    var opensAtLogin: Bool {
        get { state.loginItemStatus == .enabled || state.loginItemStatus == .requiresApproval }
        set {
            let status = loginItemController.setEnabled(newValue)
            state.setLoginItemStatus(status, operationError: loginItemController.operationError)
            objectWillChange.send()
        }
    }

    var loginItemProblem: String? {
        if state.loginItemOperationError != nil {
            return "macOS didn’t let Syrinx change this. You can change it in Login Items."
        }
        if state.loginItemStatus == .requiresApproval {
            return "macOS needs your approval. Turn on Syrinx in Login Items."
        }
        return nil
    }

    func refreshLoginItem() {
        let status = loginItemController.refresh()
        state.setLoginItemStatus(status, operationError: loginItemController.operationError)
    }

    func openLoginItems() {
        loginItemController.openLoginItemsSettings()
    }

    // MARK: Text

    var textOutputMode: TextOutputMode {
        get { state.preferences.textOutputMode }
        set {
            state.preferences.textOutputMode = newValue
            objectWillChange.send()
        }
    }

    var spokenPunctuation: Bool {
        get { state.preferences.spokenPunctuationEnabled }
        set {
            state.preferences.spokenPunctuationEnabled = newValue
            objectWillChange.send()
        }
    }

    // MARK: Model

    func select(_ model: TranscriptionModel) {
        if state.modelChangeAllowed {
            onModelChanged(model)
        }
        objectWillChange.send()
    }

    var isModelBusy: Bool {
        switch state.modelState {
        case .ready, .failed: return false
        case .checking, .downloading, .downloaded, .loading: return true
        }
    }

    // MARK: Playground

    /// Why holding the shortcut would do nothing right now.
    var dictationBlocker: String? {
        if let reason = state.recordingUnavailableReason { return "\(reason). Turn it on in General." }
        if let error = state.shortcutError { return error }
        switch state.modelState {
        case .ready: return nil
        case .failed: return "The speech model isn’t working. Check the Model tab."
        case .checking, .downloading, .downloaded, .loading: return "The speech model is still getting ready."
        }
    }

    func clearPlayground() {
        playgroundText = ""
        clearDictationReport()
    }

    func clearDictationReport() {
        state.setDictationReport(nil)
    }

    // MARK: Permissions

    func recover(_ pane: SyrinxPermissionPane) {
        onPermissionRecovery(pane)
    }

    func permissionDetail(for pane: SyrinxPermissionPane) -> String {
        switch (pane, state.permissionState.status(for: pane)) {
        case (_, .restricted):
            return "This Mac’s management settings block it. Ask whoever manages the Mac to allow Syrinx."
        case (.microphone, .granted), (.microphone, .unknown):
            return "Syrinx listens only while you hold the shortcut."
        case (.microphone, _):
            return "Syrinx can’t hear you until you turn this on."
        case (.accessibility, .granted), (.accessibility, .unknown):
            return "Lets Syrinx detect the shortcut and type your words."
        case (.accessibility, _):
            return "Syrinx can’t detect the shortcut or type until you turn this on."
        }
    }
}
