import XCTest
@testable import LifeOS

// Build 29（2026-12-08）：家計簿の用途欄。docs/BUILD_29_EXPENSE_PURPOSE.md
// 本物の Firestore・ネットワーク・本物の利用者のデータは使わない（共有の支出は偽物の窓口。端末の保存は一時フォルダ）。
// Security Rules の動き（用途の形・古い版の更新・権限）は firebase/functions/test/emulator/rules.test.js（エミュレーターだけ）で確かめる。

private let build29Now = TestDates.make(2026, 12, 8, 10, 0)
private let dec2026 = BudgetMonth(year: 2026, month: 12)!

private func build29Source(_ path: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    guard let text = try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) else {
        throw XCTSkip("ソースを読めない環境のため、確認を省きます")
    }
    return text
}

/// コメント（// と ///）の行を除いたソース
private func build29CodeOnly(_ source: String) -> String {
    source.components(separatedBy: .newlines)
        .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        .joined(separator: "\n")
}

private func emptyStore() -> LifeStore {
    LifeStore(items: [], expenses: [], lists: [], inbox: [], memories: [], frequentPurchases: [], habits: [])
}

private func household(money: Bool = true) -> HouseholdSummary {
    HouseholdSummary(
        name: "テストのわが家", sharedKinds: money ? [.todo, .shopping, .money] : [.todo, .shopping], isOwner: true,
        members: [HouseholdMember(role: .owner, isSelf: true), HouseholdMember(role: .member, isSelf: false)],
        groupID: "group-build29"
    )
}

/// 共有の支出の偽物の窓口につないだ端末
private struct Build29Device {
    let store: LifeStore
    let backend: FakeSharedExpensesBackend
    let service: SharedExpensesService
    let appState: AppState
    let money: MoneyViewModel
}

private func makeDevice(store: LifeStore? = nil, joined: Bool = true) -> Build29Device {
    let store = store ?? emptyStore()
    let backend = FakeSharedExpensesBackend()
    let service = SharedExpensesService(backend: backend)
    service.attach(store)
    service.apply(household: joined ? household() : nil, isSignedIn: true)
    backend.emit([])
    let appState = AppState()
    appState.usageStyle = .shared
    let money = MoneyViewModel(store: store, appState: appState, now: build29Now)
    return Build29Device(store: store, backend: backend, service: service, appState: appState, money: money)
}

/// 入力画面で、タイトル・金額・用途を入れて保存する
@discardableResult
private func addExpense(_ device: Build29Device, title: String = "テストの文具店", amount: String = "1200", purpose: String,
                        destination: SaveDestination = .personal) -> Bool {
    device.money.startAdding()
    guard var draft = device.money.draft else { return false }
    draft.title = title
    draft.amountText = amount
    draft.purposeText = purpose
    draft.destination = destination
    return device.money.save(draft)
}

// MARK: - 1. 入力の決まり（空欄・日本語・上限・1行）

final class Build29PurposeInputTests: XCTestCase {
    /// 空欄・空白だけは未設定（従来どおり保存できる）。前後の空白は除く
    func testBlankIsUnsetAndTrimmed() throws {
        XCTAssertEqual(ExpensePurpose.normalized(""), .success(nil))
        XCTAssertEqual(ExpensePurpose.normalized("   "), .success(nil))
        XCTAssertEqual(ExpensePurpose.normalized("\u{3000}\u{3000}"), .success(nil), "全角の空白だけも未設定")
        XCTAssertEqual(ExpensePurpose.normalized("  旅行  "), .success("旅行"))
        let device = makeDevice()
        XCTAssertTrue(addExpense(device, purpose: ""))
        XCTAssertNil(device.store.expenses.first?.purpose, "空欄でも保存できる・未設定")
        XCTAssertTrue(addExpense(device, title: "テストの2件目", purpose: "  　 "))
        XCTAssertNil(device.store.expenses.last?.purpose)
    }

