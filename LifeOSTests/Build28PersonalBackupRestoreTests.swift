import XCTest
@testable import LifeOS

// Build 28（2026-12-07）：個人データのバックアップ・復元。docs/BUILD_28_PERSONAL_BACKUP_RESTORE.md
// すべてテスト用のデータ（本物の利用者のデータ・Firestore・ネットワークは使わない）。
// 端末の保存は一時フォルダ（LocalStorage.directoryOverride）だけを使う。

private let build28Now = TestDates.make(2026, 12, 7, 12, 30)
private let nov2026 = BudgetMonth(year: 2026, month: 11)!
private let dec2026 = BudgetMonth(year: 2026, month: 12)!

private func build28Source(_ path: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    guard let text = try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) else {
        throw XCTSkip("ソースを読めない環境のため、確認を省きます")
    }
    return text
}

/// コメント（// と ///）の行を除いたソース
private func build28CodeOnly(_ source: String) -> String {
    source.components(separatedBy: .newlines)
        .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        .joined(separator: "\n")
}

private func emptyStore() -> LifeStore {
    LifeStore(items: [], expenses: [], lists: [], inbox: [], memories: [], frequentPurchases: [], habits: [])
}

private func item(_ title: String, _ kind: LifeItemKind = .todo, ownership: Ownership = .personal, id: UUID = UUID()) -> LifeItem {
    LifeItem(id: id, title: title, kind: kind, ownership: ownership, date: TestDates.make(2026, 12, 3, 9, 0), hasTime: kind == .event,
             assignee: ownership == .personal ? .me : nil, softTime: kind == .shopping ? .onTheWayHome : nil)
}

private func spend(_ amount: Int, title: String = "テストの八百屋", on date: Date = TestDates.make(2026, 11, 3), id: UUID = UUID()) -> Expense {
    Expense(id: id, title: title, amount: amount, category: .food, date: date)
}

private func template(_ title: String = "テストの家賃", id: UUID = UUID(), ownership: Ownership = .personal) -> RecurringExpenseTemplate {
    RecurringExpenseTemplate(id: id, title: title, expectedAmount: 85_000, category: .other, dueDay: 27, startMonthKey: "2026-10",
                             isActive: true, ownership: ownership)
}

/// テスト用の「自分だけ」の記録をひととおり持つ端末
private func filledStore() -> (store: LifeStore, expense: Expense, rent: RecurringExpenseTemplate) {
    let store = emptyStore()
    store.add([item("テストの歯医者", .event), item("テストの書類を出す", .todo), item("テストの牛乳", .shopping)])
    let expense = spend(698)
    store.addExpense(expense, destination: .personal, lineItems: [
        ExpenseLineItem(name: "テストの牛乳", quantity: 2, unitPrice: 99, amount: 198),
        ExpenseLineItem(name: "テストのティッシュ", amount: 500)
    ])
    store.setMonthlyBudget(MonthlyBudgetPlan(totalAmount: 50_000, categoryAmounts: [.food: 20_000]), for: nov2026, scope: .personal)
    let rent = template()
    XCTAssertNil(store.saveRecurringTemplate(rent))
    XCTAssertNil(store.addRecurringExpense(spend(85_000, title: "テストの家賃", on: TestDates.make(2026, 11, 27)), templateID: rent.id, month: nov2026))
    XCTAssertNil(store.skipRecurring(templateID: rent.id, month: dec2026))
    return (store, expense, rent)
}

private func encode(_ backup: PersonalBackup) throws -> Data {
    try PersonalBackupCoding.encode(backup)
}

