import SwiftUI

/// Tries out dictation with the real shortcut, microphone, model and text settings.
struct PlaygroundPane: View {
    @ObservedObject var model: SettingsViewModel

    private var state: SettingsState { model.state }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    PracticeField(text: $model.playgroundText)
                        .frame(height: 100)
                    HStack(alignment: .firstTextBaseline) {
                        status.font(.subheadline)
                        Spacer(minLength: 8)
                        Button("Clear", action: model.clearPlayground)
                            .disabled(model.playgroundText.isEmpty && state.dictationReport == nil)
                    }
                }
            } header: {
                Text("Playground")
                Text("Hold \(state.hotkeyChoice.label), say something, then let go.")
            }
            if let report = state.dictationReport, report.outcome == .inserted {
                Section("Last dictation") {
                    LabeledContent("Model", value: report.modelName)
                    LabeledContent("Recording", value: Self.duration(report.recordingSeconds))
                    LabeledContent("Wait after letting go", value: Self.duration(report.waitSeconds))
                    if report.heard != report.typed {
                        VStack(alignment: .leading, spacing: 4) {
                            SettingLabel(
                                title: "Heard",
                                detail: "Before your replacements and spoken punctuation."
                            )
                            Text(report.heard)
                                .lineLimit(3)
                                .textSelection(.enabled)
                                .help(report.heard)
                        }
                    }
                }
            }
        }
        .settingsPane()
        .onAppear(perform: model.clearDictationReport)
    }

    @ViewBuilder
    private var status: some View {
        if let problem = model.dictationBlocker {
            ProblemRow(text: problem)
        } else if let outcome = state.dictationReport?.outcome, outcome != .inserted {
            DictationHint(outcome: outcome, key: state.hotkeyChoice.label)
        } else {
            Text("Your words appear in this box.").foregroundStyle(.secondary)
        }
    }

    static func duration(_ seconds: Double) -> String {
        seconds < 1
            ? "\(Int((seconds * 1_000).rounded())) ms"
            : "\(seconds.formatted(.number.precision(.fractionLength(1)))) s"
    }
}
