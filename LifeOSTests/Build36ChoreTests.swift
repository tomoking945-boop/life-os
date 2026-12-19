import XCTest
@testable import LifeOS

final class Build36ChoreTests: XCTestCase {
    private let start = TestDates.make(2027, 1, 31)
    private let tomorrow = TestDates.make(2027, 2, 1)
    private func draft(_ frequency: ChoreFrequency = .daily) -> ChoreDraft {
        var value = ChoreDraft(now: start)
        value.title = " 洗濯 "
        value.frequency = frequency
        return value
    }

    func testDefaultPrivateOnceAndNameValidation() {
        let store = LifeStore.empty()
        var form = ChoreDraft(now: start)
        XCTAssertEqual(form.destination, .personal)
        XCTAssertEqual(form.frequency, .once)
        for title in ["  ", String(repeating: "洗", count: 201)] {
            form.title = title
            XCTAssertNotNil(store.saveChore(form, now: start))
        }
        XCTAssertTrue(store.items.isEmpty)
        form.title = "  洗濯  "
        XCTAssertNil(store.saveChore(form, now: start))
        XCTAssertEqual(store.items.first?.title, "洗濯")
        XCTAssertNil(store.items.first?.nextChoreDate)
        XCTAssertNotNil(store.saveChore(form, now: start))
        XCTAssertEqual(store.items.count, 1)
    }

    func testMonthEndRestoresOriginalDayAndTime() {
        let plan = ChorePlan(start: TestDates.make(2027, 1, 31, 7, 45), frequency: .monthly, duty: .memberFirst)
        XCTAssertEqual(plan.date(at: 1), TestDates.make(2027, 2, 28, 7, 45))
        XCTAssertEqual(plan.date(at: 2), TestDates.make(2027, 3, 31, 7, 45))
        XCTAssertEqual(plan.date(at: 13), TestDates.make(2028, 2, 29, 7, 45))
        XCTAssertEqual(plan.index(on: TestDates.make(2027, 3, 30)), 1)
        XCTAssertEqual(plan.index(on: TestDates.make(2027, 3, 31)), 2)
    }

    func testWeeklyAndFortnightly() {
        for (frequency, interval) in [(ChoreFrequency.weekly, 7), (.fortnightly, 14)] {
            let plan = ChorePlan(start: start, frequency: frequency, duty: .either)
            XCTAssertEqual(plan.date(at: 1), TestDates.make(2027, 2, interval))
            XCTAssertEqual(plan.index(on: TestDates.make(2027, 2, interval - 1)), 0)
            XCTAssertEqual(plan.index(on: TestDates.make(2027, 2, interval)), 1)
        }
    }

    func testDailyProgressAndUndoAndRollover() throws {
        let store = LifeStore.empty()
        let state = AppState()
        XCTAssertNil(store.saveChore(draft(), now: start))
        let today = TodayViewModel(store: store, appState: state, now: start)
        let tasks = TasksViewModel(store: store, appState: state, now: start)
        let item = try XCTUnwrap(today.focusItems.first)
        today.toggle(item)
        XCTAssertTrue(tasks.todayProgress.isComplete)
        _ = tasks.toggle(item)
        XCTAssertFalse(today.focusProgress.isComplete)
        _ = tasks.toggle(item)
        today.refreshNow(tomorrow)
        tasks.refreshNow(tomorrow)
        XCTAssertEqual(today.focusItems.first?.date, tomorrow)
        XCTAssertFalse(tasks.todayProgress.isComplete)
        XCTAssertEqual(tasks.tasks.map(\.id), [item.id])
        XCTAssertTrue(store.leftovers(before: tomorrow, scope: .all).isEmpty)
        XCTAssertEqual(store.items.count, 1)
    }

    func testCompletedWeeklyChoreStaysDoneUntilNextDueDay() throws {
        let store = LifeStore.empty()
        let form = draft(.weekly)
        XCTAssertNil(store.saveChore(form, now: start))
        store.toggleCompletion(of: form.id, at: start)
        XCTAssertTrue(store.taskItems(dueOn: tomorrow, scope: .all).isEmpty)
        let next = TestDates.make(2027, 2, 7)
        let due = try XCTUnwrap(store.taskItems(dueOn: next, scope: .mine).first)
        XCTAssertFalse(due.isCompleted)
        XCTAssertEqual(due.date, next)
        XCTAssertEqual(due.nextChoreDate, TestDates.make(2027, 2, 14))
    }

