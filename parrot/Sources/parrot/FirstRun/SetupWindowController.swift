import AppKit
import SwiftUI

/// Takes someone who just opened Syrinx to their first dictation.
@MainActor
public final class SetupWindowController: NSWindowController {
    let model: SetupModel
    private let onReady: () -> Void
    private var recheckTask: Task<Void, Never>?

    public init(
        state: SettingsState,
        system: SetupSystem,
        onHotkeyChoiceChanged: @escaping (HotkeyChoice) -> Bool,
        onRetryModel: @escaping () -> Void,
        onReady: @escaping () -> Void
    ) {
        self.onReady = onReady
        model = SetupModel(
            state: state,
            system: system,
            onHotkeyChoiceChanged: onHotkeyChoiceChanged,
            onRetryModel: onRetryModel
        )
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: SetupView.size),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Set Up Syrinx"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        super.init(window: window)

        let host = NSHostingController(rootView: SetupView(model: model) { [weak window] in
            window?.close()
        })
        host.safeAreaRegions = []
        window.contentViewController = host
        window.setContentSize(SetupView.size)
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.center()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: window
        )
    }

    public required init?(coder: NSCoder) {
        fatalError("SetupWindowController does not support storyboards")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public var isOpen: Bool { window?.isVisible == true || window?.isMiniaturized == true }

    public func showSetup() {
        if !isOpen { model.startOver() }
        model.recheck()
        NSApp.activate(ignoringOtherApps: true)
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        startRechecking()
    }

    public func dictationFinished(_ outcome: DictationOutcome) {
        model.dictationFinished(outcome)
    }

    private func startRechecking() {
        recheckTask?.cancel()
        recheckTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                let step = self.model.nextStep
                self.model.recheck()
                if self.model.isReady { self.onReady() }
                // System Settings is usually in front when a step completes.
                if self.model.page == .checklist, self.model.nextStep != step {
                    self.window?.orderFrontRegardless()
                }
            }
        }
    }

    @objc private func windowWillClose(_ notification: Notification) {
        recheckTask?.cancel()
        recheckTask = nil
        model.shortcutButton.cancelRecording()
        if model.isReady { onReady() }
    }
}
