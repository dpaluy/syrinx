import Combine
import Foundation

/// The replacements table. Complete rows are saved as the user types; a row
/// without a word to replace stays in the table until it is finished.
@MainActor
final class ReplacementsModel: ObservableObject {
    enum Column: Int {
        case match
        case replacement
    }

    struct Row: Identifiable, Equatable {
        let id = UUID()
        var match: String
        var replacement: String

        var isIncomplete: Bool { match.isEmpty && !replacement.isEmpty }

        func text(in column: Column) -> String {
            column == .match ? match : replacement
        }
    }

    private(set) var rows: [Row] = []
    /// Rises when rows are added, removed or reloaded, but not while typing,
    /// so the table never rebuilds a cell the user is editing.
    @Published private(set) var revision = 0
    @Published private(set) var incompleteCount = 0
    @Published var selectedRow: Int?

    private let preferences: AppPreferences

    init(preferences: AppPreferences) {
        self.preferences = preferences
        reload()
    }

    var saved: [LiteralReplacement] {
        rows
            .filter { !$0.match.isEmpty }
            .map { LiteralReplacement(match: $0.match, replacement: $0.replacement) }
    }

    var problem: String? {
        switch incompleteCount {
        case 0: return nil
        case 1: return "1 replacement is incomplete. Enter the word to replace."
        default: return "\(incompleteCount) replacements are incomplete. Enter the words to replace."
        }
    }

    /// Picks up saved replacements without dropping an unfinished row.
    func reloadIfChanged() {
        if preferences.literalReplacements != saved {
            reload()
        }
    }

    func setText(_ text: String, row: Int, column: Column) {
        guard rows.indices.contains(row), rows[row].text(in: column) != text else { return }
        switch column {
        case .match: rows[row].match = text
        case .replacement: rows[row].replacement = text
        }
        save()
    }

    @discardableResult
    func addRow() -> Int {
        rows.append(Row(match: "", replacement: ""))
        selectedRow = rows.count - 1
        revision += 1
        return rows.count - 1
    }

    func removeSelectedRow() {
        guard let row = selectedRow, rows.indices.contains(row) else { return }
        rows.remove(at: row)
        selectedRow = rows.isEmpty ? nil : min(row, rows.count - 1)
        revision += 1
        save()
    }

    private func reload() {
        rows = preferences.literalReplacements.map {
            Row(match: $0.match, replacement: $0.replacement)
        }
        selectedRow = nil
        revision += 1
        countIncomplete()
    }

    private func save() {
        if preferences.literalReplacements != saved {
            preferences.literalReplacements = saved
        }
        countIncomplete()
    }

    private func countIncomplete() {
        let count = rows.filter(\.isIncomplete).count
        if incompleteCount != count { incompleteCount = count }
    }
}