private func json(_ data: Data) throws -> [String: Any] {
    try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func parse(_ object: [String: Any]) throws -> Result<PersonalBackup, PersonalBackupError> {
    PersonalBackupReader.parse(try JSONSerialization.data(withJSONObject: object))
}

private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Build28-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

/// 端末の「自分だけ」の記録の要約（変わっていないことを比べる）
private struct PersonalState: Equatable {
    let items: [LifeItem]
    let expenses: [Expense]
    let lineItems: [Expense.ID: [ExpenseLineItem]]
    let budgets: [String: MonthlyBudgetPlan]
    let templates: [RecurringExpenseTemplate]
    let occurrences: [String: RecurringOccurrence]

    init(_ store: LifeStore) {
        items = store.items
        expenses = store.expenses
        lineItems = store.expenseLineItems
        budgets = store.personalMonthlyBudgets
        templates = store.personalRecurringTemplates
        occurrences = store.personalRecurringOccurrences
    }
}

// MARK: - 1. バックアップの形（入るもの・入らないもの）

final class Build28BackupFormatTests: XCTestCase {
    /// アプリの識別子・形式の版・作成日時。決まった項目だけ（life-store.json の写しではない）
    func testHeaderAndAllowedFieldsOnly() throws {
        let (store, _, _) = filledStore()
        let data = try encode(store.makePersonalBackup(now: build28Now))
        let object = try json(data)
        XCTAssertEqual(Set(object.keys), ["app", "kind", "formatVersion", "createdAt", "items", "expenses", "lineItems",
                                          "monthlyBudgets", "recurringTemplates", "recurringOccurrences"])
        XCTAssertEqual(object["app"] as? String, "kurashi-os")
        XCTAssertEqual(object["kind"] as? String, "personal-backup")
        XCTAssertEqual(object["formatVersion"] as? Int, 1)
        XCTAssertEqual(object["createdAt"] as? String, PersonalBackupCoding.encoder().dateEncodingStrategyTest(build28Now))
        let allowed: [String: Set<String>] = [
            "items": ["id", "title", "kind", "date", "hasTime", "assignee", "isCompleted", "deferredTo", "droppedAt", "softTime"],
            "expenses": ["id", "title", "amount", "category", "date"],
            "lineItems": ["id", "expenseID", "name", "quantity", "unitPrice", "amount", "sortOrder"],
            "monthlyBudgets": ["month", "totalAmount", "categoryAmounts"],
            "recurringTemplates": ["id", "title", "expectedAmount", "category", "dueDay", "startMonthKey", "isActive"],
            "recurringOccurrences": ["templateID", "monthKey", "status", "expenseID"]
        ]
        for (key, fields) in allowed {
            let records = try XCTUnwrap(object[key] as? [[String: Any]], key)
            XCTAssertFalse(records.isEmpty, key)
            for record in records {
                XCTAssertTrue(Set(record.keys).isSubset(of: fields), "\(key)：\(Set(record.keys).subtracting(fields))")
            }
        }
        // life-store.json の項目・共有の情報は入れない
        let text = try XCTUnwrap(String(data: data, encoding: .utf8))
        for word in ["memoryID", "ownership", "inbox", "memories", "habits", "warrant", "lists", "budget\"", "personalConversionIDs",
                     "uid", "UID", "email", "groupID", "token", "createdBy", "registrant", "device"] {
            XCTAssertFalse(text.contains(word), word)
        }
        XCTAssertEqual(PersonalBackup.fileName(for: build28Now), "kurashi-os-backup-2026-12-07.json", "ファイル名に個人名を入れない")
    }

    /// 入れないもの：共有の項目・以前の保存データの「共有」・送信待ち・切り替えの途中・家事／支払い／習慣・メモ・Inbox・リスト・共有の家計簿
    func testExcludesSharedPendingAndOtherData() throws {
        let store = LifeStore() // 見本（Mock）のメモ・Inbox・習慣・リストなどを持つ
        store.expenses = []
        let oldShared = item("テストの以前の共有の項目", .todo, ownership: .shared)
        let chore = item("テストの家事", .chore)
        let payment = item("テストの支払い", .payment)
        let habit = item("テストの習慣の項目", .habit)
        let personal = item("テストの自分の予定", .event)
        store.items = [oldShared, chore, payment, habit, personal]
        // わが家で共有の項目（Firestore から届いたもの）
        let household = item("テストのわが家の買い物", .shopping, ownership: .shared)
        store.applyHouseholdSnapshot([SharedItemSnapshot(item: household, isConfirmed: true)])
        // わが家で共有の支出・定期支出
        let backend = FakeSharedExpensesBackend()
        let service = SharedExpensesService(backend: backend)
        service.attach(store)
        service.apply(household: HouseholdSummary(
            name: "テストのわが家", sharedKinds: [.todo, .shopping, .money], isOwner: true,
            members: [HouseholdMember(role: .owner, isSelf: true), HouseholdMember(role: .member, isSelf: false)], groupID: "group-build28-secret"
        ), isSignedIn: true)
        let sharedExpense = Expense(title: "テストのわが家の支出", amount: 5000, category: .food, date: TestDates.make(2026, 11, 5), ownership: .shared)
        backend.emit([sharedExpense])
        store.applySharedRecurringTemplates([template("テストのわが家の定期支出", ownership: .shared)])
        let backup = store.makePersonalBackup(now: build28Now)
        XCTAssertEqual(backup.items.map(\.title), ["テストの自分の予定"])
        XCTAssertTrue(backup.expenses.isEmpty, "共有の支出は入れない")
        XCTAssertFalse(store.householdExpenses.isEmpty)
        XCTAssertTrue(backup.recurringTemplates.isEmpty)
        let text = try XCTUnwrap(String(data: try encode(backup), encoding: .utf8))
        var excluded = store.memories.map(\.title) + store.inbox.map(\.text) + store.habits.map(\.title) + store.lists.map(\.title)
        excluded += ["テストの以前の共有の項目", "テストの家事", "テストの支払い", "テストの習慣の項目", "テストのわが家の買い物",
                     "テストのわが家の支出", "テストのわが家の定期支出", "テストのわが家", "group-build28-secret"]
        for word in excluded where !word.isEmpty {
            XCTAssertFalse(text.contains(word), word)
        }
    }

    /// 送信待ち・切り替えの途中の記録は入れない（共有へ変えている途中の支出・「自分だけ」へ変えている途中の予定）
    func testExcludesInFlightConversions() throws {
        let directory = try temporaryFolder()
        LocalStorage.directoryOverride = directory
        defer {
            LocalStorage.directoryOverride = nil
            try? FileManager.default.removeItem(at: directory)
        }
        // 「自分だけ」へ変えている途中の予定（life-store.json に UUID が残っている状態）
        let converting = item("テストの切り替え途中の予定", .event)
        let first = LifeStore.persistent(startEmptyIfNoSavedData: true)
        first.add([converting, item("テストの確定済みの予定", .event)])
        let url = directory.appendingPathComponent(LifeStore.fileName)
        var saved = try json(try Data(contentsOf: url))
        saved["personalConversionIDs"] = [converting.id.uuidString]
        try JSONSerialization.data(withJSONObject: saved).write(to: url)
        let store = LifeStore.persistent(startEmptyIfNoSavedData: true)
        XCTAssertTrue(store.pendingPersonalConversions.contains(converting.id))
        // 共有へ変えている途中の支出（端末にも共有にも同じ ID がある）
        let expense = spend(1200, title: "テストの共有へ変える途中の支出")
        store.addExpense(expense, destination: .personal)
        let backend = FakeSharedExpensesBackend()
        let service = SharedExpensesService(backend: backend)
        service.attach(store)
        service.apply(household: HouseholdSummary(
            name: "わが家", sharedKinds: [.money], isOwner: true,
            members: [HouseholdMember(role: .owner, isSelf: true)], groupID: "group-build28"
        ), isSignedIn: true)
        var shared = expense
        shared.ownership = .shared
        backend.emit([shared])
        let backup = store.makePersonalBackup(now: build28Now)
        XCTAssertEqual(backup.items.map(\.title), ["テストの確定済みの予定"])
        XCTAssertTrue(backup.expenses.isEmpty)
    }
}

/// 日時の書き方（テストで同じ文字を作る）
private extension JSONEncoder {
    func dateEncodingStrategyTest(_ date: Date) -> String? {
        guard let data = try? encode([date]), let text = String(data: data, encoding: .utf8) else { return nil }
        return text.trimmingCharacters(in: CharacterSet(charactersIn: "[]\" \n"))
    }
}

// MARK: - 2. 保存と復元

final class Build28RestoreTests: XCTestCase {
    /// 正常な保存と復元：空の端末へ、自分だけの記録がそのまま戻る
    func testSaveAndRestoreRoundTrip() throws {
        let (source, expense, rent) = filledStore()
        let data = try encode(source.makePersonalBackup(now: build28Now))
        let backup = try PersonalBackupReader.parse(data).get()
        XCTAssertEqual(backup.createdAt, build28Now)
        let target = emptyStore()
        let plan = try target.restorePersonalBackup(backup).get()
        XCTAssertEqual(plan.count(.events).added, 1)
        XCTAssertEqual(plan.count(.todos).added, 1)
        XCTAssertEqual(plan.count(.shopping).added, 1)
        XCTAssertEqual(plan.count(.expenses).added, 2)
        XCTAssertEqual(plan.count(.lineItems).added, 2)
        XCTAssertEqual(plan.count(.monthlyBudgets).added, 1)
        XCTAssertEqual(plan.count(.recurringTemplates).added, 1)
        XCTAssertEqual(plan.count(.recurringOccurrences).added, 2)
        XCTAssertEqual(Set(target.items), Set(source.items))
        XCTAssertEqual(Set(target.expenses), Set(source.expenses))
        XCTAssertEqual(target.lineItems(for: expense.id), source.lineItems(for: expense.id))
        XCTAssertEqual(target.personalMonthlyBudgets, source.personalMonthlyBudgets)
        XCTAssertEqual(target.personalRecurringTemplates, [rent])
        XCTAssertEqual(target.personalRecurringOccurrences, source.personalRecurringOccurrences)
        XCTAssertTrue(target.items.allSatisfy { $0.ownership == .personal })
        XCTAssertTrue(target.expenses.allSatisfy { $0.ownership == .personal })
    }

    /// 既存の記録を残して足りない分だけ足す（同じ ID・同じ月の予算は端末の内容を残す）
    func testRestoreKeepsExistingRecords() throws {
        let (source, expense, _) = filledStore()
        let backup = try PersonalBackupReader.parse(try encode(source.makePersonalBackup(now: build28Now))).get()
        let target = emptyStore()
        var kept = source.items[0]
        kept.title = "テストの端末で直した名前"
        target.add([kept])
        target.addExpense(Expense(id: expense.id, title: "テストの端末の支出", amount: 1, category: .other, date: TestDates.make(2026, 11, 3)), destination: .personal)
        target.setMonthlyBudget(MonthlyBudgetPlan(totalAmount: 99_000), for: nov2026, scope: .personal)
        let plan = try target.restorePersonalBackup(backup).get()
        XCTAssertEqual(target.items.first { $0.id == kept.id }?.title, "テストの端末で直した名前", "端末の内容を残す")
        XCTAssertEqual(target.items.filter { $0.id == kept.id }.count, 1)
        XCTAssertEqual(target.expenses.first { $0.id == expense.id }?.amount, 1)
        XCTAssertEqual(target.monthlyBudget(for: nov2026, scope: .personal)?.totalAmount, 99_000)
        XCTAssertEqual(plan.existingTotal, 1 + 1 + 2 + 1, "予定1・支出1・その明細2・予算1")
        XCTAssertEqual(target.items.count, 3)
    }

    /// 同じファイルの2回目は追加0件
    func testSecondImportAddsNothing() throws {
        let (source, _, _) = filledStore()
        let data = try encode(source.makePersonalBackup(now: build28Now))
        let target = emptyStore()
        _ = try target.restorePersonalBackup(PersonalBackupReader.parse(data).get()).get()
        let before = PersonalState(target)
        let second = try target.restorePersonalBackup(PersonalBackupReader.parse(data).get()).get()
        XCTAssertEqual(second.addedTotal, 0)
        XCTAssertEqual(second.existingTotal, 3 + 2 + 2 + 1 + 1 + 2)
        XCTAssertEqual(PersonalState(target), before, "増えない")
        // 画面からも
        let viewModel = BackupRestoreViewModel(store: target, now: { build28Now })
        viewModel.importData(data)
        XCTAssertEqual(viewModel.preview?.plan.addedTotal, 0)
        XCTAssertTrue(viewModel.confirmRestore())
        XCTAssertEqual(viewModel.message, "追加する記録はありませんでした（すべて端末にあります）。")
        XCTAssertEqual(PersonalState(target), before)
    }

    /// すでにある支出には古い明細を差し込まない。どの支出の明細か分からないものは足さない（理由と件数）
    func testLineItemParentsAreRespected() throws {
        let (source, expense, _) = filledStore()
        var backup = source.makePersonalBackup(now: build28Now)
        backup.lineItems.append(PersonalBackup.LineItemRecord(id: UUID(), expenseID: UUID(), name: "テストの迷子の明細", quantity: nil,
                                                              unitPrice: nil, amount: 10, sortOrder: 0))
        let target = emptyStore()
        target.addExpense(expense, destination: .personal, lineItems: [ExpenseLineItem(name: "テストの端末の明細", amount: 698)])
        let plan = try target.restorePersonalBackup(backup).get()
        XCTAssertEqual(target.lineItems(for: expense.id).map(\.name), ["テストの端末の明細"], "既存の支出に古い明細を差し込まない")
        XCTAssertEqual(plan.count(.lineItems).existing, 2)
        XCTAssertEqual(plan.count(.lineItems).skipped, 1)
        XCTAssertEqual(plan.skipReasons[.lineItemWithoutExpense], 1)
        XCTAssertFalse(target.expenseLineItems.values.flatMap { $0 }.contains { $0.name == "テストの迷子の明細" })
    }

    /// 定期支出：端末に同じ月の実績があれば端末を残し、バックアップのその月の支出も足さない（二重に数えない）
    func testRecurringSameMonthIsNotCountedTwice() throws {
        let (source, _, rent) = filledStore()
        let backup = try PersonalBackupReader.parse(try encode(source.makePersonalBackup(now: build28Now))).get()
        // 端末：同じ定期支出を持ち、11月分を別の支出で「追加済み」にしてある
        let target = emptyStore()
        XCTAssertNil(target.saveRecurringTemplate(rent))
        XCTAssertNil(target.addRecurringExpense(spend(86_000, title: "テストの端末の家賃", on: TestDates.make(2026, 11, 26)), templateID: rent.id, month: nov2026))
        let plan = try target.restorePersonalBackup(backup).get()
        XCTAssertEqual(plan.count(.recurringTemplates).existing, 1)
        XCTAssertEqual(plan.count(.recurringOccurrences).existing, 1, "11月は端末を残す")
        XCTAssertEqual(plan.count(.recurringOccurrences).added, 1, "12月（今月は追加しない）は足す")
        XCTAssertEqual(plan.skipReasons[.expenseOfDuplicateRecurringMonth], 1)
        let rentExpenses = target.expenses.filter { $0.title.contains("家賃") && BudgetMonth(date: $0.date) == nov2026 }
        XCTAssertEqual(rentExpenses.map(\.title), ["テストの端末の家賃"], "11月の家賃は1件だけ")
        XCTAssertEqual(target.personalRecurringOccurrences[RecurringOccurrence.id(templateID: rent.id, monthKey: "2026-12")]?.status, .skipped)
    }

    /// どの定期支出の実績か分からないもの・共有の定期支出と同じ ID のものは、ひも付けず足さない
    func testRecurringParentsAreRespected() throws {
        let (source, _, rent) = filledStore()
        var backup = source.makePersonalBackup(now: build28Now)
        let unknownTemplate = UUID()
        backup.recurringOccurrences.append(PersonalBackup.RecurringOccurrenceRecord(templateID: unknownTemplate, monthKey: "2026-09", status: "skipped", expenseID: nil))
        // 共有の定期支出に同じ ID がある端末
        let target = emptyStore()
        target.applySharedRecurringTemplates([template("テストのわが家の家賃", id: rent.id, ownership: .shared)])
        let plan = try target.restorePersonalBackup(backup).get()
        XCTAssertEqual(plan.skipReasons[.occurrenceWithoutTemplate], 1)
        XCTAssertEqual(plan.skipReasons[.occurrenceOfSharedTemplate], 2)
        XCTAssertTrue(target.personalRecurringTemplates.isEmpty, "共有と同じ ID の設定は足さない")
        XCTAssertTrue(target.personalRecurringOccurrences.isEmpty)
        XCTAssertEqual(target.householdRecurringTemplates.map(\.title), ["テストのわが家の家賃"], "共有は変えない")
    }

    /// 自分と共有の分離：共有の記録がある端末に戻しても、足すのは「自分だけ」。共有には何も頼まない
    func testPersonalAndSharedStaySeparate() throws {
        let (source, _, _) = filledStore()
        let backup = try PersonalBackupReader.parse(try encode(source.makePersonalBackup(now: build28Now))).get()
        let target = emptyStore()
        let backend = FakeSharedExpensesBackend()
        let service = SharedExpensesService(backend: backend)
        service.attach(target)
        service.apply(household: HouseholdSummary(
            name: "わが家", sharedKinds: [.todo, .shopping, .money], isOwner: true,
            members: [HouseholdMember(role: .owner, isSelf: true), HouseholdMember(role: .member, isSelf: false)], groupID: "group-build28"
        ), isSignedIn: true)
        let shared = Expense(title: "テストのわが家の支出", amount: 5000, category: .food, date: TestDates.make(2026, 11, 5), ownership: .shared)
        backend.emit([shared])
        let household = item("テストのわが家の買い物", .shopping, ownership: .shared)
        target.applyHouseholdSnapshot([SharedItemSnapshot(item: household, isConfirmed: true)])
        var notified = 0
        let observation = target.observeItems { _ in notified += 1 }
        defer { observation.cancel() }
        notified = 0
        _ = try target.restorePersonalBackup(backup).get()
        XCTAssertEqual(target.householdExpenses.map(\.id), [shared.id], "共有の支出は変えない")
        XCTAssertEqual(target.householdItems.map(\.id), [household.id])
        XCTAssertTrue(target.items.allSatisfy { $0.ownership == .personal })
        XCTAssertFalse(target.items.contains { $0.id == household.id })
        XCTAssertEqual(backend.writeCount, 0, "共有には何も送らない")
        XCTAssertEqual(target.pendingHouseholdCreateCount, 0)
        XCTAssertEqual(target.pendingSharedExpenseCreateCount, 0)
        XCTAssertEqual(notified, 1, "項目の変更の知らせは1回だけ")
    }
}

// MARK: - 3. 読めないファイル・やめたとき・保存できないとき（端末は変わらない）

final class Build28FailureTests: XCTestCase {
    /// 無関係なファイル・壊れたファイル・空のファイル
    func testUnrelatedAndCorruptedFiles() throws {
        XCTAssertEqual(PersonalBackupReader.parse(Data()).failure, .corrupted)
        XCTAssertEqual(PersonalBackupReader.parse(Data("これは JSON ではない".utf8)).failure, .corrupted)
        XCTAssertEqual(PersonalBackupReader.parse(Data("{\"app\": \"kurashi-os\", \"kind\": \"personal-backup\", \"formatVersion\": 1,".utf8)).failure, .corrupted, "途中で切れた")
        XCTAssertEqual(PersonalBackupReader.parse(Data("[1, 2, 3]".utf8)).failure, .unrelatedFile)
        XCTAssertEqual(PersonalBackupReader.parse(Data("{\"name\": \"別のアプリ\"}".utf8)).failure, .unrelatedFile)
        XCTAssertEqual(try parse(["app": "kurashi-os", "kind": "csv", "formatVersion": 1]).failure, .unrelatedFile)
        // 必要な項目が無い
        XCTAssertEqual(try parse(["app": "kurashi-os", "kind": "personal-backup", "formatVersion": 1]).failure, .corrupted)
        // Build 27 の CSV を選んだとき
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV([spend(100)], in: ExpenseCSVScope(month: nov2026, scope: .all, category: nil, showsScope: true), lineItems: { _ in [] }))
        XCTAssertEqual(PersonalBackupReader.parse(ExpenseCSVExporter.data(csv)).failure, .corrupted)
        // 理由は日本語で、端末のデータは変わらないと伝える
        for error in [PersonalBackupError.corrupted, .unrelatedFile, .tooLarge, .unreadable, .saveFailed, .invalidValue("支出の金額")] {
            XCTAssertTrue(error.message.contains("端末のデータは変わっていません"), error.message)
        }
    }

    /// 対応していない形式の版
    func testUnsupportedVersion() throws {
        let (store, _, _) = filledStore()
        var object = try json(try encode(store.makePersonalBackup(now: build28Now)))
        // 2026-12-08 Build 29：版 2（用途つき）を読めるようにしたため、対応していない新しい版の例を 2 から 3 に変えた
        object["formatVersion"] = 3
        XCTAssertEqual(try parse(object).failure, .unsupportedVersion(3))
        XCTAssertTrue(PersonalBackupError.unsupportedVersion(3).message.contains("新しい版のアプリ"))
        object["formatVersion"] = 0
        XCTAssertEqual(try parse(object).failure, .unsupportedVersion(0))
        object["formatVersion"] = "1"
        XCTAssertEqual(try parse(object).failure, .corrupted)
    }

    /// 大きさの上限：上限を超えたら読み続けない
    func testSizeLimit() throws {
        XCTAssertEqual(PersonalBackupReader.parse(Data(repeating: 0x20, count: 101), limit: 100).failure, .tooLarge)
        let directory = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let big = directory.appendingPathComponent("big.json")
        try Data(repeating: 0x20, count: 2_048).write(to: big)
        XCTAssertEqual(PersonalBackupReader.readData(from: big, limit: 1_024).failure, .tooLarge)
        let small = directory.appendingPathComponent("small.json")
        try Data("{}".utf8).write(to: small)
        XCTAssertEqual(try PersonalBackupReader.readData(from: small, limit: 1_024).get(), Data("{}".utf8))
        XCTAssertEqual(PersonalBackupReader.readData(from: directory.appendingPathComponent("none.json")).failure, .unreadable)
        XCTAssertEqual(PersonalBackup.maxFileBytes, 10 * 1024 * 1024)
    }

    /// 不正な値・識別子：ひとつでもあれば、何も足さない（すべてを先に確かめる）
    func testInvalidValuesRejectEverything() throws {
        let (source, _, _) = filledStore()
        let base = try json(try encode(source.makePersonalBackup(now: build28Now)))
        func mutated(_ key: String, _ change: (inout [String: Any]) -> Void) -> [String: Any] {
            var object = base
            var records = object[key] as? [[String: Any]] ?? []
            change(&records[0])
            object[key] = records
            return object
        }
        let cases: [(String, [String: Any])] = [
            ("ID", mutated("items") { $0["id"] = "not-a-uuid" }),
            ("種類", mutated("items") { $0["kind"] = "habit" }),
            ("名前", mutated("items") { $0["title"] = "" }),
            ("日時", mutated("items") { $0["date"] = "2026-13-45" }),
            ("担当", mutated("items") { $0["assignee"] = "boss" }),
            ("金額0", mutated("expenses") { $0["amount"] = 0 }),
            ("金額上限", mutated("expenses") { $0["amount"] = 1_000_000_000 }),
            ("カテゴリー", mutated("expenses") { $0["category"] = "rent" }),
            ("明細の数量", mutated("lineItems") { $0["quantity"] = "-1" }),
            ("明細の名前", mutated("lineItems") { $0["name"] = "テスト\n改行" }),
            ("予算の月", mutated("monthlyBudgets") { $0["month"] = "2100-01" }),
            ("予算の金額", mutated("monthlyBudgets") { $0["totalAmount"] = 0 }),
            ("定期支出の支払日", mutated("recurringTemplates") { $0["dueDay"] = 32 }),
            ("実績の状態", mutated("recurringOccurrences") { $0["status"] = "paused" })
        ]
        let target = emptyStore()
        let before = PersonalState(target)
        for (name, object) in cases {
            let result = try parse(object)
            if case .success = result { XCTFail("\(name) を断る") }
        }
        // 重複した ID
        var duplicated = base
        var items = base["items"] as? [[String: Any]] ?? []
        items[1]["id"] = items[0]["id"]
        duplicated["items"] = items
        XCTAssertEqual(try parse(duplicated).failure, .invalidValue("予定・ToDo・買い物の ID の重複"))
        XCTAssertEqual(PersonalState(target), before, "端末は変わらない")
        // 確定のときにも確かめる
        var backup = try PersonalBackupReader.parse(try JSONSerialization.data(withJSONObject: base)).get()
        backup.expenses[0].amount = -5
        XCTAssertEqual(target.restorePersonalBackup(backup).failure, .invalidValue("支出の金額"))
        XCTAssertEqual(PersonalState(target), before)
    }

    /// 途中でやめる（ファイルの選択・確認）と、端末は変わらない
    func testCancelLeavesDeviceUnchanged() throws {
        let (source, _, _) = filledStore()
        let data = try encode(source.makePersonalBackup(now: build28Now))
        let target = emptyStore()
        let before = PersonalState(target)
        let viewModel = BackupRestoreViewModel(store: target, now: { build28Now })
        viewModel.requestRestore()
        XCTAssertTrue(viewModel.isImporting)
        viewModel.importCancelled()
        XCTAssertFalse(viewModel.isImporting)
        viewModel.importData(data)
        let preview = try XCTUnwrap(viewModel.preview)
        XCTAssertEqual(preview.plan.createdAt, build28Now)
        XCTAssertEqual(viewModel.createdAtText(preview.plan.createdAt), "2026年12月7日 12:30")
        XCTAssertEqual(viewModel.countText(preview.plan.count(.expenses)), "追加 2件・すでにある 0件")
        XCTAssertEqual(PersonalState(target), before, "確認を出しただけでは足さない")
        viewModel.cancelRestore()
        XCTAssertNil(viewModel.preview)
        XCTAssertEqual(PersonalState(target), before)
        XCTAssertEqual(viewModel.message, "復元をやめました。端末のデータは変わっていません。")
        // 壊れたファイルを選んだとき
        viewModel.importData(Data("x".utf8))
        XCTAssertNil(viewModel.preview)
        XCTAssertEqual(viewModel.message, PersonalBackupError.corrupted.message)
        viewModel.importFailed()
        XCTAssertEqual(viewModel.message, PersonalBackupError.unreadable.message)
        XCTAssertEqual(PersonalState(target), before)
    }

    /// 端末に保存できないとき：ファイルも画面も変えない（部分的に足さない）
    func testSaveFailureChangesNothing() throws {
        let directory = try temporaryFolder()
        LocalStorage.directoryOverride = directory
        defer {
            LocalStorage.directoryOverride = nil
            try? FileManager.default.removeItem(at: directory)
        }
        let (source, _, _) = filledStore()
        let backup = try PersonalBackupReader.parse(try encode(source.makePersonalBackup(now: build28Now))).get()
        let target = LifeStore.persistent(startEmptyIfNoSavedData: true)
        target.add([item("テストの端末の予定", .event)])
        let file = directory.appendingPathComponent(LifeStore.fileName)
        let diskBefore = try Data(contentsOf: file)
        let before = PersonalState(target)
        // 保存先をファイルにして、書けなくする
        let blocker = directory.appendingPathComponent("not-a-folder")
        try Data("x".utf8).write(to: blocker)
        LocalStorage.directoryOverride = blocker
        let viewModel = BackupRestoreViewModel(store: target, now: { build28Now })
        viewModel.importData(try encode(backup))
        XCTAssertFalse(viewModel.confirmRestore())
        XCTAssertEqual(viewModel.message, PersonalBackupError.saveFailed.message)
        XCTAssertEqual(PersonalState(target), before, "画面の状態は変えない")
        LocalStorage.directoryOverride = directory
        XCTAssertEqual(try Data(contentsOf: file), diskBefore, "ファイルも変えない")
        // 保存できるようになれば足せる。もう一度起動しても残る
        XCTAssertTrue(viewModel.confirmRestore())
        let reloaded = LifeStore.persistent(startEmptyIfNoSavedData: true)
        XCTAssertEqual(Set(reloaded.items.map(\.id)), Set(target.items.map(\.id)))
        XCTAssertEqual(Set(reloaded.expenses.map(\.id)), Set(target.expenses.map(\.id)))
        XCTAssertEqual(reloaded.personalRecurringOccurrences, target.personalRecurringOccurrences)
    }

    /// 確定のときに競合をもう一度調べる（確認のあとで端末に同じ記録ができても、二重にしない）。続けて押しても1回だけ
    func testConfirmRechecksConflictsAndRunsOnce() throws {
        let (source, _, _) = filledStore()
        let data = try encode(source.makePersonalBackup(now: build28Now))
        let target = emptyStore()
        let viewModel = BackupRestoreViewModel(store: target, now: { build28Now })
        viewModel.importData(data)
        XCTAssertEqual(viewModel.preview?.plan.count(.events).added, 1)
        // 確認のあとで、同じ予定が端末にできた
        let event = try XCTUnwrap(source.items.first { $0.kind == .event })
        target.add([event])
        XCTAssertTrue(viewModel.confirmRestore())
        XCTAssertEqual(target.items.filter { $0.id == event.id }.count, 1)
        XCTAssertFalse(viewModel.confirmRestore(), "2回目は何もしない")
        XCTAssertEqual(target.items.count, 3)
    }
}

