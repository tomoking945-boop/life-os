import XCTest
@testable import LifeOS

final class Build47InboxSearchAndSelectionTests: XCTestCase {
    private let now = TestDates.friday

    func testSearchUsesOriginalAndEditedTextWithoutChangingSavedNotes() throws {
        let store = LifeStore.empty()
        store.addToInbox("ＡＢＣ　連絡する", now: now)
        store.addToInbox("提出物", now: now)
        store.addToInbox("牛乳を買う", now: now)
        let edited = try XCTUnwrap(store.inbox.first { $0.text == "提出物" })
        var suggestion = InboxClassifier.suggest(for: edited.text)
        suggestion.title = "病院へ連絡する"
        store.saveInboxEdit(edited.id, suggestion: suggestion)

        let model = InboxViewModel(store: store, now: now)
        model.query = " abc  "
        XCTAssertEqual(model.visibleItems.map(\.text), ["ＡＢＣ　連絡する"])
        model.query = "病院へ"
        XCTAssertEqual(model.visibleItems.map(\.id), [edited.id])
        model.query = "連絡する"
        XCTAssertEqual(model.visibleItems.count, 2)
        XCTAssertEqual(store.inbox.count, 3)
        XCTAssertEqual(store.inbox[0].text, "ＡＢＣ　連絡する")
    }

    func testSearchOnlyOpensMatchingReadyNotesAndNoMatchesOpenNothing() throws {
        let store = LifeStore.empty()
        store.addToInbox("歯医者へ連絡", now: now)
        store.addToInbox("学校へ連絡", now: now)
        store.addToInbox("牛乳を買う", now: now)
        store.postponeInbox([store.inbox[1].id], until: PostponeOption.tomorrow.date(from: now))
        let model = InboxViewModel(store: store, now: now)
        model.query = "連絡"
        XCTAssertEqual(model.visibleItems.count, 2)
        XCTAssertEqual(model.tidyUpButtonTitle, "検索結果を整理（1件）")
        model.openTidyUp()
        let request = try XCTUnwrap(model.tidyUpRequest)
        XCTAssertEqual(request.memoIDs, [store.inbox[0].id])

        model.tidyUpRequest = nil
        model.query = "結果なし"
        XCTAssertFalse(model.canTidyUp)
        model.openTidyUp()
        XCTAssertNil(model.tidyUpRequest)
        XCTAssertTrue(TidyUpViewModel(store: store, now: now, memoIDs: []).entries.isEmpty)
        XCTAssertEqual(TidyUpViewModel(store: store, now: now).entries.count, 2)
    }

    func testSelectingExcludesPostponedAndDropsSelectionsHiddenBySearch() {
        let store = LifeStore.empty()
        store.addToInbox("牛乳を買う", now: now)
        store.addToInbox("歯医者へ連絡", now: now)
        store.addToInbox("洗剤を買う", now: now)
        let ids = store.inbox.map(\.id)
        store.postponeInbox([ids[2]], until: PostponeOption.tomorrow.date(from: now))
        let model = InboxViewModel(store: store, now: now)
        model.toggleSelectionMode()
        XCTAssertFalse(model.canTidyUp)
        ids.forEach { model.toggleSelection($0) }
        XCTAssertEqual(model.tidyUpIDs, Set(ids.prefix(2)))
        model.query = "牛乳"
        XCTAssertEqual(model.selectedIDs, [ids[0]])
        model.query = ""
        XCTAssertEqual(model.tidyUpIDs, [ids[0]])
        XCTAssertEqual(model.tidyUpButtonTitle, "選んだ1件を整理")
        model.toggleSelectionMode()
        XCTAssertTrue(model.selectedIDs.isEmpty)
        XCTAssertEqual(model.tidyUpIDs, Set(ids.prefix(2)))
    }

    func testSelectedApplyAndUndoAffectOnlyTheSelectedNoteAndItsHabit() throws {
        let store = LifeStore.empty()
        store.addToInbox("水を飲む", now: now)
        store.addToInbox("牛乳を買う", now: now)
        let selected = store.inbox[0]
        let other = store.inbox[1]
        var suggestion = InboxClassifier.suggest(for: selected.text)
        suggestion.kind = .habit
        suggestion.title = "水分補給"
        store.saveInboxEdit(selected.id, suggestion: suggestion)
        let model = TidyUpViewModel(store: store, now: now, memoIDs: [selected.id])
        XCTAssertEqual(model.entries.map(\.id), [selected.id])
        XCTAssertEqual(model.entries.first?.suggestion.title, "水分補給")

        XCTAssertTrue(model.approveAll())
        XCTAssertEqual(store.inbox, [other])
        XCTAssertEqual(store.items.map(\.title), ["水分補給"])
        XCTAssertEqual(store.habits.map(\.title), ["水分補給"])
        XCTAssertTrue(model.undoApply())
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(store.habits.isEmpty)
        XCTAssertEqual(Set(store.inbox.map(\.id)), [selected.id, other.id])
        XCTAssertEqual(store.inbox.first { $0.id == selected.id }?.edit?.title, "水分補給")
    }

    func testApplyIgnoresNotesDeletedOrPostponedAfterOpening() {
        let store = LifeStore.empty()
        ["申込", "提出", "買い物"].forEach { store.addToInbox($0, now: now) }
        let ids = store.inbox.map(\.id)
        let model = TidyUpViewModel(store: store, now: now, memoIDs: Set(ids))
        store.removeFromInbox([ids[0]])
        store.postponeInbox([ids[1]], until: PostponeOption.tomorrow.date(from: now))
        XCTAssertTrue(model.approveAll())
        XCTAssertEqual(model.addedCount, 1)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.inbox.map(\.id), [ids[1]])
    }

    func testFailedApplyAndUndoKeepTheSavedStateAndCanBeRetried() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let previous = LocalStorage.directoryOverride
        LocalStorage.directoryOverride = folder
        defer {
            LocalStorage.directoryOverride = previous
            try? FileManager.default.removeItem(at: folder)
        }
        let store = LifeStore.persistent(startEmptyIfNoSavedData: true)
        store.addToInbox("申込書を出す", now: now)
        let memo = try XCTUnwrap(store.inbox.first)
        let model = TidyUpViewModel(store: store, now: now, memoIDs: [memo.id])
        let blocker = folder.appendingPathComponent("not-a-directory")
        try Data("blocked".utf8).write(to: blocker)

        LocalStorage.directoryOverride = blocker
        XCTAssertFalse(model.approveAll())
        XCTAssertEqual(store.inbox, [memo])
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertEqual(model.entries.map(\.id), [memo.id])

        LocalStorage.directoryOverride = folder
        XCTAssertTrue(model.approveAll())
        XCTAssertTrue(LifeStore.persistent().inbox.isEmpty)
        XCTAssertEqual(LifeStore.persistent().items.count, 1)

        LocalStorage.directoryOverride = blocker
        XCTAssertFalse(model.undoApply())
        XCTAssertTrue(store.inbox.isEmpty)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertTrue(model.canUndoApply)

        LocalStorage.directoryOverride = folder
        XCTAssertTrue(model.undoApply())
        XCTAssertEqual(LifeStore.persistent().inbox, [memo])
        XCTAssertTrue(LifeStore.persistent().items.isEmpty)
    }
}