    /// 新規入力・日本語・絵文字
    func testNewJapanesePurpose() throws {
        let device = makeDevice()
        XCTAssertTrue(addExpense(device, purpose: "子どもの学用品"))
        XCTAssertEqual(device.store.expenses.first?.purpose, "子どもの学用品")
        XCTAssertEqual(device.store.expenses.first?.title, "テストの文具店", "店名・タイトルとは別")
        XCTAssertEqual(device.store.expenses.first?.category, .other, "カテゴリーとは別（自動で変えない）")
        XCTAssertTrue(addExpense(device, title: "テストの花屋", purpose: "誕生日プレゼント🎁"))
        XCTAssertEqual(device.store.expenses.last?.purpose, "誕生日プレゼント🎁")
    }

    /// 上限：60文字まで。超えたら保存前に案内し、保存できない（端末と Rules で同じ数え方）
    func testLengthLimit() throws {
        let sixty = String(repeating: "あ", count: 60)
        let sixtyOne = String(repeating: "あ", count: 61)
        XCTAssertEqual(ExpensePurpose.normalized(sixty), .success(sixty))
        XCTAssertEqual(ExpensePurpose.normalized(sixtyOne), .failure(.tooLong(61)))
        XCTAssertTrue(ExpensePurpose.isAcceptable(sixty))
        XCTAssertFalse(ExpensePurpose.isAcceptable(sixtyOne))
        let device = makeDevice()
        device.money.startAdding()
        var draft = try XCTUnwrap(device.money.draft)
        draft.title = "テストの店"
        draft.amountText = "500"
        draft.purposeText = sixtyOne
        XCTAssertEqual(draft.purposeProblem, .tooLong(61))
        XCTAssertFalse(draft.canSave, "保存ボタンを押せない")
        XCTAssertEqual(device.money.purposeNote(for: draft), ExpensePurposeProblem.tooLong(61).message)
        XCTAssertTrue(device.money.purposeNote(for: draft).contains("60文字まで"))
        XCTAssertFalse(device.money.save(draft))
        XCTAssertTrue(device.store.expenses.isEmpty, "保存しない")
        draft.purposeText = sixty
        XCTAssertTrue(draft.canSave)
        // 改行は使えない（1行）
        draft.purposeText = "旅行\n京都"
        XCTAssertEqual(draft.purposeProblem, .hasLineBreak)
        XCTAssertFalse(draft.canSave)
        // 端末で通った値は、Rules の判定（制御文字が無い1〜60文字・空白だけではない）でも通る
        for text in ["旅行", sixty, "誕生日プレゼント🎁", "a b", "家族旅行（京都・奈良）"] {
            guard case .success(let value?) = ExpensePurpose.normalized(text) else { return XCTFail(text) }
            XCTAssertTrue(ExpensePurpose.isAcceptable(value), text)
        }
    }
}

// MARK: - 2. 自分だけの支出（端末の中だけ）

final class Build29PersonalPurposeTests: XCTestCase {
    /// 編集・消去（自分だけ）。送らない
    func testEditAndClearPersonal() throws {
        let device = makeDevice()
        XCTAssertTrue(addExpense(device, purpose: "旅行"))
        let saved = try XCTUnwrap(device.store.expenses.first)
        device.money.startEditing(saved)
        var draft = try XCTUnwrap(device.money.draft)
        XCTAssertEqual(draft.purposeText, "旅行", "編集画面に今の用途を出す")
        draft.purposeText = "家族旅行"
        XCTAssertTrue(device.money.save(draft))
        XCTAssertEqual(device.store.expenses.first?.purpose, "家族旅行")
        device.money.startEditing(try XCTUnwrap(device.store.expenses.first))
        draft = try XCTUnwrap(device.money.draft)
        draft.purposeText = ""
        XCTAssertTrue(device.money.save(draft))
        XCTAssertNil(device.store.expenses.first?.purpose, "空にすれば消える")
        XCTAssertEqual(device.backend.writeCount, 0, "自分だけの支出の用途は送らない")
    }

