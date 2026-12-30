import XCTest
@testable import SyrinxClient

@MainActor
final class ReplacementsModelTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var preferences: AppPreferences!

    override func setUp() async throws {
        suiteName = "SyrinxReplacementsTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        preferences = AppPreferences(defaults: defaults)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testOpeningTheTableKeepsReplacementsSavedByEarlierVersions() {
        let saved = [
            LiteralReplacement(match: " filler", replacement: ""),
            LiteralReplacement(match: "hello ", replacement: " hi"),
            LiteralReplacement(match: "a => b", replacement: "arrow"),
        ]
        preferences.literalReplacements = saved

        let model = ReplacementsModel(preferences: preferences)

        XCTAssertEqual(model.rows.map(\.match), saved.map(\.match))
        XCTAssertEqual(model.rows.map(\.replacement), saved.map(\.replacement))
        XCTAssertNil(model.problem)
        XCTAssertEqual(preferences.literalReplacements, saved)
    }

    func testIncompleteRowIsReportedAndLeavesTheOthersWorking() {
        preferences.literalReplacements = [LiteralReplacement(match: "hello", replacement: "hi")]
        let model = ReplacementsModel(preferences: preferences)

        let row = model.addRow()
        XCTAssertNil(model.problem, "A row the user has not typed in yet is not a mistake")
        model.setText("Priya", row: row, column: .replacement)

        XCTAssertEqual(model.problem, "1 replacement is incomplete. Enter the word to replace.")
        XCTAssertEqual(
            preferences.literalReplacements,
            [LiteralReplacement(match: "hello", replacement: "hi")]
        )

        model.reloadIfChanged()
        XCTAssertEqual(model.rows.count, 2, "Reopening Settings keeps the unfinished row")

        model.setText("Pria", row: row, column: .match)
        XCTAssertNil(model.problem)
        XCTAssertEqual(preferences.literalReplacements.last, LiteralReplacement(match: "Pria", replacement: "Priya"))
    }

    func testRemovingARowSavesAndSelectsItsNeighbor() {
        preferences.literalReplacements = [
            LiteralReplacement(match: "a", replacement: "1"),
            LiteralReplacement(match: "b", replacement: "2"),
        ]
        let model = ReplacementsModel(preferences: preferences)

        model.selectedRow = 1
        model.removeSelectedRow()

        XCTAssertEqual(preferences.literalReplacements, [LiteralReplacement(match: "a", replacement: "1")])
        XCTAssertEqual(model.selectedRow, 0)
        model.removeSelectedRow()
        XCTAssertEqual(preferences.literalReplacements, [])
        XCTAssertNil(model.selectedRow)
    }
}
