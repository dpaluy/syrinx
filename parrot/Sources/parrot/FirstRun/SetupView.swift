import AppKit
import SwiftUI

struct SetupView: View {
    static let size = CGSize(width: 560, height: 540)

    @ObservedObject var model: SetupModel
    var close: () -> Void

    var body: some View {
        Group {
            switch model.page {
            case .checklist: SetupChecklist(model: model)
            case .tryIt(let trial): SetupTrial(model: model, trial: trial, close: close)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }
}

private struct SetupHeader: View {
    /// The artwork itself. macOS puts a gray frame around the one it returns.
    private static let appIcon = Bundle.main.image(forResource: "AppIcon") ?? NSApp.applicationIconImage!

    var title: String
    var text: Text

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: Self.appIcon)
                .resizable()
                .frame(width: 76, height: 76)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: MajesticTokens.Text.titleLarge.size, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            text
                .multilineTextAlignment(.center)
                .frame(height: 16)
        }
        .padding(.top, 38)
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity)
    }
}

private struct SetupFooter<Actions: View>: View {
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack {
            Label("Your voice never leaves this Mac.", systemImage: "lock.fill")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            actions.controlSize(.large)
        }
        .padding(EdgeInsets(top: 4, leading: 20, bottom: 20, trailing: 20))
    }
}

// MARK: - Checklist

private struct SetupChecklist: View {
    @ObservedObject var model: SetupModel

    var body: some View {
        VStack(spacing: 0) {
            SetupHeader(
                title: "Set up Syrinx",
                text: Text("Hold a key, talk, and let go. Your words appear wherever you’re typing.")
                    .foregroundColor(.secondary)
            )
            Form {
                keyRow
                SetupRow(
                    model: model,
                    step: .microphone,
                    symbol: "mic.fill",
                    title: Text("Microphone"),
                    detail: Text("Syrinx listens only while you hold the key.")
                )
                SetupRow(
                    model: model,
                    step: .accessibility,
                    symbol: "accessibility",
                    title: Text("Accessibility"),
                    detail: Text("Lets Syrinx detect the key and type your words.")
                )
                SetupRow(
                    model: model,
                    step: .model,
                    symbol: "arrow.down",
                    title: Text("Speech model"),
                    detail: modelDetail
                )
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            SetupFooter {
                Button("Continue", action: model.continueToTrial)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.isReady)
            }
        }
    }

    @ViewBuilder
    private var keyRow: some View {
        if model.usesFnKey, !model.isChoosingAnotherKey {
            SetupRow(
                model: model,
                step: .key,
                symbol: "globe",
                title: Text("\(globe) fn key"),
                detail: model.fnKeyDoesNothing
                    ? Text("Set to “Do Nothing”, so macOS leaves it to Syrinx.")
                    : Text("Set “Press \(globe) key to” to “Do Nothing”."),
                link: "Use a different key",
                linkAction: model.chooseAnotherKey
            )
        } else {
            SetupRow(
                model: model,
                step: .key,
                symbol: "keyboard",
                title: Text("Dictation key"),
                detail: model.isChoosingAnotherKey
                    ? Text("Press the key or keys you want to hold, then let go.")
                    : Text("Hold \(model.state.hotkeyChoice.displayName) to dictate."),
                link: "Use the fn key instead",
                linkAction: model.useFnKey
            )
        }
    }

    private var globe: Image { Image(systemName: "globe") }

    private var modelDetail: Text {
        switch model.state.modelState {
        case .ready, .downloaded, .loading:
            return Text("Turns your voice into text on this Mac.")
        case .checking, .downloading, .failed:
            return Text("Turns your voice into text on this Mac. \(model.state.model.sizeText).")
        }
    }
}

private struct SetupRow: View {
    @ObservedObject var model: SetupModel
    var step: SetupStep
    var symbol: String
    var title: Text
    var detail: Text
    var link: String?
    var linkAction: () -> Void = {}