    /// 自分だけの用途は端末（life-store.json）に保存し、もう一度起動しても読める。以前の保存データ（用途なし）は未設定
    func testPersonalPurposeIsSavedOnDeviceAndOldDataLoads() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Build29-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        LocalStorage.directoryOverride = directory
        defer {
            LocalStorage.directoryOverride = nil
            try? FileManager.default.removeItem(at: directory)
        }
        let store = LifeStore.persistent(startEmptyIfNoSavedData: true)
        store.addExpense(Expense(title: "テストの書店", amount: 800, category: .other, date: build29Now, purpose: "子どもの学用品"), destination: .personal)
        store.addExpense(Expense(title: "テストの用途なし", amount: 300, category: .food, date: build29Now), destination: .personal)
        let reloaded = LifeStore.persistent(startEmptyIfNoSavedData: true)
        XCTAssertEqual(Set(reloaded.expenses.map(\.purpose)), ["子どもの学用品", nil])
        // 以前の保存データ（purpose の無い支出）・空白だけの用途は未設定として読む
        let url = directory.appendingPathComponent(LifeStore.fileName)
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var expenses = try XCTUnwrap(json["expenses"] as? [[String: Any]])
        for index in expenses.indices { expenses[index]["purpose"] = nil }
        expenses[0]["purpose"] = "   "
        json["expenses"] = expenses
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        let old = LifeStore.persistent(startEmptyIfNoSavedData: true)
        XCTAssertEqual(old.expenses.count, 2, "支出は失わない")
        XCTAssertTrue(old.expenses.allSatisfy { $0.purpose == nil })
        // 用途の無い支出は、保存の形も今までどおり（purpose の項目を書かない）。保存し直して確かめる
        old.addExpense(Expense(title: "テストの3件目", amount: 100, category: .food, date: build29Now), destination: .personal)
        let saved = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let savedExpenses = try XCTUnwrap(saved["expenses"] as? [[String: Any]])
        XCTAssertEqual(savedExpenses.count, 3)
        XCTAssertTrue(savedExpenses.allSatisfy { $0["purpose"] == nil })
    }
}

// MARK: - 3. わが家で共有の支出（Firestore の文書の purpose）

final class Build29SharedPurposeTests: XCTestCase {
    /// 共有の作成：用途があるときだけ purpose を送る（必須の9項目はそのまま）。共有されることを保存前に出す
    func testSharedCreateSendsPurposeOnlyWhenSet() throws {
        let device = makeDevice()
        device.money.startAdding()
        var draft = try XCTUnwrap(device.money.draft)
        draft.destination = .household
        XCTAssertTrue(device.money.purposeNote(for: draft).contains("わが家のメンバー"), "共有を選んだら、用途も共有されると出す")
        draft.destination = .personal
        XCTAssertFalse(device.money.purposeNote(for: draft).contains("わが家のメンバー"))
        XCTAssertTrue(addExpense(device, purpose: "旅行", destination: .household))
        let withPurpose = try XCTUnwrap(device.backend.creates.last?.fields)
        XCTAssertEqual(withPurpose["purpose"], .string("旅行"))
        XCTAssertEqual(Set(withPurpose.keys), ["schemaVersion", "title", "amount", "category", "date", "createdBy", "updatedBy", "createdAt", "updatedAt", "purpose"])
        XCTAssertTrue(addExpense(device, title: "テストの用途なし", purpose: "", destination: .household))
        let withoutPurpose = try XCTUnwrap(device.backend.creates.last?.fields)
        XCTAssertNil(withoutPurpose["purpose"], "空欄なら項目を作らない")
        XCTAssertEqual(withoutPurpose.count, 9)
        XCTAssertTrue(device.store.expenses.isEmpty, "共有の支出は端末に保存しない")
    }

