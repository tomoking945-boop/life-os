import XCTest
@testable import LifeOS

final class Build33MonthlyShiftEntryTests: XCTestCase {
    private let first = TestDates.make(2027, 1, 1)
    private let next = TestDates.make(2027, 1, 2)
    private let last = TestDates.make(2027, 1, 31)

    func testDraftAllowsOneKindPerDayAndStaysInItsMonth() {
        var draft = MonthlyShiftDraft(month: next)
        draft.assign(.work, to: first)
        draft.assign(.afterNight, to: LifeCalendar.date(on: first, hour: 19, minute: 0))
        draft.assign(.dayOff, to: last)
        draft.assign(.work, to: next)
        draft.assign(nil, to: next)
        draft.assign(.work, to: TestDates.make(2027, 2, 1))
        draft.assign(.regular, to: next)

        XCTAssertEqual(draft.month, first)
        XCTAssertEqual(draft.entries.map(\.day), [first, last])
        XCTAssertEqual(draft.entries.map(\.kind), [.afterNight, .dayOff])
        XCTAssertEqual(draft.destination, .personal)
    }

    func testPreviewDoesNotSaveAndPersonalBatchCreatesSearchableEvents() throws {
        let store = LifeStore.empty(now: first)
        let model = calendar(store: store)
        let draft = mixedDraft()
        XCTAssertEqual(model.dayCells(in: first).compactMap(\.date).count, 31)
        XCTAssertEqual(model.monthlyShiftPreview(for: draft).count, 3)
        XCTAssertTrue(store.visibleItems.isEmpty)

        let receipt = try model.saveMonthlyShifts(draft)

        XCTAssertEqual(receipt.entries.map { receipt.status(for: $0) }, [.personal, .personal, .personal])
        XCTAssertEqual(store.items.map(\.scheduleKind), [.work, .afterNight, .dayOff])
        XCTAssertEqual(store.items.map(\.eventColor), [.blue, .violet, .mint])
        XCTAssertTrue(store.items.allSatisfy { $0.kind == .event && !$0.hasTime && $0.ownership == .personal })
        XCTAssertEqual(model.searchEvents(matching: "夜勤", now: first).upcoming.map(\.displayDate), [next])
        XCTAssertTrue(model.hasDayOff(on: last))
        XCTAssertEqual(model.selectedDate, first)
    }

    func testRepeatSkipsYourExistingShiftEvenAfterEditingTitleAndTime() throws {
        let store = LifeStore.empty(now: first)
        let model = calendar(store: store)
        let draft = mixedDraft()
        _ = try model.saveMonthlyShifts(draft)
        let event = try XCTUnwrap(store.items.first)
        var edited = event
        edited.title = "中央病棟"
        edited.date = LifeCalendar.date(on: first, hour: 16, minute: 0)
        edited.hasTime = true
        XCTAssertEqual(store.saveEvent(edited, destination: .personal), .saved)

        let receipt = try model.saveMonthlyShifts(draft)

        XCTAssertEqual(receipt.entries.map { receipt.status(for: $0) }, [.alreadyRegistered, .alreadyRegistered, .alreadyRegistered])
        XCTAssertEqual(store.items.count, 3)
        XCTAssertEqual(store.items.first?.title, "中央病棟")
        XCTAssertEqual(store.items.first?.date, edited.date)
    }

    func testEmptyAndUnavailableSharingDoNotCreatePersonalEvents() {
        let store = LifeStore.empty(now: first)
        let model = calendar(store: store)
        let empty = MonthlyShiftDraft(month: first)
        XCTAssertThrowsError(try model.saveMonthlyShifts(empty)) {
            XCTAssertEqual($0 as? MonthlyShiftSaveError, .empty)
        }
        var draft = mixedDraft()
        draft.destination = .household
        XCTAssertThrowsError(try model.saveMonthlyShifts(draft)) {
            XCTAssertEqual($0 as? MonthlyShiftSaveError, .unavailable)
        }
        XCTAssertTrue(store.visibleItems.isEmpty)
        XCTAssertNil(model.latestMonthlyShiftReceipt)
    }