// MARK: - 4. 画面・ほかの機能・送らないこと・Build 番号

final class Build28SafetyTests: XCTestCase {
    /// 保存：個人情報が入ることを確かめてから、保存先を選ぶ。やめても端末は変わらない
    func testExportFlow() throws {
        let (store, _, _) = filledStore()
        let before = PersonalState(store)
        let viewModel = BackupRestoreViewModel(store: store, now: { build28Now })
        XCTAssertFalse(viewModel.prepareExport(), "確かめる前は保存の画面を出さない")
        XCTAssertTrue(viewModel.requestSave())
        XCTAssertTrue(viewModel.isConfirmingSave)
        XCTAssertFalse(viewModel.isExporting, "個人情報を確かめるまで保存の画面を出さない")
        XCTAssertTrue(viewModel.prepareExport())
        XCTAssertTrue(viewModel.isExporting)
        XCTAssertEqual(viewModel.exportFileName, "kurashi-os-backup-2026-12-07")
        let document = try XCTUnwrap(viewModel.exportDocument)
        let backup = try PersonalBackupReader.parse(document.data).get()
        XCTAssertEqual(backup.items.count, 3)
        viewModel.exportCancelled()
        XCTAssertNil(viewModel.exportDocument, "保存の画面でキャンセルしたら片付ける")
        XCTAssertFalse(viewModel.isExporting)
        XCTAssertFalse(viewModel.prepareExport(), "確かめ終わったバイト列は1回だけ使う")
        // 個人情報の確認でやめたとき
        XCTAssertTrue(viewModel.requestSave())
        viewModel.cancelSaveConfirmation()
        XCTAssertFalse(viewModel.isConfirmingSave)
        XCTAssertFalse(viewModel.prepareExport())
        XCTAssertTrue(viewModel.requestSave())
        XCTAssertTrue(viewModel.prepareExport())
        viewModel.exportFinished(succeeded: false)
        XCTAssertNil(viewModel.exportDocument)
        XCTAssertTrue(viewModel.message?.contains("保存できませんでした") == true)
        XCTAssertEqual(PersonalState(store), before, "保存は端末のデータを変えない")
    }