    /// 共有の更新・消去：値があれば送る。利用者が空にしたときだけ「項目を消す」（.null）を送る。
    /// 用途に触れない更新（用途が無いまま・古い版相当）は purpose を送らない＝文書の用途はそのまま
    func testSharedUpdateAndClear() throws {
        let device = makeDevice()
        let shared = Expense(title: "テストの共有の支出", amount: 3000, category: .food, date: build29Now, ownership: .shared, purpose: "旅行")
        device.backend.emit([shared])
        let received = try XCTUnwrap(device.store.householdExpenses.first)
        XCTAssertEqual(received.purpose, "旅行", "受け取った用途を出す")
        // 用途を変える
        device.money.startEditing(received)
        var draft = try XCTUnwrap(device.money.draft)
        XCTAssertTrue(device.money.purposeNote(for: draft).contains("わが家のメンバー"), "共有の支出の編集でも案内する")
        draft.purposeText = "家族旅行"
        XCTAssertTrue(device.money.save(draft))
        XCTAssertEqual(device.backend.updates.last?.fields["purpose"], .string("家族旅行"))
        // 金額だけ変える（用途はそのまま送る＝消さない）
        device.backend.emit([Expense(id: shared.id, title: shared.title, amount: 3000, category: .food, date: build29Now, ownership: .shared, purpose: "家族旅行")])
        device.money.startEditing(try XCTUnwrap(device.store.householdExpenses.first))
        draft = try XCTUnwrap(device.money.draft)
        draft.amountText = "3200"
        XCTAssertTrue(device.money.save(draft))
        XCTAssertEqual(device.backend.updates.last?.fields["purpose"], .string("家族旅行"))
        // 利用者が空にしたときだけ消す
        device.money.startEditing(try XCTUnwrap(device.store.householdExpenses.first))
        draft = try XCTUnwrap(device.money.draft)
        draft.purposeText = "  "
        XCTAssertTrue(device.money.save(draft))
        XCTAssertEqual(device.backend.updates.last?.fields["purpose"], .null, "空にしたときだけ消す")
        // 用途の無い支出の更新は purpose を送らない（Build 13 と同じ6項目）
        device.backend.emit([Expense(id: shared.id, title: shared.title, amount: 3200, category: .food, date: build29Now, ownership: .shared)])
        device.money.startEditing(try XCTUnwrap(device.store.householdExpenses.first))
        draft = try XCTUnwrap(device.money.draft)
        draft.title = "テストの名前を変えた"
        XCTAssertTrue(device.money.save(draft))
        XCTAssertEqual(Set(try XCTUnwrap(device.backend.updates.last?.fields).keys), ["title", "amount", "category", "date", "updatedBy", "updatedAt"])
        // 古い版（用途を知らない）と同じ送り方：updateFields は用途に触れない
        let oldStyle = try XCTUnwrap(SharedExpensePayload.updateFields(for: Expense(id: shared.id, title: "テスト", amount: 1, category: .food, date: build29Now, ownership: .shared)))
        XCTAssertNil(oldStyle["purpose"], "用途に触れない更新では、文書の用途は残る（updateData）")
    }

    /// 受け取り：用途の無い文書（以前の支出）は未設定。決まりに合わない用途は未設定にするが、支出は出す
    func testReadingSharedDocuments() throws {
        let id = UUID()
        var data: [String: Any] = ["title": "テストの支出", "amount": 1000, "category": "food", "date": build29Now]
        XCTAssertNil(SharedExpensePayload.expense(documentID: id.uuidString, data: data)?.purpose)
        XCTAssertNotNil(SharedExpensePayload.expense(documentID: id.uuidString, data: data))
        data["purpose"] = "旅行"
        XCTAssertEqual(SharedExpensePayload.expense(documentID: id.uuidString, data: data)?.purpose, "旅行")
        for bad: Any in [String(repeating: "あ", count: 61), "旅行\u{0007}", "   ", 123, NSNull()] {
            data["purpose"] = bad
            let expense = SharedExpensePayload.expense(documentID: id.uuidString, data: data)
            XCTAssertNotNil(expense, "支出そのものは出す")
            XCTAssertNil(expense?.purpose)
        }
    }

