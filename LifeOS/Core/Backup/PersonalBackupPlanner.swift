import Foundation

// 個人データの復元の計画（2026-12-07 Build 28）。docs/BUILD_28_PERSONAL_BACKUP_RESTORE.md
//
// - 復元は「足りない分を足すだけ」。端末にすでにあるもの（同じ ID・同じ月の予算・同じ定期支出の同じ月の実績）は端末の内容を残す
// - すでにある支出には、バックアップの古い商品明細を差し込まない
// - 端末に同じ定期支出の同じ月の実績があれば、バックアップのその月の支出も足さない（二重に数えない）
// - どの支出・どの定期支出のものか分からない明細・実績は、ほかのものにひも付けず足さない（理由と件数を出す）
// - 同じファイルをもう一度取り込んでも増えない（2回目はすべて「すでにある」）

/// 復元の確認画面に出す種類
enum PersonalBackupCategory: String, CaseIterable, Identifiable {
    case events
    case todos
    case chores
    case shopping
    case expenses
    case customExpenseCategories
    case lineItems
    case monthlyBudgets
    case recurringTemplates
    case recurringOccurrences

    var id: String { rawValue }

    var title: String {
        switch self {
        case .events: return "予定"
        case .todos: return "ToDo"
        case .chores: return "家事"
        case .shopping: return "買い物"
        case .expenses: return "支出"
        case .customExpenseCategories: return "自作カテゴリー"
        case .lineItems: return "商品明細"
        case .monthlyBudgets: return "月の予算"
        case .recurringTemplates: return "定期支出の設定"
        case .recurringOccurrences: return "定期支出の実績"
        }
    }
}

/// 足さない理由（日本語）
enum PersonalBackupSkipReason: String, CaseIterable, Identifiable {
    /// 明細の支出がバックアップに無い
    case lineItemWithoutExpense
    /// 支出を足さないため、その明細も足さない
    case lineItemOfSkippedExpense
    /// 実績の定期支出の設定がバックアップに無い
    case occurrenceWithoutTemplate
    /// 同じ ID の定期支出がわが家で共有にある
    case occurrenceOfSharedTemplate
    /// 「追加済み」の支出がバックアップにも端末の「自分だけ」にも無い
    case occurrenceWithoutExpense
    /// 「追加済み」の支出が、端末でほかの実績にひも付いている
    case occurrenceExpenseAlreadyLinked
    /// 同じ定期支出の同じ月の実績が端末にあるため、その月の支出を足さない
    case expenseOfDuplicateRecurringMonth

    var id: String { rawValue }

    var message: String {
        switch self {
        case .lineItemWithoutExpense: return "どの支出の明細か分からない商品明細（支出がバックアップに無い）"
        case .lineItemOfSkippedExpense: return "支出を追加しないため、その商品明細も追加しない"
        case .occurrenceWithoutTemplate: return "どの定期支出の実績か分からない（設定がバックアップに無い）"
        case .occurrenceOfSharedTemplate: return "同じ定期支出がわが家で共有にあるため、自分だけの実績にしない"
        case .occurrenceWithoutExpense: return "「追加済み」の支出が見つからない実績"
        case .occurrenceExpenseAlreadyLinked: return "支出が端末のほかの定期支出の実績にひも付いている"
        case .expenseOfDuplicateRecurringMonth: return "同じ定期支出の同じ月がすでに端末にあるため、二重に数えないよう支出を追加しない"
        }
    }
}

/// 端末の今の状態（競合を調べるのに要る ID だけ。中身は持たない）
struct PersonalBackupDeviceState: Equatable {
    /// 端末の予定・ToDo・買い物などの ID（自分だけ・共有・送信待ちのすべて）
    var itemIDs: Set<UUID> = []
    var customExpenseCategories: [CustomExpenseCategory] = []
    /// 端末の「自分だけ」の支出の ID
    var personalExpenseIDs: Set<UUID> = []
    /// 端末の共有の支出・送信待ちの支出の ID
    var otherExpenseIDs: Set<UUID> = []
    /// 端末の商品明細の ID（自分だけ・共有）
    var lineItemIDs: Set<UUID> = []
    /// 端末の「自分だけ」の月の予算の月（YYYY-MM）
    var budgetMonths: Set<String> = []
    /// 端末の「自分だけ」の定期支出の ID
    var personalTemplateIDs: Set<UUID> = []
    /// 端末の共有の定期支出の ID
    var otherTemplateIDs: Set<UUID> = []
    /// 端末の「自分だけ」の定期支出の実績（ID → 追加済みの支出の ID）
    var occurrences: [String: UUID?] = [:]
}

