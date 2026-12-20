import XCTest
@testable import LifeOS

final class Build41EditingAndMealPlanTests: XCTestCase {
    private let now = TestDates.make(2027, 2, 4, 9, 15)

    func testRenamingOnlyPreservesTimeDeferralAndCompletion() throws {
        let store = LifeStore.empty()
        var todo = LifeItem(title: "連絡", kind: .todo, ownership: .personal, date: now, hasTime: true, isCompleted: true)
        todo.deferredTo = TestDates.make(2027, 2, 6, 18)
        let shopping = LifeItem(title: "牛乳", kind: .shopping, ownership: .personal, date: now, isCompleted: true)
        store.add([todo, shopping])

        XCTAssertTrue(store.rename(todo.id, to: " 取引先へ連絡 "))
        XCTAssertTrue(store.rename(shopping.id, to: "低脂肪乳"))
        XCTAssertFalse(store.rename(shopping.id, to: " \n"))
        XCTAssertFalse(store.rename(UUID(), to: "別の品名"))

        let edited = try XCTUnwrap(store.items.first)
        XCTAssertEqual(edited.title, "取引先へ連絡")
        XCTAssertEqual(edited.date, todo.date)
        XCTAssertEqual(edited.displayDate, todo.displayDate)
        XCTAssertTrue(edited.hasTime)
        XCTAssertTrue(edited.isCompleted)
        XCTAssertTrue(try XCTUnwrap(store.items.last).isCompleted)
        XCTAssertEqual(store.items.last?.title, "低脂肪乳")
    }

    func testListEditingCheckAndOrderSurviveRelaunch() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let before = LocalStorage.directoryOverride
        LocalStorage.directoryOverride = folder
        defer {
            LocalStorage.directoryOverride = before
            try? FileManager.default.removeItem(at: folder)
        }

        let store = LifeStore.persistent(startEmptyIfNoSavedData: true)
        store.addList(title: "行きたい場所")
        let id = try XCTUnwrap(store.lists.first?.id)
        ["カフェ", "美術館", "公園"].forEach { store.addItem($0, toList: id) }
        let item = try XCTUnwrap(store.list(id: id)?.items.first)
        XCTAssertTrue(store.renameListItem(item.id, in: id, to: " 新しいカフェ "))
        XCTAssertTrue(store.toggleListItem(item.id, in: id))
        XCTAssertTrue(store.moveListItems(from: [0, 2], to: 3, in: id))
        XCTAssertFalse(store.moveListItems(from: [9], to: 0, in: id))
        XCTAssertFalse(store.renameListItem(item.id, in: id, to: " "))

        let stored = try XCTUnwrap(LifeStore.persistent().list(id: id))
        XCTAssertEqual(stored.items.map(\.title), ["美術館", "新しいカフェ", "公園"])
        XCTAssertEqual(stored.items[1].id, item.id)
        XCTAssertTrue(stored.items[1].isChecked)
        XCTAssertFalse(stored.items[0].isChecked)
    }

    func testLegacyListWithoutCheckFieldStartsUnchecked() throws {
        let json = #"{"id":"550E8400-E29B-41D4-A716-446655440000","title":"映画"}"#
        let item = try JSONDecoder().decode(LifeListItem.self, from: Data(json.utf8))
        XCTAssertFalse(item.isChecked)
        XCTAssertEqual(item.title, "映画")
    }

    func testPantryRankingAndQuickRecipesWorkWithoutAI() {
        let ingredients = MealPlanning.pantry(from: "豆腐、キャベツ 豆腐 / 卵")
        XCTAssertEqual(ingredients, ["豆腐", "キャベツ", "卵"])
        let candidates = MealPlanning.candidates(pantry: ingredients, quickOnly: true)
        XCTAssertGreaterThanOrEqual(candidates.count, 7)
        XCTAssertTrue(candidates.allSatisfy { $0.minutes <= 20 })
        XCTAssertEqual(candidates.first?.id, 4)
    }

    func testModelOutputMustMatchFilteredCatalogAndDayCount() throws {
        let candidates = MealPlanning.candidates(pantry: [], quickOnly: true)
        let allowedIDs = Array(candidates.prefix(3)).map(\.id)
        XCTAssertEqual(try XCTUnwrap(MealPlanning.proposedRecipes(allowedIDs, among: candidates, days: 3)).map(\.id), allowedIDs)
        XCTAssertNil(MealPlanning.proposedRecipes([1, 1, 1], among: candidates, days: 3))
        XCTAssertNil(MealPlanning.proposedRecipes([1, 2, 3], among: candidates, days: 3))
        XCTAssertNil(MealPlanning.proposedRecipes([333, 1, 3], among: candidates, days: 3))
        XCTAssertNil(MealPlanning.proposedRecipes([1, 3], among: candidates, days: 3))
    }

    func testPlanCanBeStoredEditedAndAddedWithoutDuplicateIngredients() throws {
        let plan = MealPlan(startDate: now, recipeIDs: [1, 2, 11], pantry: ["鶏もも肉", "玉ねぎ"], quickOnly: false)
        XCTAssertEqual(try JSONDecoder().decode(MealPlan.self, from: JSONEncoder().encode(plan)), plan)
        XCTAssertEqual(plan.ingredients.filter { $0 == "しめじ" }.count, 1)
        XCTAssertFalse(plan.missingIngredients.contains("玉ねぎ"))
        XCTAssertFalse(plan.missingIngredients.contains("鶏もも肉"))
        XCTAssertNil(plan.replacingMeal(at: 0, with: 2))

        let revised = try XCTUnwrap(plan.replacingMeal(at: 0, with: 3))
        XCTAssertEqual(revised.recipeIDs, [3, 2, 11])
        let store = LifeStore.empty()
        let shopping = ShoppingViewModel(store: store, appState: AppState(), now: now)
        XCTAssertEqual(shopping.addFromMealPlan(revised.missingIngredients), revised.missingIngredients.count)
        XCTAssertEqual(shopping.addFromMealPlan(revised.missingIngredients), 0)
        XCTAssertEqual(Set(store.items.map(\.ownership)), [.personal])
    }

    func testRepurchaseLearnsFromDistinctDaysAndKeepsLegacyDefault() {
        var purchase = FrequentPurchase(title: "牛乳", categories: [.chilled])
        XCTAssertEqual(purchase.suggestedInterval, 7)
        [1, 4, 7, 7].forEach { purchase.recordPurchase(on: TestDates.make(2027, 2, $0)) }
        XCTAssertEqual(purchase.recentPurchaseDays?.count, 3)
        XCTAssertEqual(purchase.suggestedInterval, 3)

        var irregular = FrequentPurchase(title: "パン", categories: [.food])
        [1, 4, 9].forEach { irregular.recordPurchase(on: TestDates.make(2027, 2, $0)) }
        XCTAssertEqual(irregular.suggestedInterval, 4)

        let store = LifeStore.empty()
        store.frequentPurchases = [purchase]
        let shopping = ShoppingViewModel(store: store, appState: AppState(), now: TestDates.make(2027, 2, 10))
        XCTAssertEqual(shopping.repurchaseCandidates.map(\.title), ["牛乳"])
    }
}
