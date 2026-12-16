import XCTest
@testable import LifeOS

final class Build31ExpensePurposeCategorySearchTests: XCTestCase {
    private let day = TestDates.make(2026, 12, 16)

    func testPurposeSearchPreservesTheSavedSpellingAndReadsItAloud() throws {
        let expense = Expense(title: "中央ホテル", amount: 8000, category: .other, date: day, purpose: "家族旅行 ＫＹＯＴＯ")
        let store = LifeStore.empty(now: day)
        store.add(expense)
        let viewModel = MoneyViewModel(store: store, appState: AppState(), now: day)
        viewModel.searchText = "　旅行 kyoto "
        let result = try XCTUnwrap(viewModel.searchResults.first)
        XCTAssertEqual(result.id, expense.id)
        XCTAssertEqual(result.matchedPurpose, "家族旅行 ＫＹＯＴＯ")
        XCTAssertFalse(result.matchesTitle)
        XCTAssertTrue(viewModel.searchSpokenLabel(for: result).contains("用途 家族旅行 ＫＹＯＴＯ"))

        var updated = expense
        updated.purpose = nil
        XCTAssertTrue(store.updateExpense(updated))
        XCTAssertTrue(viewModel.searchResults.isEmpty)
        viewModel.searchText = "ホテル"
        XCTAssertEqual(viewModel.searchResults.map(\.id), [expense.id])
    }

    func testDeletedCustomCategoryRemainsSearchableInPastExpenses() throws {
        let store = LifeStore.empty(now: day)
        let category = try store.addCustomExpenseCategory(name: "ペット用品", parent: .dailyGoods).get()
        let expense = Expense(title: "みどり商店", amount: 1800, category: category.parent, date: day,
                              customCategoryName: category.name)
        store.add(expense)
        XCTAssertTrue(store.removeCustomExpenseCategory(category))
        XCTAssertTrue(store.customExpenseCategories.isEmpty)

        let viewModel = MoneyViewModel(store: store, appState: AppState(), now: day)
        viewModel.searchText = "ﾍﾟｯﾄ"
        XCTAssertEqual(viewModel.searchResults.map(\.id), [expense.id])
        XCTAssertTrue(viewModel.searchDetailText(for: expense).contains("日用品 › ペット用品"))
        viewModel.searchText = "日用品"
        XCTAssertEqual(viewModel.searchResults.map(\.id), [expense.id])
    }

    func testMatchInSeveralFieldsStillReturnsOneExpenseAndKeepsMatchingItems() throws {
        let expense = Expense(title: "旅行用品店", amount: 900, category: .other, date: day,
                              purpose: "家族旅行", customCategoryName: "旅行用品")
        let item = ExpenseLineItem(id: UUID(), name: "旅行用ポーチ", quantity: nil, unitPrice: nil, amount: 900, sortOrder: 0)
        let outcome = ExpenseSearch.search("旅行", expenses: [expense, expense], lineItems: [expense.id: [item]])
        XCTAssertEqual(outcome.results.count, 1)
        XCTAssertEqual(outcome.checkedExpenses, 1)
        let result = try XCTUnwrap(outcome.results.first)
        XCTAssertTrue(result.matchesTitle)
        XCTAssertEqual(result.matchedPurpose, "家族旅行")
        XCTAssertEqual(result.matchedItems, [item])
    }

    func testCategorySearchRespectsScopeMonthAndParentCategory() {
        let personal = Expense(title: "店A", amount: 100, category: .dailyGoods, date: day,
                               customCategoryName: "ペット")
        let shared = Expense(title: "店B", amount: 200, category: .dailyGoods, date: day,
                             ownership: .shared, customCategoryName: "ペット")
        let lastMonth = Expense(title: "店C", amount: 150, category: .dailyGoods,
                                date: TestDates.make(2026, 11, 16), ownership: .shared, customCategoryName: "ペット")
        let anotherParent = Expense(title: "店D", amount: 300, category: .other, date: day,
                                    ownership: .shared, customCategoryName: "ペット")
        let filter = ExpenseSearchFilter(scope: .shared, month: LifeCalendar.startOfMonth(day), category: .dailyGoods)
        let outcome = ExpenseSearch.search("ペット", expenses: [personal, shared, lastMonth, anotherParent],
                                           lineItems: [:], filter: filter)
        XCTAssertEqual(outcome.results.map(\.id), [shared.id])
    }

    func testBuildNumberIsUniformAndAtLeast31() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let project = try String(contentsOf: root.appendingPathComponent("LifeOS.xcodeproj/project.pbxproj"), encoding: .utf8)
        let versions = project.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("CURRENT_PROJECT_VERSION = ") }
        XCTAssertEqual(versions.count, 4)
        XCTAssertEqual(Set(versions).count, 1)
        let version = versions.first?.split(separator: " ").last?.dropLast()
        XCTAssertGreaterThanOrEqual(Int(version ?? "") ?? 0, 31)
    }
}
