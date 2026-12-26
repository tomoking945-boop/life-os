import XCTest
@testable import LifeOS

final class Build53ReminderAndReceiptTests: XCTestCase {
    func testOnlyFutureUnfinishedPersonalTodosGetIndividualNotifications() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        var todo = LifeItem(title: "郵便を出す", kind: .todo, ownership: .personal, date: now)
        todo.todoReminderAt = now.addingTimeInterval(3600)
        let requests = LifeNotificationPlanner.individualTodoRequests(items: [todo], now: now)
        XCTAssertEqual(requests.map(\.fireDate), [todo.todoReminderAt!])
        XCTAssertTrue(LifeNotificationPlanner.individualTodoRequests(items: [todo], now: now.addingTimeInterval(3600)).isEmpty)
        todo.isCompleted = true
        XCTAssertTrue(LifeNotificationPlanner.individualTodoRequests(items: [todo], now: now).isEmpty)
        todo.isCompleted = false
        todo.ownership = .shared
        XCTAssertTrue(LifeNotificationPlanner.individualTodoRequests(items: [todo], now: now).isEmpty)
    }

    func testEnhancedPassRecoversMissingTotalButDoesNotReplaceReadableTotal() {
        let now = Date()
        let original = [ReceiptRecognizedLine(text: "店名：まちの八百屋")]
        let enhanced = original + [ReceiptRecognizedLine(text: "合計 ￥1,280")]
        let conflicting = original + [ReceiptRecognizedLine(text: "合計 ￥1,980")]
        XCTAssertEqual(ReceiptTextRecognizer.preferredLines(original, enhanced, today: now), enhanced)
        XCTAssertEqual(ReceiptTextRecognizer.preferredLines(enhanced, conflicting, today: now), enhanced)
    }
}
