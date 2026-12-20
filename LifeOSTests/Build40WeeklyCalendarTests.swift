import XCTest
@testable import LifeOS

final class Build40WeeklyCalendarTests: XCTestCase {
    func testWeekStartChangesSevenDayRangeWithoutMovingSelectedDay() {
        let sunday = day(2027, 1, 3)
        let model = CalendarViewModel(store: .empty(), appState: AppState(), now: sunday)
        XCTAssertEqual(model.displayMode, .month)
        model.displayMode = .week
        XCTAssertEqual(model.weekDays.map(\.date), (3...9).map { day(2027, 1, $0) })

        model.weekStart = .monday
        let expected = (28...31).map { day(2026, 12, $0) } + (1...3).map { day(2027, 1, $0) }
        XCTAssertEqual(model.weekDays.map(\.date), expected)
        XCTAssertEqual(model.selectedDate, sunday)
        XCTAssertTrue(model.weekTitle.contains("2026"))
        XCTAssertTrue(model.weekTitle.contains("2027"))
        XCTAssertEqual(LifeCalendar.calendar.firstWeekday, 1)
    }

    func testPreviousAndNextWeeksPreserveWeekdayAcrossYearBoundary() {
        let state = AppState()
        state.setCalendarWeekStart(.monday)
        let wednesday = day(2026, 12, 30)
        let model = CalendarViewModel(store: .empty(), appState: state, now: wednesday)
        model.displayMode = .week

        model.showNextWeek()
        XCTAssertEqual(model.selectedDate, day(2027, 1, 6))
        XCTAssertEqual(model.weekDays.first?.date, day(2027, 1, 4))
        XCTAssertEqual(model.weekDays.last?.date, day(2027, 1, 10))

        model.showPreviousWeek()
        XCTAssertEqual(model.selectedDate, wednesday)
        XCTAssertEqual(model.weekDays.first?.date, day(2026, 12, 28))
        XCTAssertEqual(model.weekDays.last?.date, day(2027, 1, 3))
    }

    func testSwitchingBackToMonthFollowsSelectedDayAndPreservesScope() {
        let model = CalendarViewModel(store: .empty(), appState: AppState(), now: day(2026, 12, 31))
        model.scope = .shared
        model.weekStart = .monday
        model.displayMode = .week

        model.showDay(day(2027, 1, 2))
        XCTAssertEqual(model.weekDays.first?.date, day(2026, 12, 28))
        model.displayMode = .month

        XCTAssertEqual(model.displayedMonth, day(2027, 1, 1))
        XCTAssertEqual(model.selectedDate, day(2027, 1, 2))
        XCTAssertEqual(model.scope, .shared)
    }

    func testOpeningWeekAfterBrowsingMonthUsesDisplayedMonth() {
        let model = CalendarViewModel(store: .empty(), appState: AppState(), now: day(2027, 1, 6))
        model.weekStart = .monday
        model.showNextMonth()
        XCTAssertEqual(model.selectedDate, day(2027, 1, 6))
        XCTAssertEqual(model.displayedMonth, day(2027, 2, 1))

        model.displayMode = .week
        XCTAssertEqual(model.selectedDate, day(2027, 2, 1))
        XCTAssertEqual(model.weekDays.first?.date, day(2027, 2, 1))
    }

    func testSharedWeekShowsBothRegistrantsAndRespectsScopeAndDates() throws {
        let sunday = day(2027, 1, 3)
        let monday = day(2027, 1, 4)
        let saturday = day(2027, 1, 9)
        let state = AppState()
        state.usageStyle = .shared
        state.scope = .shared
        let store = LifeStore.empty()
        let work = LifeItem(title: "日勤", kind: .event, ownership: .shared,
                            date: LifeCalendar.date(on: sunday, hour: 9, minute: 30), hasTime: true, scheduleKind: .work)
        let dayOff = LifeItem(title: "休み", kind: .event, ownership: .shared,
                              date: sunday, scheduleKind: .dayOff)
        let afterNight = LifeItem(title: "夜勤明け", kind: .event, ownership: .shared,
                                  date: monday, scheduleKind: .afterNight)
        let sharedEvent = LifeItem(title: "家族で出かける", kind: .event, ownership: .shared, date: saturday)
        let nextWeek = LifeItem(title: "翌週の予定", kind: .event, ownership: .shared, date: day(2027, 1, 10))
        let skipped = LifeItem(title: "外した予定", kind: .event, ownership: .shared, date: sunday, droppedAt: sunday)
        let sharedTodo = LifeItem(title: "連絡", kind: .todo, ownership: .shared, date: sunday)
        let personal = LifeItem(title: "自分の予定", kind: .event, ownership: .personal, date: sunday)

        store.add([personal])
        store.applyHouseholdSnapshot(
            [(work, ItemRegistrant.me), (dayOff, .partner), (afterNight, .partner), (sharedEvent, .unknown),
             (nextWeek, .me), (skipped, .me), (sharedTodo, .partner)].map {
                SharedItemSnapshot(item: $0.0, isConfirmed: true, registrant: $0.1)
             }
        )
        let model = CalendarViewModel(store: store, appState: state, now: sunday)
        model.displayMode = .week

        let first = try XCTUnwrap(model.weekDays.first)
        XCTAssertEqual(first.events.map(\.id), [work.id, dayOff.id])
        XCTAssertEqual(first.events.compactMap { model.registrant(for: $0) }, [.me, .partner])
        XCTAssertEqual(model.timeText(for: work), "9:30")
        XCTAssertNil(model.timeText(for: dayOff))
        XCTAssertEqual(model.weekDays[1].events, [afterNight])
        XCTAssertTrue(model.weekDays[2].events.isEmpty)
        XCTAssertEqual(model.weekDays.last?.events, [sharedEvent])
        XCTAssertEqual(model.registrant(for: sharedEvent), .unknown)
        XCTAssertTrue(model.selectedItems.contains { $0.id == sharedTodo.id })

        model.scope = .mine
        XCTAssertEqual(model.weekDays.flatMap(\.events), [personal])
        model.scope = .all
        XCTAssertEqual(Set(model.weekDays.flatMap(\.events).map(\.id)),
                       Set([work.id, dayOff.id, afterNight.id, sharedEvent.id, personal.id]))
    }

    func testWeeklyDaysFollowCalendarSearchDestination() {
        let model = CalendarViewModel(store: .empty(), appState: AppState(), now: day(2027, 1, 1))
        model.displayMode = .week
        model.showDay(day(2027, 5, 6))

        XCTAssertEqual(model.displayMode, .week)
        XCTAssertEqual(model.selectedDate, day(2027, 5, 6))
        XCTAssertEqual(model.weekDays.first?.date, day(2027, 5, 2))
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        LifeCalendar.startOfDay(TestDates.make(year, month, day))
    }
}