    /// 保存先の変更：自分だけ→共有は用途も一緒に送る。共有→自分だけは用途も端末へ。共有の保存に失敗して自分だけに残るときも用途を失わない
    func testDestinationChangesKeepPurpose() throws {
        let device = makeDevice()
        XCTAssertTrue(addExpense(device, purpose: "旅行"))
        let personal = try XCTUnwrap(device.store.expenses.first)
        // 自分だけ → 共有
        device.money.startEditing(personal)
        var draft = try XCTUnwrap(device.money.draft)
        draft.destination = .household
        XCTAssertTrue(device.money.purposeNote(for: draft).contains("わが家のメンバー"), "共有へ変えるときも用途が共有されると出す")
        XCTAssertTrue(device.money.save(draft))
        XCTAssertEqual(device.backend.creates.last?.fields["purpose"], .string("旅行"))
        // 共有 → 自分だけ
        let sharedCopy = Expense(id: personal.id, title: personal.title, amount: personal.amount, category: personal.category,
                                 date: personal.date, ownership: .shared, purpose: "旅行")
        device.backend.emit([sharedCopy])
        XCTAssertTrue(device.store.changeExpenseDestination(personal.id, to: .personal))
        XCTAssertEqual(device.store.expenses.first { $0.id == personal.id }?.purpose, "旅行", "自分だけに戻しても用途を失わない")
        // 共有の保存に失敗したとき（既存の扱い：自分だけに残す）も用途を失わない
        let failing = makeDevice()
        failing.backend.failure = .permissionDenied
        XCTAssertTrue(addExpense(failing, title: "テストの失敗する共有", purpose: "誕生日プレゼント", destination: .household))
        XCTAssertEqual(failing.store.expenses.first?.purpose, "誕生日プレゼント")
        XCTAssertEqual(failing.store.expenses.first?.ownership, .personal)
    }
}

// MARK: - 4. レシート・定期支出・バックアップ・集計・CSV

final class Build29FlowsAndRegressionTests: XCTestCase {
    /// レシート読み取りのあとの確認：用途は自動で入れない（空欄）。手で入れれば保存される
    func testReceiptFlow() throws {
        let device = makeDevice()
        let proposal = ReceiptFieldExtractor.extract(from: ["テストのコンビニ", "おにぎり ¥150", "合計 ¥150"], today: build29Now)
        var draft = ExpenseDraft(receipt: proposal, today: build29Now)
        XCTAssertEqual(draft.purposeText, "", "自動で入れない")
        draft.purposeText = "旅行"
        if draft.trimmedTitle.isEmpty { draft.title = "テストのコンビニ" }
        if draft.amount == nil { draft.amountText = "150" }
        device.money.draft = draft
        XCTAssertTrue(device.money.save(draft))
        XCTAssertEqual(device.store.expenses.first?.purpose, "旅行")
    }

    /// 定期支出の確認：用途は自動で入れない。手で入れれば、その月の支出に入る（共有なら一括の作成にも入る）
    func testRecurringFlow() throws {
        let device = makeDevice()
        let template = RecurringExpenseTemplate(id: UUID(), title: "テストの家賃", expectedAmount: 85_000, category: .other, dueDay: 27,
                                                startMonthKey: "2026-12", isActive: true, ownership: .personal)
        XCTAssertNil(device.store.saveRecurringTemplate(template))
        let candidate = try XCTUnwrap(device.money.recurringCandidates(for: .personal).first)
        device.money.startRecurringExpense(candidate)
        var draft = try XCTUnwrap(device.money.draft)
        XCTAssertEqual(draft.purposeText, "", "定期支出から自動で入れない")
        draft.purposeText = "住まい"
        XCTAssertTrue(device.money.save(draft))
        XCTAssertEqual(device.store.expenses.first?.purpose, "住まい")
        // 共有の定期支出の一括の作成で送る支出の項目（createFields と同じ）にも入る
        let shared = Expense(title: "テストの共有の家賃", amount: 85_000, category: .other, date: TestDates.make(2026, 12, 27), ownership: .shared, purpose: "住まい")
        XCTAssertEqual(SharedExpensePayload.createFields(for: shared)?["purpose"], .string("住まい"))
        let source = build29CodeOnly(try build29Source("LifeOS/Core/Sharing/SharedExpenses.swift"))
        XCTAssertTrue(source.contains("let expenseFields = SharedExpensePayload.createFields(for: expense)"), "定期支出の一括の作成も同じ項目を使う")
    }

