import XCTest
@testable import LifeOS

final class Build34TodayShiftsAndPrioritiesTests: XCTestCase {
    private let day = TestDates.make(2027, 1, 5)
    private let tomorrow = TestDates.make(2027, 1, 6)

    func testShiftsRegisteredInTheCalendarAppearOnceInToday() throws {
        let store = LifeStore.empty(now: day)
        let state = AppState()
        let calendar = CalendarViewModel(store: store, appState: state, now: day)
        var draft = MonthlyShiftDraft(month: day)
        draft.assign(.work, to: day)
        draft.assign(.afterNight, to: tomorrow)
        _ = try calendar.saveMonthlyShifts(draft)

        let today = TodayViewModel(store: store, appState: state, now: day)
        XCTAssertEqual(today.todayShifts.map(\.scheduleKind), [.work])
        XCTAssertTrue(today.focusItems.isEmpty)
        XCTAssertFalse(today.hasRemainingTimeline)
        XCTAssertFalse(today.hasNoSchedule)

        today.refreshNow(tomorrow)
        XCTAssertEqual(today.todayShifts.map(\.scheduleKind), [.afterNight])
    }

    func testShiftAndPrioritySectionsFollowScopeAndUseTheOriginalRegistrant() {
        let store = LifeStore.empty(now: day)
        let sharedShift = LifeItem(title: "病棟から帰る日", kind: .event, ownership: .shared,
                                   date: day, eventColor: .violet, scheduleKind: .afterNight)
        let sharedTask = LifeItem(title: "夕食の用意", kind: .chore, ownership: .shared, date: day)
        let myShift = LifeItem(title: "休み", kind: .event, ownership: .personal,
                               date: day, eventColor: .mint, scheduleKind: .dayOff)
        let myTask = task("買い物", kind: .shopping)
        store.add([myShift, myTask])
        store.applyHouseholdSnapshot([
            SharedItemSnapshot(item: sharedShift, isConfirmed: true, registrant: .partner),
            SharedItemSnapshot(item: sharedTask, isConfirmed: true, registrant: .partner)
        ])
        let state = AppState()
        state.usageStyle = .shared
        let today = TodayViewModel(store: store, appState: state, now: day)

        today.scope = .mine
        XCTAssertEqual(today.todayShifts, [myShift])
        XCTAssertEqual(today.focusItems, [myTask])
        today.scope = .shared
        XCTAssertEqual(today.todayShifts, [sharedShift])
        XCTAssertEqual(today.registrant(for: sharedShift), .partner)
        XCTAssertEqual(today.focusItems, [sharedTask])
        today.scope = .all
        XCTAssertEqual(Set(today.todayShifts.map(\.id)), [myShift.id, sharedShift.id])
        XCTAssertEqual(Set(today.focusItems.map(\.id)), [myTask.id, sharedTask.id])
    }

    func testPriorityPrefersTimedTasksAndKeepsOtherItemsAvailable() {
        let store = LifeStore.empty(now: day)
        let first = task("薬を受け取る", hour: 10)
        let second = task("折り返し", hour: 14)
        let third = task("ごみ出し", kind: .chore)
        let fourth = task("牛乳を買う", kind: .shopping)
        let partner = task("パートナーが電話する", hour: 9, assignee: .partner)
        let optional = LifeItem(title: "片づけ", kind: .chore, ownership: .personal, date: day, softTime: .ifYouHaveTime)
        let ordinaryEvent = LifeItem(title: "記念日", kind: .event, ownership: .personal, date: day)
        store.add([third, partner, fourth, second, optional, first, ordinaryEvent])
        let today = TodayViewModel(store: store, appState: AppState(), now: day)

        XCTAssertEqual(today.focusItems, [first, second, third])
        XCTAssertEqual(today.focusDetail(for: first), "10:00")
        XCTAssertTrue(today.todayShifts.isEmpty)
        XCTAssertEqual(Set(today.timelineSections.flatMap(\.items).map(\.id)), [partner.id, ordinaryEvent.id])
        XCTAssertEqual(today.timelineSections.first?.slot, .allDay)
        XCTAssertEqual(Set(today.extraItems.map(\.id)), [fourth.id, optional.id])
    }

    func testCompletingAPriorityTaskKeepsTheSameThreeItems() {
        let store = LifeStore.empty(now: day)
        let first = task("朝に電話", hour: 9)
        let second = task("午後に電話", hour: 14)
        let third = task("ごみ出し", kind: .chore)
        let fourth = task("買い物", kind: .shopping)
        store.add([first, second, third, fourth])
        let today = TodayViewModel(store: store, appState: AppState(), now: day)
        today.toggle(first)

        XCTAssertEqual(today.focusItems.map(\.id), [second.id, third.id, first.id])
        XCTAssertEqual(today.focusItems.last?.isCompleted, true)
        XCTAssertEqual(today.extraItems, [fourth])
    }

    func testPostponingPriorityRemovesItFromTodayAndUndoRestoresIt() {
        let store = LifeStore.empty(now: day)
        let original = task("資料を送る", hour: 10)
        store.add([original])
        let today = TodayViewModel(store: store, appState: AppState(), now: day)
        today.postpone(original, to: .tomorrow)
        XCTAssertTrue(today.focusItems.isEmpty)

        today.performUndo()

        XCTAssertEqual(today.focusItems, [original])
    }

    func testBuildNumberIsAtLeast34() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let project = try String(contentsOf: root.appendingPathComponent("LifeOS.xcodeproj/project.pbxproj"), encoding: .utf8)
        let values = project.components(separatedBy: .newlines).compactMap { line -> Int? in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("CURRENT_PROJECT_VERSION = ") else { return nil }
            return Int(trimmed.dropFirst("CURRENT_PROJECT_VERSION = ".count).dropLast())
        }
        XCTAssertEqual(values.count, 4)
        XCTAssertEqual(Set(values).count, 1)
        XCTAssertGreaterThanOrEqual(values.min() ?? 0, 34)
    }

    private func task(_ title: String, kind: LifeItemKind = .todo, hour: Int? = nil, assignee: Assignee = .me) -> LifeItem {
        LifeItem(title: title, kind: kind, ownership: .personal,
                 date: hour.map { LifeCalendar.date(on: day, hour: $0, minute: 0) } ?? day,
                 hasTime: hour != nil, assignee: assignee)
    }
}