/// 1つの種類の件数
struct PersonalBackupCount: Equatable {
    /// 追加する
    var added = 0
    /// すでにある（端末の内容を残す）
    var existing = 0
    /// 追加しない（理由つき）
    var skipped = 0
}

/// 復元の計画（確認画面に出し、確定のときに端末へ足すもの）
struct PersonalBackupPlan: Equatable {
    let createdAt: Date
    var items: [LifeItem] = []
    var expenses: [Expense] = []
    var customExpenseCategories: [CustomExpenseCategory] = []
    var lineItems: [Expense.ID: [ExpenseLineItem]] = [:]
    var monthlyBudgets: [String: MonthlyBudgetPlan] = [:]
    var recurringTemplates: [RecurringExpenseTemplate] = []
    var recurringOccurrences: [RecurringOccurrence] = []
    var counts: [PersonalBackupCategory: PersonalBackupCount] = [:]
    var skipReasons: [PersonalBackupSkipReason: Int] = [:]

    /// 追加する件数の合計
    var addedTotal: Int { counts.values.reduce(0) { $0 + $1.added } }
    /// すでにある件数の合計
    var existingTotal: Int { counts.values.reduce(0) { $0 + $1.existing } }

    func count(_ category: PersonalBackupCategory) -> PersonalBackupCount {
        counts[category] ?? PersonalBackupCount()
    }

    fileprivate mutating func add(_ category: PersonalBackupCategory) { counts[category, default: .init()].added += 1 }
    fileprivate mutating func exists(_ category: PersonalBackupCategory) { counts[category, default: .init()].existing += 1 }
    fileprivate mutating func skip(_ category: PersonalBackupCategory, _ reason: PersonalBackupSkipReason) {
        counts[category, default: .init()].skipped += 1
        skipReasons[reason, default: 0] += 1
    }
}