    func testFutureStartAndNoBacklogAfterLongAbsence() {
        let store = LifeStore.empty()
        XCTAssertNil(store.saveChore(draft(), now: start))
        XCTAssertTrue(store.taskItems(dueOn: TestDates.make(2027, 1, 30), scope: .all).isEmpty)
        let later = TestDates.make(2030, 1, 31)
        XCTAssertEqual(store.taskItems(dueOn: later, scope: .all).map(\.date), [later])
        XCTAssertEqual(store.items.count, 1)
    }

    func testPostponeMergesWithSameDayAndPreservesAnchor() throws {
        let store = LifeStore.empty()
        let form = draft()
        XCTAssertNil(store.saveChore(form, now: start))
        store.reschedule(form.id, to: tomorrow, now: start)
        XCTAssertTrue(store.taskItems(dueOn: start, scope: .all).isEmpty)
        XCTAssertEqual(store.taskItems(dueOn: tomorrow, scope: .all).map(\.displayDate), [tomorrow])
        store.toggleCompletion(of: form.id, at: tomorrow)
        let after = TestDates.make(2027, 2, 2)
        let due = try XCTUnwrap(store.taskItems(dueOn: after, scope: .all).first)
        XCTAssertEqual(due.date, after)
        XCTAssertNil(due.deferredTo)
        XCTAssertFalse(due.isCompleted)
    }

    func testDropSkipsJustOneOccurrence() {
        let store = LifeStore.empty()
        let form = draft()
        XCTAssertNil(store.saveChore(form, now: start))
        store.drop(form.id, at: start)
        XCTAssertTrue(store.taskItems(dueOn: start, scope: .all).isEmpty)
        XCTAssertEqual(store.taskItems(dueOn: tomorrow, scope: .all).map(\.id), [form.id])
    }

    func testEditAndDeleteKeepOtherItems() throws {
        let store = LifeStore.empty()
        let other = LifeItem(title: "連絡", kind: .todo, ownership: .personal, date: start)
        store.add([other])
        let form = draft()
        XCTAssertNil(store.saveChore(form, now: start))
        var edit = ChoreDraft(item: try XCTUnwrap(store.items.last))
        store.toggleCompletion(of: form.id, at: start)
        edit.title = "洗濯物を干す"
        XCTAssertNil(store.saveChore(edit, now: start))
        XCTAssertEqual(store.items.last?.isCompleted, true)
        XCTAssertNotNil(store.saveChore(edit, now: start))
        edit = ChoreDraft(item: try XCTUnwrap(store.items.last))
        edit.frequency = .monthly
        XCTAssertNil(store.saveChore(edit, now: start))
        // Build 37：同じ予定日の履歴を残し、未記録の別日に変えたときは従来どおり未完了。
        XCTAssertEqual(store.items.last?.isCompleted, true)
        edit = ChoreDraft(item: try XCTUnwrap(store.items.last))
        edit.start = tomorrow
        XCTAssertNil(store.saveChore(edit, now: start))
        XCTAssertEqual(store.items.last?.isCompleted, false)
        XCTAssertEqual(store.items.last?.choreHistory?.count, 1)
        store.deleteItem(form.id)
        XCTAssertEqual(store.items, [other])
        XCTAssertNotNil(store.saveChore(edit, now: start))
    }

    func testDutyIsRelativeToViewer() {
        for duty in [ChoreDuty.owner, .member, .ownerFirst, .memberFirst] {
            for index in 0...3 {
                XCTAssertNotEqual(duty.assignee(index: index, viewerIsOwner: true), duty.assignee(index: index, viewerIsOwner: false))
            }
        }
        XCTAssertEqual(ChoreDuty.either.assignee(index: 1, viewerIsOwner: false), .either)
        XCTAssertFalse(ChorePlan(start: start, frequency: .once, duty: .memberFirst).isValid)
    }

    private final class Phone {
        let store = LifeStore.empty()
        let service: SharedItemsService
        let backend: FakeSharedItemsBackend
        init(_ server: FakeSharedServer, owner: Bool) {
            backend = FakeSharedItemsBackend(server: server, uid: owner ? "a" : "b")
            service = SharedItemsService(backend: backend)
            service.attach(store)
            service.apply(household: HouseholdSummary(name: "家", sharedKinds: [.chore], isOwner: owner,
                members: [.init(role: .owner, isSelf: owner), .init(role: .member, isSelf: !owner)], groupID: "family"))
        }
    }