    func testPendingSharedShiftsAreNotDuplicatedAndReachThePartner() throws {
        let server = FakeSharedServer()
        server.enabledKinds.insert("event")
        let firstStore = LifeStore.empty(now: first)
        let secondStore = LifeStore.empty(now: first)
        let firstBackend = FakeSharedItemsBackend(server: server, uid: "owner")
        let secondBackend = FakeSharedItemsBackend(server: server, uid: "partner")
        let firstService = attach(firstBackend, to: firstStore)
        let secondService = attach(secondBackend, to: secondStore)
        let model = calendar(store: firstStore)
        var draft = mixedDraft()
        draft.destination = .household

        // 同日・同区分のパートナーの予定は、自分の登録済みとして数えない。
        _ = try calendar(store: secondStore).saveMonthlyShifts(draft)
        XCTAssertEqual(server.count, 3)

        firstBackend.isOnline = false
        let receipt = try model.saveMonthlyShifts(draft)
        XCTAssertTrue(receipt.hasPendingDays)
        XCTAssertEqual(firstBackend.sentCreates.count, 3)
        XCTAssertTrue(model.monthlyShiftPreview(for: draft).allSatisfy(\.isAlreadyRegistered))

        firstBackend.goOnline()

        XCTAssertFalse(receipt.hasPendingDays)
        XCTAssertEqual(receipt.entries.map { receipt.status(for: $0) }, [.shared, .shared, .shared])
        XCTAssertEqual(server.count, 6)
        let partnerReceived = secondStore.householdItems.filter { secondStore.registrant(of: $0) == .partner }
        XCTAssertEqual(partnerReceived.map(\.scheduleKind), [.work, .afterNight, .dayOff])
        XCTAssertTrue(firstStore.items.isEmpty)
        withExtendedLifetime((firstService, secondService)) {}
    }

    func testSharingFailureIsReportedByDayAndDoesNotSavePrivately() throws {
        let server = FakeSharedServer()
        server.enabledKinds.insert("event")
        let store = LifeStore.empty(now: first)
        let backend = FakeSharedItemsBackend(server: server, uid: "owner")
        let service = attach(backend, to: store)
        let model = calendar(store: store)
        var draft = mixedDraft()
        draft.destination = .household

        backend.isOnline = false
        let receipt = try model.saveMonthlyShifts(draft)
        server.deniesEverything = true
        backend.goOnline()

        XCTAssertTrue(receipt.hasFailedDays)
        XCTAssertEqual(receipt.entries.map { receipt.status(for: $0) }, [.shareFailed, .shareFailed, .shareFailed])
        XCTAssertTrue(store.items.isEmpty)
        XCTAssertTrue(store.householdItems.isEmpty)
        XCTAssertEqual(server.count, 0)
        XCTAssertTrue(service.notice?.contains("共有できませんでした") == true)

        server.deniesEverything = false
        let retried = try model.saveMonthlyShifts(draft)
        XCTAssertEqual(retried.entries.map { retried.status(for: $0) }, [.shared, .shared, .shared])
        XCTAssertEqual(server.count, 3)
    }

    func testBuildNumberIsUniformAndAtLeast33() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let project = try String(contentsOf: root.appendingPathComponent("LifeOS.xcodeproj/project.pbxproj"), encoding: .utf8)
        let versions = project.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("CURRENT_PROJECT_VERSION = ") }
        XCTAssertEqual(versions.count, 4)
        XCTAssertEqual(Set(versions).count, 1)
        let version = versions.first?.split(separator: " ").last?.dropLast()
        XCTAssertGreaterThanOrEqual(Int(version ?? "") ?? 0, 33)
    }

    private func mixedDraft() -> MonthlyShiftDraft {
        var draft = MonthlyShiftDraft(month: first)
        draft.assign(.work, to: first)
        draft.assign(.afterNight, to: next)
        draft.assign(.dayOff, to: last)
        return draft
    }

    private func calendar(store: LifeStore) -> CalendarViewModel {
        let state = AppState()
        state.usageStyle = .shared
        return CalendarViewModel(store: store, appState: state, now: first)
    }

    private func attach(_ backend: FakeSharedItemsBackend, to store: LifeStore) -> SharedItemsService {
        let service = SharedItemsService(backend: backend)
        service.attach(store)
        service.updateSignIn(true)
        service.apply(household: HouseholdSummary(name: "わが家", sharedKinds: [.event], isOwner: true,
            members: [HouseholdMember(role: .owner, isSelf: true), HouseholdMember(role: .member, isSelf: false)],
            groupID: "build33-test"))
        return service
    }
}
