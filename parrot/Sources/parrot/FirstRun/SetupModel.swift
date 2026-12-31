import Combine
import Foundation

/// The parts of macOS that setup reads and opens.
@MainActor
public struct SetupSystem {
    /// Whether "Press 🌐 key to" is set to Do Nothing.
    public var fnKeyDoesNothing: () -> Bool
    public var openKeyboardSettings: () -> Void
    /// Opens the Accessibility list without the entry of an earlier version.
    public var openAccessibilityList: () -> Void
    /// Asks for the microphone, or opens System Settings if macOS won't ask again.
    public var requestMicrophone: () -> Void
    public var recheckPermissions: () -> Void

    public init(
        fnKeyDoesNothing: @escaping () -> Bool,
        openKeyboardSettings: @escaping () -> Void,
        openAccessibilityList: @escaping () -> Void,
        requestMicrophone: @escaping () -> Void,
        recheckPermissions: @escaping () -> Void
    ) {
        self.fnKeyDoesNothing = fnKeyDoesNothing
        self.openKeyboardSettings = openKeyboardSettings
        self.openAccessibilityList = openAccessibilityList
        self.requestMicrophone = requestMicrophone
        self.recheckPermissions = recheckPermissions
    }
}

enum SetupStep: CaseIterable {
    case key
    case microphone
    case accessibility
    case model

    /// What VoiceOver calls the step.
    var name: String {
        switch self {
        case .key: return "Dictation key"
        case .microphone: return "Microphone"
        case .accessibility: return "Accessibility"
        case .model: return "Speech model"
        }
    }
}

enum SetupStepState: Equatable {
    /// Waiting for the user to press the button.
    case todo(button: String)
    case problem(String, button: String)
    /// Nil progress means the length is unknown.
    case working(progress: Double?)
    case recordingShortcut
    case done
}

@MainActor
final class SetupModel: ObservableObject {
    enum Page: Equatable {
        case checklist
        case tryIt(Trial)
    }

    enum Trial: Equatable {
        case waiting
        case heardNothing
        case microphoneFailed
        case transcriptionFailed
        case worked
    }

    @Published private(set) var page: Page = .checklist
    @Published private(set) var isChoosingAnotherKey = false
    @Published private(set) var fnKeyDoesNothing: Bool
    /// The text in the practice box.
    @Published var practiceText = "" {
        didSet { finishTrialIfTextArrived() }
    }

    /// Shows the panel that helps in System Settings.
    var onGuideAccessibility: () -> Void = {}
    let state: SettingsState
    let shortcutButton = ShortcutRecorderButton()
    private let system: SetupSystem
    private let onHotkeyChoiceChanged: (HotkeyChoice) -> Bool
    private let onRetryModel: () -> Void
    private var insertedWords = false
    private var finishedOutsideSteps: Set<SetupStep> = []

    init(
        state: SettingsState,
        system: SetupSystem,
        onHotkeyChoiceChanged: @escaping (HotkeyChoice) -> Bool,
        onRetryModel: @escaping () -> Void
    ) {
        self.state = state
        self.system = system
        self.onHotkeyChoiceChanged = onHotkeyChoiceChanged
        self.onRetryModel = onRetryModel
        self.fnKeyDoesNothing = system.fnKeyDoesNothing()
        shortcutButton.setShortcut(state.hotkeyChoice)
        shortcutButton.onRecordingChanged = { [weak self] active in
            self?.state.setShortcutRecordingActive(active)
            if !active { self?.isChoosingAnotherKey = false }
        }
        shortcutButton.onShortcutRecorded = { [weak self] choice in
            self?.onHotkeyChoiceChanged(choice) ?? false
        }
        state.addObserver { [weak self] in
            guard let self else { return }
            self.shortcutButton.setShortcut(self.state.hotkeyChoice)
            self.objectWillChange.send()
        }
        _ = noticeFinishedOutsideStep()
    }

    var usesFnKey: Bool { state.hotkeyChoice == .fnOrGlobe }

