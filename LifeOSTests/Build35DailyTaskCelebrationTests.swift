import XCTest
@testable import LifeOS

final class Build35DailyTaskCelebrationTests: XCTestCase {
    private let day = TestDates.make(2027, 1, 5)
    private let tomorrow = TestDates.make(2027, 1, 6)

    func testOnlyTheLastPriorityCheckCelebrates() {
        let store = LifeStore.empty(now: day)
        let first = task("ごみ出し", kind: .chore)
        let second = task("連絡する")
        store.add([first, second])
        let today = TodayViewModel(store: store, appState: AppState(), now: day)

        XCTAssertEqual(today.focusProgress.total, 2)
        XCTAssertFalse(today.toggleFocusItem(first))
        XCTAssertEqual(today.focusProgress.completed, 1)
        XCTAssertTrue(today.toggleFocusItem(second))
        XCTAssertTrue(today.focusProgress.isComplete)

        XCTAssertFalse(today.toggleFocusItem(second))
        XCTAssertFalse(today.focusProgress.isComplete)
        XCTAssertFalse(today.toggleFocusItem(second))
        XCTAssertTrue(today.focusProgress.isComplete)
    }

    func testDailyListCountsTodayAcrossCompletionFilters() {
        let store = LifeStore.empty(now: day)
        let dueToday = task("今日の買い物", kind: .shopping)
        let overdue = LifeItem(title: "前からのやること", kind: .todo, ownership: .personal,
                               date: TestDates.daysAgo(1, from: day))
        let movedToToday = LifeItem(title: "今日に回したこと", kind: .todo,
                                    ownership: .personal, date: overdue.date)
        let appointment = task("予定", kind: .event)
        let habit = task("習慣", kind: .habit)
        store.add([dueToday, overdue, movedToToday, appointment, habit])
        store.reschedule(movedToToday.id, to: day)
        let tasks = TasksViewModel(store: store, appState: AppState(), now: day)

        XCTAssertEqual(tasks.todayProgress.total, 2)
        XCTAssertFalse(tasks.toggle(dueToday))
        tasks.completion = .completed
        XCTAssertEqual(tasks.todayProgress.completed, 1)
        tasks.completion = .incomplete
        XCTAssertTrue(tasks.toggle(movedToToday))
        XCTAssertTrue(tasks.todayProgress.isComplete)
        XCTAssertEqual(tasks.tasks.map(\.id), [overdue.id])
    }

    func testTodayAndTasksShareOneCelebrationPerDay() {
        let store = LifeStore.empty(now: day)
        let state = AppState()
        let item = task("電話する")
        store.add([item])
        let today = TodayViewModel(store: store, appState: state, now: day)
        let tasks = TasksViewModel(store: store, appState: state, now: day)

        XCTAssertTrue(tasks.toggle(item))
        XCTAssertTrue(today.focusProgress.isComplete)
        XCTAssertFalse(today.toggleFocusItem(item))
        XCTAssertFalse(today.focusProgress.isComplete)
        XCTAssertFalse(today.toggleFocusItem(item))
        XCTAssertTrue(tasks.todayProgress.isComplete)

        let nextTask = LifeItem(title: "翌日の買い物", kind: .shopping, ownership: .personal, date: tomorrow)
        store.add([nextTask])
        today.refreshNow(tomorrow)
        tasks.refreshNow(tomorrow)
        XCTAssertTrue(today.toggleFocusItem(nextTask))
        XCTAssertTrue(tasks.todayProgress.isComplete)
    }

    func testEmptyScopeAndFilterChangesDoNotUseUpCelebration() {
        let store = LifeStore.empty(now: day)
        let state = AppState()
        state.usageStyle = .shared
        let personal = task("自分の用事")
        store.add([personal])
        var shared = LifeItem(title: "共有する用事", kind: .todo, ownership: .shared, date: day)
        shared.isCompleted = true
        store.applyHouseholdSnapshot([SharedItemSnapshot(item: shared, isConfirmed: true, registrant: .unknown)])
        let today = TodayViewModel(store: store, appState: state, now: day)
        let tasks = TasksViewModel(store: store, appState: state, now: day)

        state.scope = .shared
        XCTAssertTrue(today.focusProgress.isComplete)
        XCTAssertTrue(tasks.todayProgress.isComplete)
        store.applyHouseholdSnapshot([])
        XCTAssertFalse(today.focusProgress.isComplete)
        XCTAssertFalse(tasks.todayProgress.isComplete)
        state.scope = .mine
        XCTAssertTrue(today.toggleFocusItem(personal))
    }

    func testPostponingTheRemainingTaskDoesNotSpendCelebration() {
        let store = LifeStore.empty(now: day)
        let state = AppState()
        let first = task("早めの用事", kind: .chore)
        let second = task("ゆっくりでいい用事")
        store.add([first, second])
        let today = TodayViewModel(store: store, appState: state, now: day)

        XCTAssertFalse(today.toggleFocusItem(first))
        today.postpone(second, to: .tomorrow)
        XCTAssertTrue(today.focusProgress.isComplete)
        today.performUndo()
        XCTAssertFalse(today.focusProgress.isComplete)
        XCTAssertTrue(today.toggleFocusItem(second))
    }

    func testFutureSegmentDoesNotCelebrate() {
        let store = LifeStore.empty(now: day)
        let state = AppState()
        let current = task("今日の用事")
        let future = LifeItem(title: "明日の用事", kind: .todo, ownership: .personal, date: tomorrow)
        store.add([current, future])
        let tasks = TasksViewModel(store: store, appState: state, now: day)

        tasks.segment = .upcoming
        XCTAssertFalse(tasks.toggle(future))
        tasks.segment = .today
        XCTAssertTrue(tasks.toggle(current))
    }

    func testBuildNumberAtLeast35() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let project = try String(contentsOf: root.appendingPathComponent("LifeOS.xcodeproj/project.pbxproj"), encoding: .utf8)
        let versions = project.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("CURRENT_PROJECT_VERSION = ") }
        XCTAssertEqual(versions.count, 4)
        XCTAssertEqual(Set(versions).count, 1)
        XCTAssertGreaterThanOrEqual(Int(versions.first?.filter(\.isNumber) ?? "") ?? 0, 35)
    }

    private func task(_ title: String, kind: LifeItemKind = .todo) -> LifeItem {
        LifeItem(title: title, kind: kind, ownership: .personal, date: day)
    }
}
