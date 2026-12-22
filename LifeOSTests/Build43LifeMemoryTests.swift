import XCTest
@testable import LifeOS

final class Build43LifeMemoryTests: XCTestCase {
    private let monday = TestDates.make(2027, 2, 22, 9)

    func testWeeklyMemoryIsVisibleInPersonalScopesWithoutCreatingATask() throws {
        let store = LifeStore.empty(now: monday)
        var draft = LifeMemoryDraft(now: monday)
        draft.title = " ゴミの日 "
        draft.frequency = .weekly
        draft.weekdays = [2, 5]
        XCTAssertTrue(store.saveMemory(draft))

        let memory = try XCTUnwrap(store.memories.first)
        XCTAssertEqual(memory.title, "ゴミの日")
        XCTAssertEqual(memory.rule, .weekdays([2, 5]))
        XCTAssertFalse(LifeMemoryEvaluator.isDue(memory, now: TestDates.make(2027, 2, 23)))
        XCTAssertTrue(store.items.isEmpty)

        let app = AppState()
        let today = TodayViewModel(store: store, appState: app, now: monday)
        for scope: ScopeFilter in [.all, .mine] {
            app.scope = scope
            XCTAssertEqual(today.visibleMemories.map(\.id), [memory.id])
        }
        app.scope = .shared
        XCTAssertFalse(today.showsMemorySection)
        XCTAssertTrue(today.visibleMemories.isEmpty)
        app.usageStyle = .solo
        XCTAssertEqual(today.visibleMemories.map(\.id), [memory.id])
    }

    func testMonthly31UsesMonthEndAndRestores31NextMonth() {
        let memory = LifeMemory(title: "集計", rule: .monthlyDay(day: 31, noticeDaysBefore: 2), action: .notifyOnly)
        let february26 = TestDates.make(2027, 2, 26)
        XCTAssertTrue(LifeMemoryEvaluator.isDue(memory, now: february26))
        XCTAssertFalse(LifeMemoryEvaluator.isDue(memory, now: TestDates.make(2027, 2, 25)))
        XCTAssertEqual(LifeMemoryEvaluator.nextExpectedDate(memory, now: february26), TestDates.make(2027, 2, 28))
        XCTAssertEqual(LifeMemoryEvaluator.message(memory, now: february26), "28日は集計の日です（あと2日）")
        XCTAssertEqual(LifeMemoryEvaluator.nextExpectedDate(memory, now: TestDates.make(2027, 3, 1)), TestDates.make(2027, 3, 31))
        XCTAssertEqual(LifeMemoryEvaluator.nextExpectedDate(memory, now: TestDates.make(2028, 2, 26)), TestDates.make(2028, 2, 29))
        XCTAssertEqual(LifeMemoryEvaluator.nextExpectedDate(memory, now: TestDates.make(2027, 4, 1)), TestDates.make(2027, 4, 30))
    }

    func testInvalidDraftsAreRejected() {
        let store = LifeStore.empty(now: monday)
        var draft = LifeMemoryDraft(now: monday)
        XCTAssertFalse(store.saveMemory(draft))
        draft.title = "掃除"
        draft.intervalDays = 0
        XCTAssertFalse(store.saveMemory(draft))
        draft.frequency = .weekly
        draft.weekdays = [0, 9]
        XCTAssertFalse(store.saveMemory(draft))
        draft.frequency = .monthly
        draft.monthDay = 32
        XCTAssertFalse(store.saveMemory(draft))
        XCTAssertTrue(store.memories.isEmpty)
    }

    func testEditingKeepsHistoryAndUsesTheExistingIdentity() throws {
        let store = LifeStore.empty(now: monday)
        let record = MemoryRecord(date: monday, by: .me)
        let decision = MemoryDecision(decidedAt: monday, choice: .accepted)
        let seasonal = SeasonalCycle(months: [2], dueAfterDays: 14, note: "冬")
        let original = LifeMemory(title: "フィルター", rule: .sinceLast(lastDate: monday, dueAfterDays: 30),
                                  action: .addToShopping("交換用フィルター"), hiddenUntil: monday,
                                  history: [record], decisions: [decision], seasonal: seasonal)
        store.memories = [original]
        var draft = LifeMemoryDraft(memory: original, now: monday)
        draft.title = "フィルター交換"
        XCTAssertTrue(store.saveMemory(draft, editing: original.id))
        XCTAssertEqual(store.memories.first?.hiddenUntil, monday)

        draft.intervalDays = 45
        XCTAssertTrue(store.saveMemory(draft, editing: original.id))
        let edited = try XCTUnwrap(store.memories.first)
        XCTAssertEqual(store.memories.count, 1)
        XCTAssertEqual(edited.id, original.id)
        XCTAssertEqual(edited.title, "フィルター交換")
        XCTAssertEqual(edited.rule, .sinceLast(lastDate: monday, dueAfterDays: 45))
        XCTAssertEqual(edited.action, original.action)
        XCTAssertEqual(edited.history, [record])
        XCTAssertEqual(edited.decisions, [decision])
        XCTAssertEqual(edited.seasonal, seasonal)
        XCTAssertNil(edited.hiddenUntil)
    }

    func testMemoryPersistsAndDeletingItKeepsPreviouslyAddedItems() throws {
        try withTemporaryStorage { _ in
            let store = LifeStore.persistent(startEmptyIfNoSavedData: true)
            var draft = LifeMemoryDraft(now: monday)
            draft.title = "洗剤"
            draft.frequency = .weekly
            draft.weekdays = [2]
            draft.action = .shopping
            XCTAssertTrue(store.saveMemory(draft))

            let reloaded = LifeStore.persistent()
            let memory = try XCTUnwrap(reloaded.memories.first)
            let today = TodayViewModel(store: reloaded, appState: AppState(), now: monday)
            today.performMemoryAction(memory)
            XCTAssertEqual(reloaded.items.first?.title, "洗剤")
            XCTAssertEqual(reloaded.items.first?.ownership, .personal)
            XCTAssertTrue(reloaded.deleteMemory(memory.id))
            XCTAssertFalse(reloaded.saveMemory(draft, editing: memory.id))

            let afterDeletion = LifeStore.persistent()
            XCTAssertTrue(afterDeletion.memories.isEmpty)
            XCTAssertEqual(afterDeletion.items.first?.title, "洗剤")
        }
    }

    func testSaveAndDeleteFailureKeepThePreviousValue() throws {
        try withTemporaryStorage { folder in
            let store = LifeStore.persistent(startEmptyIfNoSavedData: true)
            var draft = LifeMemoryDraft(now: monday)
            draft.title = "フィルター"
            XCTAssertTrue(store.saveMemory(draft))
            let original = try XCTUnwrap(store.memories.first)

            let blocker = folder.appendingPathComponent("not-a-directory")
            try Data("test".utf8).write(to: blocker)
            LocalStorage.directoryOverride = blocker
            draft.title = "変更後"
            XCTAssertFalse(store.saveMemory(draft, editing: original.id))
            XCTAssertFalse(store.deleteMemory(original.id))
            XCTAssertEqual(store.memories, [original])
            LocalStorage.directoryOverride = folder
            XCTAssertEqual(LifeStore.persistent().memories, [original])
        }
    }

    private func withTemporaryStorage(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let previous = LocalStorage.directoryOverride
        LocalStorage.directoryOverride = folder
        defer {
            LocalStorage.directoryOverride = previous
            try? FileManager.default.removeItem(at: folder)
        }
        try body(folder)
    }
}