    /// 長い名前・前後に空白のある名前の「自分だけ」の記録も、断らず・切り詰めず往復する（共有向けの 200 文字の上限を使わない）
    func testLongTitlesRoundTrip() throws {
        let longEvent = String(repeating: "あ", count: 500) + "👨‍👩‍👧"
        let longExpense = String(repeating: "店", count: 300)
        let spaced = "  テストの前後に空白  "
        let source = emptyStore()
        source.add([item(longEvent, .event), item(spaced, .todo)])
        source.addExpense(spend(1200, title: longExpense), destination: .personal)
        let backup = source.makePersonalBackup(now: build28Now)
        let data = try PersonalBackupCoding.exportData(backup).get()
        let parsed = try PersonalBackupReader.parse(data).get()
        let target = emptyStore()
        _ = try target.restorePersonalBackup(parsed).get()
        XCTAssertEqual(Set(target.items.map(\.title)), [longEvent, spaced], "切り詰めない")
        XCTAssertEqual(target.expenses.map(\.title), [longExpense])
        XCTAssertGreaterThan(longEvent.unicodeScalars.count, 200)
        // 画面からも保存できる（理由を出して止めない）
        let viewModel = BackupRestoreViewModel(store: source, now: { build28Now })
        XCTAssertTrue(viewModel.requestSave())
        XCTAssertTrue(viewModel.prepareExport())
        // 壊れた値（空の名前）は今までどおり断る
        var broken = backup
        broken.items[0].title = "   "
        XCTAssertEqual(PersonalBackupReader.parse(try PersonalBackupCoding.encode(broken)).failure, .invalidValue("予定・ToDo・買い物の名前"))
    }

