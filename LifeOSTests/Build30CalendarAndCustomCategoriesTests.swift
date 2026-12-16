import XCTest
@testable import LifeOS

final class Build30CalendarAndCustomCategoriesTests: XCTestCase {
    private let day = TestDates.make(2026, 12, 20)

    func testShiftDaysAreSavedOnceAndMarkedOnTheCalendar() throws {
        let store = LifeStore.empty(now: day)
        let model = CalendarViewModel(store: store, appState: AppState(), now: day)
        let otherDay = TestDates.make(2026, 12, 23)
        var draft = NewEventDraft(day: day)
        draft.selectScheduleKind(.dayOff)
        draft.additionalDates = Set([day, otherDay].map {
            LifeCalendar.calendar.dateComponents([.year, .month, .day], from: $0)
        })
        XCTAssertEqual(draft.daysToAdd, [day, otherDay].map(LifeCalendar.startOfDay))
        XCTAssertTrue(model.saveEvent(draft))
        XCTAssertTrue(model.saveEvent(draft))
        XCTAssertEqual(store.items.filter { $0.kind == .event }.count, 2)
        XCTAssertTrue(model.hasDayOff(on: otherDay))
        XCTAssertTrue(model.accessibilityLabel(for: otherDay).contains("休みあり"))
        XCTAssertEqual(model.dayMarkers(on: otherDay), [.eventColor(.mint)])
        let item = try XCTUnwrap(store.items(on: otherDay, scope: .mine).first)
        XCTAssertFalse(item.hasTime)
        model.startEditingEvent(item)
        var edited = try XCTUnwrap(model.eventEditSession?.draft)
        edited.eventColor = .amber
        XCTAssertTrue(model.saveEditedEvent(edited))
        XCTAssertEqual(model.dayMarkers(on: otherDay), [.eventColor(.amber)])
    }

    func testOptionalCalendarFieldsAreSharedOnlyForEvents() throws {
        var draft = NewEventDraft(day: day)
        draft.selectScheduleKind(.dayOff)
        let item = try XCTUnwrap(draft.makeItem())
        let fields = try XCTUnwrap(SharedItemPayload.createFields(for: item))
        XCTAssertEqual(fields["eventColor"], .string("mint"))
        XCTAssertEqual(fields["scheduleKind"], .string("dayOff"))
        let received = try XCTUnwrap(SharedItemPayload.item(documentID: item.id.uuidString, data: [
            "kind": "event", "title": "休み", "date": item.date, "eventColor": "mint", "scheduleKind": "dayOff"
        ]))
        XCTAssertEqual(received.eventColor, .mint)
        XCTAssertEqual(received.scheduleLabel, "休み")
        var reset = NewEventDraft(item: received)
        reset.eventColor = .automatic
        let updated = try XCTUnwrap(reset.applying(to: received))
        XCTAssertEqual(SharedItemPayload.updateFields(for: updated)?["eventColor"], .string("automatic"))
        var task = item
        task.kind = .todo
        XCTAssertNil(SharedItemPayload.createFields(for: task)?["eventColor"])
        XCTAssertNil(SharedItemPayload.updateFields(for: task)?["scheduleKind"])
    }

    func testCustomCategoryCanBeReusedAndRemovingItKeepsHistory() throws {
        let store = LifeStore.empty(now: day)
        let category = try store.addCustomExpenseCategory(name: " ペット ", parent: .dailyGoods).get()
        XCTAssertEqual(category.name, "ペット")
        XCTAssertThrowsError(try store.addCustomExpenseCategory(name: "ﾍﾟｯﾄ", parent: .dailyGoods).get())
        XCTAssertThrowsError(try store.addCustomExpenseCategory(name: "ペット\n用品", parent: .dailyGoods).get())

        let viewModel = MoneyViewModel(store: store, appState: AppState(), now: day)
        for title in ["フード", "おやつ"] {
            var draft = ExpenseDraft(newOn: day)
            draft.title = title
            draft.amountText = "500"
            draft.categoryChoice = .custom(category)
            XCTAssertTrue(viewModel.save(draft))
        }
        XCTAssertTrue(store.removeCustomExpenseCategory(category))
        XCTAssertTrue(viewModel.customExpenseCategories.isEmpty)
        XCTAssertEqual(store.expenses.map(\.categoryDisplayName), ["日用品 › ペット", "日用品 › ペット"])
        XCTAssertEqual(store.expenses.map(\.category), [.dailyGoods, .dailyGoods])
    }

    func testSharedExpenseCustomCategoryIsOptionalAndCanBeCleared() throws {
        var expense = Expense(title: "旅館", amount: 5000, category: .other, date: day, customCategoryName: "旅行")
        XCTAssertEqual(SharedExpensePayload.createFields(for: expense)?["customCategoryName"], .string("旅行"))
        let decoded = try XCTUnwrap(SharedExpensePayload.expense(documentID: expense.id.uuidString, data: [
            "title": "旅館", "amount": 5000, "category": "other", "date": day, "customCategoryName": "旅行"
        ]))
        XCTAssertEqual(decoded.categoryDisplayName, "その他 › 旅行")
        expense.customCategoryName = nil
        XCTAssertNil(SharedExpensePayload.createFields(for: expense)?["customCategoryName"])
        XCTAssertNil(SharedExpensePayload.updateFields(for: expense)?["customCategoryName"])
        XCTAssertEqual(SharedExpensePayload.updateFields(for: expense, clearingCustomCategory: true)?["customCategoryName"], .null)
    }

    func testBackupRoundTripKeepsEventMetadataAndCustomCategories() throws {
        let source = LifeStore.empty(now: day)
        _ = try source.addCustomExpenseCategory(name: "旅行", parent: .other).get()
        source.add([LifeItem(title: "休み", kind: .event, ownership: .personal, date: day, eventColor: .mint, scheduleKind: .dayOff)])
        source.add(Expense(title: "旅館", amount: 5000, category: .other, date: day, customCategoryName: "旅行"))
        let backup = source.makePersonalBackup(now: day)
        XCTAssertEqual(backup.formatVersion, 3)
        let restored = LifeStore.empty(now: day)
        let data = try PersonalBackupCoding.exportData(backup).get()
        let decoded = try PersonalBackupReader.parse(data).get()
        _ = try restored.restorePersonalBackup(decoded).get()
        XCTAssertEqual(restored.items.first?.eventColor, .mint)
        XCTAssertEqual(restored.items.first?.scheduleKind, .dayOff)
        XCTAssertEqual(restored.expenses.first?.customCategoryName, "旅行")
        XCTAssertEqual(restored.customExpenseCategories, source.customExpenseCategories)
        XCTAssertEqual(try restored.restorePersonalBackup(decoded).get().addedTotal, 0)
    }

    func testBuildNumberIsAtLeast30() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let project = try String(contentsOf: root.appendingPathComponent("LifeOS.xcodeproj/project.pbxproj"), encoding: .utf8)
        let versions = project.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("CURRENT_PROJECT_VERSION = ") }
        XCTAssertEqual(versions.count, 4)
        XCTAssertEqual(Set(versions).count, 1)
        let number = versions.first.flatMap {
            Int($0.replacingOccurrences(of: "CURRENT_PROJECT_VERSION = ", with: "").replacingOccurrences(of: ";", with: ""))
        }
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(number), 30)
    }
}
