import ApplicationServices
import AppKit
import AVFoundation
import Foundation
import SyrinxClient

@main
struct SyrinxApplication {
    static func main() {
        let application = NSApplication.shared
        let delegate = SyrinxAppDelegate()
        application.delegate = delegate
        application.mainMenu = MainMenu.make()
        application.setActivationPolicy(.accessory)
        application.run()
    }
}

@MainActor
final class SyrinxAppDelegate: NSObject, NSApplicationDelegate {
    /// Set by earlier versions after their first-run message, so people who
    /// already use Syrinx do not see setup again.
    private static let setupCompleteKey = "Syrinx.didShowFirstRunGuidance"

    private var session: DictationSession?
    private var setupWindow: SetupWindowController?

    private var isSetupComplete: Bool {
        get { UserDefaults.standard.bool(forKey: Self.setupCompleteKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.setupCompleteKey) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let session = try makeSession()
            self.session = session
            session.updatePermissions(Permissions.currentState())
            session.setSetupPending(!isSetupComplete)
            Task { await prepare(session) }
            if !isSetupComplete || !session.settingsState.permissionState.allGranted {
                showSetup()
            }
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Syrinx can’t open"
            alert.informativeText = "This copy of Syrinx is missing its speech models. Download Syrinx again and replace this copy."
            alert.runModal()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        session?.stop()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        recheckPermissions()
    }

    private func makeSession() throws -> DictationSession {
        let preferences = AppPreferences()
        guard let model = ModelRegistry.preferredInProcessModel(
            selectedID: preferences.selectedModelID
        ) else {
            throw AppError.selectedModelMissing
        }
        let session = try DictationSession(
            model: model,
            preferences: preferences,
            onPermissionRecovery: { [weak self] pane in
                self?.recoverPermission(pane)
            },
            onPermissionRecheck: { [weak self] in
                self?.recheckPermissions()
            }
        )
        session.onSetupRequested = { [weak self] in
            self?.showSetup()
        }
        session.onDictationFinished = { [weak self] outcome in
            self?.setupWindow?.dictationFinished(outcome)
        }
        return session
    }

    /// The model loads while the user grants access, so neither waits.
    private func prepare(_ session: DictationSession) async {
        do {
            try await session.prepare()
        } catch {
            if setupWindow?.isOpen != true {
                session.showSettings(.model)
            }
            return
        }
        recheckPermissions()
        if session.settingsState.shortcutError != nil, setupWindow?.isOpen != true {
            session.showSettings(.general)
        }
    }

    private func recoverPermission(_ pane: SyrinxPermissionPane) {
        switch pane {
        case .microphone:
            Task {
                let prompted = await Permissions.recoverMicrophone()
                recheckPermissions()
                if prompted { returnFromPrompt() }
            }
        case .accessibility:
            preparedSetupWindow()?.guideAccessibility()
        }
    }

    /// macOS gives focus to another app when its prompt closes.
    private func returnFromPrompt() {
        if let setupWindow, setupWindow.isOpen {
            setupWindow.showSetup()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func recheckPermissions() {
        guard let session else { return }
        let state = Permissions.currentState()
        session.updatePermissions(state)
        guard state.allGranted else { return }
        // A shortcut failure shows in the menu and in Settings.
        try? session.resumeAfterPermissionRecovery()
    }

    // MARK: Setup

    private func showSetup() {
        preparedSetupWindow()?.showSetup()
    }

    private func preparedSetupWindow() -> SetupWindowController? {
        guard let session else { return nil }
        let window = setupWindow ?? makeSetupWindow(for: session)
        setupWindow = window
        return window
    }

    private func makeSetupWindow(for session: DictationSession) -> SetupWindowController {
        SetupWindowController(
            state: session.settingsState,
            system: SetupSystem(
                fnKeyDoesNothing: { FnKeySetting.doesNothing },
                openKeyboardSettings: { FnKeySetting.openSettings() },
                openAccessibilityList: { Task { await Permissions.openAccessibilityList() } },
                requestMicrophone: { [weak self] in self?.recoverPermission(.microphone) },
                recheckPermissions: { [weak self] in self?.recheckPermissions() }
            ),
            onHotkeyChoiceChanged: { [weak session] in session?.setHotkeyChoice($0) ?? false },
            onRetryModel: { [weak session] in
                guard let session else { return }
                Task { await session.setModel(session.settingsState.model) }
            },
            onReady: { [weak self] in self?.finishSetup() }
        )
    }

    private func finishSetup() {
        guard !isSetupComplete else { return }
        isSetupComplete = true
        session?.setSetupPending(false)
    }
}

private enum AppError: Error {
    case selectedModelMissing
}

@MainActor
private enum Permissions {
    static func currentState() -> SyrinxPermissionState {
        let microphone: SyrinxPermissionStatus
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            microphone = .granted
        case .notDetermined:
            microphone = .notDetermined
        case .denied:
            microphone = .denied
        case .restricted:
            microphone = .restricted
        @unknown default:
            microphone = .restricted
        }
        return SyrinxPermissionState(
            microphone: microphone,
            accessibility: AXIsProcessTrusted() ? .granted : .denied
        )
    }

    /// Asks once if macOS still can; otherwise opens the right System Settings page.
    /// Returns whether macOS showed its prompt.
    static func recoverMicrophone() async -> Bool {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
            return true
        }
        openSettings(anchor: "Privacy_Microphone")
        return false
    }

    /// macOS ties an entry to one build of an ad-hoc signed app. After an update
    /// the old entry still looks switched on but does nothing, so it goes first.
    static func openAccessibilityList() async {
        if !AXIsProcessTrusted(), let bundleID = Bundle.main.bundleIdentifier {
            await withCheckedContinuation { continuation in
                let reset = Process()
                reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
                reset.arguments = ["reset", "Accessibility", bundleID]
                reset.terminationHandler = { _ in continuation.resume() }
                do { try reset.run() } catch { continuation.resume() }
            }
        }
        openSettings(anchor: "Privacy_Accessibility")
    }

    private static func openSettings(anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + anchor) {
            NSWorkspace.shared.open(url)
        }
    }
}