    /// 復元で読み込めないバックアップは、保存の画面を開かず理由を出す（大きさの上限・正しくない値）
    func testExportRefusesUnrestorableBackup() throws {
        let (store, _, _) = filledStore()
        let before = PersonalState(store)
        // 上限を超える（テストでは上限を小さくする）
        let small = BackupRestoreViewModel(store: store, now: { build28Now })
        small.maxFileBytes = 1_000
        XCTAssertFalse(small.requestSave())
        XCTAssertFalse(small.isConfirmingSave, "個人情報の確認も出さない")
        XCTAssertFalse(small.prepareExport())
        XCTAssertFalse(small.isExporting, "保存の画面を開かない")
        XCTAssertNil(small.exportDocument)
        XCTAssertEqual(small.message, PersonalBackupError.tooLarge.exportMessage)
        XCTAssertTrue(small.message?.contains("10MB") == true)
        // 本当の上限（10MB）を超えるバックアップ
        let huge = emptyStore()
        huge.add([item(String(repeating: "あ", count: 3_600_000), .todo)])
        let hugeData = try PersonalBackupCoding.encode(huge.makePersonalBackup(now: build28Now))
        XCTAssertGreaterThan(hugeData.count, PersonalBackup.maxFileBytes)
        XCTAssertEqual(PersonalBackupCoding.exportData(huge.makePersonalBackup(now: build28Now)).failure, .tooLarge)
        let hugeViewModel = BackupRestoreViewModel(store: huge, now: { build28Now })
        XCTAssertFalse(hugeViewModel.requestSave())
        XCTAssertFalse(hugeViewModel.isExporting)
        XCTAssertNil(hugeViewModel.exportDocument)
        // 正しくない値（以前のデータに金額 0 円の支出があるなど）
        let invalid = LifeStore(items: [], expenses: [Expense(title: "テストの0円", amount: 0, category: .food, date: TestDates.make(2026, 11, 3))],
                                lists: [], inbox: [], memories: [], frequentPurchases: [], habits: [])
        let invalidViewModel = BackupRestoreViewModel(store: invalid, now: { build28Now })
        XCTAssertFalse(invalidViewModel.requestSave())
        XCTAssertFalse(invalidViewModel.isExporting)
        XCTAssertEqual(invalidViewModel.message, PersonalBackupError.invalidValue("支出の金額").exportMessage)
        XCTAssertTrue(invalidViewModel.message?.contains("支出の金額") == true, "具体的な理由")
        XCTAssertEqual(PersonalState(store), before, "保存しようとしても端末は変わらない")
    }

