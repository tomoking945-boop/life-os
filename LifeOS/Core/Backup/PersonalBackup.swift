import Foundation

// 個人データのバックアップ・復元（2026-12-07 Build 28）。docs/BUILD_28_PERSONAL_BACKUP_RESTORE.md
//
// 機種変更のときに「自分だけ」の記録を引き継ぐための、独立した形（life-store.json の丸ごとの写しではない）。
// - 入れるもの：端末の中で「自分だけ」と判定できる、確定済みの予定・ToDo・買い物と、自分だけの家計簿
//   （支出・商品明細・月の予算・定期支出の設定と月ごとの実績）。下の決まった項目だけ
// - 入れないもの：メモ（暮らしメモリー）・習慣・Inbox・家事／支払いの項目・リスト・保証書と写真・プロフィール・
//   わが家の共有のデータやその写し・送信待ちや「自分だけ」へ切り替えている途中の記録・アカウントの識別子・UID・
//   メールアドレス・グループの ID・認証や通知のトークン・端末の情報
// - アプリの識別子・形式の版・作成日時を持つ。読み込むときは、ファイルの大きさの上限を決めて読み、すべてを先に確かめる
// - 復元は「足りない分を足すだけ」。同じ ID・同じ月の予算・同じ定期支出の同じ月の実績などは端末の内容を残す
// - 外部へ送らない・自動でクラウドに置かない・中身をログに出さない

/// バックアップのファイル（決まった項目だけの独立した形。版 1）
struct PersonalBackup: Codable, Equatable {
    /// アプリの識別子（ほかのアプリ・ほかの用途の JSON と見分ける）
    static let appIdentifier = "kurashi-os"
    /// ファイルの種類
    static let kindIdentifier = "personal-backup"
    /// 形式の版（用途の無いバックアップ。Build 28 から）
    static let currentFormatVersion = 1
    /// 形式の版 2（Build 29）：支出の用途（purpose）を持つ。用途が1件でもあるバックアップだけを 2 にする。
    /// Build 28 のアプリは版 2 を「新しい版のアプリで作られた」として読まないので、用途だけが黙って消えることは無い。
    /// 用途が1件も無ければ今までどおり版 1（Build 28 のアプリでも読める）
    static let purposeFormatVersion = 2
    /// このアプリが読める版
    static let calendarAndCategoriesFormatVersion = 3
    static let choresFormatVersion = 4
    static let supportedFormatVersions: ClosedRange<Int> = 1...4
    /// 読み込むファイルの大きさの上限（10MB。これより大きいファイルは読まない）
    static let maxFileBytes = 10 * 1024 * 1024

    var app: String
    var kind: String
    var formatVersion: Int
    var createdAt: Date
    var items: [Item]
    var expenses: [ExpenseRecord]
    var lineItems: [LineItemRecord]
    var monthlyBudgets: [BudgetRecord]
    var recurringTemplates: [RecurringTemplateRecord]
    var recurringOccurrences: [RecurringOccurrenceRecord]
    var customExpenseCategories: [CustomExpenseCategory]? = nil

    var usesCalendarAndCategoryFields: Bool {
        !(customExpenseCategories?.isEmpty ?? true)
            || items.contains { $0.eventColor != nil || $0.scheduleKind != nil }
            || expenses.contains { $0.customCategoryName != nil }
    }

    /// 予定・ToDo・買い物（「自分だけ」。暮らしメモリーとのつながり・担当以外の共有の情報は持たない）
    struct Item: Codable, Equatable {
        var id: UUID
        var title: String
        /// event・todo・shopping のどれか
        var kind: String
        var date: Date
        var hasTime: Bool
        var assignee: String?
        var isCompleted: Bool
        var deferredTo: Date?
        var droppedAt: Date?
        var softTime: String?
        var eventColor: CalendarEventColor? = nil
        var scheduleKind: CalendarScheduleKind? = nil
        var chorePlan: ChorePlan? = nil
        var choreHistory: [String: ChoreCompletion]? = nil
    }

    /// 自分だけの支出
    struct ExpenseRecord: Codable, Equatable {
        var id: UUID
        var title: String
        var amount: Int
        var category: String
        var date: Date
        /// 用途（Build 29。版 2 だけ。無ければ書かない＝未設定）
        var purpose: String? = nil
        var customCategoryName: String? = nil
    }

