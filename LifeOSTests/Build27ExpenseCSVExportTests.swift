import XCTest
@testable import LifeOS

// Build 27（2026-11-19）：家計簿の CSV の書き出し。docs/BUILD_27_EXPENSE_CSV_EXPORT.md
// 本物の Firestore・ネットワークは使わない（共有の支出は偽物の窓口から受け取る）。
// CSV は端末の中で作り、一時ファイルは書き出しごとのフォルダに置いて、終わったら消すことを確かめる。

private let build27Now = TestDates.make(2026, 11, 19, 12, 0)
private let nov2026 = BudgetMonth(year: 2026, month: 11)!
private let oct2026 = BudgetMonth(year: 2026, month: 10)!
private let bom = "\u{FEFF}"
private let crlf = "\r\n"
private let expenseHeader = "日付,店名・タイトル,金額,カテゴリー,保存先,商品明細の件数,支出ID"
private let lineItemHeader = "支出日,店名・タイトル,商品名,数量,単価,商品金額,カテゴリー,保存先,支出ID,明細ID"

private func build27Source(_ path: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    guard let text = try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8) else {
        throw XCTSkip("ソースを読めない環境のため、確認を省きます")
    }
    return text
}

/// コメント（// と ///）の行を除いたソース
private func build27CodeOnly(_ source: String) -> String {
    source.components(separatedBy: .newlines)
        .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        .joined(separator: "\n")
}

private func spend(_ amount: Int, _ category: ExpenseCategory = .food, on date: Date = TestDates.make(2026, 11, 3),
                   shared: Bool = false, title: String = "まちの八百屋", id: UUID = UUID()) -> Expense {
    Expense(id: id, title: title, amount: amount, category: category, date: date, ownership: shared ? .shared : .personal)
}

private func scope(_ filter: ScopeFilter = .all, month: BudgetMonth = nov2026, category: ExpenseCategory? = nil, showsScope: Bool = true) -> ExpenseCSVScope {
    ExpenseCSVScope(month: month, scope: filter, category: category, showsScope: showsScope)
}

/// CSV の行（BOM を除き、CRLF で分ける。最後の空の行は除く）
private func rows(_ csv: String) -> [String] {
    var text = csv
    if text.hasPrefix(bom) { text.removeFirst() }
    var lines = text.components(separatedBy: crlf)
    if lines.last == "" { lines.removeLast() }
    return lines
}

private func household() -> HouseholdSummary {
    HouseholdSummary(
        name: "山田さんのわが家", sharedKinds: [.todo, .shopping, .money], isOwner: true,
        members: [HouseholdMember(role: .owner, isSelf: true), HouseholdMember(role: .member, isSelf: false)],
        groupID: "group-build27-secret"
    )
}

private struct Build27Device {
    let store: LifeStore
    let backend: FakeSharedExpensesBackend
    let service: SharedExpensesService
    let appState: AppState
    let money: MoneyViewModel
}

private func makeDevice(personal: [(Expense, [ExpenseLineItem])] = [], shared: [Expense] = [], store: LifeStore? = nil,
                        exportDirectory: URL? = nil) -> Build27Device {
    let store = store ?? LifeStore(items: [], expenses: [], lists: [], inbox: [], memories: [], frequentPurchases: [], habits: [])
    for (expense, items) in personal {
        store.addExpense(expense, destination: .personal, lineItems: items)
    }
    let backend = FakeSharedExpensesBackend()
    let service = SharedExpensesService(backend: backend)
    service.attach(store)
    service.apply(household: household(), isSignedIn: true)
    backend.emit(shared)
    let appState = AppState()
    appState.usageStyle = .shared
    let money = MoneyViewModel(store: store, appState: appState, now: build27Now)
    if let exportDirectory { money.exportDirectory = exportDirectory }
    return Build27Device(store: store, backend: backend, service: service, appState: appState, money: money)
}

private func temporaryFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Build27-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
}

// MARK: - 1. 支出の CSV（1〜8）