    /// 以前の保存データも読める（保存の形は変えていない）。保存し直しても同じ内容
    func testOldSavedDataStillLoads() throws {
        let directory = try temporaryFolder()
        LocalStorage.directoryOverride = directory
        defer {
            LocalStorage.directoryOverride = nil
            try? FileManager.default.removeItem(at: directory)
        }
        let first = LifeStore.persistent(startEmptyIfNoSavedData: true)
        first.add([item("テストの以前の予定", .event)])
        first.addExpense(spend(500), destination: .personal)
        let url = directory.appendingPathComponent(LifeStore.fileName)
        var saved = try json(try Data(contentsOf: url))
        for key in ["expenseLineItems", "monthlyBudgets", "recurringExpenses", "personalConversionIDs"] { saved[key] = nil }
        try JSONSerialization.data(withJSONObject: saved).write(to: url)
        let old = LifeStore.persistent(startEmptyIfNoSavedData: true)
        XCTAssertEqual(old.items.map(\.title), ["テストの以前の予定"])
        XCTAssertEqual(old.expenses.count, 1)
        let keys = Set(try json(try Data(contentsOf: url)).keys)
        XCTAssertFalse(keys.contains("backup"), "保存の形に新しい項目を足していない")
        XCTAssertTrue(keys.isSubset(of: ["items", "expenses", "budget", "lists", "inbox", "memories", "choreTemplates", "autopilot",
                                         "frequentPurchases", "habits", "suggestionDecisions", "warranties", "warrantyAttachments",
                                         "personalConversionIDs", "expenseLineItems", "monthlyBudgets", "recurringExpenses"]))
    }