    private var state: SetupStepState { model.stepState(step) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            tile
            VStack(alignment: .leading, spacing: 3) {
                title
                description
                if let link, showsLink {
                    Button(link, action: linkAction)
                        .buttonStyle(.link)
                        .font(.callout)
                        .foregroundStyle(Color(nsColor: MajesticTokens.Color.accent))
                }
                if case .working(let progress) = state {
                    working(progress)
                }
            }
            if case .working = state {
                EmptyView()
            } else {
                Spacer(minLength: 12)
                trailing.frame(minHeight: 28)
            }
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(step.name)
    }

    private var tile: some View {
        RoundedRectangle(cornerRadius: MajesticTokens.Radius.control, style: .continuous)
            .fill(Color(nsColor: MajesticTokens.Color.tint))
            .frame(width: MajesticTokens.Size.tile, height: MajesticTokens.Size.tile)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color(nsColor: MajesticTokens.Color.accent))
            }
            .accessibilityHidden(true)
    }

    /// Another key can always be swapped back; fn only offers it until it works.
    private var showsLink: Bool {
        state != .done || !model.usesFnKey
    }

    @ViewBuilder
    private var description: some View {
        if case .problem(let text, _) = state {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color(nsColor: MajesticTokens.Color.warning))
                    .accessibilityLabel("Problem")
                Text(text)
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            detail
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func working(_ progress: Double?) -> some View {
        HStack(spacing: 10) {
            if let progress {
                ProgressView(value: min(1, max(0, progress))).controlSize(.small)
                    .accessibilityLabel("Downloading")
                Text("\(ModelLifecycleState.percent(progress))%")
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            } else {
                ProgressView().controlSize(.mini)
                Text("Getting ready…").font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(height: 16)
    }

    /// Names the step too, because two rows can have the same button.
    private func action(_ title: String) -> some View {
        Button(title) { model.perform(step) }
            .accessibilityLabel("\(title) for \(step.name)")
    }

    @ViewBuilder
    private var trailing: some View {
        switch state {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 17))
                .foregroundStyle(Color(nsColor: MajesticTokens.Color.success))
                .accessibilityLabel("Done")
        case .todo(let button), .problem(_, let button):
            if model.nextStep == step {
                action(button).buttonStyle(.borderedProminent)
            } else {
                action(button)
            }
        case .recordingShortcut:
            ShortcutField(button: model.shortcutButton, isRecording: true)
        case .working:
            EmptyView()
        }
    }
}

// MARK: - Try it

private struct SetupTrial: View {
    @ObservedObject var model: SetupModel
    var trial: SetupModel.Trial
    var close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if trial == .worked {
                SetupHeader(
                    title: "You’re ready to dictate",
                    text: (
                        Text("It works the same way in any app. Look for ")
                            + Text(Image(nsImage: MicrophoneGlyph.image(recording: false, side: 16)))
                                .baselineOffset(-3)
                                .foregroundColor(.primary)
                            + Text(" in the menu bar.")
                    ).foregroundColor(.secondary)
                )
            } else {
                SetupHeader(title: "Try it", text: Text("Hold \(key), say a sentence, then let go."))
            }
            VStack(alignment: .leading, spacing: 8) {
                PracticeField(text: $model.practiceText)
                hint.font(.callout).frame(height: 18)
            }
            .padding(20)
            SetupFooter {
                if trial == .worked {
                    Button("Done", action: close).keyboardShortcut(.defaultAction)
                } else {
                    Button("Skip", action: close)
                }
            }
        }
    }

    private var key: Text { model.state.hotkeyChoice.label }

    @ViewBuilder
    private var hint: some View {
        switch trial {
        case .waiting:
            Text("Your words appear in this box.").foregroundStyle(.secondary)
        case .heardNothing: DictationHint(outcome: .heardNothing, key: key)
        case .microphoneFailed: DictationHint(outcome: .microphoneFailed, key: key)
        case .transcriptionFailed: DictationHint(outcome: .transcriptionFailed, key: key)
        case .worked: DictationHint(outcome: .inserted, key: key)
        }
    }
}