final class Build27ExpenseRowsTests: XCTestCase {
    /// 1：支出1件が正しい1行になる（列の順番・日付 yyyy-MM-dd・金額は整数・保存先・明細の件数・支出ID）
    func testSingleExpenseRow() throws {
        let id = UUID(uuidString: "0F8FAD5B-D9CB-469F-A165-70867728950E")!
        let expense = spend(1280, .dailyGoods, on: TestDates.make(2026, 11, 3, 21, 30), title: "ドラッグストア", id: id)
        let items = [ExpenseLineItem(name: "洗剤", amount: 480), ExpenseLineItem(name: "シャンプー", amount: 800)]
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV([expense], in: scope(), lineItems: { $0 == id ? items : [] }))
        XCTAssertEqual(rows(csv), [expenseHeader, "2026-11-03,ドラッグストア,1280,日用品,自分だけ,2,0F8FAD5B-D9CB-469F-A165-70867728950E"])
        let shared = spend(5000, .food, on: TestDates.make(2026, 11, 9), shared: true, title: "スーパー", id: id)
        let sharedCSV = try XCTUnwrap(ExpenseCSVExporter.expensesCSV([shared], in: scope(), lineItems: { _ in [] }))
        XCTAssertEqual(rows(sharedCSV)[1], "2026-11-09,スーパー,5000,食費,わが家で共有,0,0F8FAD5B-D9CB-469F-A165-70867728950E")
        XCTAssertEqual(ExpenseCSVKind.expenses.header, ["日付", "店名・タイトル", "金額", "カテゴリー", "保存先", "商品明細の件数", "支出ID"])
        XCTAssertEqual(ExpenseCSVKind.expenses.fileName(for: nov2026), "kurashi-os-expenses-2026-11.csv")
        XCTAssertEqual(ExpenseCSVKind.lineItems.fileName(for: nov2026), "kurashi-os-line-items-2026-11.csv")
    }

    /// 2：複数の支出は日付の古い順（同じ日付なら支出 ID の順）
    func testRowsAreInDateOrder() throws {
        let expenses = [
            spend(300, on: TestDates.make(2026, 11, 20), title: "3番目"),
            spend(100, on: TestDates.make(2026, 11, 1), title: "1番目"),
            spend(200, on: TestDates.make(2026, 11, 10), title: "2番目")
        ]
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV(expenses, in: scope(), lineItems: { _ in [] }))
        XCTAssertEqual(rows(csv).dropFirst().map { $0.components(separatedBy: ",")[1] }, ["1番目", "2番目", "3番目"])
        let sameDay = [spend(1, title: "b", id: UUID(uuidString: "FFFFFFFF-0000-4000-8000-000000000000")!),
                       spend(2, title: "a", id: UUID(uuidString: "00000000-0000-4000-8000-000000000000")!)]
        XCTAssertEqual(ExpenseCSVExporter.expenses(sameDay, in: scope()).map(\.title), ["a", "b"])
    }

    /// 3・4：自分だけ・共有だけの絞り込み
    func testScopeFilters() throws {
        let expenses = [spend(100, title: "自分の支出"), spend(200, shared: true, title: "共有の支出")]
        let mine = try XCTUnwrap(ExpenseCSVExporter.expensesCSV(expenses, in: scope(.mine), lineItems: { _ in [] }))
        XCTAssertEqual(rows(mine).count, 2)
        XCTAssertTrue(mine.contains("自分の支出"))
        XCTAssertFalse(mine.contains("共有の支出"))
        let shared = try XCTUnwrap(ExpenseCSVExporter.expensesCSV(expenses, in: scope(.shared), lineItems: { _ in [] }))
        XCTAssertEqual(rows(shared).count, 2)
        XCTAssertTrue(shared.contains("共有の支出"))
        XCTAssertFalse(shared.contains("自分の支出"))
        // 画面から：範囲の切り替えをそのまま使う
        let device = makeDevice(personal: [(spend(100, title: "自分の支出"), [])], shared: [spend(200, shared: true, title: "共有の支出")])
        device.money.scope = .shared
        XCTAssertEqual(device.money.exportScope.scope, .shared)
        XCTAssertEqual(device.money.exportDescription, "2026年11月・共有のデータを書き出します")
        device.money.scope = .mine
        XCTAssertEqual(device.money.exportDescription, "2026年11月・自分のデータを書き出します")
    }

    /// 5：「すべて」でも同じ支出（同じ UUID）は1行だけ
    func testAllHasNoDuplicates() throws {
        let id = UUID()
        let expense = spend(3000, shared: true, id: id)
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV([expense, expense, spend(3000, id: id)], in: scope(), lineItems: { _ in [] }))
        XCTAssertEqual(rows(csv).count, 2)
        XCTAssertEqual(csv.components(separatedBy: id.uuidString).count - 1, 1)
        // 画面から：同じ支出が端末とわが家の両方にあっても1回
        let directory = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let device = makeDevice(personal: [(spend(3000, id: id), [])], shared: [expense], exportDirectory: directory)
        device.money.scope = .all
        XCTAssertTrue(device.money.export(.expenses))
        let file = try XCTUnwrap(device.money.exportedFile)
        let written = try XCTUnwrap(String(data: Data(contentsOf: file.url), encoding: .utf8))
        XCTAssertEqual(rows(written).count, 2)
        device.money.finishExport()
    }

    /// 6：月の範囲が混ざらない（10月31日 23:59 は10月、12月1日 0:00 は12月）
    func testMonthRange() throws {
        let expenses = [
            spend(1, on: TestDates.make(2026, 10, 31, 23, 59), title: "10月"),
            spend(2, on: TestDates.make(2026, 11, 1, 0, 0), title: "11月の初め"),
            spend(3, on: TestDates.make(2026, 11, 30, 23, 59), title: "11月の終わり"),
            spend(4, on: TestDates.make(2026, 12, 1, 0, 0), title: "12月")
        ]
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV(expenses, in: scope(), lineItems: { _ in [] }))
        XCTAssertEqual(rows(csv).dropFirst().map { $0.components(separatedBy: ",")[1] }, ["11月の初め", "11月の終わり"])
        let october = try XCTUnwrap(ExpenseCSVExporter.expensesCSV(expenses, in: scope(month: oct2026), lineItems: { _ in [] }))
        XCTAssertEqual(rows(october).count, 2)
        XCTAssertTrue(rows(october)[1].hasPrefix("2026-10-31,10月,1,"))
    }

    /// 7：カテゴリーの絞り込み（画面のカテゴリーの絞り込みをそのまま使う）
    func testCategoryFilter() throws {
        let expenses = [spend(100, .food, title: "食費の支出"), spend(200, .transport, title: "交通の支出")]
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV(expenses, in: scope(category: .transport), lineItems: { _ in [] }))
        XCTAssertEqual(rows(csv).count, 2)
        XCTAssertTrue(csv.contains("交通の支出"))
        XCTAssertFalse(csv.contains("食費の支出"))
        XCTAssertNil(ExpenseCSVExporter.expensesCSV(expenses, in: scope(category: .subscription), lineItems: { _ in [] }))
        let device = makeDevice(personal: expenses.map { ($0, []) })
        device.money.selectedCategory = .transport
        XCTAssertEqual(device.money.exportScope.category, .transport)
        XCTAssertEqual(device.money.exportDescription, "2026年11月・すべて・交通のデータを書き出します")
        XCTAssertEqual(scope(category: .food, showsScope: false).title, "2026年11月・食費", "一人で使う設定は範囲の名前を出さない")
    }

    /// 8：明細の無い支出（支出の CSV は件数 0、商品明細の CSV は作らない）
    func testExpenseWithoutLineItems() throws {
        let expense = spend(500)
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV([expense], in: scope(), lineItems: { _ in [] }))
        XCTAssertEqual(rows(csv)[1].components(separatedBy: ",")[5], "0")
        XCTAssertNil(ExpenseCSVExporter.lineItemsCSV([expense], in: scope(), lineItems: { _ in [] }), "明細が無ければファイルを作らない")
    }
}