enum PersonalBackupPlanner {
    /// 確かめたバックアップと端末の今の状態から、足すものと件数を決める（端末は変えない）
    static func plan(_ backup: PersonalBackup, device: PersonalBackupDeviceState) -> PersonalBackupPlan {
        var plan = PersonalBackupPlan(createdAt: backup.createdAt)
        var categoryKeys = Set(device.customExpenseCategories.map(\.normalizedIdentity))
        for category in backup.customExpenseCategories ?? [] {
            if categoryKeys.insert(category.normalizedIdentity).inserted {
                plan.customExpenseCategories.append(category)
                plan.add(.customExpenseCategories)
            } else {
                plan.exists(.customExpenseCategories)
            }
        }

        // 予定・ToDo・買い物：同じ ID が端末にあれば端末を残す
        for record in backup.items {
            guard let kind = LifeItemKind(rawValue: record.kind) else { continue }
            let category: PersonalBackupCategory = kind == .event ? .events : (kind == .todo ? .todos : (kind == .chore ? .chores : .shopping))
            if device.itemIDs.contains(record.id) {
                plan.exists(category)
                continue
            }
            plan.items.append(LifeItem(
                id: record.id, title: record.title, kind: kind, ownership: .personal, date: record.date,
                hasTime: record.hasTime, assignee: record.assignee.flatMap(Assignee.init(rawValue:)), isCompleted: record.isCompleted,
                deferredTo: record.deferredTo, droppedAt: record.droppedAt, softTime: record.softTime.flatMap(SoftTime.init(rawValue:)),
                eventColor: record.eventColor, scheduleKind: record.scheduleKind, chorePlan: record.chorePlan, choreHistory: record.choreHistory
            ))
            plan.add(category)
        }

        // 定期支出の設定（実績より先に、復元のあとに「自分だけ」にある設定を決める）
        let backupTemplateIDs = Set(backup.recurringTemplates.map(\.id))
        var personalTemplatesAfter = device.personalTemplateIDs
        for record in backup.recurringTemplates {
            if device.personalTemplateIDs.contains(record.id) || device.otherTemplateIDs.contains(record.id) {
                plan.exists(.recurringTemplates)
                continue
            }
            guard let template = PersonalBackupValidator.template(from: record) else { continue }
            plan.recurringTemplates.append(template)
            personalTemplatesAfter.insert(record.id)
            plan.add(.recurringTemplates)
        }

        // 定期支出の実績（同じ月が端末にあれば端末を残す。そのときバックアップのその月の支出は足さない）
        let backupExpenseIDs = Set(backup.expenses.map(\.id))
        let deviceLinkedExpenses = Set(device.occurrences.values.compactMap { $0 })
        var blockedExpenses: Set<UUID> = []
        for record in backup.recurringOccurrences {
            guard let occurrence = PersonalBackupValidator.occurrence(from: record) else { continue }
            if let deviceExpense = device.occurrences[occurrence.id] {
                plan.exists(.recurringOccurrences)
                if let expenseID = occurrence.expenseID, deviceExpense != expenseID, !device.personalExpenseIDs.contains(expenseID) {
                    blockedExpenses.insert(expenseID)
                }
                continue
            }
            guard backupTemplateIDs.contains(occurrence.templateID) else {
                plan.skip(.recurringOccurrences, .occurrenceWithoutTemplate)
                continue
            }
            guard personalTemplatesAfter.contains(occurrence.templateID) else {
                plan.skip(.recurringOccurrences, .occurrenceOfSharedTemplate)
                continue
            }
            if let expenseID = occurrence.expenseID {
                guard (backupExpenseIDs.contains(expenseID) && !device.otherExpenseIDs.contains(expenseID))
                        || device.personalExpenseIDs.contains(expenseID) else {
                    plan.skip(.recurringOccurrences, .occurrenceWithoutExpense)
                    continue
                }
                guard !deviceLinkedExpenses.contains(expenseID) else {
                    plan.skip(.recurringOccurrences, .occurrenceExpenseAlreadyLinked)
                    continue
                }
            }
            plan.recurringOccurrences.append(occurrence)
            plan.add(.recurringOccurrences)
        }

        // 支出：同じ ID が端末にあれば端末を残す。二重に数える支出は足さない
        var addedExpenseIDs: Set<UUID> = []
        var existingExpenseIDs: Set<UUID> = []
        for record in backup.expenses {
            if device.personalExpenseIDs.contains(record.id) || device.otherExpenseIDs.contains(record.id) {
                existingExpenseIDs.insert(record.id)
                plan.exists(.expenses)
                continue
            }
            if blockedExpenses.contains(record.id) {
                plan.skip(.expenses, .expenseOfDuplicateRecurringMonth)
                continue
            }
            guard let category = ExpenseCategory(rawValue: record.category) else { continue }
            plan.expenses.append(Expense(id: record.id, title: record.title, amount: record.amount, category: category,
                                         date: record.date, ownership: .personal, purpose: record.purpose, customCategoryName: record.customCategoryName))
            addedExpenseIDs.insert(record.id)
            plan.add(.expenses)
        }

        // 商品明細：足す支出の明細だけ。すでにある支出には差し込まない
        var grouped: [UUID: [PersonalBackup.LineItemRecord]] = [:]
        for record in backup.lineItems {
            if !backupExpenseIDs.contains(record.expenseID) {
                plan.skip(.lineItems, .lineItemWithoutExpense)
            } else if existingExpenseIDs.contains(record.expenseID) || device.lineItemIDs.contains(record.id) {
                plan.exists(.lineItems)
            } else if !addedExpenseIDs.contains(record.expenseID) {
                plan.skip(.lineItems, .lineItemOfSkippedExpense)
            } else {
                grouped[record.expenseID, default: []].append(record)
            }
        }
        for (expenseID, records) in grouped.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            let items = records
                .sorted { $0.sortOrder == $1.sortOrder ? $0.id.uuidString < $1.id.uuidString : $0.sortOrder < $1.sortOrder }
                .compactMap(PersonalBackupValidator.lineItem(from:))
            guard case .success(let normalized) = ExpenseLineItemRules.normalized(items), !normalized.isEmpty else { continue }
            plan.lineItems[expenseID] = normalized
            for _ in normalized { plan.add(.lineItems) }
        }

        // 月の予算：同じ月が端末にあれば端末を残す
        for record in backup.monthlyBudgets {
            if device.budgetMonths.contains(record.month) {
                plan.exists(.monthlyBudgets)
                continue
            }
            plan.monthlyBudgets[record.month] = MonthlyBudgetPlan(totalAmount: record.totalAmount, rawCategoryAmounts: record.categoryAmounts)
            plan.add(.monthlyBudgets)
        }
        return plan
    }
}
