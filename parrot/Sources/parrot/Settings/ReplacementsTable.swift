import AppKit
import SwiftUI

/// A two-column editable table, like the ones in System Settings.
struct ReplacementsTable: NSViewRepresentable {
    @ObservedObject var model: ReplacementsModel

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let table = ReplacementsTableView()
        table.style = .fullWidth
        table.rowHeight = 24
        table.backgroundColor = .clear
        table.allowsMultipleSelection = false
        table.allowsColumnReordering = false
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.setAccessibilityLabel("Replacements")
        for (identifier, title) in [(Coordinator.matchColumn, "Replace"), (Coordinator.replacementColumn, "With")] {
            let column = NSTableColumn(identifier: identifier)
            column.title = title
            column.width = 210
            column.minWidth = 100
            table.addTableColumn(column)
        }
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.onDelete = { [weak model] in model?.removeSelectedRow() }
        context.coordinator.table = table

        let scrollView = NSScrollView()
        scrollView.documentView = table
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.update()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        static let matchColumn = NSUserInterfaceItemIdentifier("match")
        static let replacementColumn = NSUserInterfaceItemIdentifier("replacement")

        weak var table: NSTableView?
        private let model: ReplacementsModel
        private var shownRevision: Int?

        init(model: ReplacementsModel) {
            self.model = model
        }

        func update() {
            guard let table, shownRevision != model.revision else { return }
            let isFirstLoad = shownRevision == nil
            let rowWasAdded = !isFirstLoad && model.rows.count == table.numberOfRows + 1
            shownRevision = model.revision
            let selectedRow = model.selectedRow
            table.reloadData()
            guard let selectedRow else { return }
            table.selectRowIndexes([selectedRow], byExtendingSelection: false)
            table.scrollRowToVisible(selectedRow)
            if rowWasAdded {
                edit(row: selectedRow, column: 0)
            } else if !isFirstLoad {
                table.window?.makeFirstResponder(table)
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            model.rows.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let tableColumn, model.rows.indices.contains(row) else { return nil }
            let column = Self.column(for: tableColumn)
            let cell = tableView.makeView(withIdentifier: tableColumn.identifier, owner: nil)
                as? ReplacementCellView ?? ReplacementCellView(column: column)
            cell.identifier = tableColumn.identifier
            cell.field.delegate = self
            cell.show(model.rows[row])
            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let table else { return }
            let selectedRow = table.selectedRow >= 0 ? table.selectedRow : nil
            if model.selectedRow != selectedRow { model.selectedRow = selectedRow }
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let table,
                  let field = notification.object as? NSTextField,
                  let cell = field.superview?.superview as? ReplacementCellView
            else { return }
            let row = table.row(for: cell)
            model.setText(field.stringValue, row: row, column: cell.column)
            guard model.rows.indices.contains(row),
                  let matchCell = table.view(
                      atColumn: ReplacementsModel.Column.match.rawValue,
                      row: row,
                      makeIfNecessary: false
                  ) as? ReplacementCellView
            else { return }
            matchCell.showProblem(model.rows[row].isIncomplete)
        }

        /// Tab moves through the cells in reading order, then leaves the table.
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard let table,
                  let cell = control.superview?.superview as? ReplacementCellView
            else { return false }
            let step: Int
            switch selector {
            case #selector(NSResponder.insertTab(_:)): step = 1
            case #selector(NSResponder.insertBacktab(_:)): step = -1
            default: return false
            }
            let next = table.row(for: cell) * 2 + cell.column.rawValue + step
            guard next >= 0, next < model.rows.count * 2 else { return false }
            edit(row: next / 2, column: next % 2)
            return true
        }

        private func edit(row: Int, column: Int) {
            guard let table,
                  let cell = table.view(atColumn: column, row: row, makeIfNecessary: true) as? ReplacementCellView
            else { return }
            if table.selectedRow != row {
                table.selectRowIndexes([row], byExtendingSelection: false)
            }
            table.scrollRowToVisible(row)
            table.window?.makeFirstResponder(cell.field)
        }

        private static func column(for tableColumn: NSTableColumn) -> ReplacementsModel.Column {
            tableColumn.identifier == matchColumn ? .match : .replacement
        }
    }
}

/// Deletes the selected row with the Delete key, as Mac tables do.
private final class ReplacementsTableView: NSTableView {
    var onDelete: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers?.unicodeScalars.first.map({
            [NSDeleteCharacter, NSDeleteFunctionKey].contains(Int($0.value))
        }) == true, selectedRow >= 0 {
            onDelete?()
        } else {
            super.keyDown(with: event)
        }
    }
}

final class ReplacementCellView: NSTableCellView {
    let column: ReplacementsModel.Column
    let field = ReplacementField()
    private let problemIcon = NSImageView()
    private let placeholder: String

    init(column: ReplacementsModel.Column) {
        self.column = column
        placeholder = column == .match ? "Word to replace" : "Nothing"
        super.init(frame: .zero)

        field.isBordered = false
        field.drawsBackground = false
        field.isEditable = true
        field.focusRingType = .none
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.setAccessibilityLabel(column == .match ? "Replace" : "With")
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.onEditingChanged = { [weak self] in self?.showPlaceholder() }
        textField = field

        problemIcon.image = NSImage(
            systemSymbolName: "exclamationmark.triangle.fill",
            accessibilityDescription: "Incomplete"
        )
        problemIcon.contentTintColor = .systemOrange
        problemIcon.setContentHuggingPriority(.required, for: .horizontal)
        problemIcon.isHidden = true

        let stack = NSStackView(views: [problemIcon, field])
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        showPlaceholder()
    }

    required init?(coder: NSCoder) {
        fatalError("ReplacementCellView does not support storyboards")
    }

    func show(_ row: ReplacementsModel.Row) {
        field.stringValue = row.text(in: column)
        showProblem(row.isIncomplete)
    }

    func showProblem(_ isIncomplete: Bool) {
        problemIcon.isHidden = column != .match || !isIncomplete
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { showPlaceholder() }
    }

    /// The standard placeholder color disappears on the selection color. While
    /// editing, the field has its own background instead.
    private func showPlaceholder() {
        let color: NSColor = backgroundStyle == .emphasized && !field.isEditing
            ? .alternateSelectedControlTextColor.withAlphaComponent(0.75)
            : .placeholderTextColor
        field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [
            .foregroundColor: color,
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
        ])
    }
}

final class ReplacementField: NSTextField {
    var onEditingChanged: (() -> Void)?
    private(set) var isEditing = false

    override func becomeFirstResponder() -> Bool {
        // The editor copies the placeholder as it opens.
        isEditing = true
        onEditingChanged?()
        guard super.becomeFirstResponder() else {
            isEditing = false
            onEditingChanged?()
            return false
        }
        return true
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        isEditing = false
        onEditingChanged?()
    }
}