    /// Build 28 のバックアップ：用途も往復する。用途があれば版 2（Build 28 のアプリは読まない＝黙って消えない）。無ければ版 1
    func testBackupRoundTrip() throws {
        let source = emptyStore()
        source.addExpense(Expense(title: "テストの書店", amount: 800, category: .other, date: build29Now, purpose: "子どもの学用品"), destination: .personal)
        source.addExpense(Expense(title: "テストの用途なし", amount: 300, category: .food, date: build29Now), destination: .personal)
        let backup = source.makePersonalBackup(now: build29Now)
        XCTAssertEqual(backup.formatVersion, 2)
        let data = try PersonalBackupCoding.exportData(backup).get()
        let parsed = try PersonalBackupReader.parse(data).get()
        let target = emptyStore()
        _ = try target.restorePersonalBackup(parsed).get()
        XCTAssertEqual(Set(target.expenses.map(\.purpose)), ["子どもの学用品", nil])
        // 用途が無ければ版 1（Build 28 のアプリでも読める）
        let plain = emptyStore()
        plain.addExpense(Expense(title: "テストの用途なし", amount: 300, category: .food, date: build29Now), destination: .personal)
        let plainBackup = plain.makePersonalBackup(now: build29Now)
        XCTAssertEqual(plainBackup.formatVersion, 1)
        let plainJSON = try XCTUnwrap(String(data: try PersonalBackupCoding.encode(plainBackup), encoding: .utf8))
        XCTAssertFalse(plainJSON.contains("purpose"))
        // Build 28 で作った版 1 のファイルは読める。版 1 なのに用途があるファイルは断る（互換性の扱いを決めてある）
        XCTAssertNoThrow(try PersonalBackupReader.parse(try PersonalBackupCoding.encode(plainBackup)).get())
        var mixed = backup
        mixed.formatVersion = 1
        XCTAssertEqual(PersonalBackupReader.parse(try PersonalBackupCoding.encode(mixed)).failure, .invalidValue("形式 1 のバックアップの用途"))
        // 決まりに合わない用途は断る
        var bad = backup
        bad.expenses[0].purpose = String(repeating: "あ", count: 61)
        XCTAssertEqual(PersonalBackupReader.parse(try PersonalBackupCoding.encode(bad)).failure, .invalidValue("支出の用途"))
        // 版 4 は新しい版のアプリのもの
        var newer = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        newer["formatVersion"] = 5
        XCTAssertEqual(PersonalBackupReader.parse(try JSONSerialization.data(withJSONObject: newer)).failure, .unsupportedVersion(5))
    }

