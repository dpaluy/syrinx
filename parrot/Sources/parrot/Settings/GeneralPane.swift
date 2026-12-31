import SwiftUI

struct GeneralPane: View {
    @ObservedObject var model: SettingsViewModel

    private var state: SettingsState { model.state }

    var body: some View {
        Form {
            Section {
                shortcut
                login
            }
            Section("Permissions") {
                permission(.microphone, title: "Microphone")
                permission(.accessibility, title: "Accessibility")
            }
            Section("About") {
                LabeledContent("Version", value: state.appVersion)
                LabeledContent("Powered by MajesticLabs") {
                    Link("majesticlabs.dev", destination: URL(string: "https://majesticlabs.dev")!)
                        .foregroundStyle(Color(nsColor: MajesticTokens.Color.accent))
                }
            }
        }
        .settingsPane()
    }

    private var shortcut: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent {
                ShortcutField(button: model.shortcutButton, isRecording: state.shortcutRecordingActive)
            } label: {
                SettingLabel(
                    title: "Hold to dictate",
                    detail: state.shortcutRecordingActive
                        ? "Press the key or keys to hold, or Esc to cancel."
                        : "Let go to insert your words. Press Esc to cancel."
                )
            }
            if let error = state.shortcutError {
                ProblemRow(text: error)
            }
        }
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Open at login", isOn: $model.opensAtLogin)
            if let problem = model.loginItemProblem {
                ProblemRow(
                    text: problem,
                    buttonTitle: "Open Login Items…",
                    action: model.openLoginItems
                )
            }
        }
    }

    private func permission(_ pane: SyrinxPermissionPane, title: String) -> some View {
        let status = state.permissionState.status(for: pane)
        return LabeledContent {
            if status == .granted {
                StatusLabel.good(status.displayText)
            } else if status == .unknown {
                Text(status.displayText)
            } else {
                StatusLabel.problem(status.displayText)
            }
            if let recovery = state.permissionState.recoveryTitle(for: pane) {
                Button(recovery) { model.recover(pane) }
                    .accessibilityLabel("\(recovery) for \(title)")
            }
        } label: {
            SettingLabel(title: title, detail: model.permissionDetail(for: pane))
        }
    }
}