    /// 用途があるか（あれば版 2 にする）
    var containsPurpose: Bool { expenses.contains { $0.purpose != nil } }

    /// 自分だけの支出の商品明細（どの支出の明細かを expenseID で持つ）
    struct LineItemRecord: Codable, Equatable {
        var id: UUID
        var expenseID: UUID
        var name: String
        /// 数量（"2"・"1.5"。分からなければ無い）
        var quantity: String?
        var unitPrice: Int?
        var amount: Int
        var sortOrder: Int
    }

    /// 自分だけの月の予算
    struct BudgetRecord: Codable, Equatable {
        /// YYYY-MM
        var month: String
        var totalAmount: Int
        /// カテゴリー（rawValue）ごとの予算。設定していないカテゴリーは入れない
        var categoryAmounts: [String: Int]
    }

    /// 自分だけの定期支出の設定
    struct RecurringTemplateRecord: Codable, Equatable {
        var id: UUID
        var title: String
        var expectedAmount: Int
        var category: String
        var dueDay: Int
        var startMonthKey: String
        var isActive: Bool
    }

    /// 自分だけの定期支出の月ごとの実績（追加済み・今月は追加しない）
    struct RecurringOccurrenceRecord: Codable, Equatable {
        var templateID: UUID
        var monthKey: String
        /// created（追加済み）・skipped（今月は追加しない）
        var status: String
        /// 追加済みなら作った支出の ID（今月は追加しないなら無い）
        var expenseID: UUID?
    }

    /// ファイル名（「kurashi-os-backup-2026-12-07.json」。個人名・わが家の名前は入れない）
    static func fileName(for date: Date, calendar: Calendar = LifeCalendar.calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "kurashi-os-backup-%04d-%02d-%02d.json", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

/// バックアップの JSON の書き方・読み方（日時は ISO 8601。ミリ秒まで）
enum PersonalBackupCoding {
    private static func formatter(fractional: Bool) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = fractional ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return formatter
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let formatter = formatter(fractional: true)
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        let fractional = formatter(fractional: true)
        let plain = formatter(fractional: false)
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = fractional.date(from: text) ?? plain.date(from: text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "date")
            }
            return date
        }
        return decoder
    }

    /// バックアップを JSON にする
    static func encode(_ backup: PersonalBackup) throws -> Data {
        try encoder().encode(backup)
    }

    /// 保存するバイト列を作る。取り込み側と同じ大きさの上限・確かめ方で読み戻せることを、保存の画面を開く前に確かめる
    /// （読み戻せないファイルを「保存できた」として渡さない）
    static func exportData(_ backup: PersonalBackup, limit: Int = PersonalBackup.maxFileBytes) -> Result<Data, PersonalBackupError> {
        guard let data = try? encode(backup) else { return .failure(.encodingFailed) }
        guard data.count <= limit else { return .failure(.tooLarge) }
        switch PersonalBackupReader.parse(data, limit: limit) {
        case .failure(let error):
            return .failure(error)
        case .success(let restored):
            // 件数がそろっていること（読み戻すと欠ける記録が無い）
            guard restored.items.count == backup.items.count,
                  restored.expenses.count == backup.expenses.count,
                  restored.lineItems.count == backup.lineItems.count,
                  restored.monthlyBudgets.count == backup.monthlyBudgets.count,
                  restored.recurringTemplates.count == backup.recurringTemplates.count,
                  restored.recurringOccurrences.count == backup.recurringOccurrences.count,
                  restored.customExpenseCategories == backup.customExpenseCategories else { return .failure(.encodingFailed) }
            return .success(data)
        }
    }
}

/// 読み込めなかった・保存できなかった理由（日本語。中身・名前・金額は入れない）
enum PersonalBackupError: Error, Equatable {
    /// 空・JSON でない・壊れている
    case corrupted
    /// JSON だが、くらしOS のバックアップではない
    case unrelatedFile
    /// 対応していない形式の版
    case unsupportedVersion(Int)
    /// 大きすぎる
    case tooLarge
    /// 正しくない値・識別子がある（どの種類か）
    case invalidValue(String)
    /// ファイルを読めなかった（場所を開けない・権限が無い）
    case unreadable
    /// 端末に保存できなかった（端末のデータは変えていない）
    case saveFailed
    /// バックアップを作れなかった
    case encodingFailed

