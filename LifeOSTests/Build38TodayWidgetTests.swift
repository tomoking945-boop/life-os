import XCTest
@testable import LifeOS

final class Build38TodayWidgetTests: XCTestCase {
    private let now = TestDates.make(2027, 1, 8, 10, 0)

    func testWidgetUsesThePersonalTodayTotalsRegardlessOfAppScope() {
        let store = LifeStore.empty()
        let appState = AppState()
        appState.usageStyle = .shared
        let model = TodayViewModel(store: store, appState: appState, now: now)
        let personalShift = event(.work, title: "勤務先の名前", minutes: 525)
        let off = event(.dayOff, title: "個人的な休み")
        let doneChore = item(.chore, completed: true)
        let openChore = item(.chore)
        let droppedChore = item(.chore, dropped: true)
        let futureChore = item(.chore, date: LifeCalendar.calendar.date(byAdding: .day, value: 1, to: now))
        let sharedShift = event(.afterNight, title: "パートナーの勤務", minutes: 360, ownership: .shared)
        let sharedChore = item(.chore, ownership: .shared)
        store.add([personalShift, off, doneChore, openChore, droppedChore, futureChore, sharedShift, sharedChore])
        model.scope = .mine
        let mine = model.focusProgress
        XCTAssertEqual(model.todayShifts.map(\.id), [personalShift.id, off.id])

        for scope in ScopeFilter.allCases {
            model.scope = scope
            let snapshot = store.todayWidgetSnapshot(at: now)
            XCTAssertEqual(snapshot.shift, .init(kind: .work, startMinute: 525))
            XCTAssertEqual(snapshot.additionalShifts, 1)
            XCTAssertEqual(snapshot.focusRemaining, mine.total - mine.completed)
            XCTAssertEqual(snapshot.choresRemaining, 1)
        }
    }

    func testCompletedAndRepeatingChoreFollowToday() {
        let store = LifeStore.empty()
        var draft = ChoreDraft(now: now)
        draft.title = "洗濯"
        draft.frequency = .daily
        XCTAssertNil(store.saveChore(draft, now: now))
        XCTAssertEqual(store.todayWidgetSnapshot(at: now).choresRemaining, 1)

        store.toggleCompletion(of: draft.id, at: now)
        let completed = store.todayWidgetSnapshot(at: now)
        XCTAssertEqual(completed.focusRemaining, 0)
        XCTAssertEqual(completed.choresRemaining, 0)

        let tomorrow = LifeCalendar.calendar.date(byAdding: .day, value: 1, to: now)!
        let next = store.todayWidgetSnapshot(at: tomorrow)
        XCTAssertEqual(next.focusRemaining, 1)
        XCTAssertEqual(next.choresRemaining, 1)
        XCTAssertFalse(completed.isForToday(at: tomorrow, calendar: LifeCalendar.calendar))
    }

    func testShiftLabelsKeepAllDayAndWorkTimesDistinct() {
        for (source, expected) in [(CalendarScheduleKind.dayOff, TodayWidgetSnapshot.Shift.Kind.dayOff), (.afterNight, .afterNight)] {
            let store = LifeStore.empty()
            store.add([event(.regular, title: "予定", minutes: 360), event(source, title: "勤務の詳細")])
            XCTAssertEqual(store.todayWidgetSnapshot(at: now).shift, .init(kind: expected, startMinute: nil))
        }

        let store = LifeStore.empty()
        store.add([event(.regular, title: "通常の予定", minutes: 360)])
        let empty = store.todayWidgetSnapshot(at: now)
        XCTAssertNil(empty.shift)
        XCTAssertEqual(empty.additionalShifts, 0)
        XCTAssertEqual(empty.focusRemaining, 0)
        XCTAssertEqual(empty.choresRemaining, 0)
    }

