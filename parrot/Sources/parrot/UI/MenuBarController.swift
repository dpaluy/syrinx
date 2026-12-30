import AppKit

/// Where a menu item takes the user.
public enum MenuDestination: Equatable, Sendable {
    case setup
    case settings(SettingsPane)
    case permission(SyrinxPermissionPane)
}

/// Status bar item in the top-right of the menu bar. Shows recording state at
/// a glance and provides the only persistent control surface for the daemon
/// (since we run as `.accessory`  -  no dock icon, no main window).
@MainActor
public final class MenuBarController: NSObject {
    /// The first line of the menu: what is happening, or what to fix.
    private enum Status {
        case note(String)
        case problem(String, fix: String, MenuDestination?)
        case setup
    }

    private enum Activity {
        case idle
        case recording
        case transcribing
    }

    enum DictationProblem {
        case microphoneFailed
        case transcriptionFailed
    }

    private let statusItem: NSStatusItem
    private let noteItem = NSMenuItem.sectionHeader(title: "")
    private let actionItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let copyLastDictationItem: NSMenuItem
    private var modelName: String
    private var settingsAction: (() -> Void)?
    private var copyLastDictationAction: (() -> Void)?
    private var destinationAction: ((MenuDestination) -> Void)?
    private var destination: MenuDestination?
    private var modelState: ModelLifecycleState?
    private var modelFailure: ModelFailure = .download
    private var permissionState: SyrinxPermissionState = .unknown
    private var hotkeyChoice: HotkeyChoice = .fnOrGlobe
    private var shortcutHasError = false
    private var activity: Activity = .idle
    private var isStarted = false
    private var isSetupPending = false
    private var shortcutFailure: String?
    private var dictationProblem: DictationProblem?
    private(set) var statusTitleForTesting = ""

    public init(modelID: String, settingsAction: (() -> Void)? = nil) {
        self.modelName = ModelRegistry.find(modelID)?.displayName ?? modelID
        self.settingsAction = settingsAction
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        copyLastDictationItem = NSMenuItem(
            title: "Copy Last Dictation",
            action: #selector(copyLastDictationClicked),
            keyEquivalent: ""
        )
        super.init()

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(noteItem)
        actionItem.target = self
        menu.addItem(actionItem)
        menu.addItem(.separator())

        copyLastDictationItem.target = self
        copyLastDictationItem.isEnabled = false
        menu.addItem(copyLastDictationItem)

        let settings = NSMenuItem(
            title: "Settings…",
            action: #selector(settingsClicked),
            keyEquivalent: ","
        )
        settings.target = self
        menu.addItem(settings)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: "Quit Syrinx",
            action: #selector(quitClicked),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
        render()
    }

    public func setSettingsAction(_ action: (() -> Void)?) {
        settingsAction = action
    }

    public func setCopyLastDictationAction(_ action: (() -> Void)?) {
        copyLastDictationAction = action
    }

    /// Called when the user chooses a problem or an unfinished setup.
    public func setDestinationAction(_ action: ((MenuDestination) -> Void)?) {
        destinationAction = action
    }

    public func setLastDictationAvailable(_ available: Bool) {
        copyLastDictationItem.isEnabled = available
    }

    public func bind(to state: SettingsState) {
        state.addObserver { [weak self, weak state] in
            guard let self, let state else { return }
            self.modelState = state.modelState
            self.modelFailure = state.modelFailure
            self.hotkeyChoice = state.hotkeyChoice
            self.permissionState = state.permissionState
            self.shortcutHasError = state.shortcutError != nil
            self.modelName = state.model.displayName
            self.render()
        }
    }

    public func setRecording(_ recording: Bool) {
        activity = recording ? .recording : .idle
        if recording {
            shortcutFailure = nil
            dictationProblem = nil
        }
        render()
    }

    public func setTranscribing() {
        activity = .transcribing
        render()
    }

    public func setStarted(_ started: Bool) {
        isStarted = started
        if started {
            shortcutFailure = nil
        }
        render()
    }

    public func setSetupPending(_ pending: Bool) {
        isSetupPending = pending
        render()
    }

    /// Stays visible until the shortcut works again.
    internal func setFailure(_ failure: String) {
        shortcutFailure = failure
        activity = .idle
        render()
    }

    internal func clearFailure() {
        shortcutFailure = nil
        render()
    }

    /// Stays visible until the next recording starts.
    internal func setDictationProblem(_ problem: DictationProblem) {
        dictationProblem = problem
        render()
    }

    public func setModelState(_ state: ModelLifecycleState) {
        modelState = state
        render()
    }

    public func setModel(_ model: TranscriptionModel) {
        modelName = model.displayName
        render()
    }