    /// 書き出し（保存）のときの理由。復元で読み込めないファイルは渡さない
    var exportMessage: String {
        switch self {
        case .tooLarge:
            return "バックアップが \(PersonalBackup.maxFileBytes / 1024 / 1024)MB を超えるため保存しませんでした（復元で読み込めないファイルになるため）。端末のデータは変わっていません。"
        case .invalidValue(let what):
            return "記録の中に、復元で読み込めない値（\(what)）があるため保存しませんでした。その記録を直してからもう一度お試しください。端末のデータは変わっていません。"
        default:
            return PersonalBackupError.encodingFailed.message
        }
    }

    var message: String {
        switch self {
        case .corrupted:
            return "ファイルが壊れているか、JSON ではないため読み込めませんでした。端末のデータは変わっていません。"
        case .unrelatedFile:
            return "くらしOS のバックアップではないファイルです。端末のデータは変わっていません。"
        case .unsupportedVersion(let version):
            return version > PersonalBackup.supportedFormatVersions.upperBound
                ? "新しい版のアプリで作られたバックアップのため読み込めません（形式 \(version)）。アプリを最新にしてからお試しください。"
                : "対応していない形式のバックアップです（形式 \(version)）。端末のデータは変わっていません。"
        case .tooLarge:
            return "ファイルが大きすぎるため読み込めません（\(PersonalBackup.maxFileBytes / 1024 / 1024)MB まで）。端末のデータは変わっていません。"
        case .invalidValue(let what):
            return "バックアップの中に正しくない値（\(what)）があるため、何も追加しませんでした。端末のデータは変わっていません。"
        case .unreadable:
            return "ファイルを開けませんでした。もう一度選んでください。端末のデータは変わっていません。"
        case .saveFailed:
            return "端末に保存できなかったため、復元をやめました。端末のデータは変わっていません。"
        case .encodingFailed:
            return "バックアップを作れませんでした。もう一度お試しください。"
        }
    }
}

/// バックアップのファイルを読む（大きさの上限を決めて読み、形・値をすべて先に確かめる。ひとつでも違えば何も返さない）
enum PersonalBackupReader {
    /// ファイルを、上限＋1バイトまでだけ読む（上限を超えたら読み続けない）
    static func readData(from url: URL, limit: Int = PersonalBackup.maxFileBytes) -> Result<Data, PersonalBackupError> {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > limit {
            return .failure(.tooLarge)
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .failure(.unreadable) }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: limit + 1) else { return .failure(.unreadable) }
        guard data.count <= limit else { return .failure(.tooLarge) }
        return .success(data)
    }

    /// 読んだバイト列を、確かめたバックアップにする
    static func parse(_ data: Data, limit: Int = PersonalBackup.maxFileBytes) -> Result<PersonalBackup, PersonalBackupError> {
        guard data.count <= limit else { return .failure(.tooLarge) }
        guard !data.isEmpty, let object = try? JSONSerialization.jsonObject(with: data) else { return .failure(.corrupted) }
        // 先に「くらしOS のバックアップか」「版はいくつか」だけを見る（ほかの JSON を壊れたものと言わない）
        guard let header = object as? [String: Any],
              header["app"] as? String == PersonalBackup.appIdentifier,
              header["kind"] as? String == PersonalBackup.kindIdentifier else { return .failure(.unrelatedFile) }
        guard let version = header["formatVersion"] as? Int else { return .failure(.corrupted) }
        guard PersonalBackup.supportedFormatVersions.contains(version) else { return .failure(.unsupportedVersion(version)) }
        guard let backup = try? PersonalBackupCoding.decoder().decode(PersonalBackup.self, from: data) else {
            return .failure(.corrupted)
        }
        if let problem = PersonalBackupValidator.problem(in: backup) { return .failure(.invalidValue(problem)) }
        return .success(backup)
    }
}