    func testHandoffStoresOnlySummaryAndAvoidsUnchangedWrites() throws {
        let store = LifeStore.empty()
        let secret = "公開しない勤務先"
        store.add([event(.work, title: secret, minutes: 555), item(.chore)])
        let snapshot = store.todayWidgetSnapshot(at: now)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("today.json")

        XCTAssertTrue(try TodayWidgetHandoff.update(snapshot, at: file))
        XCTAssertEqual(TodayWidgetHandoff.read(from: file), snapshot)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["dayStart", "shift", "additionalShifts", "focusRemaining", "choresRemaining"])
        let shift = try XCTUnwrap(json["shift"] as? [String: Any])
        XCTAssertEqual(Set(shift.keys), ["kind", "startMinute"])
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains(secret))
        XCTAssertFalse(try TodayWidgetHandoff.update(snapshot, at: file))

        try Data("invalid".utf8).write(to: file)
        XCTAssertNil(TodayWidgetHandoff.read(from: file))
        XCTAssertTrue(try TodayWidgetHandoff.update(snapshot, at: file))
        XCTAssertTrue(try TodayWidgetHandoff.update(nil, at: file))
        XCTAssertNil(TodayWidgetHandoff.read(from: file))
        XCTAssertFalse(try TodayWidgetHandoff.update(nil, at: file))
    }

    func testSnapshotExpiresPreciselyAtLocalMidnight() throws {
        let calendar = LifeCalendar.calendar
        let snapshot = LifeStore.empty().todayWidgetSnapshot(at: now)
        let end = try XCTUnwrap(calendar.dateInterval(of: .day, for: now)?.end)
        XCTAssertTrue(snapshot.isForToday(at: now, calendar: calendar))
        XCTAssertTrue(snapshot.isForToday(at: end.addingTimeInterval(-1), calendar: calendar))
        XCTAssertFalse(snapshot.isForToday(at: end, calendar: calendar))
    }

    func testWidgetURLRoutesOnlyToToday() throws {
        let appState = AppState()
        appState.selectedTab = .money
        appState.isQuickAddPresented = true
        for input in ["com.tomoking945boop.lifeos://invite?token=demo",
                      "https://kurashi-os-production.web.app/invite?token=demo",
                      "com.tomoking945boop.lifeos://today/other"] {
            XCTAssertFalse(appState.openTodayFromWidget(try XCTUnwrap(URL(string: input))))
            XCTAssertEqual(appState.selectedTab, .money)
            XCTAssertTrue(appState.isQuickAddPresented)
        }
        XCTAssertTrue(appState.openTodayFromWidget(TodayWidgetHandoff.todayURL))
        XCTAssertEqual(appState.selectedTab, .today)
        XCTAssertFalse(appState.isQuickAddPresented)
    }

    func testAppContainsWidgetWithMatchingVersionAndBuild() throws {
        let app = Bundle.main
        let folder = try XCTUnwrap(app.builtInPlugInsURL)
        let widget = try XCTUnwrap(Bundle(url: folder.appendingPathComponent("TodayWidget.appex")))
        let extensionInfo = try XCTUnwrap(widget.infoDictionary?["NSExtension"] as? [String: Any])
        XCTAssertEqual(extensionInfo["NSExtensionPointIdentifier"] as? String, "com.apple.widgetkit-extension")
        XCTAssertEqual(widget.infoDictionary?["CFBundleVersion"] as? String, app.infoDictionary?["CFBundleVersion"] as? String)
        XCTAssertEqual(widget.infoDictionary?["CFBundleShortVersionString"] as? String,
                       app.infoDictionary?["CFBundleShortVersionString"] as? String)
        XCTAssertGreaterThanOrEqual(Int(widget.infoDictionary?["CFBundleVersion"] as? String ?? "") ?? 0, 38)
    }

    private func item(_ kind: LifeItemKind, completed: Bool = false, dropped: Bool = false,
                      date: Date? = nil, ownership: Ownership = .personal) -> LifeItem {
        LifeItem(title: "テスト", kind: kind, ownership: ownership, date: date ?? now,
                 isCompleted: completed, droppedAt: dropped ? now : nil)
    }

    private func event(_ kind: CalendarScheduleKind, title: String, minutes: Int? = nil,
                       ownership: Ownership = .personal) -> LifeItem {
        let date = minutes.map { LifeCalendar.startOfDay(now).addingTimeInterval(Double($0 * 60)) } ?? now
        return LifeItem(title: title, kind: .event, ownership: ownership, date: date,
                        hasTime: minutes != nil, scheduleKind: kind)
    }
}