    /// カテゴリー別の集計・予算・月次レポート・CSV の列と形は変わらない（用途で集計しない・CSV に用途の列を足さない）
    func testCategoryReportAndCSVUnchanged() throws {
        let device = makeDevice()
        XCTAssertTrue(addExpense(device, title: "テストの文具店", amount: "1200", purpose: "子どもの学用品"))
        XCTAssertTrue(addExpense(device, title: "テストの駅", amount: "300", purpose: ""))
        let money = device.money
        money.scope = .all
        let report = money.monthlyReport
        XCTAssertEqual(report.total, 1_500)
        XCTAssertEqual(report.categories.map(\.category), [.other], "カテゴリーで集計（用途では分けない）")
        XCTAssertEqual(money.categoryTotals.count, 1)
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV(device.store.expenses, in: money.exportScope, lineItems: device.store.lineItems(for:)))
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}日付,店名・タイトル,金額,カテゴリー,保存先,商品明細の件数,支出ID\r\n"), "CSV の列は Build 27 のまま")
        XCTAssertFalse(csv.contains("子どもの学用品"), "CSV に用途の列を足していない")
        XCTAssertEqual(ExpenseCSVKind.expenses.header.count, 7)
    }

    /// 画面：入力画面の「用途（任意）」・詳細では値があるときだけ・キーボードの閉じ方は Build 22 のまま
    func testScreens() throws {
        let view = build29CodeOnly(try build29Source("LifeOS/Features/Money/MoneyView.swift"))
        for snippet in ["Text(\"用途（任意）\")", "TextField(\"例：旅行・子どもの学用品\", text: $draft.purposeText)",
                        ".focused($focusedField, equals: .purpose)", "viewModel.purposeNote(for: draft)",
                        ".accessibilityLabel(\"用途（任意）\")", ".lifeKeyboardDismissal()", ".lifeKeyboardDoneButton { focusedField = nil }"] {
            XCTAssertTrue(view.contains(snippet), snippet)
        }
        XCTAssertTrue(view.contains(".disabled(!draft.canSave)"), "上限を超えたら保存できない")
        let detail = build29CodeOnly(try build29Source("LifeOS/Features/Money/ExpenseDetailView.swift"))
        XCTAssertTrue(detail.contains("if let purpose = expense.purpose {"))
        XCTAssertTrue(detail.contains("LabeledContent(\"用途\", value: purpose)"))
    }

    /// 送らない・ログに出さない・新しい外部送信なし。Rules は支出の文書だけに任意の purpose
    func testNoLogsAndRulesScope() throws {
        for path in ["LifeOS/Core/Models/Expense.swift", "LifeOS/Core/Sharing/SharedExpenses.swift", "LifeOS/Features/Money/MoneyViewModel.swift"] {
            let code = build29CodeOnly(try build29Source(path))
            for word in ["print(", "NSLog(", "os_log(", "Logger(", "URLSession", "Analytics"] {
                XCTAssertFalse(code.contains(word), "\(path)：\(word)")
            }
        }
        let rules = build29CodeOnly(try build29Source("firestore.rules"))
        let start = try XCTUnwrap(rules.range(of: "match /expenses/{expenseID} {"))
        let end = try XCTUnwrap(rules.range(of: "match /expenseLineItems/{expenseID} {"))
        XCTAssertFalse(rules[..<start.lowerBound].contains("purpose"), "purpose を足したのは支出の文書だけ")
        XCTAssertFalse(rules[end.lowerBound...].contains("purpose"))
        XCTAssertTrue(rules.contains("data.purpose.matches('^[^[:cntrl:]]{1,60}$')"))
        XCTAssertEqual(ExpensePurpose.maxLength, 60)
    }

    /// Build 番号は4か所とも同じで 29 以上。Version は 1.0、暗号化の申告は NO、署名は自動のまま。Build 16 は欠番
    func testBuildNumberIsAtLeast29() throws {
        let project = try build29Source("LifeOS.xcodeproj/project.pbxproj")
        let lines = project.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let builds = lines.filter { $0.hasPrefix("CURRENT_PROJECT_VERSION = ") }
        XCTAssertEqual(builds.count, 4)
        XCTAssertEqual(Set(builds).count, 1)
        let number = builds.first.flatMap {
            Int($0.replacingOccurrences(of: "CURRENT_PROJECT_VERSION = ", with: "").replacingOccurrences(of: ";", with: ""))
        }
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(number), 29)
        XCTAssertEqual(lines.filter { $0.hasPrefix("MARKETING_VERSION =") }, Array(repeating: "MARKETING_VERSION = 1.0;", count: 4))
        XCTAssertEqual(lines.filter { $0.hasPrefix("INFOPLIST_KEY_ITSAppUsesNonExemptEncryption =") }, Array(repeating: "INFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO;", count: 2))
        XCTAssertEqual(lines.filter { $0.hasPrefix("CODE_SIGN_STYLE =") }, Array(repeating: "CODE_SIGN_STYLE = Automatic;", count: 4))
        XCTAssertTrue(try build29Source("docs/BUILD_29_EXPENSE_PURPOSE.md").contains("Build 16 は欠番"))
    }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
