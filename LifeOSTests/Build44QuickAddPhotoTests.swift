import XCTest
@testable import LifeOS

final class Build44QuickAddPhotoTests: XCTestCase {
    @MainActor
    func testPhotoPreviewOnlyAppendsEditedTextAfterConfirmation() async throws {
        let store = LifeStore.empty()
        let model = QuickAddViewModel(store: store)
        model.inputText = "元のメモ"
        model.destination = .household
        let photo = QuickAddDocumentInput()

        let reading = photo.start(.photo) { QuickAddDocumentText(lines: ["名前", "牛乳", "ティッシュ"]) }
        XCTAssertNil(photo.start(.photo) { QuickAddDocumentText(lines: ["別の結果"]) })
        XCTAssertNil(photo.takeDraft())
        await reading?.value
        XCTAssertEqual(photo.phase, .review)
        XCTAssertEqual(model.inputText, "元のメモ")
        XCTAssertTrue(store.inbox.isEmpty)
        photo.draft = "牛乳\nティッシュ"

        model.appendImportedText(try XCTUnwrap(photo.takeDraft()), destination: .initial)
        XCTAssertEqual(model.inputText, "元のメモ\n牛乳\nティッシュ")
        XCTAssertEqual(model.destination, .personal)
        XCTAssertEqual(photo.draft, "")
        XCTAssertNil(photo.takeDraft())
        XCTAssertTrue(store.inbox.isEmpty)
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(model.saveToInbox())
        XCTAssertEqual(store.inbox.count, 1)
    }

    @MainActor
    func testCancellationPreventsAnOlderResultFromReturning() async {
        let (answers, olderResult) = AsyncStream.makeStream(of: String.self)
        let (starts, started) = AsyncStream.makeStream(of: Void.self)
        var signal = starts.makeAsyncIterator()
        let photo = QuickAddDocumentInput()
        let oldTask = photo.start(.photo) {
            var reader = answers.makeAsyncIterator()
            started.yield(())
            let result = await reader.next() ?? "古い結果"
            return QuickAddDocumentText(lines: [result])
        }

        _ = await signal.next()
        photo.cancel()
        XCTAssertEqual(photo.phase, .idle)
        XCTAssertEqual(photo.draft, "")
        await photo.start(.photo) { QuickAddDocumentText(lines: ["新しい結果"]) }?.value
        olderResult.yield("古い結果")
        olderResult.finish()
        started.finish()
        await oldTask?.value
        XCTAssertEqual(photo.draft, "新しい結果")
    }

    @MainActor
    func testDismissalBeforeLoadingDoesNotAccessThePhoto() async {
        var didLoad = false
        let photo = QuickAddDocumentInput()
        let task = photo.start(.photo) {
            didLoad = true
            return QuickAddDocumentText(lines: ["読んだ文字"])
        }
        photo.cancel()
        await task?.value
        XCTAssertFalse(didLoad)
        XCTAssertEqual(photo.phase, .idle)
        XCTAssertNil(photo.notice)
    }

    @MainActor
    func testUnreadableAndBlankPhotosLeaveManualInputAvailable() async {
        let photo = QuickAddDocumentInput()
        await photo.start(.photo) { try await QuickAddPhotoRecognizer.importText { nil } }?.value
        XCTAssertEqual(photo.notice, ReceiptImageError.loadFailed.message)
        XCTAssertEqual(photo.phase, .idle)

        await photo.start(.photo) { QuickAddDocumentText(lines: [" \n"]) }?.value
        XCTAssertNotNil(photo.notice)
        XCTAssertEqual(photo.phase, .idle)
        XCTAssertNil(photo.takeDraft())
    }

    @MainActor
    func testEmptyEditedPreviewCannotBeAccepted() async {
        let photo = QuickAddDocumentInput()
        await photo.start(.photo) { QuickAddDocumentText(lines: ["不要な行"]) }?.value
        photo.draft = " \n"
        XCTAssertFalse(photo.canUseDraft)
        XCTAssertNil(photo.takeDraft())
        photo.cancel()
        XCTAssertEqual(photo.draft, "")
    }

    func testPhotoTextPreservesLineOrderAndMarksLongResults() {
        let normal = QuickAddDocumentText(lines: [" 先頭 ", "  ", "次の行"])
        XCTAssertEqual(normal.text, "先頭\n次の行")
        XCTAssertFalse(normal.wasTruncated)
        let longResult = QuickAddDocumentText(lines: [String(repeating: "字", count: QuickAddDocumentText.characterLimit + 1)])
        XCTAssertEqual(longResult.text.count, QuickAddDocumentText.characterLimit)
        XCTAssertTrue(longResult.wasTruncated)
    }

    func testOnDeviceRecognizerReadsASyntheticScreenshotAndRejectsInvalidData() async throws {
        let result = try await QuickAddPhotoRecognizer.recognize(WarrantyTestImages.text(["Meeting today", "Buy milk"]))
        let rows = result.text.lowercased().split(separator: "\n")
        XCTAssertEqual(rows.count, 2)
        // The OS recognizer can misread individual letters. Verify meaningful words and line order.
        XCTAssertTrue(rows.first?.hasPrefix("meeting ") == true)
        XCTAssertTrue(rows.last?.hasPrefix("buy ") == true)

        do {
            _ = try await QuickAddPhotoRecognizer.recognize(Data([1, 2, 3]))
            XCTFail("写真ではないデータは読み取らない")
        } catch let error as ReceiptImageError {
            XCTAssertEqual(error, .unreadable)
        }
    }
}
