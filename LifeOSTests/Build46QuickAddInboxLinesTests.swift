import XCTest
@testable import LifeOS

final class Build46QuickAddInboxLinesTests: XCTestCase {
    func testLineSplitUsesNonemptyLinesAndPreservesTheirOrder() {
        let text = "  案内 \r\n\r\n\t  \n 明日 18時\r牛乳を買う\u{2028}振込確認 "
        XCTAssertEqual(QuickAddInboxDraft.lines(from: text), ["案内", "明日 18時", "牛乳を買う", "振込確認"])
        XCTAssertEqual(QuickAddInboxDraft.lines(from: "前に入れた文章"), ["前に入れた文章"])
        XCTAssertTrue(QuickAddInboxDraft.lines(from: " \r\n \t").isEmpty)
    }

    func testNoLineIsSelectedUntilTheUserChooses() {
        var draft = QuickAddInboxDraft(lines: ["案内", "集合", "持ち物"])
        XCTAssertTrue(draft.selectedTexts.isEmpty)
        draft.setAllSelected(true)
        draft.rows[0].isSelected = false
        draft.rows[1].text = "  集合 18時  "
        draft.rows[2].text = " \n "
        XCTAssertEqual(draft.selectedTexts, ["集合 18時"])
        draft.setAllSelected(false)
        XCTAssertTrue(draft.selectedTexts.isEmpty)
    }

    func testMergingAdjacentLinesKeepsOrderAndDoesNotSelectUnchosenText() {
        var draft = QuickAddInboxDraft(lines: ["明日18時", "歯医者", "牛乳"])
        draft.rows[0].isSelected = true
        let firstID = draft.rows[0].id
        draft.mergeWithPrevious(draft.rows[1].id)
        XCTAssertEqual(draft.rows.map(\.text), ["明日18時\n歯医者", "牛乳"])
        XCTAssertEqual(draft.rows[0].id, firstID)
        XCTAssertTrue(draft.selectedTexts.isEmpty)
        draft.setAllSelected(true)
        draft.mergeWithPrevious(draft.rows[1].id)
        XCTAssertEqual(draft.selectedTexts, ["明日18時\n歯医者\n牛乳"])
        draft.mergeWithPrevious(firstID)
        XCTAssertEqual(draft.rows.count, 1)
    }

    func testOnlyConfirmedRowsPersistAsIndividualInboxMemos() throws {
        try withStorage { _ in
            let now = TestDates.friday
            let store = LifeStore.persistent(startEmptyIfNoSavedData: true)
            store.addToInbox("以前のメモ", now: TestDates.daysAgo(1, from: now))
            let model = QuickAddViewModel(store: store, now: now)
            model.destination = .household
            model.appendImportedText("氏名の欄\n明日18時に歯医者\n牛乳を買う")
            var draft = QuickAddInboxDraft(lines: QuickAddInboxDraft.lines(from: model.inputText))
            draft.rows[1].isSelected = true
            draft.rows[2].isSelected = true
            XCTAssertEqual(store.inbox.map(\.text), ["以前のメモ"])
            XCTAssertTrue(model.saveInboxLines(draft.selectedTexts))
            XCTAssertFalse(model.saveInboxLines(draft.selectedTexts))

            let reloaded = LifeStore.persistent()
            let inbox = InboxViewModel(store: reloaded, now: now)
            XCTAssertEqual(inbox.items.map(\.text), ["明日18時に歯医者", "牛乳を買う", "以前のメモ"])
            XCTAssertEqual(inbox.readyCount, 3)
            XCTAssertTrue(reloaded.items.isEmpty)
            XCTAssertTrue(reloaded.expenses.isEmpty)
            XCTAssertEqual(model.inputText, "")
        }
    }

    func testFailedBatchRetainsInputAndLeavesNoPartialSave() throws {
        try withStorage { folder in
            let store = LifeStore.persistent(startEmptyIfNoSavedData: true)
            let model = QuickAddViewModel(store: store, now: TestDates.friday)
            model.inputText = "提出する\n買い物"
            let texts = ["提出する", "買い物"]
            let blocker = folder.appendingPathComponent("not-a-directory")
            try Data("block writes".utf8).write(to: blocker)
            LocalStorage.directoryOverride = blocker
            XCTAssertFalse(model.saveInboxLines(texts))
            XCTAssertEqual(model.inputText, "提出する\n買い物")
            XCTAssertTrue(store.inbox.isEmpty)

            LocalStorage.directoryOverride = folder
            XCTAssertTrue(LifeStore.persistent().inbox.isEmpty)
            XCTAssertTrue(model.saveInboxLines(texts))
            XCTAssertEqual(LifeStore.persistent().inbox.map(\.text), texts)
        }
    }

    func testOversizedBatchIsNotSilentlyTruncatedAndWholeNoteStillSaves() {
        let allLines = (1...52).map { "用件 \($0)" }
        let text = allLines.joined(separator: "\n")
        let store = LifeStore.empty()
        let model = QuickAddViewModel(store: store, now: TestDates.friday)
        model.inputText = text
        XCTAssertEqual(QuickAddInboxDraft.lines(from: text).count, QuickAddInboxDraft.lineLimit + 1)
        XCTAssertFalse(model.saveInboxLines(allLines))
        XCTAssertFalse(model.saveInboxLines([" \n "]))
        XCTAssertEqual(model.inputText, text)
        XCTAssertTrue(store.inbox.isEmpty)
        XCTAssertTrue(model.saveToInbox())
        XCTAssertEqual(store.inbox.map(\.text), [text])
    }

    private func withStorage(_ work: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let previous = LocalStorage.directoryOverride
        LocalStorage.directoryOverride = folder
        defer {
            LocalStorage.directoryOverride = previous
            try? FileManager.default.removeItem(at: folder)
        }
        try work(folder)
    }
}
