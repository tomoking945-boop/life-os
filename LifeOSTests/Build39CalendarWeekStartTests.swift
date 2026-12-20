import XCTest
@testable import LifeOS

final class Build39CalendarWeekStartTests: XCTestCase {
    func testWeekdayHeadersAndDatesMoveTogetherAcrossMonths() throws {
        let model = CalendarViewModel(store: .empty(), appState: AppState(), now: TestDates.make(2026, 11, 1))
        let november = TestDates.make(2026, 11, 1) // 日曜日
        let february = TestDates.make(2027, 2, 1) // 月曜日
        let leapFebruary = TestDates.make(2028, 2, 1) // 火曜日

        XCTAssertEqual(model.weekStart, .sunday)
        XCTAssertEqual(model.weekdaySymbols, ["日", "月", "火", "水", "木", "金", "土"])
        XCTAssertEqual(model.dayCells(in: november).prefix { $0.date == nil }.count, 0)
        XCTAssertEqual(model.dayCells(in: february).prefix { $0.date == nil }.count, 1)
        let sundayDates = model.dayCells(in: leapFebruary).compactMap(\.date)
        XCTAssertEqual(sundayDates.count, 29)

        model.weekStart = .monday
        XCTAssertEqual(model.weekdaySymbols, ["月", "火", "水", "木", "金", "土", "日"])
        XCTAssertEqual(model.dayCells(in: november).prefix { $0.date == nil }.count, 6)
        XCTAssertEqual(model.dayCells(in: february).prefix { $0.date == nil }.count, 0)
        XCTAssertEqual(model.dayCells(in: leapFebruary).prefix { $0.date == nil }.count, 1)
        XCTAssertEqual(model.dayCells(in: leapFebruary).compactMap(\.date), sundayDates)
        XCTAssertEqual(LifeCalendar.calendar.firstWeekday, 1)
    }

    func testChangingWeekStartKeepsSelectedDayAndSharedEvent() {
        let appState = AppState()
        appState.usageStyle = .shared
        let store = LifeStore.empty()
        let date = TestDates.make(2027, 1, 3, 10, 0)
        let shared = LifeItem(title: "家族の予定", kind: .event, ownership: .shared, date: date, hasTime: true)
        let personal = LifeItem(title: "自分の予定", kind: .event, ownership: .personal, date: date)
        store.add([shared, personal])
        let model = CalendarViewModel(store: store, appState: appState, now: date)
        model.scope = .shared
        model.showDay(date)
        let selectedDate = model.selectedDate
        let displayedMonth = model.displayedMonth
        XCTAssertEqual(model.selectedItems, [shared])

        model.weekStart = .monday
        XCTAssertEqual(model.selectedDate, selectedDate)
        XCTAssertEqual(model.displayedMonth, displayedMonth)
        XCTAssertEqual(model.scope, .shared)
        XCTAssertEqual(model.selectedItems, [shared])
        XCTAssertEqual(store.items, [shared, personal])

        model.scope = .mine
        XCTAssertEqual(model.selectedItems, [personal])
        XCTAssertEqual(model.weekStart, .monday)
    }

    func testWeekStartPersistsAndMissingOrUnknownValueUsesSunday() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let previousDirectory = LocalStorage.directoryOverride
        LocalStorage.directoryOverride = folder
        defer {
            LocalStorage.directoryOverride = previousDirectory
            try? FileManager.default.removeItem(at: folder)
        }
        let state = AppState.persistent()
        XCTAssertEqual(state.calendarWeekStart, .sunday)
        state.updateName("テストユーザー")
        state.setCalendarWeekStart(.monday)
        XCTAssertEqual(AppState.persistent().calendarWeekStart, .monday)

        let settings = folder.appendingPathComponent("app-settings.json")
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: settings)) as? [String: Any])
        for value in [nil, "unsupported"] as [String?] {
            json["calendarWeekStart"] = value
            try JSONSerialization.data(withJSONObject: json).write(to: settings)
            let restored = AppState.persistent()
            XCTAssertEqual(restored.calendarWeekStart, .sunday)
            XCTAssertEqual(restored.profile.name, "テストユーザー")
        }
    }

    func testBuild39IsConsistentInAppAndWidget() throws {
        let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        XCTAssertGreaterThanOrEqual(Int(version ?? "") ?? 0, 39)
        let plugins = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let widget = try XCTUnwrap(Bundle(url: plugins.appendingPathComponent("TodayWidget.appex")))
        XCTAssertEqual(widget.infoDictionary?["CFBundleVersion"] as? String, version)
    }
}