    func stepState(_ step: SetupStep) -> SetupStepState {
        switch step {
        case .key:
            if isChoosingAnotherKey { return .recordingShortcut }
            if let error = state.shortcutError {
                return .problem(error, button: "Choose Another Key…")
            }
            return !usesFnKey || fnKeyDoesNothing ? .done : .todo(button: "Open Keyboard Settings…")
        case .microphone:
            switch state.permissionState.microphone {
            case .granted: return .done
            case .unknown, .notDetermined: return .todo(button: "Allow…")
            case .denied, .restricted:
                return .problem(
                    "Microphone access is off. Turn on Syrinx in System Settings.",
                    button: "Open System Settings…"
                )
            }
        case .accessibility:
            if state.permissionState.accessibility == .granted { return .done }
            return .todo(button: "Allow…")
        case .model:
            switch state.modelState {
            case .ready: return .done
            case .downloading(let progress): return .working(progress: progress)
            case .checking, .downloaded, .loading: return .working(progress: nil)
            case .failed:
                return .problem(
                    state.modelFailure == .download
                        ? "The download stopped. Check your internet connection."
                        : "The model didn’t load.",
                    button: "Try Again"
                )
            }
        }
    }

    /// The step whose button is highlighted.
    var nextStep: SetupStep? {
        guard !isChoosingAnotherKey else { return nil }
        return SetupStep.allCases.first { step in
            switch stepState(step) {
            case .todo, .problem: return true
            case .working, .recordingShortcut, .done: return false
            }
        }
    }

    var isReady: Bool {
        SetupStep.allCases.allSatisfy { stepState($0) == .done }
    }

    func perform(_ step: SetupStep) {
        switch step {
        case .key:
            if state.shortcutError != nil {
                chooseAnotherKey()
            } else {
                system.openKeyboardSettings()
            }
        case .microphone:
            system.requestMicrophone()
        case .accessibility:
            onGuideAccessibility()
            system.openAccessibilityList()
        case .model:
            onRetryModel()
        }
    }

    func chooseAnotherKey() {
        isChoosingAnotherKey = true
        shortcutButton.beginRecording()
    }

    func useFnKey() {
        shortcutButton.cancelRecording()
        isChoosingAnotherKey = false
        _ = onHotkeyChoiceChanged(.fnOrGlobe)
    }

    /// macOS does not announce these changes, so the window asks regularly.
    func recheck() {
        system.recheckPermissions()
        let fnKeyDoesNothing = system.fnKeyDoesNothing()
        if self.fnKeyDoesNothing != fnKeyDoesNothing {
            self.fnKeyDoesNothing = fnKeyDoesNothing
        }
    }

    /// Whether a step that sends the user to a macOS prompt or System Settings
    /// was finished since the last call. The model is not one: it finishes by
    /// itself, and must not interrupt other work.
    func noticeFinishedOutsideStep() -> Bool {
        let finished = Set([.key, .microphone, .accessibility].filter { stepState($0) == .done })
        defer { finishedOutsideSteps = finished }
        return !finished.isSubset(of: finishedOutsideSteps)
    }

    func startOver() {
        page = .checklist
        practiceText = ""
        insertedWords = false
    }

    func continueToTrial() {
        guard isReady else { return }
        page = .tryIt(.waiting)
    }

    func dictationFinished(_ outcome: DictationOutcome) {
        guard case .tryIt(let trial) = page, trial != .worked else { return }
        switch outcome {
        case .inserted:
            insertedWords = true
            finishTrialIfTextArrived()
        case .heardNothing: page = .tryIt(.heardNothing)
        case .microphoneFailed: page = .tryIt(.microphoneFailed)
        case .transcriptionFailed: page = .tryIt(.transcriptionFailed)
        }
    }

    /// The words are typed or pasted into the box a moment after dictation ends.
    private func finishTrialIfTextArrived() {
        guard insertedWords, !practiceText.isEmpty, case .tryIt = page else { return }
        page = .tryIt(.worked)
    }
}
