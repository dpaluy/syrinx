import Foundation

public enum ModelLifecycleState: Equatable, Sendable {
    case checking
    case downloading(progress: Double?)
    case downloaded
    case loading
    case ready
    case failed(String)

    public func displayText(
        modelName: String,
        failure: ModelFailure = .download
    ) -> String {
        switch self {
        case .checking, .downloaded, .loading:
            return "Getting \(modelName) ready…"
        case .downloading(let progress):
            guard let progress else { return "Downloading \(modelName)…" }
            return "Downloading \(modelName)… \(Self.percent(progress))%"
        case .ready:
            return "\(modelName) is ready"
        case .failed:
            return failure == .download
                ? "\(modelName) didn’t download"
                : "\(modelName) didn’t load"
        }
    }

    public var progressFraction: Double? {
        guard case .downloading(let progress) = self else { return nil }
        return progress
    }

    static func percent(_ value: Double) -> Int {
        Int((max(0, min(1, value)) * 100).rounded())
    }
}

@MainActor
public final class SettingsState {
    public private(set) var model: TranscriptionModel
    public let selectableModels: [TranscriptionModel]
    public let appVersion: String
    public let preferences: AppPreferences

    public private(set) var modelState: ModelLifecycleState
    public private(set) var modelFailure: ModelFailure = .download
    public private(set) var loginItemStatus: LoginItemStatus
    public private(set) var loginItemOperationError: String?
    public private(set) var hotkeyChoice: HotkeyChoice
    public private(set) var hotkeyChangeAllowed = true
    public private(set) var shortcutRecordingActive = false
    public private(set) var modelChangeAllowed = true
    public private(set) var shortcutError: String?
    public private(set) var permissionState: SyrinxPermissionState
    private(set) var dictationReport: DictationReport?

    public var recordingUnavailableReason: String? {
        permissionState.recordingUnavailableReason
    }

    private var observers: [() -> Void] = []

    public init(
        model: TranscriptionModel,
        selectableModels: [TranscriptionModel] = ModelRegistry.inProcessModels,
        appVersion: String = AppVersion.current(),
        preferences: AppPreferences = AppPreferences(),
        modelState: ModelLifecycleState = .checking,
        loginItemStatus: LoginItemStatus = .disabled,
        loginItemOperationError: String? = nil,
        permissionState: SyrinxPermissionState = .unknown
    ) {
        self.model = model
        self.selectableModels = selectableModels
        self.appVersion = appVersion
        self.preferences = preferences
        self.modelState = modelState
        self.loginItemStatus = loginItemStatus
        self.loginItemOperationError = loginItemOperationError
        self.hotkeyChoice = preferences.hotkeyChoice
        self.permissionState = permissionState
    }

    public func addObserver(_ observer: @escaping () -> Void) {
        observers.append(observer)
        observer()
    }

    private var lastModelStateSequence: UInt64 = 0

    public func setModelState(
        _ state: ModelLifecycleState,
        sequence: UInt64? = nil,
        failure: ModelFailure = .download
    ) {
        let nextSequence = sequence ?? lastModelStateSequence &+ 1
        guard nextSequence > lastModelStateSequence else { return }
        lastModelStateSequence = nextSequence
        guard modelState != state else { return }
        modelState = state
        modelFailure = failure
        notifyObservers()
    }

    public func setModel(_ model: TranscriptionModel) {
        guard self.model.id != model.id else { return }
        self.model = model
        notifyObservers()
    }

    public func setHotkeyChoice(_ choice: HotkeyChoice) {
        guard hotkeyChoice != choice else { return }
        hotkeyChoice = choice
        notifyObservers()
    }

    public func setLoginItemStatus(
        _ status: LoginItemStatus,
        operationError: String? = nil
    ) {
        guard loginItemStatus != status || loginItemOperationError != operationError else { return }
        loginItemStatus = status
        loginItemOperationError = operationError
        notifyObservers()
    }

    func setDictationReport(_ report: DictationReport?) {
        guard dictationReport != report else { return }
        dictationReport = report
        notifyObservers()
    }

    public func setHotkeyChangeAllowed(_ allowed: Bool) {
        guard hotkeyChangeAllowed != allowed else { return }
        hotkeyChangeAllowed = allowed
        notifyObservers()
    }

    public func setShortcutRecordingActive(_ active: Bool) {
        guard shortcutRecordingActive != active else { return }
        shortcutRecordingActive = active
        notifyObservers()
    }

    public func setModelChangeAllowed(_ allowed: Bool) {
        guard modelChangeAllowed != allowed else { return }
        modelChangeAllowed = allowed
        notifyObservers()
    }

    public func setShortcutError(_ message: String?) {
        guard shortcutError != message else { return }
        shortcutError = message
        notifyObservers()
    }

    public func setPermissionState(_ state: SyrinxPermissionState) {
        guard permissionState != state else { return }
        permissionState = state
        notifyObservers()
    }

    public func refreshPreferences() {
        let choice = preferences.hotkeyChoice
        guard hotkeyChoice != choice else { return }
        hotkeyChoice = choice
        notifyObservers()
    }

    private func notifyObservers() {
        observers.forEach { $0() }
    }
}
