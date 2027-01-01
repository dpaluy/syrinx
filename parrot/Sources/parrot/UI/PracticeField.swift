import AppKit
import SwiftUI

/// A plain text box that takes the keyboard when it appears, so dictated words land in it.
struct PracticeField: View {
    @Binding var text: String

    var body: some View {
        PracticeTextBox(text: $text)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.accentColor.opacity(0.55), lineWidth: 2)
            }
    }
}

private struct PracticeTextBox: NSViewRepresentable {
    @Binding var text: String

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = PracticeTextView.scrollableTextView()
        if let view = scrollView.documentView as? NSTextView {
            view.font = .systemFont(ofSize: 15)
            view.isRichText = false
            view.allowsUndo = true
            view.textContainerInset = NSSize(width: 8, height: 10)
            view.setAccessibilityLabel("Practice box")
            view.delegate = context.coordinator
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let view = scrollView.documentView as? NSTextView, view.string != text else { return }
        view.string = text
    }
}

final class PracticeTextView: NSTextView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        center.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: nil)
        guard let window else { return }
        center.addObserver(
            self,
            selector: #selector(windowDidBecomeKey(_:)),
            name: NSWindow.didBecomeKeyNotification,
            object: window
        )
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
    }

    /// Closing Settings takes the keyboard away from every control.
    @objc private func windowDidBecomeKey(_ notification: Notification) {
        guard let window, window.firstResponder === window else { return }
        window.makeFirstResponder(self)
    }
}

/// How the last dictation went and, if it failed, what to try.
struct DictationHint: View {
    var outcome: DictationOutcome
    var key: Text

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Image(systemName: outcome == .inserted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(Color(nsColor: outcome == .inserted ? MajesticTokens.Color.success : MajesticTokens.Color.warning))
                .accessibilityHidden(true)
            message
        }
    }

    private var message: Text {
        switch outcome {
        case .inserted:
            Text("That worked.")
        case .heardNothing:
            Text("Syrinx didn’t hear anything. Hold \(key) while you talk, and check your microphone.")
        case .microphoneFailed:
            Text("The microphone didn’t start. Check that one is connected, then try again.")
        case .transcriptionFailed:
            Text("That didn’t work. Hold \(key) and try again.")
        }
    }
}

extension HotkeyChoice {
    /// The key as its keycap shows it.
    var label: Text {
        self == .fnOrGlobe
            ? Text("\(Image(systemName: "globe")) fn")
            : Text(displayName)
    }
}