    public func setHotkeyChoice(_ choice: HotkeyChoice) {
        hotkeyChoice = choice
        render()
    }

    private var isReady: Bool {
        guard isStarted, shortcutFailure == nil else { return false }
        if let modelState, modelState != .ready { return false }
        return true
    }

    private var status: Status {
        switch activity {
        case .recording: return .note("Recording…")
        case .transcribing: return .note("Transcribing…")
        case .idle: break
        }
        if isSetupPending { return .setup }
        if let shortcutFailure {
            return .problem(
                shortcutFailure,
                fix: "Open Settings to choose it again",
                .settings(.general)
            )
        }
        if let problem = permissionProblem { return problem }
        if let modelState, modelState != .ready {
            let text = modelState.displayText(modelName: modelName, failure: modelFailure)
            guard case .failed = modelState else { return .note(text) }
            return .problem(text, fix: "Open Settings to try again", .settings(.model))
        }
        guard isStarted else {
            guard shortcutHasError else { return .note("Getting \(modelName) ready…") }
            return .problem(
                "The shortcut isn’t working",
                fix: "Open Settings to choose another",
                .settings(.general)
            )
        }
        switch dictationProblem {
        case .microphoneFailed:
            return .problem(
                "The microphone didn’t start",
                fix: "Check that one is connected, then try again",
                nil
            )
        case .transcriptionFailed:
            return .problem(
                "The last dictation didn’t work",
                fix: "Hold \(hotkeyChoice.displayName) to try again",
                nil
            )
        case nil:
            return .note("Hold \(hotkeyChoice.displayName) to dictate")
        }
    }

    private var permissionProblem: Status? {
        guard let title = permissionState.recordingUnavailableReason,
              permissionState != .unknown
        else { return nil }
        switch (permissionState.microphone, permissionState.accessibility) {
        case (.denied, .granted):
            return .problem(title, fix: "Turn it on in System Settings", .permission(.microphone))
        case (.granted, _):
            return .problem(title, fix: "Turn it on in System Settings", .permission(.accessibility))
        case (_, .granted):
            return .problem(title, fix: "Open Settings to turn it on", .settings(.general))
        default:
            return .problem(title, fix: "Open Settings to turn them on", .settings(.general))
        }
    }

    private func render() {
        let status = self.status
        switch status {
        case .note(let title):
            statusTitleForTesting = title
            noteItem.title = title
            destination = nil
        case .problem(let title, let fix, let destination):
            statusTitleForTesting = title
            configureActionItem(title: title, fix: fix, destination: destination)
        case .setup:
            statusTitleForTesting = "Finish Setting Up Syrinx…"
            configureActionItem(title: statusTitleForTesting, fix: nil, destination: .setup)
        }
        if case .note = status {
            noteItem.isHidden = false
            actionItem.isHidden = true
        } else {
            noteItem.isHidden = true
            actionItem.isHidden = false
        }
        renderIcon()
    }

    private func configureActionItem(title: String, fix: String?, destination: MenuDestination?) {
        self.destination = destination
        actionItem.title = title
        actionItem.action = destination == nil ? nil : #selector(actionClicked)
        actionItem.isEnabled = destination != nil
        actionItem.image = fix == nil ? nil : Self.problemImage
        if #available(macOS 14.4, *) {
            actionItem.subtitle = fix
        } else if let fix {
            actionItem.title = title + ". " + fix
        }
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) {
            actionItem.preferredImageVisibility = .visible
        }
        #endif
    }

    private static let problemImage = NSImage(
        systemSymbolName: "exclamationmark.triangle.fill",
        accessibilityDescription: "Problem"
    )?.withSymbolConfiguration(.init(paletteColors: [.white, .systemOrange]))

    private static let readyIcon = MicrophoneGlyph.image(recording: false)
    private static let recordingIcon = MicrophoneGlyph.image(recording: true)

    private func renderIcon() {
        guard let button = statusItem.button else { return }
        let isRecording = activity == .recording
        button.image = isRecording ? Self.recordingIcon : Self.readyIcon
        button.appearsDisabled = activity == .idle && !isReady
        switch activity {
        case .recording: button.setAccessibilityLabel("Syrinx, recording")
        case .transcribing: button.setAccessibilityLabel("Syrinx, transcribing")
        case .idle: button.setAccessibilityLabel(isReady ? "Syrinx, ready" : "Syrinx, not ready")
        }
    }

    internal func chooseStatusItemForTesting() { actionClicked() }

    @objc private func actionClicked() {
        guard let destination else { return }
        destinationAction?(destination)
    }

    @objc private func quitClicked() {
        NSApp.terminate(nil)
    }

    @objc private func settingsClicked() {
        settingsAction?()
    }

    @objc private func copyLastDictationClicked() {
        copyLastDictationAction?()
    }
}
