import AppKit
import SwiftUI

public enum SettingsPane: Int, CaseIterable, Sendable {
    case general
    case text
    case model
    case playground

    var title: String {
        switch self {
        case .general: return "General"
        case .text: return "Text"
        case .model: return "Model"
        case .playground: return "Playground"
        }
    }

    fileprivate var symbolName: String {
        switch self {
        case .general: return "gearshape"
        case .text: return "character.cursor.ibeam"
        case .model: return "cpu"
        case .playground: return "waveform"
        }
    }
}

@MainActor
public final class SettingsWindowController: NSWindowController {
    let model: SettingsViewModel
    private let tabs = NSTabViewController()
    private let onPermissionRecheck: () -> Void
    private let activeScreenVisibleFrame: () -> NSRect?

    public init(
        state: SettingsState,
        loginItemController: LoginItemController? = nil,
        onHotkeyChoiceChanged: @escaping (HotkeyChoice) -> Bool,
        onModelChanged: @escaping (TranscriptionModel) -> Void = { _ in },
        onPermissionRecovery: @escaping (SyrinxPermissionPane) -> Void = { _ in },
        onPermissionRecheck: @escaping () -> Void = {},
        activeScreenVisibleFrame: @escaping () -> NSRect? = {
            NSScreen.main?.visibleFrame ?? NSScreen.screens.first?.visibleFrame
        }
    ) {
        self.model = SettingsViewModel(
            state: state,
            loginItemController: loginItemController ?? LoginItemController(),
            onHotkeyChoiceChanged: onHotkeyChoiceChanged,
            onModelChanged: onModelChanged,
            onPermissionRecovery: onPermissionRecovery
        )
        self.onPermissionRecheck = onPermissionRecheck
        self.activeScreenVisibleFrame = activeScreenVisibleFrame

        tabs.tabStyle = .toolbar
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        super.init(window: window)

        addPane(.general, GeneralPane(model: model))
        addPane(.text, TextPane(model: model))
        addPane(.model, ModelPane(model: model))
        addPane(.playground, PlaygroundPane(model: model))

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsWindowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: window
        )
        // The user may be back from approving Syrinx in Login Items.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsWindowDidBecomeKey(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: window
        )
    }

    public required init?(coder: NSCoder) {
        fatalError("SettingsWindowController does not support storyboards")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// Opens Settings on the given pane, or on the last one used.
    public func showSettings(_ pane: SettingsPane? = nil) {
        onPermissionRecheck()
        model.state.refreshPreferences()
        model.refreshLoginItem()
        model.replacements.reloadIfChanged()
        if let pane {
            tabs.selectedTabViewItemIndex = pane.rawValue
        }
        window?.layoutIfNeeded()
        let visibleFrame = activeScreenVisibleFrame()
        showWindow(nil)
        if let visibleFrame {
            centerWindow(in: visibleFrame)
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func addPane(_ pane: SettingsPane, _ view: some View) {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = [.preferredContentSize]
        host.title = pane.title
        let item = NSTabViewItem(viewController: host)
        item.label = pane.title
        item.image = NSImage(systemSymbolName: pane.symbolName, accessibilityDescription: nil)
        tabs.addTabViewItem(item)
    }

    private func centerWindow(in visibleFrame: NSRect) {
        guard let window else { return }

        let windowFrame = window.frame
        let centeredX = visibleFrame.midX - (windowFrame.width / 2)
        let centeredY = visibleFrame.midY - (windowFrame.height / 2)
        let maximumX = max(visibleFrame.minX, visibleFrame.maxX - windowFrame.width)
        let maximumY = max(visibleFrame.minY, visibleFrame.maxY - windowFrame.height)
        let origin = NSPoint(
            x: min(max(centeredX, visibleFrame.minX), maximumX),
            y: min(max(centeredY, visibleFrame.minY), maximumY)
        )
        window.setFrameOrigin(origin)
    }

    @objc private func settingsWindowWillClose(_ notification: Notification) {
        model.shortcutButton.cancelRecording()
        // Ends an edit in the replacements table, which saves it.
        window?.makeFirstResponder(nil)
    }

    @objc private func settingsWindowDidBecomeKey(_ notification: Notification) {
        model.refreshLoginItem()
    }

    func beginShortcutRecordingForTesting() {
        model.shortcutButton.beginRecording()
    }

    var shortcutButtonTitleForTesting: String {
        model.shortcutButton.title
    }

    func handleShortcutKeyDownForTesting(
        keyCode: CGKeyCode,
        modifierFlags: NSEvent.ModifierFlags,
        charactersIgnoringModifiers: String?
    ) {
        model.shortcutButton.handleKeyDown(
            keyCode: keyCode,
            modifierFlags: modifierFlags,
            charactersIgnoringModifiers: charactersIgnoringModifiers
        )
    }

    func handleShortcutFlagsChangedForTesting(
        keyCode: CGKeyCode,
        modifierFlags: NSEvent.ModifierFlags
    ) {
        model.shortcutButton.handleFlagsChanged(
            keyCode: keyCode,
            modifierFlags: modifierFlags
        )
    }
}
