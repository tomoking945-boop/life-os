import XCTest
@testable import LifeOS

final class Build37ChoreBalanceTests: XCTestCase {
    private let day = TestDates.friday
    private func draft(_ store: LifeStore, shared: Bool = false) -> ChoreDraft {
        var form = ChoreDraft(now: day, householdSession: store.choreHouseholdSession)
        form.title = "食器洗い"
        form.frequency = .daily
        form.destination = shared ? .household : .personal
        return form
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
        var report: ChoreBalance {
            ChoreBalance(items: store.visibleItems(asOf: TestDates.friday), scope: .shared,
                         viewerIsOwner: store.choreViewerIsOwner, now: TestDates.friday,
                         period: .week, joined: store.choreJoinedAt)
        }
        func thank(_ row: ChoreActivity) -> Bool {
            store.thankForChore(row, session: store.choreHouseholdSession)
        }
    }

    private func pair() -> (FakeSharedServer, Phone, Phone) {
        let server = FakeSharedServer()
        server.enabledKinds = ["chore"]
        let a = Phone(server, owner: true)
        let b = Phone(server, owner: false)
        var form = draft(a.store, shared: true)
        form.duty = .owner
        form.effort = 3
        XCTAssertNil(a.store.saveChore(form, now: day))
        b.store.toggleCompletion(of: form.id, at: day)
        return (server, a, b)
    }

    func testCountsWhoCheckedEvenWhenPartnerWasAssigned() throws {
        let (_, a, b) = pair()
        XCTAssertEqual(a.report.count(mine: false), 1)
        XCTAssertEqual(a.report.points(mine: false), 3)
        XCTAssertEqual(a.report.points(mine: true), 0)
        XCTAssertEqual(b.report.points(mine: true), 3)
        XCTAssertEqual(try XCTUnwrap(a.report.entries.first).id, b.report.entries.first?.id)
        XCTAssertTrue(a.store.makePersonalBackup().items.isEmpty)
    }

    func testThanksOnceFromPartnerAndVisibleToBoth() throws {
        let (_, a, b) = pair()
        let row = try XCTUnwrap(a.report.entries.first)
        XCTAssertFalse(b.thank(try XCTUnwrap(b.report.entries.first)))
        XCTAssertTrue(a.thank(row))
        XCTAssertFalse(a.thank(row))
        XCTAssertFalse(a.thank(try XCTUnwrap(a.report.entries.first)))
        XCTAssertEqual(a.report.sent, 1)
        XCTAssertEqual(b.report.received, 1)
        XCTAssertEqual(a.report.received, 0)
        XCTAssertEqual(a.backend.sentUpdates.count, 1)
        XCTAssertEqual(a.report.points(mine: false), 3)
    }

    func testUndoClearsThanksAndRedoStartsFresh() throws {
        let (_, a, b) = pair()
        let row = try XCTUnwrap(a.report.entries.first)
        XCTAssertTrue(a.thank(row))
        b.store.toggleCompletion(of: row.itemID, at: day)
        XCTAssertTrue(a.report.entries.isEmpty)
        XCTAssertFalse(a.thank(row))
        a.store.toggleCompletion(of: row.itemID, at: day)
        XCTAssertEqual(a.report.received, 0)
        XCTAssertEqual(b.report.count(mine: false), 1)
        XCTAssertTrue(b.thank(try XCTUnwrap(b.report.entries.first)))
        XCTAssertEqual(a.report.received, 1)
    }

    func testRejectedThanksDoesNotPersistOrCreatePrivateCopy() throws {
        let (server, a, b) = pair()
        server.deniesEverything = true
        XCTAssertTrue(a.thank(try XCTUnwrap(a.report.entries.first)))
        XCTAssertNotNil(a.service.notice)
        XCTAssertEqual(a.report.sent, 0)
        XCTAssertEqual(b.report.received, 0)
        XCTAssertTrue(a.store.items.isEmpty)
    }

    func testStaleSessionAndMembershipCannotThank() throws {
        let (_, a, _) = pair()
        let row = try XCTUnwrap(a.report.entries.first)
        XCTAssertFalse(a.store.thankForChore(row, session: UUID()))
        a.store.choreJoinedAt = day.addingTimeInterval(1)
        XCTAssertTrue(a.report.entries.isEmpty)
        XCTAssertFalse(a.thank(row))
        a.service.apply(household: nil)
        XCTAssertFalse(a.thank(row))
        XCTAssertTrue(a.backend.sentUpdates.isEmpty)
    }