    func testSharedRotationCompletionAndPartnerEdit() throws {
        let server = FakeSharedServer()
        server.enabledKinds = ["chore"]
        let a = Phone(server, owner: true)
        let b = Phone(server, owner: false)
        var form = draft()
        form.destination = .household
        form.householdSession = a.store.choreHouseholdSession
        form.duty = .ownerFirst
        XCTAssertNil(a.store.saveChore(form, now: start))
        XCTAssertEqual(server.count, 1)
        XCTAssertEqual(a.store.visibleItems(asOf: start).first?.assignee, .me)
        XCTAssertEqual(b.store.visibleItems(asOf: start).first?.assignee, .partner)
        XCTAssertTrue(b.store.taskItems(dueOn: start, scope: .mine).isEmpty)
        b.store.toggleCompletion(of: form.id, at: start)
        XCTAssertEqual(a.store.taskItems(dueOn: start, scope: .shared).first?.isCompleted, true)
        XCTAssertEqual(a.store.visibleItems(asOf: tomorrow).first?.assignee, .partner)
        let current = try XCTUnwrap(b.store.visibleItems(asOf: tomorrow).first)
        XCTAssertEqual(current.assignee, .me)
        var edit = ChoreDraft(item: current, householdSession: b.store.choreHouseholdSession)
        edit.duty = .either
        XCTAssertNil(b.store.saveChore(edit, now: tomorrow))
        XCTAssertEqual(a.store.visibleItems(asOf: tomorrow).first?.assignee, .either)
        XCTAssertEqual(server.count, 1)
        XCTAssertTrue(a.store.makePersonalBackup().items.isEmpty)
        b.store.deleteItem(form.id)
        XCTAssertTrue(a.store.visibleItems.isEmpty)
    }

    func testOffOrDeniedNeverFallsBackToPrivate() {
        var form = draft()
        form.destination = .household
        let store = LifeStore.empty()
        XCTAssertNotNil(store.saveChore(form, now: start))
        XCTAssertTrue(store.items.isEmpty)
        let server = FakeSharedServer()
        server.deniesEverything = true
        let phone = Phone(server, owner: true)
        form.householdSession = phone.store.choreHouseholdSession
        XCTAssertNil(phone.store.saveChore(form, now: start))
        XCTAssertNotNil(phone.service.notice)
        XCTAssertTrue(phone.store.items.isEmpty)
        XCTAssertTrue(phone.store.householdItems.isEmpty)
    }

    func testPrivateBackupRestoresPlanAndRejectsForeignAssignment() throws {
        let phone = Phone(FakeSharedServer(), owner: false)
        let form = draft(.monthly)
        XCTAssertNil(phone.store.saveChore(form, now: start))
        XCTAssertEqual(phone.backend.totalCalls, 0)
        var backup = phone.store.makePersonalBackup(now: start)
        XCTAssertEqual(backup.formatVersion, 4)
        let data = try PersonalBackupCoding.exportData(backup).get()
        let decoded = try PersonalBackupReader.parse(data).get()
        let other = LifeStore.empty()
        _ = try other.restorePersonalBackup(decoded).get()
        _ = try other.restorePersonalBackup(decoded).get()
        XCTAssertEqual(other.items.count, 1)
        XCTAssertEqual(other.items.first?.nextChoreDate, TestDates.make(2027, 2, 28))
        backup.items[0].chorePlan?.duty = .member
        XCTAssertNotNil(PersonalBackupValidator.problem(in: backup))
    }

    func testSharedDraftCannotFollowHouseholdSwitch() throws {
        let server = FakeSharedServer()
        let phone = Phone(server, owner: true)
        let model = TasksViewModel(store: phone.store, appState: AppState(), now: start)
        model.editChore()
        var form = try XCTUnwrap(model.choreDraft)
        form.title = "水やり"
        form.destination = .household
        phone.service.apply(household: HouseholdSummary(name: "別の家", sharedKinds: [.chore], isOwner: true,
            members: [.init(role: .owner, isSelf: true)], groupID: "new"))
        XCTAssertNotNil(phone.store.saveChore(form, now: start))
        XCTAssertEqual(server.count, 0)
        XCTAssertTrue(phone.store.items.isEmpty)
    }

    func testAddingFromCompletedListShowsNewChore() throws {
        let store = LifeStore.empty()
        let model = TasksViewModel(store: store, appState: AppState(), now: start)
        model.segment = .chores
        model.completion = .completed
        let form = draft()
        XCTAssertNil(store.saveChore(form, now: start))
        model.didSaveChore(form)
        XCTAssertEqual(model.tasks.map(\.id), [form.id])
    }

    func testBuildNumberIs36() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let project = try String(contentsOf: root.appendingPathComponent("LifeOS.xcodeproj/project.pbxproj"), encoding: .utf8)
        let versions = project.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("CURRENT_PROJECT_VERSION = ") }
        XCTAssertEqual(versions.count, 4)
        XCTAssertEqual(Set(versions).count, 1)
        XCTAssertGreaterThanOrEqual(Int(versions.first?.filter(\.isNumber) ?? "") ?? 0, 36)
    }
}
