import Foundation

// 家計簿の CSV の書き出し（2026-11-19 Build 27）。docs/BUILD_27_EXPENSE_CSV_EXPORT.md
//
// - 端末に読み込んである支出・商品明細だけから、端末の中で CSV を作る（書き出すために Firestore を新しく読まない・どこにも送らない）
// - 範囲は月次レポートと同じ：表示している月・すべて／自分／共有・カテゴリーの絞り込み。同じ支出（同じ UUID）は1回だけ
// - 入れるのは決まった列だけ。UID・メールアドレス・グループの ID・端末の ID・通知のトークン・レシートの写真・読み取った全文・
//   店名や金額の候補・検索の履歴・予算の編集の履歴は入れない（支出・明細のデータにも、もともと持っていない）
// - UTF-8（BOM 付き。日本語版 Excel で文字化けしにくい）・カンマ区切り・改行は CRLF・
//   カンマ／改行／ダブルクォートは " で囲み、" は "" にする・数式として動く先頭の文字は ' を付けて文字にする
// - 元のデータは変えない。CSV の中身・店名・商品名・金額はログに出さない
// - これはバックアップ・復元ではない（読み込む機能は無い）

/// 書き出す CSV の種類
enum ExpenseCSVKind: String, CaseIterable, Identifiable {
    case expenses
    case lineItems

    var id: String { rawValue }

    /// ボタンの名前
    var title: String {
        switch self {
        case .expenses: return "支出のCSV"
        case .lineItems: return "商品明細のCSV"
        }
    }

    /// ファイル名の初めの部分（個人名・わが家の名前は入れない）
    var fileNamePrefix: String {
        switch self {
        case .expenses: return "kurashi-os-expenses"
        case .lineItems: return "kurashi-os-line-items"
        }
    }

    /// 書き出すものが無いときの案内
    var emptyMessage: String {
        switch self {
        case .expenses: return "対象の支出がありません"
        case .lineItems: return "対象の商品明細がありません"
        }
    }

    /// 1行目（列の名前。この順番で書く）
    var header: [String] {
        switch self {
        case .expenses:
            return ["日付", "店名・タイトル", "金額", "カテゴリー", "保存先", "商品明細の件数", "支出ID"]
        case .lineItems:
            return ["支出日", "店名・タイトル", "商品名", "数量", "単価", "商品金額", "カテゴリー", "保存先", "支出ID", "明細ID"]
        }
    }

    /// ファイル名（「kurashi-os-expenses-2026-11.csv」）
    func fileName(for month: BudgetMonth) -> String {
        "\(fileNamePrefix)-\(month.key).csv"
    }
}

/// 書き出す範囲（月次レポートで選んでいる条件）
struct ExpenseCSVScope: Equatable {
    let month: BudgetMonth
    let scope: ScopeFilter
    let category: ExpenseCategory?
    /// 範囲の切り替えを出しているか（一人で使う設定では範囲の名前を出さない）
    let showsScope: Bool

    /// 「2026年11月・共有」「2026年11月・すべて・食費」
    var title: String {
        var parts = [month.title]
        if showsScope {
            switch scope {
            case .all: parts.append("すべて")
            case .mine: parts.append("自分")
            case .shared: parts.append("共有")
            }
        }
        if let category { parts.append(category.label) }
        return parts.joined(separator: "・")
    }

    /// 範囲に入る支出か（Build 23 の絞り込みと同じ決まり：範囲・月・カテゴリー）
    func includes(_ expense: Expense) -> Bool {
        ExpenseSearchFilter(scope: scope, month: LifeCalendar.startOfMonth(month.firstDay()), category: category).includes(expense)
    }
}

/// CSV を作る（端末の中だけ。ファイルには書かない）
enum ExpenseCSVExporter {
    /// UTF-8 の BOM（日本語版 Excel が UTF-8 と分かるように）
    static let byteOrderMark = "\u{FEFF}"
    /// 改行（CRLF）
    static let lineBreak = "\r\n"
    /// 数式として動くおそれのある先頭の文字（全角も含める。Swift では CRLF が1文字になるので、それも入れる）
    static let formulaPrefixes: Set<Character> = ["=", "+", "-", "@", "\t", "\r", "\n", "\r\n", "＝", "＋", "－", "＠"]

    /// 範囲の支出（日付の古い順。同じ日付なら支出の ID の順。同じ支出は1回だけ）
    static func expenses(_ expenses: [Expense], in scope: ExpenseCSVScope) -> [Expense] {
        var seen: Set<Expense.ID> = []
        return expenses
            .filter { scope.includes($0) && seen.insert($0.id).inserted }
            .sorted { $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date }
    }

