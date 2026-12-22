import XCTest
@testable import LifeOS

final class Build48SharedDaysOffTests: XCTestCase {
    private let sunday = TestDates.make(2027, 1, 3)

    func testOnlySeparateConfirmedAllDayOffsCreateOneMatchPerDay() throws {
        let (store, model) = makeCalendar()
        let monday = day(1)
        let tuesday = day(2)
        let wednesday = day(3)
        let thursday = day(4)
        let friday = day(5)
        store.applyHouseholdSnapshot([
            shift(.dayOff, .me, sunday), shift(.dayOff, .partner, sunday), shift(.dayOff, .me, sunday),
            shift(.dayOff, .me, monday), shift(.dayOff, .me, monday),
            shift(.dayOff, .me, tuesday), shift(.dayOff, .unknown, tuesday),
            shift(.dayOff, .partner, wednesday), shift(.regular, .me, wednesday, title: "休み"),
            shift(.dayOff, .me, thursday, hasTime: true), shift(.dayOff, .partner, thursday),
            shift(.dayOff, .me, friday), shift(.dayOff, .partner, friday, dropped: true)
        ])

        XCTAssertEqual(matches(model), [sunday])
        XCTAssertEqual(try XCTUnwrap(model.weekDays.first).events.count, 3, "元の予定はそれぞれ表示する")
    }

    func testSharedWorkOrAfterNightOverridesEvenIfBothHaveAnOffEntry() {
        let (store, model) = makeCalendar()
        let monday = day(1)
        let tuesday = day(2)
        store.applyHouseholdSnapshot([
            shift(.dayOff, .me, sunday), shift(.dayOff, .partner, sunday), shift(.work, .me, sunday),
            shift(.dayOff, .me, monday), shift(.dayOff, .partner, monday), shift(.afterNight, .partner, monday),
            shift(.dayOff, .me, tuesday), shift(.dayOff, .partner, tuesday), shift(.regular, .unknown, tuesday)
        ])
        XCTAssertEqual(matches(model), [tuesday])
    }

    func testAConfirmationChangeUpdatesTheMatchWithoutChangingTheEvents() {
        let (store, model) = makeCalendar()
        let unconfirmed = shift(.dayOff, .me, sunday, confirmed: false)
        let partner = shift(.dayOff, .partner, sunday)
        store.applyHouseholdSnapshot([unconfirmed, partner])
        let before = model.weekDays.flatMap(\.events)
        XCTAssertEqual(before.count, 2)
        XCTAssertTrue(matches(model).isEmpty)

        store.applyHouseholdSnapshot([SharedItemSnapshot(item: unconfirmed.item, isConfirmed: true, registrant: .me), partner])
        XCTAssertEqual(model.weekDays.flatMap(\.events), before)
        XCTAssertEqual(matches(model), [sunday])
        store.clearHouseholdItems()
        XCTAssertTrue(matches(model).isEmpty)
        XCTAssertTrue(store.confirmedHouseholdEventIDs.isEmpty)
    }

    func testPrivateDaysOffDoNotAffectTheSharedSummaryAndPersonalModeHidesIt() {
        let state = AppState()
        let (store, model) = makeCalendar(state: state)
        let monday = day(1)
        store.add([LifeItem(title: "休み", kind: .event, ownership: .personal, date: sunday, scheduleKind: .dayOff)])
        store.applyHouseholdSnapshot([shift(.dayOff, .partner, sunday), shift(.dayOff, .me, monday), shift(.dayOff, .partner, monday)])
        XCTAssertEqual(matches(model), [monday])
        model.scope = .all
        XCTAssertEqual(matches(model), [monday])
        model.scope = .mine
        XCTAssertTrue(matches(model).isEmpty)
        model.scope = .all
        state.usageStyle = .solo
        XCTAssertTrue(matches(model).isEmpty)
    }

    func testRemovingARecordedDayOffRemovesTheMatch() {
        let (store, model) = makeCalendar()
        let mine = shift(.dayOff, .me, sunday)
        let partner = shift(.dayOff, .partner, sunday)
        store.applyHouseholdSnapshot([mine, partner])
        XCTAssertEqual(matches(model), [sunday])
        store.applyHouseholdSnapshot([mine])
        XCTAssertTrue(matches(model).isEmpty)
    }

    func testMatchesFollowWeekStartAndWeekNavigationAcrossTheYear() {
        let (store, model) = makeCalendar()
        let past = day(-3)
        let next = day(7)
        store.applyHouseholdSnapshot([past, sunday, next].flatMap { date in
            [shift(.dayOff, .me, date), shift(.dayOff, .partner, date)]
        })
        model.weekStart = .sunday
        XCTAssertEqual(matches(model), [sunday])
        model.weekStart = .monday
        XCTAssertEqual(matches(model), [past, sunday])
        model.showNextWeek()
        XCTAssertEqual(matches(model), [next])
        model.showPreviousWeek()
        XCTAssertEqual(matches(model), [past, sunday])
    }

    private func makeCalendar(state: AppState = AppState()) -> (LifeStore, CalendarViewModel) {
        let store = LifeStore.empty()
        state.usageStyle = .shared
        state.scope = .shared
        let model = CalendarViewModel(store: store, appState: state, now: sunday)
        model.displayMode = .week
        return (store, model)
    }

    private func day(_ offset: Int) -> Date {
        TestDates.daysAgo(-offset, from: sunday)
    }

    private func matches(_ model: CalendarViewModel) -> [Date] {
        model.weekDays.filter(\.isSharedDayOff).map(\.date)
    }

    private func shift(_ kind: CalendarScheduleKind, _ registrant: ItemRegistrant, _ date: Date,
                       title: String? = nil, hasTime: Bool = false, dropped: Bool = false,
                       confirmed: Bool = true) -> SharedItemSnapshot {
        let event = LifeItem(title: title ?? kind.label, kind: .event, ownership: .shared,
                             date: hasTime ? LifeCalendar.date(on: date, hour: 9, minute: 0) : date,
                             hasTime: hasTime, droppedAt: dropped ? date : nil, scheduleKind: kind)
        return SharedItemSnapshot(item: event, isConfirmed: confirmed, registrant: registrant)
    }
}