// MARK: - 2. 商品明細の CSV（9〜11）

final class Build27LineItemRowsTests: XCTestCase {
    /// 9：複数の明細（1行が1件。列の順番。支出の日付の順、同じ支出の中は明細の並び順）
    func testMultipleLineItems() throws {
        let first = spend(698, on: TestDates.make(2026, 11, 3), title: "まちの八百屋", id: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!)
        let second = spend(300, .dailyGoods, on: TestDates.make(2026, 11, 5), shared: true, title: "コンビニ", id: UUID(uuidString: "00000000-0000-4000-8000-000000000002")!)
        let milk = ExpenseLineItem(id: UUID(uuidString: "10000000-0000-4000-8000-000000000001")!, name: "牛乳", quantity: 2, unitPrice: 99, amount: 198, sortOrder: 0)
        let tissue = ExpenseLineItem(id: UUID(uuidString: "10000000-0000-4000-8000-000000000002")!, name: "ティッシュ", amount: 500, sortOrder: 1)
        let pen = ExpenseLineItem(id: UUID(uuidString: "10000000-0000-4000-8000-000000000003")!, name: "ボールペン", quantity: Decimal(string: "1.5"), unitPrice: 200, amount: 300, sortOrder: 0)
        let items: [UUID: [ExpenseLineItem]] = [first.id: [tissue, milk], second.id: [pen]]
        let csv = try XCTUnwrap(ExpenseCSVExporter.lineItemsCSV([second, first], in: scope(), lineItems: { items[$0] ?? [] }))
        XCTAssertEqual(rows(csv), [
            lineItemHeader,
            "2026-11-03,まちの八百屋,牛乳,2,99,198,食費,自分だけ,00000000-0000-4000-8000-000000000001,10000000-0000-4000-8000-000000000001",
            "2026-11-03,まちの八百屋,ティッシュ,,,500,食費,自分だけ,00000000-0000-4000-8000-000000000001,10000000-0000-4000-8000-000000000002",
            "2026-11-05,コンビニ,ボールペン,1.5,200,300,日用品,わが家で共有,00000000-0000-4000-8000-000000000002,10000000-0000-4000-8000-000000000003"
        ])
        let expenseCSV = try XCTUnwrap(ExpenseCSVExporter.expensesCSV([first, second], in: scope(), lineItems: { items[$0] ?? [] }))
        XCTAssertEqual(rows(expenseCSV).dropFirst().map { $0.components(separatedBy: ",")[5] }, ["2", "1"], "明細の件数")
    }

