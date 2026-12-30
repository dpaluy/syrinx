import SwiftUI

struct TextPane: View {
    @ObservedObject var model: SettingsViewModel
    @ObservedObject var replacements: ReplacementsModel

    init(model: SettingsViewModel) {
        self.model = model
        replacements = model.replacements
    }

    var body: some View {
        Form {
            Section {
                Picker(selection: $model.textOutputMode) {
                    ForEach(TextOutputMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                } label: {
                    SettingLabel(
                        title: "Insert words by",
                        detail: "If an app ignores your words, try Pasting. Your clipboard is put back afterward."
                    )
                }
                Toggle(isOn: $model.spokenPunctuation) {
                    SettingLabel(
                        title: "Spoken punctuation",
                        detail: "Say “comma” to get a comma, or “new line” to start one."
                    )
                }
            }
            Section {
                VStack(spacing: 0) {
                    ReplacementsTable(model: replacements)
                        .frame(height: 156)
                        .overlay {
                            if replacements.rows.isEmpty {
                                Text("No replacements")
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 24)
                                    .allowsHitTesting(false)
                            }
                        }
                    Divider()
                    buttons
                }
                .listRowInsets(EdgeInsets())
                if let problem = replacements.problem {
                    ProblemRow(text: problem)
                }
            } header: {
                Text("Replacements")
                Text("Fix words Syrinx gets wrong. Spelling and capitals must match what it typed.")
            }
        }
        .settingsPane()
    }

    private var buttons: some View {
        HStack(spacing: 0) {
            Button { replacements.addRow() } label: {
                Image(systemName: "plus").frame(width: 28, height: 24).contentShape(Rectangle())
            }
            .help("Add a replacement")
            .accessibilityLabel("Add replacement")
            Divider().frame(height: 14)
            Button { replacements.removeSelectedRow() } label: {
                Image(systemName: "minus").frame(width: 28, height: 24).contentShape(Rectangle())
            }
            .help("Remove the selected replacement")
            .accessibilityLabel("Remove replacement")
            .disabled(replacements.selectedRow == nil)
            Spacer()
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 4)
    }
}