    func testPendingSnapshotDisablesThanks() throws {
        let (_, a, _) = pair()
        let row = try XCTUnwrap(a.report.entries.first)
        let item = try XCTUnwrap(a.store.householdItems.first)
        a.store.applyHouseholdSnapshot([SharedItemSnapshot(item: item, isConfirmed: false, registrant: .me)])
        XCTAssertFalse(a.thank(row))
        a.backend.emitCurrent()
        XCTAssertTrue(a.thank(row))
    }

    func testScopeAndSoloPrivacy() throws {
        let (_, a, _) = pair()
        let form = draft(a.store)
        XCTAssertNil(a.store.saveChore(form, now: day))
        a.store.toggleCompletion(of: form.id, at: day)
        let state = AppState()
        state.usageStyle = .shared
        let model = TasksViewModel(store: a.store, appState: state, now: day)
        model.scope = .all
        let personal = model.choreBalance(shared: false, period: .month)
        XCTAssertEqual(personal.entries.count, 1)
        XCTAssertEqual(personal.points(mine: true), 2)
        XCTAssertFalse(a.thank(try XCTUnwrap(personal.entries.first)))
        XCTAssertEqual(model.choreBalance(shared: true, period: .month).entries.count, 1)
        model.scope = .shared
        XCTAssertTrue(model.choreBalance(shared: false, period: .week).entries.isEmpty)
        model.scope = .mine
        XCTAssertTrue(model.choreBalance(shared: true, period: .week).entries.isEmpty)
        model.scope = .all
        state.usageStyle = .solo
        XCTAssertTrue(model.choreBalance(shared: true, period: .week).entries.isEmpty)
        XCTAssertTrue(a.backend.sentUpdates.isEmpty)
    }

    func testRolloverAndEffortEditKeepPreviousScore() throws {
        let store = LifeStore.empty()
        let form = draft(store)
        XCTAssertNil(store.saveChore(form, now: day))
        store.toggleCompletion(of: form.id, at: day)
        var edit = ChoreDraft(item: try XCTUnwrap(store.items.first))
        edit.effort = 1
        XCTAssertNil(store.saveChore(edit, now: day))
        let next = day.addingTimeInterval(86400)
        store.toggleCompletion(of: form.id, at: next)
        let history = try XCTUnwrap(store.items.first?.choreHistory)
        XCTAssertEqual(history.count, 2)
        XCTAssertEqual(history[ChoreCompletion.key(day)]?.points, 2)
        XCTAssertEqual(history[ChoreCompletion.key(next)]?.points, 1)
        store.toggleCompletion(of: form.id, at: next)
        XCTAssertEqual(store.items.first?.choreHistory?.count, 1)
    }

    func testScheduleEditDoesNotDuplicateSameDay() throws {
        let store = LifeStore.empty()
        let form = draft(store)
        XCTAssertNil(store.saveChore(form, now: day))
        store.toggleCompletion(of: form.id, at: day)
        var edit = ChoreDraft(item: try XCTUnwrap(store.items.first))
        edit.frequency = .weekly
        XCTAssertNil(store.saveChore(edit, now: day))
        XCTAssertEqual(store.items.first?.isCompleted, true)
        XCTAssertEqual(store.items.first?.choreHistory?.count, 1)
    }

    func testLegacyNoBackfillAndInvalidEffort() throws {
        let store = LifeStore.empty()
        var form = draft(store)
        form.effort = 4
        XCTAssertNotNil(store.saveChore(form, now: day))
        form.effort = 2
        var old = try XCTUnwrap(form.makeItem(current: nil, now: day, viewerIsOwner: true))
        old.chorePlan?.effort = nil
        old.isCompleted = true
        let decoded = try JSONDecoder().decode(LifeItem.self, from: JSONEncoder().encode(old))
        XCTAssertEqual(decoded.chorePoints, 2)
        XCTAssertTrue(ChoreBalance(items: [decoded], scope: .mine, viewerIsOwner: true, now: day, period: .week).entries.isEmpty)
    }

