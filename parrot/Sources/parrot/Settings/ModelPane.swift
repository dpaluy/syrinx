import AppKit
import SwiftUI

struct ModelPane: View {
    @ObservedObject var model: SettingsViewModel

    private var state: SettingsState { model.state }

    var body: some View {
        Form {
            Section {
                ForEach(state.selectableModels.sorted { $0.sizeMB < $1.sizeMB }, id: \.id) { choice in
                    row(for: choice)
                }
            } header: {
                Text("Speech model")
                Text("Turns your voice into English text on this Mac. A model downloads the first time you choose it.")
            } footer: {
                if model.isModelBusy {
                    Text("You can’t dictate or switch models until this finishes.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .settingsPane()
    }

    private func row(for choice: TranscriptionModel) -> some View {
        let isSelected = choice.id == state.model.id
        let isLocked = !state.modelChangeAllowed && !isSelected
        let secondary: HierarchicalShapeStyle = isLocked ? .tertiary : .secondary
        return VStack(alignment: .leading, spacing: 8) {
            LabeledContent {
                HStack(spacing: 10) {
                    if isSelected, state.modelState == .ready {
                        StatusLabel.good("Ready")
                    }
                    Text(choice.sizeText).monospacedDigit().foregroundStyle(secondary)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    RadioButton(
                        title: choice.displayName,
                        accessibilityLabel: [choice.displayName, choice.summary, choice.sizeText]
                            .compactMap { $0 }.joined(separator: ", "),
                        isOn: isSelected,
                        isEnabled: !isLocked
                    ) { model.select(choice) }
                    if let summary = choice.summary {
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(secondary)
                            .padding(.leading, 22)
                            .accessibilityHidden(true)
                    }
                }
            }
            if isSelected {
                progress(of: choice).padding(.leading, 22)
            }
        }
    }

    @ViewBuilder
    private func progress(of choice: TranscriptionModel) -> some View {
        switch state.modelState {
        case .ready:
            EmptyView()
        case .downloading(let fraction?):
            HStack(spacing: 10) {
                ProgressView(value: min(1, max(0, fraction))).controlSize(.small)
                    .accessibilityLabel("Downloading \(choice.displayName)")
                Text("Downloading \(ModelLifecycleState.percent(fraction))%")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        case .downloading(nil):
            waiting("Downloading…")
        case .checking, .downloaded, .loading:
            waiting("Getting ready…")
        case .failed:
            ProblemRow(
                text: state.modelFailure == .download
                    ? "Couldn’t download \(choice.displayName). Check your internet connection and try again, or choose another model."
                    : "Couldn’t load \(choice.displayName). Try again, or choose another model.",
                buttonTitle: "Try Again"
            ) { model.select(choice) }
        }
    }

    private func waiting(_ text: String) -> some View {
        HStack(spacing: 6) {
            ProgressView().controlSize(.mini)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

extension TranscriptionModel {
    /// What sets this model apart, in the words of someone choosing one.
    var summary: String? {
        switch id {
        case "tinyasr-en": return "Smallest download"
        case "whisper-base.en": return "Recommended"
        case "whisper-small.en": return "More accurate, slower"
        case "whisper-large-v3-turbo": return "Most accurate, slowest to start"
        default: return nil
        }
    }

    var sizeText: String {
        guard sizeMB >= 1_000 else { return "\(sizeMB) MB" }
        return (Double(sizeMB) / 1_000).formatted(.number.precision(.fractionLength(1))) + " GB"
    }
}

/// SwiftUI has no single radio button to place inside a row.
private struct RadioButton: NSViewRepresentable {
    var title: String
    var accessibilityLabel: String
    var isOn: Bool
    var isEnabled: Bool
    var action: () -> Void

    @MainActor
    final class Coordinator: NSObject {
        var action: () -> Void = {}
        @objc func clicked() { action() }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            radioButtonWithTitle: title,
            target: context.coordinator,
            action: #selector(Coordinator.clicked)
        )
        button.setContentHuggingPriority(.required, for: .vertical)
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.action = action
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: isEnabled ? NSColor.labelColor : NSColor.tertiaryLabelColor,
        ])
        button.state = isOn ? .on : .off
        button.isEnabled = isEnabled
        button.setAccessibilityLabel(accessibilityLabel)
    }
}
