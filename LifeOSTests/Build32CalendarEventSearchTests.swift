import XCTest
@testable import LifeOS

final class Build32CalendarEventSearchTests: XCTestCase {
    private let today = TestDates.make(2026, 12, 16)

    func testSearchMatchesTitlesAndShiftKinds() {
        let store = LifeStore.empty(now: today)
        let titled = event("駅前　ｶﾌｪ Ａ", date: today)
        let shift = event("翌日はゆっくり", date: today, shift: .afterNight)
        let dayOff = event("シフト調整済み", date: today, shift: .dayOff)
        let work = event("午前のシフト", date: today, shift: .work)
        store.add([titled, shift, dayOff, work])
        let model = CalendarViewModel(store: store, appState: AppState(), now: today)

        XCTAssertEqual(model.searchEvents(matching: "　カフェ a  ", now: today).upcoming.map(\.id), [titled.id])
        XCTAssertEqual(model.searchEvents(matching: "夜勤", now: today).upcoming.map(\.id), [shift.id])
        XCTAssertEqual(model.searchEvents(matching: "休み", now: today).upcoming.map(\.id), [dayOff.id])
        XCTAssertEqual(model.searchEvents(matching: "勤務", now: today).upcoming.map(\.id), [work.id])
        XCTAssertTrue(model.searchEvents(matching: "　\n", now: today).isEmpty)
    }

    func testResultsRespectScopeAndExcludeDroppedItemsAndTasks() {
        let store = LifeStore.empty(now: today)
        let personal = event("家族の予定", date: today)
        let shared = event("家族の予定", date: today, ownership: .shared)
        let task = LifeItem(title: "家族の予定", kind: .todo, ownership: .personal, date: today)
        var dropped = event("家族の予定", date: today)
        dropped.droppedAt = today
        store.add([personal, shared, task, dropped])
        let appState = AppState()
        appState.usageStyle = .shared
        let model = CalendarViewModel(store: store, appState: appState, now: today)

        XCTAssertEqual(Set(model.searchEvents(matching: "家族", now: today).upcoming.map(\.id)), [personal.id, shared.id])
        model.scope = .mine
        XCTAssertEqual(model.searchEvents(matching: "家族", now: today).upcoming.map(\.id), [personal.id])
        model.scope = .shared
        XCTAssertEqual(model.searchEvents(matching: "家族", now: today).upcoming.map(\.id), [shared.id])
        appState.usageStyle = .solo
        XCTAssertEqual(model.eventSearchScope, .all)
        XCTAssertEqual(Set(model.searchEvents(matching: "家族", now: today).upcoming.map(\.id)), [personal.id, shared.id])
    }

    func testResultsAreOrderedByDisplayedDateAcrossMonths() {
        let store = LifeStore.empty(now: today)
        let previous = event("通院", date: TestDates.make(2026, 11, 2))
        let recent = event("通院", date: TestDates.make(2026, 12, 15))
        let current = event("通院", date: today)
        var moved = event("通院", date: TestDates.make(2026, 10, 3))
        moved.deferredTo = TestDates.make(2027, 1, 2)
        let upcoming = event("通院", date: TestDates.make(2027, 2, 10))
        store.add([upcoming, recent, previous, moved, current])
        let model = CalendarViewModel(store: store, appState: AppState(), now: today)

        let result = model.searchEvents(matching: "通院", now: today)
        XCTAssertEqual(result.upcoming.map(\.id), [current.id, moved.id, upcoming.id])
        XCTAssertEqual(result.past.map(\.id), [recent.id, previous.id])
    }

    func testOpeningAResultSelectsItsDisplayDayAndMonth() {
        let store = LifeStore.empty(now: today)
        let date = TestDates.make(2027, 2, 10)
        let booking = event("予約", date: LifeCalendar.date(on: date, hour: 14, minute: 30))
        store.add([booking])
        let model = CalendarViewModel(store: store, appState: AppState(), now: today)
        model.scope = .mine

        model.showDay(booking.displayDate)

        XCTAssertEqual(model.displayedMonth, LifeCalendar.startOfMonth(date))
        XCTAssertEqual(model.selectedDate, LifeCalendar.startOfDay(date))
        XCTAssertEqual(model.selectedItems.map(\.id), [booking.id])
        XCTAssertEqual(model.scope, .mine)
    }

    func testBuildNumberIsUniformAndAtLeast32() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let project = try String(contentsOf: root.appendingPathComponent("LifeOS.xcodeproj/project.pbxproj"), encoding: .utf8)
        let versions = project.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("CURRENT_PROJECT_VERSION = ") }
        XCTAssertEqual(versions.count, 4)
        XCTAssertEqual(Set(versions).count, 1)
        let version = versions.first?.split(separator: " ").last?.dropLast()
        XCTAssertGreaterThanOrEqual(Int(version ?? "") ?? 0, 32)
    }

    private func event(_ title: String, date: Date, ownership: Ownership = .personal,
                       shift: CalendarScheduleKind? = nil) -> LifeItem {
        LifeItem(title: title, kind: .event, ownership: ownership, date: date, scheduleKind: shift)
    }
}