    /// 10・11：数量・単価が分からなければ空欄。0円の単価は「0」（未設定と分ける）
    func testEmptyAndZeroAreDifferent() throws {
        let expense = spend(100)
        let unknown = ExpenseLineItem(name: "値引き前", amount: 100, sortOrder: 0)
        let zero = ExpenseLineItem(name: "無料の袋", quantity: 1, unitPrice: 0, amount: 0, sortOrder: 1)
        let csv = try XCTUnwrap(ExpenseCSVExporter.lineItemsCSV([expense], in: scope(), lineItems: { _ in [unknown, zero] }))
        let fields = rows(csv).dropFirst().map { $0.components(separatedBy: ",") }
        XCTAssertEqual(fields[0][3], "", "数量は空欄")
        XCTAssertEqual(fields[0][4], "", "単価は空欄")
        XCTAssertEqual(fields[0][5], "100")
        XCTAssertEqual(fields[1][3], "1")
        XCTAssertEqual(fields[1][4], "0", "0円は 0（空欄にしない）")
        XCTAssertEqual(fields[1][5], "0")
    }
}

// MARK: - 3. CSV の形（12〜19）

final class Build27CSVFormatTests: XCTestCase {
    /// 12：カンマを含む店名は " で囲む
    func testCommaInTitle() throws {
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV([spend(100, title: "Café, 本店")], in: scope(), lineItems: { _ in [] }))
        XCTAssertTrue(rows(csv)[1].hasPrefix("2026-11-03,\"Café, 本店\",100,"))
    }

    /// 13：改行を含む商品名は " で囲む（行の区切りの CRLF と混ざらない）
    func testNewlineInName() throws {
        let item = ExpenseLineItem(name: "おにぎり\n鮭", amount: 150)
        let csv = try XCTUnwrap(ExpenseCSVExporter.lineItemsCSV([spend(150)], in: scope(), lineItems: { _ in [item] }))
        XCTAssertTrue(csv.contains(",\"おにぎり\n鮭\",,,150,"))
        XCTAssertEqual(ExpenseCSVExporter.text("1行目\r\n2行目"), "\"1行目\r\n2行目\"")
    }

    /// 14：ダブルクォートは "" にして " で囲む
    func testDoubleQuote() throws {
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV([spend(100, title: "\"特売\"の店")], in: scope(), lineItems: { _ in [] }))
        XCTAssertTrue(rows(csv)[1].contains(",\"\"\"特売\"\"の店\",100,"))
        XCTAssertEqual(ExpenseCSVExporter.text("a\"b"), "\"a\"\"b\"")
    }

    /// 15・16：日本語・絵文字はそのまま（UTF-8）
    func testJapaneseAndEmoji() throws {
        let item = ExpenseLineItem(name: "🍙 おにぎり（鮭）", amount: 150)
        let expense = spend(150, title: "コンビニ🏪 駅前店")
        let csv = try XCTUnwrap(ExpenseCSVExporter.lineItemsCSV([expense], in: scope(), lineItems: { _ in [item] }))
        let data = ExpenseCSVExporter.data(csv)
        let decoded = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(decoded.contains("コンビニ🏪 駅前店,🍙 おにぎり（鮭）,,,150,食費,自分だけ"))
        XCTAssertTrue(decoded.contains("支出日,店名・タイトル,商品名"))
    }

    /// 17：先頭に UTF-8 の BOM（EF BB BF）
    func testUTF8BOM() throws {
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV([spend(100)], in: scope(), lineItems: { _ in [] }))
        XCTAssertEqual(Array(ExpenseCSVExporter.data(csv).prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertEqual(ExpenseCSVExporter.data(csv).prefix(3).count, 3)
        XCTAssertEqual(csv.components(separatedBy: bom).count - 1, 1, "BOM は初めに1つだけ")
    }

    /// 18：改行は CRLF（最後の行のあとも CRLF。LF だけの改行は無い）
    func testCRLF() throws {
        let csv = try XCTUnwrap(ExpenseCSVExporter.expensesCSV([spend(100), spend(200)], in: scope(), lineItems: { _ in [] }))
        XCTAssertTrue(csv.hasSuffix(crlf))
        XCTAssertEqual(csv.components(separatedBy: crlf).count - 1, 3, "見出し＋2行")
        XCTAssertEqual(csv.replacingOccurrences(of: crlf, with: "").contains("\n"), false, "LF だけの改行は無い")
    }

    /// 19：数式として動く先頭の文字（= + - @ タブ 改行）には ' を付けて、ただの文字にする
    func testFormulaInjectionIsNeutralized() throws {
        XCTAssertEqual(ExpenseCSVExporter.text("=HYPERLINK(\"http://example.com\")"), "\"'=HYPERLINK(\"\"http://example.com\"\")\"")
        XCTAssertEqual(ExpenseCSVExporter.text("+81"), "'+81")
        XCTAssertEqual(ExpenseCSVExporter.text("-1+2"), "'-1+2")
        XCTAssertEqual(ExpenseCSVExporter.text("@SUM(A1)"), "'@SUM(A1)")
        XCTAssertEqual(ExpenseCSVExporter.text("\tcmd"), "'\tcmd")
        XCTAssertEqual(ExpenseCSVExporter.text("\nline"), "\"'\nline\"")
        XCTAssertEqual(ExpenseCSVExporter.text("\rline"), "\"'\rline\"")
        XCTAssertEqual(ExpenseCSVExporter.text("\r\nline"), "\"'\r\nline\"", "CRLF から始まる値も")
        XCTAssertEqual(ExpenseCSVExporter.text("＝SUM(A1)"), "'＝SUM(A1)", "全角も")
        XCTAssertEqual(ExpenseCSVExporter.text("家賃=8万円"), "家賃=8万円", "先頭でなければそのまま")
        let item = ExpenseLineItem(name: "=1+1", amount: 100)
        let csv = try XCTUnwrap(ExpenseCSVExporter.lineItemsCSV([spend(100, title: "@店")], in: scope(), lineItems: { _ in [item] }))
        let fields = rows(csv)[1].components(separatedBy: ",")
        XCTAssertEqual(fields[1], "'@店")
        XCTAssertEqual(fields[2], "'=1+1")
        // 元のデータは変えない
        XCTAssertEqual(item.name, "=1+1")
    }
}