    /// 支出の CSV（1行目が列の名前。そのあと1行が1件の支出）。範囲の支出が無ければ nil（ファイルを作らない）
    static func expensesCSV(
        _ expenses: [Expense],
        in scope: ExpenseCSVScope,
        lineItems: (Expense.ID) -> [ExpenseLineItem],
        calendar: Calendar = LifeCalendar.calendar
    ) -> String? {
        let rows = self.expenses(expenses, in: scope)
        guard !rows.isEmpty else { return nil }
        let lines = rows.map { expense in
            line([
                text(dateText(expense.date, calendar: calendar)),
                text(expense.title),
                String(expense.amount),
                text(expense.categoryDisplayName),
                text(ownershipText(expense.ownership)),
                String(lineItems(expense.id).count),
                text(expense.id.uuidString),
            ])
        }
        return document(header: ExpenseCSVKind.expenses.header, lines: lines)
    }

    /// 商品明細の CSV（1行が1件の明細。支出の日付の古い順、同じ支出の中は明細の並び順）。明細が1件も無ければ nil
    static func lineItemsCSV(
        _ expenses: [Expense],
        in scope: ExpenseCSVScope,
        lineItems: (Expense.ID) -> [ExpenseLineItem],
        calendar: Calendar = LifeCalendar.calendar
    ) -> String? {
        var lines: [String] = []
        for expense in self.expenses(expenses, in: scope) {
            let items = lineItems(expense.id).sorted { $0.sortOrder == $1.sortOrder ? $0.id.uuidString < $1.id.uuidString : $0.sortOrder < $1.sortOrder }
            for item in items {
                lines.append(line([
                    text(dateText(expense.date, calendar: calendar)),
                    text(expense.title),
                    text(item.name),
                    // 数量・単価は、分からなければ空欄（0 とは分ける）
                    item.quantity.map(ExpenseLineItemRules.text(for:)) ?? "",
                    item.unitPrice.map { String($0) } ?? "",
                    String(item.amount),
                    text(expense.categoryDisplayName),
                    text(ownershipText(expense.ownership)),
                    text(expense.id.uuidString),
                    text(item.id.uuidString),
                ]))
            }
        }
        guard !lines.isEmpty else { return nil }
        return document(header: ExpenseCSVKind.lineItems.header, lines: lines)
    }

    /// 書き出すバイト列（UTF-8。BOM は文字列の初めに入っている）
    static func data(_ csv: String) -> Data {
        Data(csv.utf8)
    }

    /// 文字の値：数式として動く先頭の文字があれば ' を付け、カンマ・改行・ダブルクォートがあれば " で囲む
    static func text(_ value: String) -> String {
        var value = value
        if let first = value.first, formulaPrefixes.contains(first) {
            value = "'" + value
        }
        // 文字（Character）ではなく Unicode のスカラーで探す（Swift では CRLF が1文字になり、"\n" と一致しないため）
        let needsQuotes = value.unicodeScalars.contains { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }
        guard needsQuotes else { return value }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// 日付（yyyy-MM-dd。端末の暦で）
    static func dateText(_ date: Date, calendar: Calendar = LifeCalendar.calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func ownershipText(_ ownership: Ownership) -> String {
        ownership == .shared ? "わが家で共有" : "自分だけ"
    }

    private static func line(_ fields: [String]) -> String {
        fields.joined(separator: ",")
    }

    private static func document(header: [String], lines: [String]) -> String {
        byteOrderMark + ([line(header.map(text))] + lines).joined(separator: lineBreak) + lineBreak
    }
}

/// 書き出した一時ファイル（共有の画面に渡す）
struct ExportedCSVFile: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    /// 書き出しごとのフォルダ（共有が終わったら、フォルダごと消す）
    let folder: URL
    let kind: ExpenseCSVKind
}

/// 一時ファイルの置き場（端末の一時フォルダの中だけ。書き出しごとに別のフォルダにするので、同じ名前をくり返しても重ならない）
enum ExpenseCSVFiles {
    /// 書き出し用の一時フォルダ（端末の一時フォルダの中）
    static var defaultDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("kurashi-os-csv-export", isDirectory: true)
    }

    /// CSV を一時ファイルに書く（書き出しごとに新しいフォルダ）。書けなければ nil
    static func write(_ csv: String, kind: ExpenseCSVKind, month: BudgetMonth, in directory: URL = defaultDirectory) -> ExportedCSVFile? {
        let folder = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = folder.appendingPathComponent(kind.fileName(for: month))
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try ExpenseCSVExporter.data(csv).write(to: url, options: .atomic)
            return ExportedCSVFile(url: url, folder: folder, kind: kind)
        } catch {
            // 中身・名前・金額は出さない。途中まで書いたものは消す
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
    }

    /// 書き出しのフォルダを消す（共有が終わった・やめた）。無ければ何もしない
    static func remove(_ file: ExportedCSVFile) {
        try? FileManager.default.removeItem(at: file.folder)
    }

    /// 前に残った一時ファイルを片付ける（アプリが途中で終わったときの残り）
    static func removeAll(in directory: URL = defaultDirectory) {
        try? FileManager.default.removeItem(at: directory)
    }
}
