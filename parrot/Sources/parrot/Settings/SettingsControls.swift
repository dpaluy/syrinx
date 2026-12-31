import SwiftUI

/// A setting's name with one line that says what it does.
struct SettingLabel: View {
    var title: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            if let detail {
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One problem, what to do about it, and a button that starts doing it.
struct ProblemRow: View {
    var text: String
    var buttonTitle: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color(nsColor: MajesticTokens.Color.warning))
                .accessibilityLabel("Problem")
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let buttonTitle {
                Button(buttonTitle, action: action)
            }
        }
    }
}

struct StatusLabel: View {
    var text: String
    var symbol: String
    var color: Color

    static func good(_ text: String) -> StatusLabel {
        StatusLabel(text: text, symbol: "checkmark.circle.fill", color: Color(nsColor: MajesticTokens.Color.success))
    }

    static func problem(_ text: String) -> StatusLabel {
        StatusLabel(text: text, symbol: "exclamationmark.triangle.fill", color: Color(nsColor: MajesticTokens.Color.warning))
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(.isStaticText)
    }
}

/// Shows an AppKit control that its owner keeps and updates.
struct HostedControl: NSViewRepresentable {
    let control: NSControl

    func makeNSView(context: Context) -> ControlHost { ControlHost(control: control) }
    func updateNSView(_ host: ControlHost, context: Context) {}
}

/// SwiftUI also makes copies of a view to measure it. A control can only be in
/// one place, so it goes to the copy that is in a window.
final class ControlHost: NSView {
    private let control: NSControl

    init(control: NSControl) {
        self.control = control
        super.init(frame: .zero)
        setContentHuggingPriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) {
        fatalError("ControlHost does not support storyboards")
    }

    override var intrinsicContentSize: NSSize { control.intrinsicContentSize }
    override var alignmentRectInsets: NSEdgeInsets { control.alignmentRectInsets }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        control.frame = bounds
        control.autoresizingMask = [.width, .height]
        addSubview(control)
    }
}

/// The shortcut button, ringed while it waits for keys.
struct ShortcutField: View {
    var button: ShortcutRecorderButton
    var isRecording: Bool

    var body: some View {
        HostedControl(control: button)
            .frame(width: 108)
            .alignmentGuide(.firstTextBaseline) { _ in button.firstBaselineOffsetFromTop }
            .overlay {
                if isRecording {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .inset(by: -2)
                        .stroke(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 3)
                }
            }
    }
}

extension View {
    /// Every pane sizes its window to fit, so nothing scrolls.
    func settingsPane() -> some View {
        formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 540)
    }
}