// MARK: - 4. 入れない情報（20・21）

final class Build27PrivacyTests: XCTestCase {
    /// 20・21：UID・メールアドレス・グループの ID・わが家の名前・端末・通知のトークン・レシートの写真・読み取った全文・候補・検索語を入れない
    func testForbiddenInformationIsNotIncluded() throws {
        let directory = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let personal = spend(698, title: "まちの八百屋")
        let device = makeDevice(personal: [(personal, [ExpenseLineItem(name: "牛乳", amount: 198)])],
                                shared: [spend(5000, shared: true, title: "スーパー")], exportDirectory: directory)
        device.money.searchText = "検索だけの言葉"
        device.money.clearSearch()
        var outputs: [String] = []
        for kind in ExpenseCSVKind.allCases {
            XCTAssertTrue(device.money.export(kind))
            let file = try XCTUnwrap(device.money.exportedFile)
            XCTAssertEqual(file.url.lastPathComponent, kind.fileName(for: nov2026), "ファイル名に個人名・わが家の名前を入れない")
            outputs.append(try XCTUnwrap(String(data: Data(contentsOf: file.url), encoding: .utf8)))
            device.money.finishExport()
        }
        let all = outputs.joined(separator: "\n")
        for word in ["group-build27-secret", "山田", "わが家の名前", "@example.com", "uid", "UID", "createdBy", "updatedBy",
                     "fcmToken", "apnsToken", "deviceID", "token", "receipt", "レシート", "ocr", "OCR", "全文", "候補",
                     "検索だけの言葉", "予算", "groupID"] {
            XCTAssertFalse(all.contains(word), word)
        }
        // 列は決まったものだけ
        XCTAssertEqual(rows(outputs[0])[0], expenseHeader)
        XCTAssertEqual(rows(outputs[1])[0], lineItemHeader)
        // 支出・明細のデータにも、写真・全文・候補・UID の項目はもともと無い
        // 2026-12-08 Build 29：利用者が自分で入れる任意の用途（purpose）を足した（読み取りの候補・写真などは今も足していない）
        XCTAssertEqual(Set(Mirror(reflecting: personal).children.compactMap(\.label)), ["id", "title", "amount", "category", "date", "ownership", "purpose", "customCategoryName"])
        XCTAssertEqual(Set(Mirror(reflecting: ExpenseLineItem(name: "a", amount: 1)).children.compactMap(\.label)), ["id", "name", "quantity", "unitPrice", "amount", "sortOrder"])
        let source = build27CodeOnly(try build27Source("LifeOS/Core/Utilities/ExpenseCSVExporter.swift"))
        // （「uid」は uuidString の一部にもなるので、言葉として探さない）
        for word in ["receiptImage", "recognizedText", "candidates", "currentUser", "email", "groupID", "fcmToken", "searchText"] {
            XCTAssertFalse(source.contains(word), word)
        }
    }
}

// MARK: - 5. 書き出しの動き（22〜27）