    /// Build 27 の CSV・月次レポートは今までどおり（復元した支出も入る）
    func testCSVAndReportStillWork() throws {
        let (source, _, _) = filledStore()
        let target = emptyStore()
        _ = try target.restorePersonalBackup(PersonalBackupReader.parse(try encode(source.makePersonalBackup(now: build28Now))).get()).get()
        let appState = AppState()
        let money = MoneyViewModel(store: target, appState: appState, now: TestDates.make(2026, 11, 30, 12, 0))
        XCTAssertEqual(money.monthlyReport.total, 698 + 85_000)
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV(target.expenses, in: money.exportScope, lineItems: target.lineItems(for:)))
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}日付,店名・タイトル,金額,カテゴリー,保存先,商品明細の件数,支出ID\r\n"))
        XCTAssertTrue(csv.contains("テストの八百屋,698,食費,自分だけ,2,"))
        XCTAssertEqual(money.recurringCandidates(for: .personal).first?.state, .created, "定期支出の実績も戻る")
    }

    /// 画面：プロフィール → 設定 → バックアップと復元。入る・入らないもの・個人情報の注意・「ファイル」の画面
    func testScreenAndEntryPoint() throws {
        let profile = build28CodeOnly(try build28Source("LifeOS/Features/Profile/ProfileView.swift"))
        XCTAssertTrue(profile.contains("ProfileLinkRow(title: \"バックアップと復元\")"))
        XCTAssertTrue(profile.contains("BackupRestoreView(store: store)"))
        XCTAssertTrue(profile.contains("PartnerAccountView(auth: auth)"), "既存の行はそのまま")
        let view = build28CodeOnly(try build28Source("LifeOS/Features/Profile/BackupRestoreView.swift"))
        for snippet in [
            "LifeButton(\"バックアップを保存\"", "LifeButton(\"バックアップから復元\"",
            ".alert(\"バックアップには個人情報が入ります\"", ".fileExporter(", "contentTypes: [.json]", ".fileImporter(", "allowedContentTypes: [.json]",
            "viewModel.cancelSaveConfirmation()",
            "BackupRestoreViewModel.includedTitles", "BackupRestoreViewModel.excludedTitles",
            "バックアップの作成日時", "viewModel.confirmRestore()", "viewModel.cancelRestore()",
            ".accessibilityIdentifier(\"backup.save\")", ".accessibilityIdentifier(\"backup.restore\")",
            ".accessibilityIdentifier(\"backup.preview.confirm\")", ".accessibilityIdentifier(\"backup.message\")"
        ] {
            XCTAssertTrue(view.contains(snippet), snippet)
        }
        XCTAssertFalse(view.contains("contentType: .json"), "FileDocument と onCancellation では contentTypes（配列）を使う")
        let excluded = BackupRestoreViewModel.excludedTitles.joined()
        for word in ["メモ", "習慣", "Inbox", "保証書", "プロフィール", "わが家で共有", "トークン", "アカウントの識別子"] {
            XCTAssertTrue(excluded.contains(word), word)
        }
    }

    /// 送らない・ログに出さない・自動のクラウド同期をしない・Firebase の側は変えない
    func testNoNetworkLogsOrFirebaseChanges() throws {
        for path in ["LifeOS/Core/Backup/PersonalBackup.swift", "LifeOS/Core/Backup/PersonalBackupPlanner.swift",
                     "LifeOS/Features/Profile/BackupRestoreView.swift", "LifeOS/Features/Profile/BackupRestoreViewModel.swift"] {
            let code = build28CodeOnly(try build28Source(path))
            for word in ["URLSession", "URLRequest", "Firestore", "import Firebase", "Analytics", "Crashlytics", "UserDefaults",
                         "print(", "debugPrint(", "NSLog(", "os_log(", "Logger(", "dump(", "ubiquity", "NSUbiquitous", "CloudKit",
                         "MFMailComposeViewController", "UIActivityViewController"] {
                XCTAssertFalse(code.contains(word), "\(path)：\(word)")
            }
        }
        let rules = try build28Source("firestore.rules")
        XCTAssertFalse(rules.contains("backup"), "Rules は変えない")
        let project = try build28Source("LifeOS.xcodeproj/project.pbxproj")
        let products = project.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("productName = Firebase") }
        XCTAssertEqual(products.count, 6, "外部のライブラリを足していない")
    }

    /// Build 番号は4か所とも同じで 28 以上。Version は 1.0、暗号化の申告は NO、署名は自動のまま。Build 16 は欠番
    /// （2026-12-08 Build 29：Build 番号を 29 に上げたため「28 ちょうど」から「4か所とも同じで 28 以上」に変えた。
    ///  Build 29 ちょうどは Build29ExpensePurposeTests.testBuildNumberIs29 で確かめる）
    func testBuildNumberIs28() throws {
        let project = try build28Source("LifeOS.xcodeproj/project.pbxproj")
        let lines = project.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let versions = lines.filter { $0.hasPrefix("CURRENT_PROJECT_VERSION =") }
        XCTAssertEqual(versions.count, 4)
        XCTAssertEqual(Set(versions).count, 1, "4か所とも同じ")
        let number = Int(versions.first?.replacingOccurrences(of: "CURRENT_PROJECT_VERSION = ", with: "").replacingOccurrences(of: ";", with: "") ?? "") ?? 0
        XCTAssertGreaterThanOrEqual(number, 28)
        XCTAssertEqual(lines.filter { $0.hasPrefix("MARKETING_VERSION =") }, Array(repeating: "MARKETING_VERSION = 1.0;", count: 4))
        XCTAssertEqual(lines.filter { $0.hasPrefix("INFOPLIST_KEY_ITSAppUsesNonExemptEncryption =") }, Array(repeating: "INFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO;", count: 2))
        XCTAssertEqual(lines.filter { $0.hasPrefix("CODE_SIGN_STYLE =") }, Array(repeating: "CODE_SIGN_STYLE = Automatic;", count: 4))
        XCTAssertTrue(try build28Source("docs/BUILD_28_PERSONAL_BACKUP_RESTORE.md").contains("Build 16 は欠番"))
    }
}

private extension Result {
    /// 失敗の理由（成功なら nil）
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