/// バックアップの値をすべて確かめる（どれか1つでも正しくなければ、そのファイルは使わない）
enum PersonalBackupValidator {
    /// 日時の範囲（西暦1年〜9999年。ISO 8601 の4桁の年で書ける範囲。壊れた値・極端な値を断る）
    /// （2026-12-07 修正：初めは 1900〜2200年にしていたが、アプリで保存できる日付を断らないよう、書ける範囲すべてにした）
    static let dateRange: ClosedRange<Date> = Date(timeIntervalSince1970: -62_135_596_800)...Date(timeIntervalSince1970: 253_402_300_799)
    /// 戻せる項目の種類
    static let itemKinds: Set<LifeItemKind> = [.event, .todo, .shopping]

    /// 正しくない値の種類（正しければ nil）
    static func problem(in backup: PersonalBackup) -> String? {
        guard dateRange.contains(backup.createdAt) else { return "作成日時" }
        // 版と用途（Build 29）：版 1 は用途を持たない。用途は版 2 だけ（Build 28 のアプリで黙って消えないように）
        guard PersonalBackup.supportedFormatVersions.contains(backup.formatVersion) else { return "形式の版" }
        if backup.formatVersion == PersonalBackup.currentFormatVersion, backup.containsPurpose { return "形式 1 のバックアップの用途" }
        if backup.formatVersion < PersonalBackup.calendarAndCategoriesFormatVersion, backup.usesCalendarAndCategoryFields {
            return "予定の色・勤務区分・自作カテゴリーの形式"
        }
        var categoryKeys: Set<CustomExpenseCategory> = []
        for category in backup.customExpenseCategories ?? [] {
            guard CustomExpenseCategory.normalizedName(category.name) == category.name,
                  categoryKeys.insert(category.normalizedIdentity).inserted else { return "自作カテゴリー" }
        }
        // 予定・ToDo・買い物
        var itemIDs: Set<UUID> = []
        for item in backup.items {
            guard itemIDs.insert(item.id).inserted else { return "予定・ToDo・買い物の ID の重複" }
            guard let kind = LifeItemKind(rawValue: item.kind) else { return "項目の種類" }
            if kind == .chore {
                guard backup.formatVersion >= PersonalBackup.choresFormatVersion,
                      let plan = item.chorePlan, plan.duty == .owner, plan.isValid,
                      dateRange.contains(plan.start), plan.start <= item.date, item.assignee == Assignee.me.rawValue
                else { return "自分の家事の設定" }
                if let log = item.choreHistory {
                    guard log.count <= ChoreCompletion.limit, log.allSatisfy({ key, row in
                        Int(key) != nil && row.owner && !row.thanked && (1...3).contains(row.points) && dateRange.contains(row.at)
                    }) else { return "自分の家事の完了記録" }
                }
            } else if !itemKinds.contains(kind) || item.chorePlan != nil || item.choreHistory != nil { return "予定・ToDo・買い物の種類" }
            guard validTitle(item.title) else { return "予定・ToDo・買い物の名前" }
            guard dateRange.contains(item.date),
                  item.deferredTo.map(dateRange.contains) ?? true,
                  item.droppedAt.map(dateRange.contains) ?? true else { return "予定・ToDo・買い物の日時" }
            if let assignee = item.assignee, Assignee(rawValue: assignee) == nil { return "予定・ToDo・買い物の担当" }
            if let softTime = item.softTime, SoftTime(rawValue: softTime) == nil { return "予定・ToDo・買い物の時間帯" }
            if kind != .event, item.eventColor != nil || item.scheduleKind != nil { return "予定の色・勤務区分" }
        }
        // 支出
        var expenseIDs: Set<UUID> = []
        for expense in backup.expenses {
            guard expenseIDs.insert(expense.id).inserted else { return "支出の ID の重複" }
            guard validTitle(expense.title) else { return "支出の名前" }
            guard (1...ExpenseLineItemRules.maxAmount).contains(expense.amount) else { return "支出の金額" }
            guard ExpenseCategory(rawValue: expense.category) != nil else { return "支出のカテゴリー" }
            guard dateRange.contains(expense.date) else { return "支出の日付" }
            if let purpose = expense.purpose, !ExpensePurpose.isAcceptable(purpose) { return "支出の用途" }
            if let name = expense.customCategoryName, CustomExpenseCategory.normalizedName(name) != name {
                return "支出の自作カテゴリー"
            }
        }
        // 商品明細
        var lineItemIDs: Set<UUID> = []
        var perExpense: [UUID: Int] = [:]
        for record in backup.lineItems {
            guard lineItemIDs.insert(record.id).inserted else { return "商品明細の ID の重複" }
            guard let item = lineItem(from: record), ExpenseLineItemRules.issue(of: item) == nil,
                  ExpenseLineItemRules.normalizedName(record.name) == record.name, record.sortOrder >= 0 else { return "商品明細" }
            perExpense[record.expenseID, default: 0] += 1
            guard perExpense[record.expenseID, default: 0] <= ExpenseLineItemRules.maxCount else { return "商品明細の件数" }
        }
        // 月の予算
        var months: Set<String> = []
        for record in backup.monthlyBudgets {
            guard let month = BudgetMonth(key: record.month), month.isStorable, month.key == record.month else { return "月の予算の月" }
            guard months.insert(record.month).inserted else { return "月の予算の月の重複" }
            guard record.categoryAmounts.keys.allSatisfy({ ExpenseCategory(rawValue: $0) != nil }),
                  MonthlyBudgetPlan(totalAmount: record.totalAmount, rawCategoryAmounts: record.categoryAmounts).validationError == nil
            else { return "月の予算の金額" }
        }
        // 定期支出の設定
        var templateIDs: Set<UUID> = []
        for record in backup.recurringTemplates {
            guard templateIDs.insert(record.id).inserted else { return "定期支出の ID の重複" }
            guard let template = template(from: record), template.validationError == nil,
                  RecurringExpenseInput.trimmedTitle(record.title) == record.title else { return "定期支出の設定" }
        }
        // 定期支出の月ごとの実績
        var occurrenceIDs: Set<String> = []
        var linkedExpenses: Set<UUID> = []
        for record in backup.recurringOccurrences {
            guard let occurrence = occurrence(from: record), occurrence.isValid,
                  let month = BudgetMonth(key: record.monthKey), month.isStorable, month.key == record.monthKey else { return "定期支出の実績" }
            guard occurrenceIDs.insert(occurrence.id).inserted else { return "定期支出の実績の重複" }
            if let expenseID = record.expenseID {
                guard linkedExpenses.insert(expenseID).inserted else { return "定期支出の実績の支出の重複" }
            }
        }
        return nil
    }