final class Build27ExportFlowTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = try temporaryFolder()
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func files() -> [URL] {
        (FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "csv" }
    }

    /// 22：対象の月に支出が無ければファイルを作らず案内を出す（商品明細が無いときも）
    func testEmptyMonthShowsMessageWithoutFile() {
        let device = makeDevice(personal: [(spend(100, on: TestDates.make(2026, 10, 3)), [])], exportDirectory: directory)
        XCTAssertFalse(device.money.export(.expenses))
        XCTAssertEqual(device.money.exportMessage, "対象の支出がありません")
        XCTAssertNil(device.money.exportedFile)
        XCTAssertFalse(device.money.isExporting)
        XCTAssertTrue(files().isEmpty, "ファイルを作らない")
        device.money.showPreviousMonth()
        XCTAssertFalse(device.money.export(.lineItems))
        XCTAssertEqual(device.money.exportMessage, "対象の商品明細がありません")
        XCTAssertTrue(files().isEmpty)
        // 書けなかったとき：理由を出す（保存先をファイルにして書けなくする）
        let blocker = directory.appendingPathComponent("not-a-folder")
        FileManager.default.createFile(atPath: blocker.path, contents: Data("x".utf8))
        device.money.exportDirectory = blocker.appendingPathComponent("export", isDirectory: true)
        XCTAssertFalse(device.money.export(.expenses))
        XCTAssertEqual(device.money.exportMessage, "CSVを作成できませんでした。もう一度お試しください")
        XCTAssertFalse(device.money.isExporting)
        XCTAssertNil(device.money.exportedFile)
    }

    /// 23：支出1,000件・明細5,000件でも作れる（同じ支出は1行。件数が合う）
    func testManyExpensesAndLineItems() throws {
        var expenses: [Expense] = []
        var items: [UUID: [ExpenseLineItem]] = [:]
        for index in 0..<1_000 {
            let expense = spend(100 + index, ExpenseCategory.allCases[index % 6], on: TestDates.make(2026, 11, 1 + index % 30, 9, 0), shared: index % 2 == 0, title: "店\(index)")
            expenses.append(expense)
            items[expense.id] = (0..<5).map { ExpenseLineItem(name: "商品\(index)-\($0)", quantity: 1, unitPrice: 20, amount: 20, sortOrder: $0) }
        }
        let expenseCSV = try XCTUnwrap(ExpenseCSVExporter.expensesCSV(expenses + expenses.prefix(200), in: scope(), lineItems: { items[$0] ?? [] }))
        XCTAssertEqual(rows(expenseCSV).count, 1 + 1_000)
        let lineCSV = try XCTUnwrap(ExpenseCSVExporter.lineItemsCSV(expenses, in: scope(), lineItems: { items[$0] ?? [] }))
        XCTAssertEqual(rows(lineCSV).count, 1 + 5_000)
        let file = try XCTUnwrap(ExpenseCSVFiles.write(lineCSV, kind: .lineItems, month: nov2026, in: directory))
        XCTAssertEqual(try Data(contentsOf: file.url), ExpenseCSVExporter.data(lineCSV))
        ExpenseCSVFiles.remove(file)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.folder.path))
    }

    /// 24：書き出しの途中（共有の画面を出しているあいだ）は、もう一度押しても2つ目を始めない
    func testDoubleExportIsPrevented() throws {
        let device = makeDevice(personal: [(spend(100), [ExpenseLineItem(name: "牛乳", amount: 100)])], exportDirectory: directory)
        XCTAssertTrue(device.money.export(.expenses))
        XCTAssertTrue(device.money.isExporting)
        let first = try XCTUnwrap(device.money.exportedFile)
        XCTAssertFalse(device.money.export(.expenses), "2回目は始めない")
        XCTAssertFalse(device.money.export(.lineItems))
        XCTAssertEqual(device.money.exportedFile, first)
        XCTAssertEqual(files().count, 1)
        device.money.showExportOptions()
        XCTAssertFalse(device.money.isShowingExportOptions, "途中は選択も出さない")
        device.money.finishExport()
        XCTAssertFalse(device.money.isExporting)
        // 終わったあとは、同じ名前のファイルをもう一度書き出せる（別のフォルダなので落ちない）
        XCTAssertTrue(device.money.export(.expenses))
        let second = try XCTUnwrap(device.money.exportedFile)
        XCTAssertEqual(second.url.lastPathComponent, first.url.lastPathComponent)
        XCTAssertNotEqual(second.folder, first.folder)
        device.money.finishExport()
        let again = try XCTUnwrap(ExpenseCSVFiles.write("a", kind: .expenses, month: nov2026, in: directory))
        let andAgain = try XCTUnwrap(ExpenseCSVFiles.write("b", kind: .expenses, month: nov2026, in: directory))
        XCTAssertNotEqual(again.url, andAgain.url, "同じ名前でも重ならない")
    }

    /// 25：キャンセル（選択・共有の画面）で支出データを変えない。書き出しても元のデータは変わらない
    func testCancelDoesNotChangeData() throws {
        let persistence = try temporaryFolder()
        LocalStorage.directoryOverride = persistence
        defer {
            LocalStorage.directoryOverride = nil
            try? FileManager.default.removeItem(at: persistence)
        }
        let store = LifeStore.persistent(startEmptyIfNoSavedData: true)
        let device = makeDevice(personal: [(spend(100, title: "=SUM(A1)"), [ExpenseLineItem(name: "@牛乳", amount: 100)])],
                                store: store, exportDirectory: directory)
        let saved = persistence.appendingPathComponent(LifeStore.fileName)
        let before = try Data(contentsOf: saved)
        let expensesBefore = device.store.expenses
        let itemsBefore = device.store.lineItems(for: expensesBefore[0].id)
        // 選択でキャンセル
        device.money.showExportOptions()
        XCTAssertTrue(device.money.isShowingExportOptions)
        device.money.isShowingExportOptions = false
        // 共有の画面でキャンセル
        XCTAssertTrue(device.money.export(.lineItems))
        device.money.finishExport()
        XCTAssertTrue(device.money.export(.expenses))
        device.money.finishExport()
        XCTAssertEqual(device.store.expenses, expensesBefore, "支出は変わらない（数式の対策もデータには入れない）")
        XCTAssertEqual(device.store.lineItems(for: expensesBefore[0].id), itemsBefore)
        XCTAssertEqual(try Data(contentsOf: saved), before, "端末のファイルも変わらない")
        XCTAssertEqual(device.backend.writeCount, 0, "Firestore へ書かない")
    }

    /// 26：一時ファイルは、共有が終わった・やめたら消す（何回呼んでもよい）。前に残ったものも片付ける
    func testTemporaryFilesAreRemoved() throws {
        let device = makeDevice(personal: [(spend(100), [])], exportDirectory: directory)
        XCTAssertTrue(device.money.export(.expenses))
        let file = try XCTUnwrap(device.money.exportedFile)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.url.path))
        device.money.finishExport()
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.folder.path))
        device.money.finishExport()
        XCTAssertNil(device.money.exportedFile)
        // 前に残った一時ファイル（途中で終わったときの残り）は、次の書き出しの前に片付ける
        let leftover = try XCTUnwrap(ExpenseCSVFiles.write("old", kind: .expenses, month: oct2026, in: directory))
        XCTAssertTrue(device.money.export(.expenses))
        XCTAssertFalse(FileManager.default.fileExists(atPath: leftover.url.path))
        XCTAssertEqual(files().count, 1)
        device.money.finishExport()
        XCTAssertTrue(files().isEmpty)
        // 一時フォルダは端末の一時フォルダの中
        XCTAssertTrue(ExpenseCSVFiles.defaultDirectory.path.hasPrefix(FileManager.default.temporaryDirectory.path))
    }

    /// 27：VoiceOver の名前・識別子（画面のつながりも）
    func testAccessibilityIdentifiers() throws {
        let view = build27CodeOnly(try build27Source("LifeOS/Features/Money/ExpenseExportViews.swift"))
        for snippet in [
            "LifeButton(\"データを書き出す\"",
            ".accessibilityLabel(\"データを書き出す\")",
            ".accessibilityIdentifier(\"money.export.open\")",
            ".accessibilityIdentifier(\"money.export.\\(kind.rawValue)\")",
            ".accessibilityIdentifier(\"money.export.cancel\")",
            ".accessibilityIdentifier(\"money.export.message\")",
            ".accessibilityLabel(message)",
            ".disabled(viewModel.isExporting)",
            "Button(\"キャンセル\", role: .cancel)",
            "onDismiss: { viewModel.finishExport() }",
            "controller.completionWithItemsHandler",
            "UIActivityViewController(activityItems: [url]"
        ] {
            XCTAssertTrue(view.contains(snippet), snippet)
        }
        XCTAssertEqual(ExpenseCSVKind.expenses.title, "支出のCSV")
        XCTAssertEqual(ExpenseCSVKind.lineItems.title, "商品明細のCSV")
        let report = build27CodeOnly(try build27Source("LifeOS/Features/Money/MonthlyReportViews.swift"))
        XCTAssertTrue(report.contains("ExpenseExportSection(viewModel: viewModel)"), "月次レポートの画面から")
    }
}