    func testPeriodsUseCompletionTimeAndExcludeUpperBound() throws {
        let now = TestDates.make(2027, 1, 1, 15, 0)
        var item = try XCTUnwrap(draft(.empty()).makeItem(current: nil, now: day, viewerIsOwner: true))
        for period in ChorePeriod.allCases {
            let current = period.interval(now: now, previous: false)
            let prior = period.interval(now: now, previous: true)
            XCTAssertEqual(prior.end, current.start)
            if period == .month { XCTAssertEqual(prior.start, LifeCalendar.startOfDay(TestDates.make(2026, 12, 1))) }
            let dates = [prior.start, current.start, current.end.addingTimeInterval(-1), current.end]
            item.choreHistory = Dictionary(uniqueKeysWithValues: dates.enumerated().map { i, date in
                (String(i), ChoreCompletion(at: date, owner: true, points: 1, thanked: false))
            })
            let report = ChoreBalance(items: [item], scope: .mine, viewerIsOwner: true, now: now, period: period)
            XCTAssertEqual(report.entries.map(\.key), ["2", "1"])
            let previous = ChoreBalance(items: [item], scope: .mine, viewerIsOwner: true, now: now, period: period, previous: true)
            XCTAssertEqual(previous.entries.map(\.key), ["0"])
        }
    }

    func testPrivateBackupRoundTripAndTamperRejection() throws {
        let store = LifeStore.empty()
        let form = draft(store)
        XCTAssertNil(store.saveChore(form, now: day))
        store.toggleCompletion(of: form.id, at: day)
        var backup = store.makePersonalBackup(now: day)
        let copy = LifeStore.empty()
        let data = try PersonalBackupCoding.exportData(backup).get()
        _ = try copy.restorePersonalBackup(PersonalBackupReader.parse(data).get()).get()
        XCTAssertEqual(copy.items.first?.choreHistory, store.items.first?.choreHistory)
        let key = try XCTUnwrap(backup.items[0].choreHistory?.keys.first)
        backup.items[0].choreHistory?[key]?.thanked = true
        XCTAssertNotNil(PersonalBackupValidator.problem(in: backup))
    }

    func testRecordLimitEvictsOldest() throws {
        var item = try XCTUnwrap(draft(.empty()).makeItem(current: nil, now: day, viewerIsOwner: true))
        for i in 0...120 {
            item.date = day.addingTimeInterval(Double(i) * 86400)
            item.isCompleted = false
            item.toggleChoreRecord(at: item.date, owner: true)
        }
        XCTAssertEqual(item.choreHistory?.count, 120)
        XCTAssertNil(item.choreHistory?[ChoreCompletion.key(day)])
        XCTAssertNotNil(item.choreHistory?[ChoreCompletion.key(item.date)])
    }

    func testThanksSurvivesSharedEditAndDeletionRemovesHistory() throws {
        let (_, a, b) = pair()
        let row = try XCTUnwrap(a.report.entries.first)
        XCTAssertTrue(a.thank(row))
        var edit = ChoreDraft(item: try XCTUnwrap(b.store.householdItems.first), householdSession: b.store.choreHouseholdSession)
        edit.frequency = .weekly
        edit.effort = 1
        XCTAssertNil(b.store.saveChore(edit, now: day))
        XCTAssertEqual(a.report.sent, 1)
        XCTAssertEqual(b.report.received, 1)
        XCTAssertEqual(b.report.points(mine: true), 3)
        XCTAssertEqual(a.store.householdItems.first?.isCompleted, true)
        b.store.deleteItem(row.itemID)
        XCTAssertTrue(a.report.entries.isEmpty)
        XCTAssertTrue(b.report.entries.isEmpty)
    }

    func testBuildNumberIs37() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let project = try String(contentsOf: root.appendingPathComponent("LifeOS.xcodeproj/project.pbxproj"), encoding: .utf8)
        let versions = project.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("CURRENT_PROJECT_VERSION = ") }
        XCTAssertEqual(versions.count, 4)
        XCTAssertEqual(Set(versions).count, 1)
        XCTAssertGreaterThanOrEqual(Int(versions.first?.filter(\.isNumber) ?? "") ?? 0, 37)
    }
}