    /// 予定・ToDo・買い物・支出の名前：空（空白だけ）でなければよい。
    /// アプリの「自分だけ」の記録は空でなければ保存できるので、共有向けの文字数の上限（200文字）では断らない・切り詰めない。
    /// 前後の空白・改行もそのまま往復させる（2026-12-07 修正）。大きすぎるファイルは、ファイルの大きさの上限で断る
    private static func validTitle(_ title: String) -> Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func lineItem(from record: PersonalBackup.LineItemRecord) -> ExpenseLineItem? {
        var quantity: Decimal?
        if let text = record.quantity {
            guard text.range(of: #"^[0-9]{1,4}(\.[0-9]{1,3})?$"#, options: .regularExpression) != nil,
                  let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
            quantity = value
        }
        return ExpenseLineItem(id: record.id, name: record.name, quantity: quantity, unitPrice: record.unitPrice,
                               amount: record.amount, sortOrder: record.sortOrder)
    }

    static func template(from record: PersonalBackup.RecurringTemplateRecord) -> RecurringExpenseTemplate? {
        guard let category = ExpenseCategory(rawValue: record.category) else { return nil }
        return RecurringExpenseTemplate(id: record.id, title: record.title, expectedAmount: record.expectedAmount, category: category,
                                        dueDay: record.dueDay, startMonthKey: record.startMonthKey, isActive: record.isActive, ownership: .personal)
    }

    static func occurrence(from record: PersonalBackup.RecurringOccurrenceRecord) -> RecurringOccurrence? {
        guard let status = RecurringOccurrence.Status(rawValue: record.status) else { return nil }
        return RecurringOccurrence(templateID: record.templateID, monthKey: record.monthKey, status: status, expenseID: record.expenseID)
    }
}