// MARK: - 6. ほかの機能・送らないこと・Build 番号（28〜30）

final class Build27SafetyTests: XCTestCase {
    /// 28：検索・購入履歴・予算・定期支出・月次レポートは今までどおり
    func testExistingFeaturesStillWork() throws {
        let directory = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: directory) }
        let veg = spend(698, title: "まちの八百屋")
        let device = makeDevice(personal: [(veg, [ExpenseLineItem(name: "牛乳", amount: 198), ExpenseLineItem(name: "ティッシュ", amount: 500)])],
                                shared: [spend(5000, .dailyGoods, shared: true, title: "スーパー")], exportDirectory: directory)
        device.store.setMonthlyBudget(MonthlyBudgetPlan(totalAmount: 30_000, categoryAmounts: [:]), for: nov2026, scope: .personal)
        let template = RecurringExpenseTemplate(id: UUID(), title: "家賃", expectedAmount: 85_000, category: .other, dueDay: 27,
                                                startMonthKey: "2026-11", isActive: true, ownership: .personal)
        XCTAssertNil(device.store.saveRecurringTemplate(template))
        let money = device.money
        money.scope = .all
        let reportBefore = money.monthlyReport
        let budgetBefore = money.budgetSummaries
        XCTAssertTrue(money.export(.expenses))
        money.finishExport()
        XCTAssertTrue(money.export(.lineItems))
        money.finishExport()
        XCTAssertEqual(money.monthlyReport, reportBefore, "月次レポートの計算は変わらない")
        XCTAssertEqual(money.budgetSummaries, budgetBefore)
        XCTAssertEqual(reportBefore.total, 5_698, "定期支出の候補は入らない")
        XCTAssertEqual(money.recurringCandidates(for: .personal).first?.state, .unconfirmed)
        money.searchText = "牛乳"
        XCTAssertEqual(money.searchResults.count, 1, "検索")
        money.clearSearch()
        let milk = try XCTUnwrap(device.store.lineItems(for: veg.id).first)
        XCTAssertEqual(money.purchaseHistory(for: money.historyTarget(for: milk)).records.count, 1, "購入履歴")
        // 定期支出の候補は CSV にも入らない（支出ではない）
        let file = try XCTUnwrap({ () -> ExportedCSVFile? in
            money.export(.expenses)
            return money.exportedFile
        }())
        let csv = try XCTUnwrap(String(data: Data(contentsOf: file.url), encoding: .utf8))
        XCTAssertFalse(csv.contains("家賃"))
        money.finishExport()
    }

    /// 送らない・ログに出さない・外部のライブラリを足さない・Firebase の側は変えない
    func testNoNetworkLogsOrFirebaseChanges() throws {
        for path in ["LifeOS/Core/Utilities/ExpenseCSVExporter.swift", "LifeOS/Features/Money/ExpenseExportViews.swift"] {
            let code = build27CodeOnly(try build27Source(path))
            for word in ["URLSession", "URLRequest", "Firestore", "import Firebase", "Analytics", "Crashlytics", "UserDefaults",
                         "print(", "debugPrint(", "NSLog(", "os_log(", "Logger(", "dump(", "MFMailComposeViewController", "ubiquity", "iCloud"] {
                XCTAssertFalse(code.contains(word), "\(path)：\(word)")
            }
        }
        let rules = try build27Source("firestore.rules")
        XCTAssertFalse(rules.contains("export") || rules.contains("csv"), "Rules は変えない")
        let project = try build27Source("LifeOS.xcodeproj/project.pbxproj")
        let products = project.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("productName = Firebase") }
        XCTAssertEqual(products.count, 6, "外部のライブラリを足していない")
    }

    /// 29・30：Build 番号は4か所とも同じで 27 以上。Version は 1.0、暗号化の申告は NO のまま。Build 16 は欠番
    /// （2026-12-07 Build 28：Build 番号を 28 に上げたため「27 ちょうど」から「4か所とも同じで 27 以上」に変えた。
    ///  Build 28 ちょうどは Build28PersonalBackupRestoreTests.testBuildNumberIs28 で確かめる）
    func testBuildNumberIs27() throws {
        let project = try build27Source("LifeOS.xcodeproj/project.pbxproj")
        let lines = project.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let versions = lines.filter { $0.hasPrefix("CURRENT_PROJECT_VERSION =") }
        XCTAssertEqual(versions.count, 4)
        XCTAssertEqual(Set(versions).count, 1, "4か所とも同じ")
        let number = Int(versions.first?.replacingOccurrences(of: "CURRENT_PROJECT_VERSION = ", with: "").replacingOccurrences(of: ";", with: "") ?? "") ?? 0
        XCTAssertGreaterThanOrEqual(number, 27)
        XCTAssertEqual(lines.filter { $0.hasPrefix("MARKETING_VERSION =") }, Array(repeating: "MARKETING_VERSION = 1.0;", count: 4))
        XCTAssertEqual(lines.filter { $0.hasPrefix("INFOPLIST_KEY_ITSAppUsesNonExemptEncryption =") }, Array(repeating: "INFOPLIST_KEY_ITSAppUsesNonExemptEncryption = NO;", count: 2))
        XCTAssertTrue(try build27Source("docs/BUILD_27_EXPENSE_CSV_EXPORT.md").contains("Build 16 は欠番"))
    }
}
