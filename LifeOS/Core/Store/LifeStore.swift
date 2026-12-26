import Foundation
import Observation

/// アプリ内データの置き場。
/// アプリ本体では `LifeStore.persistent()` を使い、変更のたびに端末内へ保存する。
/// プレビューなどで `LifeStore()` を使った場合は保存しない（Mock のまま）。
/// Repository の窓口（Core/Repositories）にすべて適合している。Firebase 接続時は Firestore 版の Repository に差し替える。
@Observable
final class LifeStore {
    var items: [LifeItem]
    var expenses: [Expense]
    var budget: MonthlyBudget
    var lists: [LifeList]
    /// おまかせInbox（未整理の生活メモ）
    var inbox: [InboxItem]
    /// 暮らしメモリー
    var memories: [LifeMemory]
    /// 家事オートパイロットの候補
    var choreTemplates: [ChoreTemplate]
    private(set) var choreHouseholdSession = UUID()
    var choreViewerIsOwner = true
    private(set) var pendingChoreIDs: Set<UUID> = []
    var chorePartnerJoined = false
    var choreJoinedAt = Date.distantFuture
    /// 家事オートパイロットの今日の状態
    var autopilot: AutopilotDay?
    /// よく買うもの
    var frequentPurchases: [FrequentPurchase]
    /// 習慣（毎日くり返す。Calm Future 第3段階）
    var habits: [Habit]
    /// LifeOSからの提案に答えた記録（Calm Future 第3段階）
    var suggestionDecisions: [SuggestionDecision]
    /// 保証書（Premium「大切な書類」2026-10-13）。端末内にだけ保存する
    var warranties: [WarrantyDocument]
    /// 保証書の写真の情報（写真そのものは WarrantyAttachmentStorage が別のファイルに保存する）
    var warrantyAttachments: [WarrantyAttachment]

    /// 保証書の写真の保存先（テストでは一時フォルダに差し替える）
    @ObservationIgnored var warrantyStorage = WarrantyAttachmentStorage()

    /// true のとき、変更のたびに端末内へ保存する
    @ObservationIgnored private var persists = false

    /// パートナー共有（2026-10-11）：項目の変更を知らせる先（observeItems で登録）
    @ObservationIgnored private var itemObservers: [UUID: ([LifeItem]) -> Void] = [:]

    /// わが家で共有している ToDo・買い物（2026-10-28 Build 7）。Firestore から受け取る。
    /// 端末の life-store.json には保存しない（items とは別。個人データの保存の形は変えない）
    private(set) var householdItems: [LifeItem] = []
    /// 共有項目の保存を頼む先（SharedItemsService）。無ければ「わが家で共有」は選べない
    @ObservationIgnored weak var householdSync: HouseholdItemSyncing?
    /// 共有の保存の結果がまだ届いていない作成（2026-10-28 Build 9）。
    /// Firestore から空・古い一覧が届いても、結果が届くまでは画面から消さない
    @ObservationIgnored private var pendingHouseholdCreates: [LifeItem.ID: LifeItem] = [:]
    /// 一括登録だけが使う日ごとの結果。失敗時の保存先の切り替えを行わない作成も、この辞書で識別する。
    @ObservationIgnored private var monthlyShiftCompletions: [LifeItem.ID: (Bool) -> Void] = [:]
    /// 送信待ちの作成の数（確認用。2026-10-28 Build 10）
    var pendingHouseholdCreateCount: Int { pendingHouseholdCreates.count }

    /// わが家で共有している家計簿の支出（2026-11-01 Build 13）。Firestore から受け取る。
    /// 端末の life-store.json には保存しない（expenses は「自分だけ」の支出だけ）
    private(set) var householdExpenses: [Expense] = []
    /// 共有の支出の保存を頼む先（SharedExpensesService）。無ければ「わが家で共有」は選べない
    @ObservationIgnored weak var expenseSync: HouseholdExpenseSyncing?
    /// 共有の保存の結果がまだ届いていない支出の作成（空・古い一覧が届いても、結果が届くまでは画面から消さない）
    @ObservationIgnored private var pendingSharedExpenseCreates: [Expense.ID: Expense] = [:]
    var pendingSharedExpenseCreateCount: Int { pendingSharedExpenseCreates.count }
    /// 共有の支出の一覧を実際に入れ替えた回数（確認用。同じ一覧が届いても増えない）
    @ObservationIgnored private(set) var householdExpenseUpdateCount = 0
    /// 自分だけの支出の商品明細（2026-11-08 Build 21）。支出の ID ごと。端末の life-store.json に保存する
    /// （明細ID・商品名・数量・単価・金額・表示順だけ。レシートの写真・全文・候補・信頼度・位置は持たない）
    private(set) var expenseLineItems: [Expense.ID: [ExpenseLineItem]] = [:]
    /// わが家で共有の支出の商品明細（Build 21）。Firestore から受け取る。端末の life-store.json には保存しない
    private(set) var householdExpenseLineItems: [Expense.ID: [ExpenseLineItem]] = [:]
    /// 共有の作成の結果がまだ届いていない支出の明細（空・古い一覧が届いても、結果が届くまでは消さない）
    @ObservationIgnored private var pendingSharedLineItems: [Expense.ID: [ExpenseLineItem]] = [:]
    /// 共有項目の一覧を実際に入れ替えた回数（確認用。同じ一覧が届いても増えない）
    @ObservationIgnored private(set) var householdUpdateCount = 0
    /// 端末で登録した自作カテゴリー。共有するのは共有支出に選んだ名前だけ。
    private(set) var customExpenseCategories: [CustomExpenseCategory] = []
    /// 自分だけの月の予算（2026-11-10 Build 24）。月のキー（YYYY-MM）ごと。端末の life-store.json にだけ保存する（送らない）
    private(set) var personalMonthlyBudgets: [String: MonthlyBudgetPlan] = [:]
    /// わが家の共有予算（Build 24）。Firestore から受け取る。端末の life-store.json には保存しない
    private(set) var householdMonthlyBudgets: [String: MonthlyBudgetPlan] = [:]
    /// 自分だけの定期支出の設定と月ごとの状態（2026-11-11 Build 25）。端末の life-store.json にだけ保存する（送らない）
    private(set) var personalRecurringTemplates: [RecurringExpenseTemplate] = []
    private(set) var personalRecurringOccurrences: [String: RecurringOccurrence] = [:]
    /// わが家で共有の定期支出の設定と月ごとの状態（Build 25）。Firestore から受け取る。端末の life-store.json には保存しない
    private(set) var householdRecurringTemplates: [RecurringExpenseTemplate] = []
    private(set) var householdRecurringOccurrences: [String: RecurringOccurrence] = [:]
    /// 共有の保存の結果がまだ届いていない設定・月ごとの状態（Build 25。古い一覧が届いても、結果が届くまでは画面の内容を保つ）
    @ObservationIgnored private var pendingRecurringTemplates: [UUID: RecurringExpenseTemplate] = [:]
    @ObservationIgnored private var pendingRecurringOccurrences: [String: PendingRecurringOccurrence] = [:]
    /// 最後に Firestore から届いた月ごとの状態（保存が断られたときに戻す先。Build 25）
    @ObservationIgnored private var receivedRecurringOccurrences: [String: RecurringOccurrence] = [:]
    /// 最後に Firestore から届いた設定（Build 25）
    @ObservationIgnored private var receivedRecurringTemplates: [RecurringExpenseTemplate] = []

    /// 送信待ちの月ごとの状態（置く・消す）
    private enum PendingRecurringOccurrence {
        case set(RecurringOccurrence)
        case removed
    }

    /// 「わが家で共有」から「自分だけ」へ変えている途中の予定の UUID（Build 17）。
    /// 端末の life-store.json にも保存する（UUID だけ。外へは送らない）。共有の予定の削除がサーバーで確かめられるまで、
    /// - 同じ UUID の共有の予定が届いても、画面には出さない（自分だけの予定の1件だけを出す）
    /// - 同じ UUID の共有の予定が届いても、端末の自分だけの予定を片付けない（データを失わない）
    @ObservationIgnored private(set) var pendingPersonalConversions: Set<LifeItem.ID> = []
    /// この起動中に、自分だけへの変更のための削除を送った予定（同じ予定の削除は、1回の起動で1回だけ）
    @ObservationIgnored private var personalConversionDeletesSent: Set<LifeItem.ID> = []
    /// いちばん最近届いた共有の一覧にあった UUID（画面に出さないものも含む）
    @ObservationIgnored private var lastHouseholdSnapshotIDs: Set<LifeItem.ID> = []
    /// 共有項目を最初に登録した人（Build 19。起動中だけ。UID は持たない。life-store.json には保存しない）
    private(set) var householdRegistrants: [LifeItem.ID: ItemRegistrant] = [:]
    /// 共有カレンダーで受信済みの予定を、送信待ちの予定と区別する。端末には保存しない。
    private(set) var confirmedHouseholdEventIDs: Set<LifeItem.ID> = []

    /// 端末内に保存する形
    /// v2 で追加した項目は、以前の保存データには無いため Optional（無ければ Mock の例で始める）
    private struct Snapshot: Codable {
        var items: [LifeItem]
        var expenses: [Expense]
        var budget: MonthlyBudget
        var lists: [LifeList]
        var inbox: [InboxItem]?
        var memories: [LifeMemory]?
        var choreTemplates: [ChoreTemplate]?
        var autopilot: AutopilotDay?
        var frequentPurchases: [FrequentPurchase]?
        // Calm Future 第3段階で追加
        var habits: [Habit]?
        var suggestionDecisions: [SuggestionDecision]?
        // 保証書管理（2026-10-13）で追加。以前の保存データには無いため Optional（無ければ空）
        var warranties: [WarrantyDocument]?
        var warrantyAttachments: [WarrantyAttachment]?
        // Build 17 で追加：「自分だけ」へ変えている途中の予定の UUID（以前の保存データには無いため Optional）
        var personalConversionIDs: [UUID]?
        // Build 21 で追加：自分だけの支出の商品明細（以前の保存データには無いため Optional。読めない記録は飛ばす）
        var expenseLineItems: ExpenseLineItemRecords?
        // Build 24 で追加：自分だけの月の予算（以前の保存データには無いため Optional＝予算は未設定。読めない記録は飛ばす）
        var monthlyBudgets: MonthlyBudgetRecords?
        // Build 25 で追加：自分だけの定期支出の設定と月ごとの状態（以前の保存データには無いため Optional＝定期支出なし。読めない記録は飛ばす）
        var recurringExpenses: RecurringExpenseRecords?
        var customExpenseCategories: [CustomExpenseCategory]?
    }

    /// 保存ファイルの名前（AppState が既存の利用者かどうかを調べるときにも使う）
    static let fileName = "life-store.json"

    init(
        items: [LifeItem] = MockData.items(),
        expenses: [Expense] = MockData.expenses(),
        budget: MonthlyBudget = MockData.budget(),
        lists: [LifeList] = MockData.lists,
        inbox: [InboxItem] = MockData.inbox(),
        memories: [LifeMemory] = MockData.memories(),
        choreTemplates: [ChoreTemplate] = MockData.choreTemplates,
        autopilot: AutopilotDay? = nil,
        frequentPurchases: [FrequentPurchase] = MockData.frequentPurchases(),
        habits: [Habit] = MockData.habits(),
        suggestionDecisions: [SuggestionDecision] = [],
        warranties: [WarrantyDocument] = [],
        warrantyAttachments: [WarrantyAttachment] = []
    ) {
        self.items = items
        self.expenses = expenses
        self.budget = budget
        self.lists = lists
        self.inbox = inbox
        self.memories = memories
        self.choreTemplates = choreTemplates
        self.autopilot = autopilot
        self.frequentPurchases = frequentPurchases
        self.habits = habits
        self.suggestionDecisions = suggestionDecisions
        self.warranties = warranties
        self.warrantyAttachments = warrantyAttachments
    }

    /// 端末内に保存されたデータを読み込む。初回（保存がない）ときは Mock データで始めて保存する。
    static func persistent() -> LifeStore {
        persistent(startEmptyIfNoSavedData: false)
    }

    /// はじめての設定（2026-10-09）：端末内に保存されたデータを読み込む。
    /// 保存が無いとき、`startEmptyIfNoSavedData` が true なら空のデータ（`LifeStore.empty()`）で始める。
    /// 新しく使い始める人には見本（Mock）データを入れず、はじめての設定で本人のデータを作る。
    /// 保存済みのデータはこれまでどおりそのまま読み込む（以前の保存データに無い項目だけ、これまでどおり補う）。
    static func persistent(startEmptyIfNoSavedData: Bool) -> LifeStore {
        let store: LifeStore
        if let snapshot = LocalStorage.load(Snapshot.self, from: fileName) {
            store = LifeStore(
                items: snapshot.items,
                // Build 13：端末に保存されている支出は、すべて「自分だけ」として読む（以前の保存データには区別が無い）
                expenses: snapshot.expenses.map(Self.personalExpense),
                budget: snapshot.budget,
                lists: snapshot.lists,
                inbox: snapshot.inbox ?? MockData.inbox(),
                memories: snapshot.memories ?? MockData.memories(),
                choreTemplates: snapshot.choreTemplates ?? MockData.choreTemplates,
                autopilot: snapshot.autopilot,
                frequentPurchases: snapshot.frequentPurchases ?? MockData.frequentPurchases(),
                habits: snapshot.habits ?? migratedHabits(from: snapshot.items),
                suggestionDecisions: snapshot.suggestionDecisions ?? [],
                warranties: snapshot.warranties ?? [],
                warrantyAttachments: snapshot.warrantyAttachments ?? []
            )
            store.customExpenseCategories = snapshot.customExpenseCategories ?? []
            // Build 17：「自分だけ」へ変えている途中の予定（前回の起動で、共有の予定の削除が確かめられなかったもの）
            store.pendingPersonalConversions = Set(snapshot.personalConversionIDs ?? [])
            // Build 21：自分だけの支出の商品明細（以前の保存データには無い＝明細なし。支出そのものは変えない）
            store.expenseLineItems = Self.loadedLineItems(snapshot.expenseLineItems, personalIDs: Set(store.expenses.map(\.id)))
            // Build 24：自分だけの月の予算（以前の保存データには無い＝どの月も未設定。以前の「予算」の値は月の予算にしない）
            store.personalMonthlyBudgets = snapshot.monthlyBudgets?.budgets ?? [:]
            // Build 25：自分だけの定期支出（以前の保存データには無い＝定期支出なし）
            store.personalRecurringTemplates = snapshot.recurringExpenses?.templates ?? []
            store.personalRecurringOccurrences = Dictionary(
                (snapshot.recurringExpenses?.occurrences ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }
            )
        } else if startEmptyIfNoSavedData {
            store = LifeStore.empty()
        } else {
            store = LifeStore()
        }
        store.persists = true
        store.save()
        // 保証書：前回の途中で残った一時ファイルと、どの保証書からも参照されていない写真を消す
        store.cleanUpWarrantyFiles()
        return store
    }

    /// 端末へ保存する。
    /// - Returns: 保存できたら true（保存しない置き場＝テスト・プレビューでは、いつも true）
    @discardableResult
    private func save() -> Bool {
        notifyItemObservers()
        guard persists else { return true }
        return LocalStorage.save(snapshot(), to: Self.fileName)
    }

    /// 端末に保存する形を作る（Build 28：復元では、足したあとの候補で先に保存できるかを確かめるため、値を差し替えて作れるようにした。
    /// 何も渡さなければ今の値。保存の形は変えていない）
    private func snapshot(
        items: [LifeItem]? = nil,
        inbox: [InboxItem]? = nil,
        memories: [LifeMemory]? = nil,
        habits: [Habit]? = nil,
        expenses: [Expense]? = nil,
        lineItems: [Expense.ID: [ExpenseLineItem]]? = nil,
        monthlyBudgets: [String: MonthlyBudgetPlan]? = nil,
        recurringTemplates: [RecurringExpenseTemplate]? = nil,
        recurringOccurrences: [String: RecurringOccurrence]? = nil,
        customCategories: [CustomExpenseCategory]? = nil
    ) -> Snapshot {
        let items = items ?? self.items
        let expenses = expenses ?? self.expenses
        let lineItems = lineItems ?? expenseLineItems
        let monthlyBudgets = monthlyBudgets ?? personalMonthlyBudgets
        let recurringTemplates = recurringTemplates ?? personalRecurringTemplates
        let recurringOccurrences = recurringOccurrences ?? personalRecurringOccurrences
        let customCategories = customCategories ?? customExpenseCategories
        return Snapshot(
            items: items,
            expenses: expenses,
            budget: budget,
            lists: lists,
            inbox: inbox ?? self.inbox,
            memories: memories ?? self.memories,
            choreTemplates: choreTemplates,
            autopilot: autopilot,
            frequentPurchases: frequentPurchases,
            habits: habits ?? self.habits,
            suggestionDecisions: suggestionDecisions,
            warranties: warranties,
            warrantyAttachments: warrantyAttachments,
            personalConversionIDs: pendingPersonalConversions.isEmpty
                ? nil
                : pendingPersonalConversions.sorted { $0.uuidString < $1.uuidString },
            expenseLineItems: lineItemRecordsForSaving(expenses: expenses, lineItems: lineItems),
            monthlyBudgets: monthlyBudgets.isEmpty ? nil : MonthlyBudgetRecords(budgets: monthlyBudgets),
            recurringExpenses: recurringTemplates.isEmpty ? nil : RecurringExpenseRecords(
                templates: recurringTemplates,
                occurrences: recurringOccurrences.values.sorted { $0.id < $1.id }
            ),
            customExpenseCategories: customCategories.isEmpty ? nil : customCategories
        )
    }

    // MARK: - 個人データのバックアップ・復元（2026-12-07 Build 28。docs/BUILD_28_PERSONAL_BACKUP_RESTORE.md）

    /// 「自分だけ」と判定できる、確定済みの予定・ToDo・買い物（送信待ち・切り替えの途中・共有にも同じ ID があるものは入れない。
    /// 以前の保存データで「共有」となっている端末の項目を、自分だけに読み替えない）
    private var backupItems: [LifeItem] {
        let householdIDs = Set(householdItems.map(\.id))
        return items.filter { item in
            item.ownership == .personal
                && (PersonalBackupValidator.itemKinds.contains(item.kind) || (item.kind == .chore && item.chorePlan != nil))
                && !pendingPersonalConversions.contains(item.id)
                && pendingHouseholdCreates[item.id] == nil
                && !householdIDs.contains(item.id)
        }
    }

    /// 「自分だけ」の確定済みの支出（共有への切り替えの途中・共有にも同じ ID があるものは入れない）
    private var backupExpenses: [Expense] {
        let householdIDs = Set(householdExpenses.map(\.id))
        return expenses.filter { expense in
            expense.ownership == .personal
                && pendingSharedExpenseCreates[expense.id] == nil
                && !householdIDs.contains(expense.id)
        }
    }

    /// 個人データのバックアップを作る（決まった項目だけ。端末のデータは変えない。外へは送らない）
    func makePersonalBackup(now: Date = LifeCalendar.now) -> PersonalBackup {
        let items = backupItems.sorted { $0.id.uuidString < $1.id.uuidString }
        let expenses = backupExpenses.sorted { $0.id.uuidString < $1.id.uuidString }
        let expenseIDs = Set(expenses.map(\.id))
        let lineItems = expenseLineItems
            .filter { expenseIDs.contains($0.key) }
            .sorted { $0.key.uuidString < $1.key.uuidString }
            .flatMap { expenseID, records in
                records.sorted { $0.sortOrder < $1.sortOrder }.map { item in
                    PersonalBackup.LineItemRecord(
                        id: item.id, expenseID: expenseID, name: item.name,
                        quantity: item.quantity.map(ExpenseLineItemRules.text(for:)), unitPrice: item.unitPrice,
                        amount: item.amount, sortOrder: item.sortOrder
                    )
                }
            }
        let templates = personalRecurringTemplates.filter { $0.ownership == .personal }.sorted { $0.id.uuidString < $1.id.uuidString }
        let templateIDs = Set(templates.map(\.id))
        // Build 29：用途が1件でもあれば版 2（Build 28 のアプリは読まない＝用途が黙って消えない）。無ければ版 1
        let containsPurpose = expenses.contains { $0.purpose != nil }
        var backup = PersonalBackup(
            app: PersonalBackup.appIdentifier,
            kind: PersonalBackup.kindIdentifier,
            formatVersion: containsPurpose ? PersonalBackup.purposeFormatVersion : PersonalBackup.currentFormatVersion,
            createdAt: now,
            items: items.map { item in
                PersonalBackup.Item(
                    id: item.id, title: item.title, kind: item.kind.rawValue, date: item.date, hasTime: item.hasTime,
                    assignee: item.assignee?.rawValue, isCompleted: item.isCompleted, deferredTo: item.deferredTo,
                    droppedAt: item.droppedAt, softTime: item.softTime?.rawValue,
                    eventColor: item.eventColor, scheduleKind: item.scheduleKind, chorePlan: item.chorePlan, choreHistory: item.choreHistory
                )
            },
            expenses: expenses.map { expense in
                PersonalBackup.ExpenseRecord(id: expense.id, title: expense.title, amount: expense.amount,
                                             category: expense.category.rawValue, date: expense.date, purpose: expense.purpose,
                                             customCategoryName: expense.customCategoryName)
            },
            lineItems: lineItems,
            monthlyBudgets: personalMonthlyBudgets.sorted { $0.key < $1.key }.map { month, plan in
                PersonalBackup.BudgetRecord(month: month, totalAmount: plan.totalAmount, categoryAmounts: plan.categoryAmounts)
            },
            recurringTemplates: templates.map { template in
                PersonalBackup.RecurringTemplateRecord(
                    id: template.id, title: template.title, expectedAmount: template.expectedAmount,
                    category: template.category.rawValue, dueDay: template.dueDay,
                    startMonthKey: template.startMonthKey, isActive: template.isActive
                )
            },
            recurringOccurrences: personalRecurringOccurrences.values
                .filter { templateIDs.contains($0.templateID) }
                .sorted { $0.id < $1.id }
                .map { occurrence in
                    PersonalBackup.RecurringOccurrenceRecord(templateID: occurrence.templateID, monthKey: occurrence.monthKey,
                                                              status: occurrence.status.rawValue, expenseID: occurrence.expenseID)
                },
            customExpenseCategories: customExpenseCategories.isEmpty ? nil : customExpenseCategories
        )
        if backup.usesCalendarAndCategoryFields {
            backup.formatVersion = PersonalBackup.calendarAndCategoriesFormatVersion
        }
        if items.contains(where: { $0.chorePlan != nil }) { backup.formatVersion = PersonalBackup.choresFormatVersion }
        return backup
    }

    /// 競合を調べるための端末の今の状態（ID だけ）
    var personalBackupDeviceState: PersonalBackupDeviceState {
        var state = PersonalBackupDeviceState()
        state.itemIDs = Set(items.map(\.id))
            .union(householdItems.map(\.id))
            .union(pendingHouseholdCreates.keys)
            .union(pendingPersonalConversions)
        state.personalExpenseIDs = Set(expenses.map(\.id))
        state.customExpenseCategories = customExpenseCategories
        state.otherExpenseIDs = Set(householdExpenses.map(\.id)).union(pendingSharedExpenseCreates.keys)
        state.lineItemIDs = Set(expenseLineItems.values.flatMap { $0.map(\.id) })
            .union(householdExpenseLineItems.values.flatMap { $0.map(\.id) })
        state.budgetMonths = Set(personalMonthlyBudgets.keys)
        state.personalTemplateIDs = Set(personalRecurringTemplates.map(\.id))
        state.otherTemplateIDs = Set(householdRecurringTemplates.map(\.id))
        state.occurrences = Dictionary(uniqueKeysWithValues: personalRecurringOccurrences.map { ($0.key, $0.value.expenseID) })
        return state
    }

    /// バックアップから復元する（足りない分を足すだけ）。確定のときに、端末の今の状態で競合をもう一度調べてから足す。
    /// 足したあとの候補を、先に端末のファイルへ保存できたときだけ画面の状態に入れる（保存できなければ、ファイルも画面も変えない）。
    /// 共有・送信には何も頼まない（足すのは「自分だけ」の記録だけ）
    func restorePersonalBackup(_ backup: PersonalBackup) -> Result<PersonalBackupPlan, PersonalBackupError> {
        if let problem = PersonalBackupValidator.problem(in: backup) { return .failure(.invalidValue(problem)) }
        let plan = PersonalBackupPlanner.plan(backup, device: personalBackupDeviceState)
        guard plan.addedTotal > 0 else { return .success(plan) }
        let newItems = items + plan.items
        let newExpenses = expenses + plan.expenses
        let newCustomCategories = customExpenseCategories + plan.customExpenseCategories
        var newLineItems = expenseLineItems
        for (expenseID, lineItems) in plan.lineItems where newLineItems[expenseID] == nil {
            newLineItems[expenseID] = lineItems
        }
        var newBudgets = personalMonthlyBudgets
        for (month, budget) in plan.monthlyBudgets where newBudgets[month] == nil {
            newBudgets[month] = budget
        }
        let newTemplates = personalRecurringTemplates + plan.recurringTemplates
        var newOccurrences = personalRecurringOccurrences
        for occurrence in plan.recurringOccurrences where newOccurrences[occurrence.id] == nil {
            newOccurrences[occurrence.id] = occurrence
        }
        if persists {
            let candidate = snapshot(items: newItems, expenses: newExpenses, lineItems: newLineItems, monthlyBudgets: newBudgets,
                                     recurringTemplates: newTemplates, recurringOccurrences: newOccurrences, customCategories: newCustomCategories)
            guard LocalStorage.save(candidate, to: Self.fileName) else { return .failure(.saveFailed) }
        }
        // 保存できたので、画面の状態に入れる
        items = newItems
        expenses = newExpenses
        customExpenseCategories = newCustomCategories
        expenseLineItems = newLineItems
        personalMonthlyBudgets = newBudgets
        personalRecurringTemplates = newTemplates
        personalRecurringOccurrences = newOccurrences
        notifyItemObservers()
        return .success(plan)
    }

    // MARK: - 監視（パートナー共有 2026-10-11）

    /// 項目の変更を監視する（LifeItemRepository）。変更を保存するたびに、今の一覧で呼ぶ
    func observeItems(_ onChange: @escaping ([LifeItem]) -> Void) -> RepositoryObservation {
        let id = UUID()
        itemObservers[id] = onChange
        onChange(items)
        return RepositoryObservation { [weak self] in
            self?.itemObservers[id] = nil
        }
    }

    private func notifyItemObservers() {
        guard !itemObservers.isEmpty else { return }
        let current = items
        for observer in itemObservers.values {
            observer(current)
        }
    }

    /// 新しく使い始める人の空のデータ（保存しない。保存は persistent から）。
    /// 予定・支出・リスト・Inbox・暮らしメモリー・よく買うもの・習慣は空。予算は 0 円。
    /// 新しい解釈：家事オートパイロットの候補（ゴミをまとめる 等）は本人の記録ではなく「今日の余力」の選択肢なので残す。
    static func empty(now: Date = LifeCalendar.now) -> LifeStore {
        LifeStore(
            items: [],
            expenses: [],
            budget: MonthlyBudget(month: LifeCalendar.startOfMonth(now), spent: 0, budget: 0),
            lists: [],
            inbox: [],
            memories: [],
            choreTemplates: MockData.choreTemplates,
            autopilot: nil,
            frequentPurchases: [],
            habits: [],
            suggestionDecisions: []
        )
    }

    /// 開発用：保存したデータを捨てて、今日の日付の Mock データに戻す
    /// 保証書（2026-10-13）は利用者の書類のため、ここでは消さない（Mock の保証書は無い）
    func resetToMock() {
        items = MockData.items()
        expenses = MockData.expenses()
        budget = MockData.budget()
        lists = MockData.lists
        inbox = MockData.inbox()
        memories = MockData.memories()
        choreTemplates = MockData.choreTemplates
        autopilot = nil
        frequentPurchases = MockData.frequentPurchases()
        habits = MockData.habits()
        suggestionDecisions = []
        expenseLineItems = [:]
        customExpenseCategories = []
        personalMonthlyBudgets = [:]
        personalRecurringTemplates = []
        personalRecurringOccurrences = [:]
        save()
    }

    /// 第3段階より前の保存データ：日付つきの習慣の項目（水を飲む など）から、毎日くり返す習慣を作る。
    /// もとの項目は消さない（カレンダーのその日には今までどおり出る）。今日画面では同じ名前の習慣として表示する。
    /// 習慣の項目が無ければ Mock の習慣で始める。
    static func migratedHabits(from items: [LifeItem]) -> [Habit] {
        let habitItems = items.filter { $0.isHabit && !$0.isDropped }
        guard !habitItems.isEmpty else { return MockData.habits() }
        var titles: [String] = []
        for item in habitItems where !titles.contains(item.title) {
            titles.append(item.title)
        }
        return titles.map { title in
            let sameTitle = habitItems.filter { $0.title == title }
            let startedAt = sameTitle.map(\.displayDate).min() ?? LifeCalendar.now
            let doneDays = sameTitle.filter(\.isCompleted).map { LifeCalendar.startOfDay($0.displayDate) }
            return Habit(
                title: title,
                isLight: MockData.lightHabitTitles.contains(title),
                startedAt: startedAt,
                doneDays: Array(Set(doneDays))
            )
        }
    }

    // MARK: - 項目

    func toggleCompletion(of id: LifeItem.ID) {
        toggleCompletion(of: id, at: LifeCalendar.now)
    }

    /// 完了を切り替える。暮らしメモリーから追加した項目なら、完了で「前回」の記録を残し、取り消しで記録を消す。
    /// わが家の共有項目なら、共有の保存先へ送る（2026-10-28）
    func toggleCompletion(of id: LifeItem.ID, at now: Date) {
        if let i = householdItems.firstIndex(where: { $0.id == id && $0.chorePlan != nil }) {
            let previous = householdItems[i].currentChore(at: now, viewerIsOwner: choreViewerIsOwner)
            var item = previous
            item.toggleChoreRecord(at: now, owner: choreViewerIsOwner)
            householdItems[i] = item
            householdSync?.updateChoreCompletion(item, previous: previous)
            return
        }
        if updateHouseholdItem(id, at: now, { $0.isCompleted.toggle() }) { return }
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        if items[index].chorePlan != nil {
            var updated = items
            updated[index] = updated[index].currentChore(at: now, viewerIsOwner: true)
            updated[index].toggleChoreRecord(at: now, owner: true)
            guard !persists || LocalStorage.save(snapshot(items: updated), to: Self.fileName) else { return }
            items = updated
            notifyItemObservers()
            return
        }
        items[index].isCompleted.toggle()
        let item = items[index]
        if let memoryID = item.memoryID, let memoryIndex = memories.firstIndex(where: { $0.id == memoryID }) {
            var history = memories[memoryIndex].history ?? []
            history.removeAll { $0.itemID == item.id }
            if item.isCompleted {
                // 新しい解釈：この端末で完了した人を「対応した人」とする。パートナー担当の項目はパートナー。
                // TODO: 共有の同期をつないだら、実際に完了したメンバーを記録する。
                history.append(MemoryRecord(date: now, by: item.assignee == .partner ? .partner : .me, itemID: item.id))
            }
            memories[memoryIndex].history = history
        }
        save()
    }

    func add(_ newItems: [LifeItem]) {
        items.append(contentsOf: newItems)
        registerHabits(from: newItems)
        save()
    }

    /// 習慣の追加・編集（2026-10-08）：種類「習慣」で追加した項目（Inbox の修正・詳しく整える など）は、
    /// 毎日くり返す習慣としても登録する。習慣の id は項目と同じにして、「元に戻す」で項目と一緒に消せるようにする。
    /// 同じ名前の習慣がすでにあれば登録しない。
    private func registerHabits(from newItems: [LifeItem]) {
        habits = habitsAdding(newItems)
    }

    private func habitsAdding(_ newItems: [LifeItem]) -> [Habit] {
        var updated = habits
        for item in newItems where item.isHabit && !updated.contains(where: { $0.title == item.title }) {
            updated.append(Habit(id: item.id, title: item.title, startedAt: item.date))
        }
        return updated
    }

    /// 指定日に表示する項目（フィルター適用・時刻のあるものを先に、その後にタスク）
    /// 「あとで」「未完了救済」で回した項目は、回した先の日に表示する（元の日付は変えない）。
    /// 「もうやらない」にした項目は出さない。
    func items(on day: Date, scope: ScopeFilter) -> [LifeItem] {
        items(on: day, scope: scope, asOf: LifeCalendar.now)
    }

    func items(on day: Date, scope: ScopeFilter, asOf: Date) -> [LifeItem] {
        visibleItems(asOf: asOf)
            .filter { !$0.isDropped && LifeCalendar.isSameDay($0.displayDate, day) && scope.includes($0.ownership) }
            .sorted { lhs, rhs in
                if lhs.showsTime != rhs.showsTime { return lhs.showsTime }
                return lhs.displayDate < rhs.displayDate
            }
    }

    /// やることの「今日」（2026-10-28 Build 10。docs/BUILD_10_PERFORMANCE_AND_TODO_CONSISTENCY.md）。
    /// 今日画面と同じ正本（visibleItems：端末の項目＋わが家の共有項目＋送信待ち。同じ ID は1回だけ）から絞る：
    /// - その日に表示する項目（今日の流れと同じ日付の決まり：「あとで」で回した先の日＝displayDate）
    /// - それより前に残っている未完了の項目（今日画面の「昨日残ったもの」と同じ。やることから消えないように）
    /// - 習慣・予定・「もうやらない」は出さない。完了は「完了」の切り替えで出す
    func taskItems(dueOn day: Date, scope: ScopeFilter) -> [LifeItem] {
        let start = LifeCalendar.startOfDay(day)
        return visibleItems(asOf: day).filter { item in
            item.isTask && !item.isHabit && !item.isDropped && scope.includes(item.ownership)
                && (LifeCalendar.isSameDay(item.displayDate, day) || (!item.isCompleted && item.displayDate < start))
        }
    }

    /// 未完了救済：指定日より前に残っている未完了のタスク（習慣は除く）
    func leftovers(before day: Date, scope: ScopeFilter) -> [LifeItem] {
        let start = LifeCalendar.startOfDay(day)
        return visibleItems(asOf: day)
            .filter { item in
                item.isTask && !item.isHabit && !item.isCompleted && !item.isDropped
                    && item.displayDate < start && scope.includes(item.ownership)
            }
            .sorted { $0.displayDate < $1.displayDate }
    }

    /// あとで・未完了救済：表示先の日時を変える（元の日付 `date` は変えない）
    func reschedule(_ id: LifeItem.ID, to date: Date) {
        reschedule(id, to: date, now: LifeCalendar.now)
    }

    func reschedule(_ id: LifeItem.ID, to date: Date, now: Date) {
        if updateHouseholdItem(id, at: now, { $0.deferredTo = date }) { return }
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index] = items[index].currentChore(at: now, viewerIsOwner: true)
        items[index].deferredTo = date
        save()
    }

    /// もうやらない：削除せず、一覧に出さないだけにする
    func drop(_ id: LifeItem.ID, at date: Date = LifeCalendar.now) {
        if updateHouseholdItem(id, at: date, { $0.droppedAt = date }) { return }
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index] = items[index].currentChore(at: date, viewerIsOwner: true)
        items[index].droppedAt = date
        save()
    }

    /// パートナーと共有：自分の項目を共有にする（担当は「どちらでも」）
    func share(_ id: LifeItem.ID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].ownership = .shared
        items[index].assignee = .either
        save()
    }

    // MARK: - 編集・削除（2026-10-28）

    /// 名前を変える（端末の項目も、わが家の共有項目も）。空白だけの名前は受け付けない
    @discardableResult
    func rename(_ id: LifeItem.ID, to title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if updateHouseholdItem(id, { $0.title = trimmed }) { return true }
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        let previousTitle = items[index].title
        items[index].title = trimmed
        if save() { return true }
        items[index].title = previousTitle
        return false
    }

    /// 予定のタイトル・日付・終日／時刻を変更する（Build 15）。ID と保存先は変えない。
    /// 共有の予定は Firestore へ送り、個人の予定は端末だけに保存する。
    @discardableResult
    func updateEvent(_ updated: LifeItem) -> Bool {
        let trimmed = updated.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard updated.kind == .event, !trimmed.isEmpty else { return false }
        if householdItems.contains(where: { $0.id == updated.id && $0.kind == .event }) {
            return updateHouseholdItem(updated.id) { item in
                item.title = trimmed
                item.date = updated.date
                item.hasTime = updated.hasTime
                item.eventColor = updated.eventColor
                item.scheduleKind = updated.scheduleKind
                item.deferredTo = nil
            }
        }
        guard let index = items.firstIndex(where: { $0.id == updated.id && $0.kind == .event }) else { return false }
        items[index].title = trimmed
        items[index].date = updated.date
        items[index].hasTime = updated.hasTime
        items[index].eventColor = updated.eventColor
        items[index].scheduleKind = updated.scheduleKind
        items[index].deferredTo = nil
        save()
        return true
    }

    // MARK: - 予定の保存先の変更（Build 17。docs/BUILD_17_EVENT_DESTINATION_SWITCH.md）

    /// 予定の編集を保存する。保存先（自分だけ／わが家で共有）も変えられる。UUID は変えない（2件にしない）。
    /// - 保存先が同じ：これまでどおり（Build 15 の `updateEvent`）
    /// - 自分だけ → わが家で共有：編集後の内容を端末の同じ予定へ保存してから、同じ UUID で Firestore への作成を始める。
    ///   サーバーで保存が確かめられるまで端末の予定は消さない。断られたら、編集後の予定が「自分だけ」として1件残る
    /// - わが家で共有 → 自分だけ：編集後の予定を同じ UUID で端末へ先に保存し、保存できたことを確かめてから
    ///   共有の予定を1回だけ消す。削除が確かめられるまで、同じ UUID の共有の予定は画面に出さず、端末の予定も消さない
    ///   （わが家の設定で「予定」がオフでもできる）
    @discardableResult
    func saveEvent(_ updated: LifeItem, destination: SaveDestination) -> EventSaveOutcome {
        let trimmed = updated.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard updated.kind == .event, !trimmed.isEmpty else { return .failed(EventSaveOutcome.notSavedMessage) }
        let isShared = householdItems.contains { $0.id == updated.id && $0.kind == .event }
        let isPersonal = items.contains { $0.id == updated.id && $0.kind == .event }
        guard isShared || isPersonal else { return .failed(EventSaveOutcome.notSavedMessage) }
        switch (isShared ? SaveDestination.household : .personal, destination) {
        case (.personal, .personal), (.household, .household):
            return updateEvent(updated) ? .saved : .failed(EventSaveOutcome.notSavedMessage)
        case (.personal, .household):
            return makeEventShared(updated)
        case (.household, .personal):
            return makeEventPersonal(updated, title: trimmed)
        }
    }

    /// 自分だけ → わが家で共有
    private func makeEventShared(_ updated: LifeItem) -> EventSaveOutcome {
        guard let sync = householdSync else { return .failed(EventSharingBlock.notConnected.message) }
        if let block = sync.eventSharingBlock { return .failed(block.message) }
        guard canShareInHousehold(.event), HouseholdItemPolicy.canShare(updated) else {
            return .failed(EventSharingBlock.eventOff.message)
        }
        if pendingPersonalConversions.contains(updated.id) {
            // 前の「自分だけ」への変更で、共有の予定がまだサーバーに残っている：重ねて作らない
            guard !lastHouseholdSnapshotIDs.contains(updated.id) else { return .failed(EventSaveOutcome.conversionInProgressMessage) }
            // 共有の予定はもう無い（削除の結果だけが届かなかった）：印を外して進める
            pendingPersonalConversions.remove(updated.id)
        }
        // 1. 編集後のタイトル・日付・終日／時刻を、端末の同じ予定へ保存する
        guard updateEvent(updated) else { return .failed(EventSaveOutcome.notSavedMessage) }
        // 2. 同じ UUID で Firestore への作成を始める（確かめられてから端末の予定を片付ける。SharedItemsService）
        guard convertToHousehold(updated.id) else { return .failed(EventSharingBlock.notConnected.message) }
        return .sharingStarted
    }

    /// わが家で共有 → 自分だけ
    private func makeEventPersonal(_ updated: LifeItem, title: String) -> EventSaveOutcome {
        guard let shared = householdItems.first(where: { $0.id == updated.id && $0.kind == .event }),
              let sync = householdSync, sync.canDeleteHouseholdItems else {
            return .failed(EventSaveOutcome.notJoinedMessage)
        }
        let id = shared.id
        var edited = shared
        edited.title = title
        edited.date = updated.date
        edited.hasTime = updated.hasTime
        edited.deferredTo = nil
        let personal = Self.personalCopy(edited)
        let previous = items
        // 1. 編集後の予定を、同じ UUID で端末へ先に保存する
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index] = personal
        } else {
            items.append(personal)
        }
        pendingPersonalConversions.insert(id)
        guard save() else {
            // 端末に保存できなかった：何も変えず、共有のまま残す（共有の予定は消さない）
            items = previous
            pendingPersonalConversions.remove(id)
            return .failed(EventSaveOutcome.deviceSaveFailedMessage)
        }
        // 2. 保存できたので、共有の予定を1回だけ消す（結果は finishPersonalConversion へ。失敗しても端末の予定は残る）
        householdItems.removeAll { $0.id == id }
        pendingHouseholdCreates[id] = nil
        personalConversionDeletesSent.insert(id)
        sync.deleteHouseholdItemForPersonalConversion(id)
        return .madePersonal
    }

    /// 自分だけへの変更で、共有の予定の削除がサーバーで確かめられた（SharedItemsService から）
    func finishPersonalConversion(_ id: LifeItem.ID) {
        guard pendingPersonalConversions.remove(id) != nil else { return }
        save()
    }

    /// 「自分だけ」へ変えている途中の予定の数（確認用）
    var pendingPersonalConversionCount: Int { pendingPersonalConversions.count }

    /// 前の起動で消せなかった共有の予定を、この起動で1回だけ消す（くり返し送らない）
    private func retryPersonalConversionDeletes(_ ids: Set<LifeItem.ID>) {
        let retry = ids.subtracting(personalConversionDeletesSent)
        guard !retry.isEmpty, let sync = householdSync, sync.canDeleteHouseholdItems else { return }
        for id in retry.sorted(by: { $0.uuidString < $1.uuidString }) {
            personalConversionDeletesSent.insert(id)
            sync.deleteHouseholdItemForPersonalConversion(id)
        }
    }

    /// ToDoの名前と日付を変更する（Build 15）。ID と保存先は変えない。
    /// 明示して日付を選んだときは「あとで」の表示先を解除し、新しい日付を正本にする。
    @discardableResult
    func updateTodo(_ updated: LifeItem, changesDate: Bool = true) -> Bool {
        let trimmed = updated.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard updated.kind == .todo, !trimmed.isEmpty else { return false }
        let day = LifeCalendar.startOfDay(updated.date)
        if householdItems.contains(where: { $0.id == updated.id && $0.kind == .todo }) {
            return updateHouseholdItem(updated.id) { item in
                item.title = trimmed
                item.date = day
                item.hasTime = false
                item.deferredTo = nil
            }
        }
        guard let index = items.firstIndex(where: { $0.id == updated.id && $0.kind == .todo }) else { return false }
        let previous = items[index]
        items[index].title = trimmed
        if changesDate {
            items[index].date = day
            items[index].hasTime = false
            items[index].deferredTo = nil
        }
        items[index].todoReminderAt = updated.todoReminderAt
        if save() { return true }
        items[index] = previous
        return false
    }

    /// 削除する（利用者が編集画面で「削除」を選んだときだけ）。わが家の共有項目なら、相手の画面からも消える
    /// 予定を1件だけ消す（カレンダーの「予定を削除」。2026-11-01 Build 13・14）。
    /// - 自分だけの予定：端末から消して保存する（アプリを開き直しても戻らない）
    /// - わが家で共有している予定（Build 14）：Firestore の共有項目を1回だけ消す（予定がオフでも消せる）。端末には保存しない
    /// - 予定でない項目（ToDo・買い物・家事など）は、ここからは消さない
    /// 通知は MainTabView が予定の変化で予約し直す
    /// - Returns: 消したら true
    @discardableResult
    func deleteEvent(_ id: LifeItem.ID) -> Bool {
        if let shared = householdItems.first(where: { $0.id == id }) {
            guard shared.kind == .event else { return false }
            deleteHouseholdItem(id)
            return true
        }
        guard items.contains(where: { $0.id == id && $0.kind == .event }) else { return false }
        items.removeAll { $0.id == id && $0.kind == .event }
        save()
        return true
    }

    /// 予定を新しく「わが家で共有」にできない理由（できるなら nil。Build 14）
    var eventSharingBlock: EventSharingBlock? {
        guard let householdSync else { return .notConnected }
        return householdSync.eventSharingBlock
    }

    /// わが家で共有している予定（ローカル通知の予約に使う。端末には保存しない。Build 14）
    var householdEvents: [LifeItem] {
        householdItems.filter { $0.kind == .event && !$0.isDropped }
    }

    /// ローカル通知を予約する項目：端末の項目＋わが家で共有している予定（同じ ID は1つだけ。Build 14）。
    /// 共有の ToDo・買い物は入れない（これまでどおり。共有の通知はプッシュ通知で届く）
    var notificationItems: [LifeItem] {
        let events = householdEvents
        guard !events.isEmpty else { return items }
        let sharedIDs = Set(events.map(\.id))
        return items.filter { !sharedIDs.contains($0.id) } + events
    }

    func deleteItem(_ id: LifeItem.ID) {
        if isHouseholdItem(id) {
            deleteHouseholdItem(id)
            return
        }
        guard items.contains(where: { $0.id == id }) else { return }
        items.removeAll { $0.id == id }
        save()
    }

    // MARK: - わが家で共有（2026-10-28 Build 7。docs/SHARED_TODO_SHOPPING_FOUNDATION.md）

    /// 画面に出す項目：端末の項目＋わが家の共有項目。
    /// 同じ ID（共有へ変換中）なら共有の方だけを出す（二重に出さない）
    var visibleItems: [LifeItem] { visibleItems(asOf: LifeCalendar.now) }

    func visibleItems(asOf day: Date) -> [LifeItem] {
        let raw = combinedItems
        guard raw.contains(where: { $0.chorePlan != nil }) else { return raw }
        return raw.map { $0.currentChore(at: day, viewerIsOwner: choreViewerIsOwner) }
    }

    private var combinedItems: [LifeItem] {
        guard !householdItems.isEmpty else { return items }
        let sharedIDs = Set(householdItems.map(\.id))
        return items.filter { !sharedIDs.contains($0.id) } + householdItems
    }

    /// 最初に登録した人（Build 19）。端末の項目（自分だけ）は「自分」。
    /// 共有の項目は Firestore の createdBy から決めた値（送信待ちの自分の作成は「自分」、分からなければ「不明」）
    func registrant(of item: LifeItem) -> ItemRegistrant {
        guard isHouseholdItem(item.id) else { return .me }
        if let registrant = householdRegistrants[item.id] { return registrant }
        return pendingHouseholdCreates[item.id] != nil ? .me : .unknown
    }

    /// わが家の共有項目か（共有マークを出す）
    func isHouseholdItem(_ id: LifeItem.ID) -> Bool {
        householdItems.contains { $0.id == id }
    }

    /// その種類で「わが家で共有」を選べるか（ToDo・買い物で、わが家の設定でオン）
    func canShareInHousehold(_ kind: LifeItemKind) -> Bool {
        (kind == .chore || HouseholdItemPolicy.kinds.contains(kind)) && (householdSync?.allowsSharing(kind) ?? false)
    }

    /// 新しい項目を、選んだ保存先へ追加する。
    /// 「わが家で共有」は、共有できる種類（予定・ToDo・買い物）で、わが家の設定でオンのときだけ。それ以外は「自分だけ」として端末に保存する。
    /// - Returns: わが家で共有した件数
    @discardableResult
    func add(_ newItems: [LifeItem], destination: SaveDestination) -> Int {
        guard destination == .household else {
            add(newItems.map(Self.personalCopy))
            return 0
        }
        var local: [LifeItem] = []
        var sharedCount = 0
        for item in newItems {
            if let sync = householdSync, canShareInHousehold(item.kind), HouseholdItemPolicy.canShare(item) {
                enqueueHouseholdCreate(item, using: sync)
                sharedCount += 1
            } else {
                local.append(Self.personalCopy(item))
            }
        }
        if !local.isEmpty { add(local) }
        return sharedCount
    }

    private func enqueueHouseholdCreate(_ item: LifeItem, using sync: HouseholdItemSyncing, convertingLocal: Bool = false) {
        let shared = Self.householdCopy(of: item)
        householdItems.append(shared)
        pendingHouseholdCreates[shared.id] = shared
        sync.createHouseholdItem(shared, convertingLocal: convertingLocal)
    }

    /// 開いたときと同じわが家・完了記録に対してだけ送る。
    @discardableResult
    func thankForChore(_ activity: ChoreActivity, session: UUID) -> Bool {
        guard activity.shared, !activity.mine, session == choreHouseholdSession,
              !pendingChoreIDs.contains(activity.itemID), chorePartnerJoined, activity.record.at >= choreJoinedAt, let sync = householdSync,
              sync.canDeleteHouseholdItems, let i = householdItems.firstIndex(where: { $0.id == activity.itemID }),
              var record = householdItems[i].choreHistory?[activity.key], record == activity.record,
              record.owner != choreViewerIsOwner, !record.thanked else { return false }
        record.thanked = true
        householdItems[i].choreHistory?[activity.key] = record
        sync.thankForChore(activity)
        return true
    }

    /// 保存先は作成時に決める。共有が使えない場合、個人用に振り替えない。
    func saveChore(_ draft: ChoreDraft, now: Date = LifeCalendar.now) -> String? {
        let current = combinedItems.first { $0.id == draft.id }
        let shared = draft.destination == .household
        if shared && draft.householdSession != choreHouseholdSession {
            return "わが家が変わりました。保存先を確認してもう一度開いてください。"
        }
        if let original = draft.original {
            guard let current, current.kind == .chore, current.chorePlan == original.chorePlan,
                  current.title == original.title, current.ownership == original.ownership,
                  shared == isHouseholdItem(draft.id), shared == (current.ownership == .shared)
            else { return "家事が変更または削除されました。もう一度開いてください。" }
        } else if current != nil { return "登録済みです。" }
        guard let item = draft.makeItem(current: current, now: now, viewerIsOwner: choreViewerIsOwner)
        else { return "名前と繰り返し、担当を確認してください。" }
        if shared {
            guard let sync = householdSync, sync.canDeleteHouseholdItems else { return "わが家への参加を確認してください。" }
            if current != nil {
                guard updateHouseholdItem(item.id, at: now, { $0 = item }) else { return "家事が見つかりません。" }
            } else {
                guard canShareInHousehold(.chore) else { return "わが家の設定で「家事」をオンにしてください。" }
                enqueueHouseholdCreate(item, using: sync)
            }
        } else {
            var updated = items
            if let i = updated.firstIndex(where: { $0.id == item.id }) { updated[i] = item }
            else { updated.append(item) }
            if persists, !LocalStorage.save(snapshot(items: updated), to: Self.fileName) {
                return "このiPhoneに保存できませんでした。空き容量を確認してください。"
            }
            items = updated
            notifyItemObservers()
        }
        return nil
    }

    func addMonthlyShiftEvents(
        _ events: [LifeItem],
        destination: SaveDestination,
        onShareResult: @escaping (Date, Bool) -> Void
    ) throws {
        guard !events.isEmpty else { return }
        if destination == .personal {
            let candidate = items + events.map(Self.personalCopy)
            if persists, !LocalStorage.save(snapshot(items: candidate), to: Self.fileName) {
                throw MonthlyShiftSaveError.deviceStorage
            }
            items = candidate
            notifyItemObservers()
            return
        }

        guard let sync = householdSync, sync.eventSharingBlock == nil,
              sync.allowsSharing(.event), events.allSatisfy(HouseholdItemPolicy.canShare) else {
            throw MonthlyShiftSaveError.unavailable
        }
        for event in events {
            monthlyShiftCompletions[event.id] = { didSave in onShareResult(event.date, didSave) }
            enqueueHouseholdCreate(event, using: sync)
        }
    }

    /// 端末の項目を「わが家で共有」にする（利用者が編集画面で選んだときだけ）。
    /// 端末の項目は、サーバーで保存が確かめられるまで消さない（通信できない・断られたときも残る）。
    /// - Returns: 共有の保存を始めたら true
    @discardableResult
    func convertToHousehold(_ id: LifeItem.ID) -> Bool {
        guard !isHouseholdItem(id),
              let item = items.first(where: { $0.id == id }),
              !item.isDropped,
              canShareInHousehold(item.kind),
              HouseholdItemPolicy.canShare(item),
              let sync = householdSync else { return false }
        enqueueHouseholdCreate(item, using: sync, convertingLocal: true)
        return true
    }

    /// Firestore から届いた一覧で、共有項目を入れ替える（自分の変更も相手の変更も、ここに1件ずつだけ）。
    /// サーバーで保存が確かめられた項目と同じ ID の端末の ToDo・買い物（共有へ変換したもの）は、ここで片付ける
    func applyHouseholdSnapshot(_ snapshots: [SharedItemSnapshot]) {
        let pending = Set(snapshots.filter { !$0.isConfirmed && $0.item.chorePlan != nil }.map(\.item.id))
        if pendingChoreIDs != pending { pendingChoreIDs = pending }
        lastHouseholdSnapshotIDs = Set(snapshots.map(\.item.id))
        // Build 17：「自分だけ」へ変えている途中の予定は、共有の一覧から外す（自分だけの予定の1件だけを画面に出す）
        let hidden = pendingPersonalConversions
        var received = snapshots.map(\.item).filter { !hidden.contains($0.id) }
        // 保存の結果がまだ届いていない自分の作成は、一覧に無くても残す（最初の・一時的な空の一覧で消さない。2026-10-28 Build 9）
        let receivedIDs = Set(received.map(\.id))
        // 並びを毎回同じにする（辞書の順番で並びが変わり、同じ内容でも描き直さないように）
        for item in pendingHouseholdCreates.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) where !receivedIDs.contains(item.id) {
            received.append(item)
        }
        // 同じ内容なら入れ替えない（入れ替えると、今日・やること・買い物・カレンダーが全部描き直されるため。2026-10-28 Build 10）
        if received != householdItems {
            householdItems = received
            householdUpdateCount += 1
        }
        // 登録した人（Build 19）。送信待ちの自分の作成は「自分」。同じ内容なら書き込まない（描き直さない）
        var registrants: [LifeItem.ID: ItemRegistrant] = [:]
        for snapshot in snapshots where !hidden.contains(snapshot.item.id) {
            registrants[snapshot.item.id] = snapshot.registrant
        }
        for id in pendingHouseholdCreates.keys where registrants[id] == nil || registrants[id] == .unknown {
            registrants[id] = .me
        }
        if registrants != householdRegistrants {
            householdRegistrants = registrants
        }
        let confirmedItems = snapshots.filter(\.isConfirmed).map(\.item)
        let confirmedEvents = Set(confirmedItems.filter { $0.kind == .event && !hidden.contains($0.id) }.map(\.id))
        if confirmedHouseholdEventIDs != confirmedEvents { confirmedHouseholdEventIDs = confirmedEvents }
        let confirmed = Set(confirmedItems.map(\.id))
        removeConvertedLocalItems(confirmed)
        // Build 17：前の起動で消せなかった共有の予定がまだサーバーにある：この起動で1回だけ、もう一度消す
        retryPersonalConversionDeletes(confirmed.intersection(hidden))
    }

    /// 共有への変換がサーバーで保存されたとき（SharedItemsService から）
    func finishHouseholdConversion(_ id: LifeItem.ID) {
        removeConvertedLocalItems([id])
    }

    /// 共有の保存が断られたとき、従来の作成と変換では個人の予定を端末に残す。
    /// 一括登録では結果をその日に返し、保存先を切り替えない。
    func householdCreateFailed(_ item: LifeItem, convertingLocal: Bool) -> Bool {
        pendingHouseholdCreates[item.id] = nil
        householdItems.removeAll { $0.id == item.id }
        if let completion = monthlyShiftCompletions.removeValue(forKey: item.id) {
            completion(false)
            return false
        }
        if item.chorePlan != nil { return false }
        guard !convertingLocal, !items.contains(where: { $0.id == item.id }) else { return true }
        items.append(Self.personalCopy(item))
        save()
        return true
    }

    /// 共有項目の表示を消す（退出・わが家の削除・サインアウトのとき）。端末の個人データは消さない
    func clearHouseholdItems() {
        pendingChoreIDs = []
        chorePartnerJoined = false
        choreJoinedAt = .distantFuture
        choreHouseholdSession = UUID()
        // 送信待ちの表示を外す。共有の結果を受ける処理は、返事が来るまで残す。
        pendingHouseholdCreates = [:]
        lastHouseholdSnapshotIDs = []
        if !householdRegistrants.isEmpty { householdRegistrants = [:] }
        if !confirmedHouseholdEventIDs.isEmpty { confirmedHouseholdEventIDs = [] }
        guard !householdItems.isEmpty else { return }
        householdItems = []
    }

    /// 端末の中の Firestore を片付ける前に（FirestoreLocalCacheRepair。2026-10-31 Build 10）：
    /// 一度もサーバーに届いていなかった共有の ToDo・買い物の新規作成を、「自分だけ」の項目として端末に残す（消さない）。
    /// 同じ ID の項目がすでに端末にあれば足さない（2つ作らない）。
    /// - Returns: 足した件数
    @discardableResult
    func recoverUnsentHouseholdItems(_ unsent: [LifeItem]) -> Int {
        var added = 0
        for item in unsent where HouseholdItemPolicy.kinds.contains(item.kind) && !items.contains(where: { $0.id == item.id }) {
            items.append(Self.personalCopy(item))
            added += 1
        }
        if added > 0 { save() }
        return added
    }

    /// 共有の作成がサーバーで受け付けられたとき（SharedItemsService から）：送信待ちの印を外す
    func finishHouseholdCreate(_ id: LifeItem.ID) {
        pendingHouseholdCreates[id] = nil
        monthlyShiftCompletions.removeValue(forKey: id)?(true)
    }

    private func removeConvertedLocalItems(_ ids: Set<LifeItem.ID>) {
        // Build 17：「自分だけ」へ変えている途中の予定は、同じ UUID の共有の予定があっても片付けない（データを失わない）
        let ids = ids.subtracting(pendingPersonalConversions)
        guard !ids.isEmpty else { return }
        let before = items.count
        items.removeAll { ids.contains($0.id) && HouseholdItemPolicy.kinds.contains($0.kind) }
        if items.count != before { save() }
    }

    /// わが家の共有項目を変えて、共有の保存先へ送る。共有項目でなければ false（端末の項目として扱う）
    private func updateHouseholdItem(_ id: LifeItem.ID, at now: Date = LifeCalendar.now, _ change: (inout LifeItem) -> Void) -> Bool {
        guard let index = householdItems.firstIndex(where: { $0.id == id }) else { return false }
        var item = householdItems[index].currentChore(at: now, viewerIsOwner: choreViewerIsOwner)
        change(&item)
        householdItems[index] = item
        householdSync?.updateHouseholdItem(item)
        return true
    }

    private func deleteHouseholdItem(_ id: LifeItem.ID) {
        pendingHouseholdCreates[id] = nil
        householdItems.removeAll { $0.id == id }
        householdSync?.deleteHouseholdItem(id)
    }

    /// 共有へ送る形（持ち主は共有・担当なし・柔らかい時間と暮らしメモリーのつながりは送らない）
    private static func householdCopy(of item: LifeItem) -> LifeItem {
        var copy = item
        copy.ownership = .shared
        if item.chorePlan == nil { copy.assignee = nil }
        copy.softTime = nil
        copy.memoryID = nil
        copy.title = SharedItemPayload.title(item.title)
        return copy
    }

    /// 端末に保存する形（自分だけ）
    private static func personalCopy(_ item: LifeItem) -> LifeItem {
        var copy = item
        copy.ownership = .personal
        if copy.assignee == nil || copy.assignee == .either { copy.assignee = .me }
        return copy
    }

    // MARK: - 元に戻す（Calm Future）

    /// 「元に戻す」：あとで・救済・もうやらない・共有 の前の状態に戻す。
    /// 戻すのは表示先・もうやらない・持ち主・担当だけ。その間に変えた完了チェックやタイトルは残す。
    func restore(_ snapshot: LifeItem) {
        // わが家の共有項目：表示先・もうやらないだけを戻す（持ち主・担当は共有のまま）
        if updateHouseholdItem(snapshot.id, { item in
            item.deferredTo = snapshot.deferredTo
            item.droppedAt = snapshot.droppedAt
        }) { return }
        guard let index = items.firstIndex(where: { $0.id == snapshot.id }) else { return }
        items[index].deferredTo = snapshot.deferredTo
        items[index].droppedAt = snapshot.droppedAt
        items[index].ownership = snapshot.ownership
        items[index].assignee = snapshot.assignee
        save()
    }

    /// 「元に戻す」：直前に追加した項目を取り除く
    func removeItems(withIDs ids: Set<LifeItem.ID>) {
        guard !ids.isEmpty else { return }
        // わが家の共有項目は、共有の保存先から消す（2026-10-28）
        for id in ids where isHouseholdItem(id) {
            deleteHouseholdItem(id)
        }
        items.removeAll { ids.contains($0.id) }
        // 項目と一緒に登録した習慣も取り除く（id が同じ）
        habits.removeAll { ids.contains($0.id) }
        save()
    }

    /// 「元に戻す」：暮らしメモリーを前の状態（周期・表示しない期間）に戻す
    func restoreMemory(_ snapshot: LifeMemory) {
        guard let index = memories.firstIndex(where: { $0.id == snapshot.id }) else { return }
        memories[index] = snapshot
        save()
    }

    // MARK: - 買い物

    /// 買い物を追加する（ワンタップ追加・献立から作成）。同じ品名の未完了の買い物があれば追加しない。
    /// - Returns: 実際に追加した件数
    @discardableResult
    func addShopping(_ names: [String], ownership: Ownership, now: Date = LifeCalendar.now) -> Int {
        let today = LifeCalendar.startOfDay(now)
        let open = Set(items
            .filter { $0.kind == .shopping && !$0.isCompleted && !$0.isDropped }
            .map { ShoppingCategorizer.itemName(from: $0.title) })
        let newItems = names
            .filter { !open.contains($0) }
            .map { name in
                LifeItem(
                    title: "\(name)を買う",
                    kind: .shopping,
                    ownership: ownership,
                    date: today,
                    assignee: ownership == .shared ? .either : .me
                )
            }
        guard !newItems.isEmpty else { return 0 }
        items.append(contentsOf: newItems)
        save()
        return newItems.count
    }

    /// 買い物を、選んだ保存先へ追加する（2026-10-28）。同じ品名の未完了の買い物（共有の買い物も含む）があれば追加しない。
    /// 「わが家で共有」は、わが家の設定で買い物がオンのときだけ。それ以外は自分だけ
    /// - Returns: 実際に追加した件数
    @discardableResult
    func addShopping(_ names: [String], destination: SaveDestination, now: Date = LifeCalendar.now) -> Int {
        let today = LifeCalendar.startOfDay(now)
        let open = Set(visibleItems
            .filter { $0.kind == .shopping && !$0.isCompleted && !$0.isDropped }
            .map { ShoppingCategorizer.itemName(from: $0.title) })
        var seen = Set<String>()
        let newItems = names
            .filter { !open.contains($0) && seen.insert($0).inserted }
            .map { name in
                LifeItem(title: "\(name)を買う", kind: .shopping, ownership: .personal, date: today, assignee: .me)
            }
        guard !newItems.isEmpty else { return 0 }
        add(newItems, destination: destination)
        return newItems.count
    }

    /// 買えたとき：よく買うものの「前回購入」を今日にする
    func markPurchased(_ title: String, now: Date = LifeCalendar.now) {
        let name = ShoppingCategorizer.itemName(from: title)
        guard let index = frequentPurchases.firstIndex(where: { $0.title == name }) else { return }
        frequentPurchases[index].recordPurchase(on: now)
        save()
    }

    // MARK: - おまかせInbox

    /// 分類せずに「とりあえず保存」する
    func addToInbox(_ text: String, now: Date = LifeCalendar.now) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        inbox.append(InboxItem(text: trimmed, createdAt: now))
        save()
    }

    /// 確認した複数のメモを一度に保存し、書き込めた場合だけ一覧に反映する。
    func addInboxMemos(_ texts: [String], now: Date) -> Bool {
        let additions = texts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { InboxItem(text: $0, createdAt: now) }
        guard !additions.isEmpty else { return false }
        let updated = inbox + additions
        guard !persists || LocalStorage.save(snapshot(inbox: updated), to: Self.fileName) else { return false }
        inbox = updated
        return true
    }

    func applyInboxMemos(_ ids: Set<InboxItem.ID>, adding newItems: [LifeItem]) -> Bool {
        let updatedInbox = inbox.filter { !ids.contains($0.id) }
        guard !ids.isEmpty, newItems.count == ids.count, inbox.count - updatedInbox.count == ids.count else { return false }
        return saveInboxChanges(items: items + newItems, inbox: updatedInbox, habits: habitsAdding(newItems))
    }

    func undoInboxMemos(_ memos: [InboxItem], removing itemIDs: Set<LifeItem.ID>) -> Bool {
        let existing = Set(inbox.map(\.id))
        return saveInboxChanges(
            items: items.filter { !itemIDs.contains($0.id) },
            inbox: inbox + memos.filter { !existing.contains($0.id) },
            habits: habits.filter { !itemIDs.contains($0.id) }
        )
    }

    /// メモとそこから作った項目を一つの書き込みにする。失敗したときは、どちらも公開しない。
    private func saveInboxChanges(items: [LifeItem], inbox: [InboxItem], habits: [Habit]) -> Bool {
        if persists, !LocalStorage.save(snapshot(items: items, inbox: inbox, habits: habits), to: Self.fileName) { return false }
        self.items = items
        self.inbox = inbox
        self.habits = habits
        notifyItemObservers()
        return true
    }

    func removeFromInbox(_ ids: Set<InboxItem.ID>) {
        inbox.removeAll { ids.contains($0.id) }
        save()
    }

    /// 「後で」：指定日時まで、おまかせ整理に出さない（Inbox には残る）
    func postponeInbox(_ ids: Set<InboxItem.ID>, until date: Date) {
        for index in inbox.indices where ids.contains(inbox[index].id) {
            inbox[index].postponedUntil = date
        }
        save()
    }

    /// 「修正」した理解を保存する（nil で修正前に戻す）。「入力をもっと賢く」2026-10-07
    func saveInboxEdit(_ id: InboxItem.ID, suggestion: InboxSuggestion?) {
        guard let index = inbox.firstIndex(where: { $0.id == id }) else { return }
        inbox[index].edit = suggestion
        save()
    }

    /// 「元に戻す」：Inbox のメモを前の状態に戻す（消したものは戻し、変えたものは元の内容にする）
    func restoreInbox(_ snapshots: [InboxItem]) {
        guard !snapshots.isEmpty else { return }
        for snapshot in snapshots {
            if let index = inbox.firstIndex(where: { $0.id == snapshot.id }) {
                inbox[index] = snapshot
            } else {
                inbox.append(snapshot)
            }
        }
        save()
    }

    // MARK: - 暮らしメモリー

    @discardableResult
    func saveMemory(_ draft: LifeMemoryDraft, editing id: LifeMemory.ID? = nil) -> Bool {
        let index = id.flatMap { id in memories.firstIndex { $0.id == id } }
        if id != nil && index == nil { return false }
        guard let memory = draft.applying(to: index.map { memories[$0] }) else { return false }
        var next = memories
        if let index {
            next[index] = memory
        } else {
            next.append(memory)
        }
        return replaceMemories(next)
    }

    @discardableResult
    func deleteMemory(_ id: LifeMemory.ID) -> Bool {
        guard let index = memories.firstIndex(where: { $0.id == id }) else { return false }
        var next = memories
        next.remove(at: index)
        return replaceMemories(next)
    }

    private func replaceMemories(_ next: [LifeMemory]) -> Bool {
        if persists && !LocalStorage.save(snapshot(memories: next), to: Self.fileName) { return false }
        memories = next
        return true
    }

    /// 指定日時まで今日画面に出さない
    func hideMemory(_ id: LifeMemory.ID, until date: Date) {
        guard let index = memories.firstIndex(where: { $0.id == id }) else { return }
        memories[index].hiddenUntil = date
        save()
    }

    /// 「前回から」の起点を変える（今回はスキップ：周期をここから数え直す）
    func restartMemoryCycle(_ id: LifeMemory.ID, from date: Date) {
        guard let index = memories.firstIndex(where: { $0.id == id }) else { return }
        if case let .sinceLast(_, dueAfterDays) = memories[index].rule {
            memories[index].rule = .sinceLast(lastDate: date, dueAfterDays: dueAfterDays)
        }
        save()
    }

    /// 暮らしメモリーの提案に答えた記録を残す（買い物に追加＝採用、今回はスキップ＝スキップ）
    func recordMemoryDecision(_ id: LifeMemory.ID, choice: SuggestionChoice, at date: Date) {
        guard let index = memories.firstIndex(where: { $0.id == id }) else { return }
        var decisions = memories[index].decisions ?? []
        decisions.append(MemoryDecision(decidedAt: date, choice: choice))
        memories[index].decisions = decisions
        save()
    }

    // MARK: - 習慣（Calm Future 第3段階）

    /// その日に出す習慣（始めた日以降で、くり返しのルール上ある日）
    func habits(on day: Date) -> [Habit] {
        habits.filter { $0.isActive(on: day) }
    }

    /// 習慣を追加する（名前が空、または同じ名前の習慣があれば追加しない）
    /// - Returns: 追加した習慣
    @discardableResult
    func addHabit(title: String, isLight: Bool, repeatRule: HabitRepeat, startedAt: Date) -> Habit? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !habits.contains(where: { $0.title == trimmed }) else { return nil }
        let habit = Habit(title: trimmed, repeatRule: repeatRule, isLight: isLight, startedAt: startedAt)
        habits.append(habit)
        save()
        return habit
    }

    /// 習慣の名前・軽い習慣か・くり返しを変える（できた日の記録はそのまま）。名前が空なら名前は変えない
    func updateHabit(_ id: Habit.ID, title: String, isLight: Bool, repeatRule: HabitRepeat) {
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { habits[index].title = trimmed }
        habits[index].isLight = isLight
        habits[index].repeatRule = repeatRule
        save()
    }

    /// 習慣を削除する。「元に戻す」のため、消した習慣と位置を返す
    @discardableResult
    func removeHabit(_ id: Habit.ID) -> (habit: Habit, index: Int)? {
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return nil }
        let habit = habits.remove(at: index)
        save()
        return (habit, index)
    }

    /// 「元に戻す」：消した習慣を同じ位置に戻す（できた日の記録も戻る）
    func restoreHabit(_ habit: Habit, at index: Int) {
        guard !habits.contains(where: { $0.id == habit.id }) else { return }
        habits.insert(habit, at: min(max(index, 0), habits.count))
        save()
    }

    /// その日にできたかを切り替える
    func toggleHabit(_ id: Habit.ID, on day: Date) {
        guard let index = habits.firstIndex(where: { $0.id == id }) else { return }
        let start = LifeCalendar.startOfDay(day)
        if habits[index].isDone(on: start) {
            habits[index].doneDays.removeAll { LifeCalendar.isSameDay($0, start) }
        } else {
            habits[index].doneDays.append(start)
        }
        save()
    }

    // MARK: - LifeOSからの提案（Calm Future 第3段階）

    func recordSuggestion(_ decision: SuggestionDecision) {
        suggestionDecisions.append(decision)
        save()
    }

    /// 「元に戻す」：答えた記録を消す（同じ日にまた提案が出る）
    func removeSuggestionDecision(_ id: SuggestionDecision.ID) {
        suggestionDecisions.removeAll { $0.id == id }
        save()
    }

    // MARK: - 家事オートパイロット

    /// 今日の状態（日付が変わっていたら新しい日として扱う）
    func autopilotDay(for now: Date) -> AutopilotDay {
        let today = LifeCalendar.startOfDay(now)
        if let current = autopilot, LifeCalendar.isSameDay(current.day, today) {
            return current
        }
        return AutopilotDay(day: today, energy: nil, doneChoreIDs: [])
    }

    func setEnergy(_ energy: EnergyLevel, now: Date) {
        var day = autopilotDay(for: now)
        day.energy = energy
        autopilot = day
        save()
    }

    func toggleChore(_ choreID: ChoreTemplate.ID, now: Date) {
        var day = autopilotDay(for: now)
        if day.doneChoreIDs.contains(choreID) {
            day.doneChoreIDs.removeAll { $0 == choreID }
        } else {
            day.doneChoreIDs.append(choreID)
        }
        autopilot = day
        save()
    }

    // MARK: - お金

    /// 「自分だけ」の支出を足す（端末の中だけ。Firestore へは送らない）
    func add(_ expense: Expense) {
        expenses.append(Self.personalExpense(expense))
        save()
    }

    // MARK: - 家計簿：自分だけ／わが家で共有（2026-11-01 Build 13。docs/BUILD_13_SHARED_HOUSEHOLD_BUDGET_AND_EVENT_DELETE.md）

    func addCustomExpenseCategory(name: String, parent: ExpenseCategory) -> Result<CustomExpenseCategory, CustomExpenseCategoryError> {
        guard let name = CustomExpenseCategory.normalizedName(name) else { return .failure(.invalidName) }
        let category = CustomExpenseCategory(name: name, parent: parent)
        guard !customExpenseCategories.contains(where: { $0.normalizedIdentity == category.normalizedIdentity }),
              ExpenseSearchText.normalized(parent.label) != category.normalizedIdentity.name else { return .failure(.duplicate) }
        guard saveCustomExpenseCategories(customExpenseCategories + [category]) else { return .failure(.saveFailed) }
        return .success(category)
    }

    func removeCustomExpenseCategory(_ category: CustomExpenseCategory) -> Bool {
        saveCustomExpenseCategories(customExpenseCategories.filter { $0 != category })
    }

    private func saveCustomExpenseCategories(_ categories: [CustomExpenseCategory]) -> Bool {
        if persists, !LocalStorage.save(snapshot(customCategories: categories), to: Self.fileName) { return false }
        customExpenseCategories = categories
        return true
    }

    /// 端末に保存する形（いつも「自分だけ」）
    static func personalExpense(_ expense: Expense) -> Expense {
        var copy = expense
        copy.ownership = .personal
        return copy
    }

    /// 画面に出す支出：自分だけの支出＋わが家の共有の支出（範囲で絞る）。
    /// 同じ ID（保存先を変えている途中）は「自分だけ」の方だけを出す（二重に数えない）
    func visibleExpenses(scope: ScopeFilter) -> [Expense] {
        let personalIDs = Set(expenses.map(\.id))
        let shared = householdExpenses.filter { !personalIDs.contains($0.id) }
        return (expenses + shared).filter { scope.includes($0.ownership) }
    }

    /// 新しく「わが家で共有」にできない理由（できるなら nil）
    var expenseSharingBlock: ExpenseSharingBlock? {
        guard let expenseSync else { return .notConnected }
        return expenseSync.expenseSharingBlock
    }

    /// 共有の支出を変更・削除できるか（わが家に参加していれば、家計簿がオフでもできる）
    var canEditSharedExpenses: Bool { expenseSync?.canEditSharedExpenses ?? false }

    /// 支出を足す。「わが家で共有」は利用者が選んだときだけ（初期値は自分だけ）。共有できないときは自分だけに保存する
    /// - Returns: 共有の保存を始めたら true
    @discardableResult
    func addExpense(_ expense: Expense, destination: SaveDestination) -> Bool {
        addExpense(expense, destination: destination, lineItems: [])
    }

    /// 支出を、商品明細と一緒に足す（Build 21）。明細は形を確かめてから保存する（正しくなければ明細は保存しない）。
    /// 同じ ID の支出がすでにあれば何もしない（同じ保存をくり返しても2件にしない）
    /// - Returns: 共有の保存を始めたら true
    @discardableResult
    func addExpense(_ expense: Expense, destination: SaveDestination, lineItems: [ExpenseLineItem]) -> Bool {
        guard !expenses.contains(where: { $0.id == expense.id }),
              !householdExpenses.contains(where: { $0.id == expense.id }) else { return false }
        let items = Self.validLineItems(lineItems)
        guard destination == .household,
              let sync = expenseSync,
              sync.expenseSharingBlock == nil,
              SharedExpensePayload.canShare(expense) else {
            add(expense, lineItems: items)
            return false
        }
        var shared = expense
        shared.ownership = .shared
        householdExpenses.append(shared)
        pendingSharedExpenseCreates[shared.id] = shared
        if !items.isEmpty {
            householdExpenseLineItems[shared.id] = items
            pendingSharedLineItems[shared.id] = items
        }
        sync.createSharedExpense(shared, convertingPersonal: false, lineItems: items)
        return true
    }

    /// 「自分だけ」の支出を、商品明細と一緒に足す（端末の中だけ。1回の保存で両方を書く）
    private func add(_ expense: Expense, lineItems: [ExpenseLineItem]) {
        expenses.append(Self.personalExpense(expense))
        if !lineItems.isEmpty { expenseLineItems[expense.id] = lineItems }
        save()
    }

    /// 支出を変える（自分だけの支出は端末だけ、共有の支出は Firestore だけ）
    /// - Returns: 変えたら true
    @discardableResult
    func updateExpense(_ updated: Expense) -> Bool {
        if let index = expenses.firstIndex(where: { $0.id == updated.id }) {
            expenses[index] = Self.personalExpense(updated)
            save()
            return true
        }
        guard let index = householdExpenses.firstIndex(where: { $0.id == updated.id }),
              let sync = expenseSync, sync.canEditSharedExpenses,
              SharedExpensePayload.canShare(updated) else { return false }
        var shared = updated
        shared.ownership = .shared
        let previous = householdExpenses[index]
        householdExpenses[index] = shared
        if pendingSharedExpenseCreates[shared.id] != nil { pendingSharedExpenseCreates[shared.id] = shared }
        sync.updateSharedExpense(shared, previous: previous)
        return true
    }

    /// 支出を消す（自分だけの支出は端末だけ、共有の支出は Firestore だけ）
    /// - Returns: 消したら true
    @discardableResult
    func deleteExpense(_ id: Expense.ID) -> Bool {
        if expenses.contains(where: { $0.id == id }) {
            expenses.removeAll { $0.id == id }
            // Build 21：その支出の商品明細も一緒に消す（明細だけを残さない）
            expenseLineItems[id] = nil
            save()
            return true
        }
        guard let shared = householdExpenses.first(where: { $0.id == id }),
              let sync = expenseSync, sync.canEditSharedExpenses else { return false }
        householdExpenses.removeAll { $0.id == id }
        pendingSharedExpenseCreates[id] = nil
        pendingSharedLineItems[id] = nil
        let items = householdExpenseLineItems.removeValue(forKey: id) ?? []
        // 共有の明細を先に消してから支出を消す（SharedExpensesService）
        sync.deleteSharedExpense(shared, keepingPersonalCopy: false, lineItems: items)
        return true
    }

    /// 保存先を変える（編集画面から）。
    /// - 自分だけ → 共有：Firestore への保存が確かめられてから、端末の支出を消す（失敗したら自分だけのまま）
    /// - 共有 → 自分だけ：先に端末へ保存してから、Firestore の共有の支出を消す（失敗したら端末の写しを片付け、共有のまま）
    /// - Returns: 変更を始めたら true
    @discardableResult
    func changeExpenseDestination(_ id: Expense.ID, to destination: SaveDestination) -> Bool {
        switch destination {
        case .household:
            guard let personal = expenses.first(where: { $0.id == id }),
                  let sync = expenseSync, sync.expenseSharingBlock == nil,
                  SharedExpensePayload.canShare(personal),
                  !householdExpenses.contains(where: { $0.id == id }) else { return false }
            var shared = personal
            shared.ownership = .shared
            householdExpenses.append(shared)
            pendingSharedExpenseCreates[id] = shared
            // Build 21：商品明細も一緒に共有へ移す（端末の明細は、共有の保存が確かめられてから片付ける。重ならない）
            let items = expenseLineItems[id] ?? []
            if !items.isEmpty {
                householdExpenseLineItems[id] = items
                pendingSharedLineItems[id] = items
            }
            sync.createSharedExpense(shared, convertingPersonal: true, lineItems: items)
            return true
        case .personal:
            guard !expenses.contains(where: { $0.id == id }),
                  let shared = householdExpenses.first(where: { $0.id == id }),
                  let sync = expenseSync, sync.canEditSharedExpenses else { return false }
            // 1. 先に端末へ「自分だけ」として保存する（Build 21：商品明細も一緒に。明細ID は変えない）
            let items = householdExpenseLineItems[id] ?? []
            expenses.append(Self.personalExpense(shared))
            if !items.isEmpty { expenseLineItems[id] = items }
            save()
            // 2. そのあとで共有の明細と支出を消す
            householdExpenses.removeAll { $0.id == id }
            householdExpenseLineItems[id] = nil
            pendingSharedExpenseCreates[id] = nil
            pendingSharedLineItems[id] = nil
            sync.deleteSharedExpense(shared, keepingPersonalCopy: true, lineItems: items)
            return true
        }
    }

    /// Firestore から届いた共有の支出の一覧で入れ替える（同じ一覧なら入れ替えない。書き戻さない）
    func applySharedExpenseSnapshot(_ snapshots: [SharedExpenseSnapshot]) {
        var received = snapshots.map(\.expense)
        let receivedIDs = Set(received.map(\.id))
        for expense in pendingSharedExpenseCreates.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) where !receivedIDs.contains(expense.id) {
            received.append(expense)
        }
        if received != householdExpenses {
            householdExpenses = received
            householdExpenseUpdateCount += 1
        }
    }

    /// 共有の支出の表示を消す（退出・わが家の削除・サインアウトのとき）。端末の個人の支出は消さない
    func clearHouseholdExpenses() {
        pendingSharedExpenseCreates = [:]
        clearHouseholdLineItems()
        guard !householdExpenses.isEmpty else { return }
        householdExpenses = []
    }

    /// 共有の支出の作成が断られた：新しく作った支出は「自分だけ」として端末に残す（消さない・2件にしない）。
    /// 変換なら端末の支出がそのまま残っている
    func sharedExpenseCreateFailed(_ expense: Expense, convertingPersonal: Bool, lineItems: [ExpenseLineItem] = []) {
        pendingSharedExpenseCreates[expense.id] = nil
        pendingSharedLineItems[expense.id] = nil
        householdExpenses.removeAll { $0.id == expense.id }
        householdExpenseLineItems[expense.id] = nil
        guard !convertingPersonal, !expenses.contains(where: { $0.id == expense.id }) else { return }
        expenses.append(Self.personalExpense(expense))
        // Build 21：商品明細も「自分だけ」として残す（失わない）
        let items = Self.validLineItems(lineItems)
        if !items.isEmpty { expenseLineItems[expense.id] = items }
        save()
    }

    /// 共有の支出の作成がサーバーで受け付けられた。変換なら、ここで初めて端末の支出を片付ける
    func finishSharedExpenseCreate(_ id: Expense.ID, convertingPersonal: Bool) {
        pendingSharedExpenseCreates[id] = nil
        pendingSharedLineItems[id] = nil
        guard convertingPersonal, expenses.contains(where: { $0.id == id }) else { return }
        expenses.removeAll { $0.id == id }
        // Build 21：端末の商品明細も片付ける（共有の方に同じ明細がある。2件にしない）
        expenseLineItems[id] = nil
        save()
    }

    /// 共有 → 自分だけの変更に失敗した：端末の写しを片付け、共有のまま残す
    func sharedExpenseConversionFailed(_ expense: Expense, lineItems: [ExpenseLineItem] = []) {
        if expenses.contains(where: { $0.id == expense.id }) {
            expenses.removeAll { $0.id == expense.id }
            expenseLineItems[expense.id] = nil
            save()
        }
        if !householdExpenses.contains(where: { $0.id == expense.id }) {
            var shared = expense
            shared.ownership = .shared
            householdExpenses.append(shared)
        }
        // Build 21：共有の明細を元に戻す（失わない）
        if !lineItems.isEmpty, householdExpenseLineItems[expense.id] == nil {
            householdExpenseLineItems[expense.id] = lineItems
        }
    }

    // MARK: - 支出の商品明細（2026-11-08 Build 21。docs/BUILD_21_RECEIPT_LINE_ITEM_HISTORY.md）

    /// 支出の商品明細（表示順。無ければ空）。自分だけの支出は端末の明細、共有の支出は Firestore の明細
    func lineItems(for id: Expense.ID) -> [ExpenseLineItem] {
        if expenses.contains(where: { $0.id == id }) {
            return expenseLineItems[id] ?? []
        }
        return householdExpenseLineItems[id] ?? []
    }

    /// 複数の支出の商品明細をまとめて（Build 23。家計簿の検索・購入履歴用）。lineItems(for:) と同じ決まりで、
    /// 支出の一覧を1回だけ調べる（支出1,000件でも、支出ごとに一覧を調べ直さない）。読むだけで、何も保存・送信しない
    func lineItemsByExpense(_ ids: [Expense.ID]) -> [Expense.ID: [ExpenseLineItem]] {
        let personalIDs = Set(expenses.map(\.id))
        var result: [Expense.ID: [ExpenseLineItem]] = [:]
        for id in ids where result[id] == nil {
            let items = personalIDs.contains(id) ? expenseLineItems[id] : householdExpenseLineItems[id]
            if let items, !items.isEmpty { result[id] = items }
        }
        return result
    }

    /// 支出の商品明細を置き換える（詳細画面の修正・削除から）。形を確かめ、表示順を振り直す。
    /// - 自分だけの支出：端末に保存できなければ元に戻す（元の内容を失わない）
    /// - 共有の支出：Firestore へ送る。断られたら元に戻す（SharedExpensesService が sharedLineItemsSaveFailed を呼ぶ）
    @discardableResult
    func setLineItems(_ items: [ExpenseLineItem], for id: Expense.ID) -> Result<[ExpenseLineItem], ExpenseLineItemSaveError> {
        let normalized: [ExpenseLineItem]
        switch ExpenseLineItemRules.normalized(items) {
        case .success(let value): normalized = value
        case .failure(let error): return .failure(error)
        }
        if expenses.contains(where: { $0.id == id }) {
            let previous = expenseLineItems[id]
            expenseLineItems[id] = normalized.isEmpty ? nil : normalized
            guard save() else {
                expenseLineItems[id] = previous
                return .failure(.storageFailed)
            }
            return .success(normalized)
        }
        guard let shared = householdExpenses.first(where: { $0.id == id }) else { return .failure(.expenseNotFound) }
        guard let sync = expenseSync, sync.canEditSharedExpenses else { return .failure(.notEditable) }
        let previous = householdExpenseLineItems[id] ?? []
        householdExpenseLineItems[id] = normalized.isEmpty ? nil : normalized
        if pendingSharedLineItems[id] != nil || pendingSharedExpenseCreates[id] != nil {
            pendingSharedLineItems[id] = normalized.isEmpty ? nil : normalized
        }
        sync.saveSharedLineItems(normalized, for: shared, previous: previous)
        return .success(normalized)
    }

    /// 明細1件を直す（明細ID・表示順は変えない）
    @discardableResult
    func updateLineItem(_ item: ExpenseLineItem, in id: Expense.ID) -> Result<[ExpenseLineItem], ExpenseLineItemSaveError> {
        var items = lineItems(for: id)
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return .failure(.lineItemNotFound) }
        items[index] = item
        return setLineItems(items, for: id)
    }

    /// 明細1件を消す（支出そのものは消さない）
    @discardableResult
    func deleteLineItem(_ itemID: ExpenseLineItem.ID, in id: Expense.ID) -> Result<[ExpenseLineItem], ExpenseLineItemSaveError> {
        var items = lineItems(for: id)
        guard items.contains(where: { $0.id == itemID }) else { return .failure(.lineItemNotFound) }
        items.removeAll { $0.id == itemID }
        return setLineItems(items, for: id)
    }

    /// Firestore から届いた共有の明細の一覧で入れ替える（同じ一覧なら入れ替えない。書き戻さない）
    func applySharedLineItemsSnapshot(_ snapshots: [SharedExpenseLineItemsSnapshot]) {
        var received: [Expense.ID: [ExpenseLineItem]] = [:]
        for snapshot in snapshots where !snapshot.items.isEmpty {
            received[snapshot.expenseID] = snapshot.items
        }
        for (id, items) in pendingSharedLineItems where received[id] == nil {
            received[id] = items
        }
        if received != householdExpenseLineItems {
            householdExpenseLineItems = received
        }
    }

    /// 共有の明細の表示を消す（退出・わが家の削除・サインアウト・読めなくなったとき）。端末の明細は消さない
    func clearHouseholdLineItems() {
        pendingSharedLineItems = [:]
        if !householdExpenseLineItems.isEmpty { householdExpenseLineItems = [:] }
    }

    /// 共有の明細の変更が断られた：元の明細に戻す
    func sharedLineItemsSaveFailed(_ id: Expense.ID, restoring previous: [ExpenseLineItem]) {
        guard householdExpenses.contains(where: { $0.id == id }) else { return }
        householdExpenseLineItems[id] = previous.isEmpty ? nil : previous
        if pendingSharedLineItems[id] != nil { pendingSharedLineItems[id] = previous.isEmpty ? nil : previous }
    }

    /// 保存してよい明細（形が正しくなければ空＝明細は保存しない）
    static func validLineItems(_ items: [ExpenseLineItem]) -> [ExpenseLineItem] {
        guard case .success(let normalized) = ExpenseLineItemRules.normalized(items) else { return [] }
        return normalized
    }

    /// 端末に保存する明細の記録（自分だけの支出の分だけ。支出の ID の順）
    private func lineItemRecordsForSaving(expenses: [Expense], lineItems: [Expense.ID: [ExpenseLineItem]]) -> ExpenseLineItemRecords? {
        let personalIDs = Set(expenses.map(\.id))
        let records = lineItems
            .filter { personalIDs.contains($0.key) && !$0.value.isEmpty }
            .sorted { $0.key.uuidString < $1.key.uuidString }
            .map { ExpenseLineItemRecords.Record(expenseID: $0.key, items: $0.value) }
        return records.isEmpty ? nil : ExpenseLineItemRecords(records: records)
    }

    /// 端末のファイルから読んだ明細（形の正しいものだけ。その支出が端末にあるものだけ）
    private static func loadedLineItems(_ saved: ExpenseLineItemRecords?, personalIDs: Set<Expense.ID>) -> [Expense.ID: [ExpenseLineItem]] {
        var result: [Expense.ID: [ExpenseLineItem]] = [:]
        for record in saved?.records ?? [] where personalIDs.contains(record.expenseID) && result[record.expenseID] == nil {
            let items = validLineItems(record.items.sorted { $0.sortOrder < $1.sortOrder })
            if !items.isEmpty { result[record.expenseID] = items }
        }
        return result
    }

    // MARK: - 月の予算（2026-11-10 Build 24。docs/BUILD_24_MONTHLY_BUDGET_AND_CATEGORY_SUMMARY.md）

    /// その月の予算（未設定なら nil）。自分だけは端末の予算、わが家で共有は Firestore の予算
    func monthlyBudget(for month: BudgetMonth, scope: BudgetScope) -> MonthlyBudgetPlan? {
        switch scope {
        case .personal: return personalMonthlyBudgets[month.key]
        case .household: return householdMonthlyBudgets[month.key]
        }
    }

    /// 新しく、わが家の予算を作れない理由（作れるなら nil。家計簿の共有がオフ・わが家に参加していない など）
    var householdBudgetBlock: ExpenseSharingBlock? {
        guard let expenseSync else { return .notConnected }
        if !expenseSync.canShareBudgets { return .notConnected }
        return expenseSync.expenseSharingBlock
    }

    /// すでにある、わが家の予算を変える・解除できるか（わが家に参加していれば、家計簿がオフでもできる。支出と同じ）
    var canEditHouseholdBudgets: Bool {
        guard let expenseSync else { return false }
        return expenseSync.canShareBudgets && expenseSync.canEditSharedExpenses
    }

    /// 月の予算を置く・解除する（plan が nil なら解除）。保存できなければ理由を返す（元の予算のまま）。
    /// - 自分だけ：端末に保存する（送らない）。保存できなければ元に戻す
    /// - わが家で共有：Firestore へ送る。断られたら元に戻す（SharedExpensesService が sharedBudgetSaveFailed を呼ぶ）
    @discardableResult
    func setMonthlyBudget(_ plan: MonthlyBudgetPlan?, for month: BudgetMonth, scope: BudgetScope) -> BudgetInputError? {
        guard month.isStorable else { return .invalidMonth }
        if let plan, let error = plan.validationError { return error }
        let key = month.key
        switch scope {
        case .personal:
            let previous = personalMonthlyBudgets[key]
            guard previous != plan else { return nil }
            personalMonthlyBudgets[key] = plan
            guard save() else {
                personalMonthlyBudgets[key] = previous
                return .saveFailed
            }
            return nil
        case .household:
            guard let expenseSync else { return .notEditable(ExpenseSharingBlock.notConnected.message) }
            let previous = householdMonthlyBudgets[key]
            if previous == nil, plan != nil, let block = householdBudgetBlock {
                return .notEditable(block.message)
            }
            guard canEditHouseholdBudgets else { return .notEditable(ExpenseSharingBlock.notJoined.message) }
            guard previous != plan else { return nil }
            householdMonthlyBudgets[key] = plan
            expenseSync.saveSharedBudget(plan, for: month, previous: previous)
            return nil
        }
    }

    /// Firestore から届いた、わが家の予算の一覧で入れ替える（同じ一覧なら入れ替えない。書き戻さない）
    func applySharedBudgetSnapshot(_ snapshots: [SharedMonthlyBudgetSnapshot]) {
        var received: [String: MonthlyBudgetPlan] = [:]
        for snapshot in snapshots where received[snapshot.month.key] == nil {
            received[snapshot.month.key] = snapshot.plan
        }
        if received != householdMonthlyBudgets {
            householdMonthlyBudgets = received
        }
    }

    /// わが家の予算の表示を消す（退出・わが家の削除・サインアウト・読めなくなったとき）。自分だけの予算は消さない
    func clearHouseholdBudgets() {
        if !householdMonthlyBudgets.isEmpty { householdMonthlyBudgets = [:] }
    }

    /// わが家の予算の保存が断られた：元の予算に戻す
    func sharedBudgetSaveFailed(_ month: BudgetMonth, restoring previous: MonthlyBudgetPlan?) {
        householdMonthlyBudgets[month.key] = previous
    }

    // MARK: - 固定費・定期支出（2026-11-11 Build 25。docs/BUILD_25_RECURRING_EXPENSES.md）

    /// その範囲の設定（自分だけは端末、わが家で共有は Firestore）
    func recurringTemplates(scope: BudgetScope) -> [RecurringExpenseTemplate] {
        scope == .personal ? personalRecurringTemplates : householdRecurringTemplates
    }

    /// その範囲の月ごとの状態（記録が無い月は未確認）
    func recurringOccurrences(scope: BudgetScope) -> [String: RecurringOccurrence] {
        scope == .personal ? personalRecurringOccurrences : householdRecurringOccurrences
    }

    /// 設定を ID で探す（自分だけ・共有の両方から）
    func recurringTemplate(id: UUID) -> RecurringExpenseTemplate? {
        personalRecurringTemplates.first { $0.id == id } ?? householdRecurringTemplates.first { $0.id == id }
    }

    /// 新しく、わが家で共有の定期支出を作れない理由（作れるなら nil。家計簿の共有がオフ・わが家に参加していない など）
    var householdRecurringBlock: ExpenseSharingBlock? {
        guard let expenseSync, expenseSync.canShareRecurringExpenses else { return .notConnected }
        return expenseSync.expenseSharingBlock
    }

    /// すでにある、わが家で共有の定期支出を変える（編集・停止・再開・今月は追加しない）ことができるか
    var canEditHouseholdRecurring: Bool {
        guard let expenseSync else { return false }
        return expenseSync.canShareRecurringExpenses && expenseSync.canEditSharedExpenses
    }

    /// 設定を作る・変える（編集は、未確認の月と先の候補にだけ反映。作った支出は変えない）。保存先はあとから変えない
    @discardableResult
    func saveRecurringTemplate(_ template: RecurringExpenseTemplate) -> RecurringExpenseError? {
        if let error = template.validationError { return error }
        let inPersonal = personalRecurringTemplates.firstIndex { $0.id == template.id }
        let inHousehold = householdRecurringTemplates.firstIndex { $0.id == template.id }
        switch template.ownership {
        case .personal:
            guard inHousehold == nil else { return .notEditable("保存先は変えられません。") }
            let previous = personalRecurringTemplates
            if let inPersonal {
                guard personalRecurringTemplates[inPersonal] != template else { return nil }
                personalRecurringTemplates[inPersonal] = template
            } else {
                personalRecurringTemplates.append(template)
            }
            guard save() else {
                personalRecurringTemplates = previous
                return .saveFailed
            }
            return nil
        case .shared:
            guard inPersonal == nil else { return .notEditable("保存先は変えられません。") }
            guard let expenseSync else { return .notEditable(ExpenseSharingBlock.notConnected.recurringMessage) }
            if let inHousehold {
                guard canEditHouseholdRecurring else { return .notEditable(ExpenseSharingBlock.notJoined.recurringMessage) }
                let previous = householdRecurringTemplates[inHousehold]
                guard previous != template else { return nil }
                householdRecurringTemplates[inHousehold] = template
                pendingRecurringTemplates[template.id] = template
                expenseSync.saveSharedRecurringTemplate(template, isNew: false, previous: previous)
            } else {
                if let block = householdRecurringBlock { return .notEditable(block.recurringMessage) }
                householdRecurringTemplates.append(template)
                pendingRecurringTemplates[template.id] = template
                expenseSync.saveSharedRecurringTemplate(template, isNew: true, previous: nil)
            }
            return nil
        }
    }

    /// 停止・再開（停止しても、作った支出・追加済み・今月は追加しないの記録は消さない。再開は、再開した月以降の候補を出す）
    @discardableResult
    func setRecurringTemplateActive(_ id: UUID, isActive: Bool, resumingIn month: BudgetMonth) -> RecurringExpenseError? {
        guard var template = recurringTemplate(id: id) else { return .notFound }
        guard template.isActive != isActive else { return nil }
        template.isActive = isActive
        if isActive, month.isStorable, let start = template.startMonth, start < month {
            // 再開：止めていたあいだの月の候補は出さない（開始月を再開した月にする。記録は残る）
            template.startMonthKey = month.key
        }
        return saveRecurringTemplate(template)
    }

    /// 「今月分を追加」の保存：ふつうの支出を1件作り、その月を「追加済み」にする（同じ設定の同じ月は1件だけ）。
    /// - 自分だけ：支出と「追加済み」を1回の保存で端末に書く。保存できなければ両方とも元に戻す（候補は未確認のまま）
    /// - わが家で共有：共有の支出と「追加済み」を1回の書き込みで Firestore へ送る。断られたら両方とも消す（自分だけには変えない）
    @discardableResult
    func addRecurringExpense(_ expense: Expense, templateID: UUID, month: BudgetMonth) -> RecurringExpenseError? {
        guard let template = recurringTemplate(id: templateID) else { return .notFound }
        let occurrences = recurringOccurrences(scope: template.isShared ? .household : .personal)
        let occurrence = RecurringOccurrence(templateID: templateID, monthKey: month.key, status: .created, expenseID: expense.id)
        guard occurrences[occurrence.id] == nil else { return .alreadyProcessed }
        guard template.isActive, let start = template.startMonth, month >= start else { return .paused }
        guard month.contains(expense.date) else { return .dateOutsideMonth(month) }
        guard SharedExpensePayload.canShare(expense) else { return .invalidExpense }
        guard !expenses.contains(where: { $0.id == expense.id }),
              !householdExpenses.contains(where: { $0.id == expense.id }) else { return .alreadyProcessed }
        guard template.isShared else {
            expenses.append(Self.personalExpense(expense))
            personalRecurringOccurrences[occurrence.id] = occurrence
            guard save() else {
                // 端末に保存できなかった：支出と「追加済み」の両方を元に戻す
                expenses.removeAll { $0.id == expense.id }
                personalRecurringOccurrences[occurrence.id] = nil
                return .saveFailed
            }
            return nil
        }
        guard let sync = expenseSync, sync.canShareRecurringExpenses else { return .notEditable(ExpenseSharingBlock.notConnected.recurringMessage) }
        if let block = sync.expenseSharingBlock { return .notEditable(block.recurringMessage) }
        var shared = expense
        shared.ownership = .shared
        householdExpenses.append(shared)
        householdExpenseUpdateCount += 1
        pendingSharedExpenseCreates[shared.id] = shared
        householdRecurringOccurrences[occurrence.id] = occurrence
        pendingRecurringOccurrences[occurrence.id] = .set(occurrence)
        sync.createRecurringSharedExpense(shared, occurrence: occurrence)
        return nil
    }

    /// 「今月は追加しない」（支出は作らない。予算にも入らない。あとで「未確認に戻す」で取り消せる）
    @discardableResult
    func skipRecurring(templateID: UUID, month: BudgetMonth) -> RecurringExpenseError? {
        guard let template = recurringTemplate(id: templateID) else { return .notFound }
        let occurrence = RecurringOccurrence(templateID: templateID, monthKey: month.key, status: .skipped, expenseID: nil)
        guard recurringOccurrences(scope: template.isShared ? .household : .personal)[occurrence.id] == nil else { return .alreadyProcessed }
        guard template.isActive, let start = template.startMonth, month >= start else { return .paused }
        guard occurrence.isValid else { return .invalidMonth }
        guard template.isShared else {
            personalRecurringOccurrences[occurrence.id] = occurrence
            guard save() else {
                personalRecurringOccurrences[occurrence.id] = nil
                return .saveFailed
            }
            return nil
        }
        guard canEditHouseholdRecurring, let sync = expenseSync else { return .notEditable(ExpenseSharingBlock.notJoined.recurringMessage) }
        householdRecurringOccurrences[occurrence.id] = occurrence
        pendingRecurringOccurrences[occurrence.id] = .set(occurrence)
        sync.saveSharedRecurringSkip(occurrence)
        return nil
    }

    /// 「今月は追加しない」を未確認に戻す（追加済みは戻せない：二重に登録しないため）
    @discardableResult
    func undoRecurringSkip(templateID: UUID, month: BudgetMonth) -> RecurringExpenseError? {
        guard let template = recurringTemplate(id: templateID) else { return .notFound }
        let id = RecurringOccurrence.id(templateID: templateID, monthKey: month.key)
        guard let occurrence = recurringOccurrences(scope: template.isShared ? .household : .personal)[id] else { return .notFound }
        guard occurrence.status == .skipped else { return .cannotUndoCreated }
        guard template.isShared else {
            personalRecurringOccurrences[id] = nil
            guard save() else {
                personalRecurringOccurrences[id] = occurrence
                return .saveFailed
            }
            return nil
        }
        guard canEditHouseholdRecurring, let sync = expenseSync else { return .notEditable(ExpenseSharingBlock.notJoined.recurringMessage) }
        householdRecurringOccurrences[id] = nil
        pendingRecurringOccurrences[id] = .removed
        sync.undoSharedRecurringSkip(occurrence)
        return nil
    }

    /// Firestore から届いた設定の一覧で入れ替える（送信待ちの変更は、結果が届くまで保つ。書き戻さない）
    func applySharedRecurringTemplates(_ templates: [RecurringExpenseTemplate]) {
        receivedRecurringTemplates = templates
        rebuildHouseholdRecurringTemplates()
    }

    /// Firestore から届いた月ごとの状態の一覧で入れ替える（送信待ちの変更は、結果が届くまで保つ。書き戻さない）
    func applySharedRecurringOccurrences(_ occurrences: [RecurringOccurrence]) {
        var received: [String: RecurringOccurrence] = [:]
        for occurrence in occurrences where received[occurrence.id] == nil {
            received[occurrence.id] = occurrence
        }
        receivedRecurringOccurrences = received
        rebuildHouseholdRecurringOccurrences()
    }

    private func rebuildHouseholdRecurringTemplates() {
        var result = receivedRecurringTemplates.filter { pendingRecurringTemplates[$0.id] == nil }
        let receivedIDs = Set(result.map(\.id))
        for template in pendingRecurringTemplates.values.sorted(by: { $0.id.uuidString < $1.id.uuidString }) where !receivedIDs.contains(template.id) {
            result.append(template)
        }
        if result != householdRecurringTemplates { householdRecurringTemplates = result }
    }

    private func rebuildHouseholdRecurringOccurrences() {
        var result = receivedRecurringOccurrences
        for (id, pending) in pendingRecurringOccurrences {
            switch pending {
            case .set(let occurrence):
                // ほかの iPhone の記録がすでに届いていれば、そちらを使う（同じ月は1件だけ）
                if result[id] == nil { result[id] = occurrence }
            case .removed:
                result[id] = nil
            }
        }
        if result != householdRecurringOccurrences { householdRecurringOccurrences = result }
    }

    /// わが家で共有の定期支出の表示を消す（退出・わが家の削除・サインアウト・読めなくなったとき）。自分だけの定期支出は消さない
    func clearHouseholdRecurringExpenses() {
        pendingRecurringTemplates = [:]
        pendingRecurringOccurrences = [:]
        receivedRecurringTemplates = []
        receivedRecurringOccurrences = [:]
        if !householdRecurringTemplates.isEmpty { householdRecurringTemplates = [] }
        if !householdRecurringOccurrences.isEmpty { householdRecurringOccurrences = [:] }
    }

    /// 共有の設定の保存が確かめられた
    func sharedRecurringTemplateSaved(_ id: UUID) {
        if let template = pendingRecurringTemplates.removeValue(forKey: id) {
            receivedRecurringTemplates.removeAll { $0.id == id }
            receivedRecurringTemplates.append(template)
        }
        rebuildHouseholdRecurringTemplates()
    }

    /// 共有の設定の保存が断られた：元に戻す（新しい設定なら消す）
    func sharedRecurringTemplateSaveFailed(_ id: UUID, restoring previous: RecurringExpenseTemplate?) {
        pendingRecurringTemplates[id] = nil
        receivedRecurringTemplates.removeAll { $0.id == id }
        if let previous { receivedRecurringTemplates.append(previous) }
        rebuildHouseholdRecurringTemplates()
    }

    /// 共有の「今月分を追加」が確かめられた（共有の支出と「追加済み」の両方が保存された）
    func recurringSharedExpenseConfirmed(_ expenseID: Expense.ID, occurrence: RecurringOccurrence) {
        pendingSharedExpenseCreates[expenseID] = nil
        sharedRecurringOccurrenceSettled(occurrence.id, keeping: occurrence)
    }

    /// 共有の「今月分を追加」が断られた：支出も「追加済み」も作らない（自分だけの支出にも変えない。候補は未確認のまま、
    /// ほかの iPhone が先に追加していれば、その「追加済み」を出す）
    func recurringSharedExpenseFailed(_ expenseID: Expense.ID, occurrence: RecurringOccurrence) {
        pendingSharedExpenseCreates[expenseID] = nil
        if householdExpenses.contains(where: { $0.id == expenseID }) {
            householdExpenses.removeAll { $0.id == expenseID }
            householdExpenseUpdateCount += 1
        }
        pendingRecurringOccurrences[occurrence.id] = nil
        householdRecurringOccurrences[occurrence.id] = receivedRecurringOccurrences[occurrence.id]
        rebuildHouseholdRecurringOccurrences()
    }

    /// 共有の「今月は追加しない」・「未確認に戻す」が確かめられた
    func sharedRecurringOccurrenceSettled(_ id: String) {
        sharedRecurringOccurrenceSettled(id, keeping: nil)
    }

    private func sharedRecurringOccurrenceSettled(_ id: String, keeping created: RecurringOccurrence?) {
        if let pending = pendingRecurringOccurrences.removeValue(forKey: id) {
            switch pending {
            case .set(let occurrence):
                if receivedRecurringOccurrences[id] == nil { receivedRecurringOccurrences[id] = created ?? occurrence }
            case .removed:
                receivedRecurringOccurrences[id] = nil
            }
        }
        rebuildHouseholdRecurringOccurrences()
    }

    /// 共有の「今月は追加しない」が断られた：未確認に戻す
    func sharedRecurringSkipFailed(_ occurrence: RecurringOccurrence) {
        pendingRecurringOccurrences[occurrence.id] = nil
        householdRecurringOccurrences[occurrence.id] = receivedRecurringOccurrences[occurrence.id]
        rebuildHouseholdRecurringOccurrences()
    }

    /// 共有の「未確認に戻す」が断られた：「今月は追加しない」のまま
    func sharedRecurringUndoSkipFailed(_ occurrence: RecurringOccurrence) {
        pendingRecurringOccurrences[occurrence.id] = nil
        householdRecurringOccurrences[occurrence.id] = receivedRecurringOccurrences[occurrence.id] ?? occurrence
        rebuildHouseholdRecurringOccurrences()
    }

    // MARK: - リスト

    func list(id: LifeList.ID) -> LifeList? {
        lists.first(where: { $0.id == id })
    }

    func addList(title: String) {
        lists.append(LifeList(title: title))
        save()
    }

    func addItem(_ title: String, toList id: LifeList.ID) {
        guard let index = lists.firstIndex(where: { $0.id == id }) else { return }
        lists[index].items.append(LifeListItem(title: title))
        save()
    }

    func removeItems(at offsets: IndexSet, fromList id: LifeList.ID) {
        guard let index = lists.firstIndex(where: { $0.id == id }) else { return }
        for offset in offsets.sorted(by: >) where lists[index].items.indices.contains(offset) {
            lists[index].items.remove(at: offset)
        }
        save()
    }

    func renameListItem(_ itemID: LifeListItem.ID, in listID: LifeList.ID, to title: String) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        return updateListItems(in: listID) { items in
            guard let index = items.firstIndex(where: { $0.id == itemID }) else { return false }
            items[index].title = title
            return true
        }
    }

    func toggleListItem(_ itemID: LifeListItem.ID, in listID: LifeList.ID) -> Bool {
        updateListItems(in: listID) { items in
            guard let index = items.firstIndex(where: { $0.id == itemID }) else { return false }
            items[index].checked = !items[index].isChecked
            return true
        }
    }

    func moveListItems(from offsets: IndexSet, to destination: Int, in listID: LifeList.ID) -> Bool {
        updateListItems(in: listID) { items in
            guard !offsets.isEmpty, offsets.allSatisfy(items.indices.contains),
                  (0...items.count).contains(destination) else { return false }
            let moving = offsets.map { items[$0] }
            let insertion = destination - offsets.count(in: 0..<destination)
            for offset in offsets.reversed() { items.remove(at: offset) }
            items.insert(contentsOf: moving, at: insertion)
            return true
        }
    }

    private func updateListItems(in listID: LifeList.ID, _ update: (inout [LifeListItem]) -> Bool) -> Bool {
        guard let index = lists.firstIndex(where: { $0.id == listID }) else { return false }
        let previous = lists[index].items
        var updated = previous
        guard update(&updated) else { return false }
        guard updated != previous else { return true }
        lists[index].items = updated
        if save() { return true }
        lists[index].items = previous
        return false
    }

    // MARK: - 保証書（Premium「大切な書類」2026-10-13）

    func warranty(id: WarrantyDocument.ID) -> WarrantyDocument? {
        warranties.first { $0.id == id }
    }

    /// 保証書の写真（保証書の並び順どおり）
    func attachments(for documentID: WarrantyDocument.ID) -> [WarrantyAttachment] {
        guard let document = warranty(id: documentID) else {
            return warrantyAttachments.filter { $0.documentID == documentID }
        }
        return document.attachmentIDs.compactMap { id in
            warrantyAttachments.first { $0.id == id && $0.documentID == documentID }
        }
    }

    /// 同じ画像（SHA-256 が同じ）がすでに登録されている保証書
    func warrantyContainingImage(sha256: String) -> WarrantyDocument? {
        guard let attachment = warrantyAttachments.first(where: { $0.sha256 == sha256 }) else { return nil }
        return warranty(id: attachment.documentID)
    }

    /// 保証書を追加・更新する。新しい写真は原本のまま保存先へ移し、取り除いた写真は消す。
    /// 写真の保存に失敗したら、データは何も変えずに throw する（移した写真は一時フォルダへ戻っている）。
    @discardableResult
    func saveWarranty(
        _ document: WarrantyDocument,
        adding newFiles: [WarrantyStagedFile] = [],
        removing removedAttachmentIDs: Set<WarrantyAttachment.ID> = [],
        now: Date = Date()
    ) throws -> WarrantyDocument {
        let title = document.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw WarrantySaveError.missingTitle }

        let keptIDs = document.attachmentIDs.filter { id in
            !removedAttachmentIDs.contains(id)
                && warrantyAttachments.contains { $0.id == id && $0.documentID == document.id }
        }
        guard keptIDs.count + newFiles.count <= WarrantyDocument.maxAttachments else {
            throw WarrantyAttachmentError.tooManyAttachments
        }

        let committed = try warrantyStorage.commit(newFiles, documentID: document.id, now: now)

        var saved = document
        saved.title = title
        saved.attachmentIDs = keptIDs + committed.map(\.id)
        saved.updatedAt = now
        let removed = warrantyAttachments.filter { $0.documentID == document.id && !saved.attachmentIDs.contains($0.id) }
        warrantyAttachments.removeAll { $0.documentID == document.id && !saved.attachmentIDs.contains($0.id) }
        warrantyAttachments.append(contentsOf: committed)
        if let index = warranties.firstIndex(where: { $0.id == document.id }) {
            saved.createdAt = warranties[index].createdAt
            warranties[index] = saved
        } else {
            warranties.append(saved)
        }
        save()
        removed.forEach(warrantyStorage.delete)
        return saved
    }

    /// 保証書を削除する：データとすべての写真を消す（通知は、保証書の一覧が変わったときに予約し直して消える）
    func deleteWarranty(id: WarrantyDocument.ID) {
        warranties.removeAll { $0.id == id }
        warrantyAttachments.removeAll { $0.documentID == id }
        save()
        warrantyStorage.deleteFiles(for: id)
    }

    /// 写真を1枚消す（Premium 終了後も、容量を空けるために使える）
    func deleteWarrantyAttachment(id: WarrantyAttachment.ID) {
        guard let attachment = warrantyAttachments.first(where: { $0.id == id }) else { return }
        warrantyAttachments.removeAll { $0.id == id }
        if let index = warranties.firstIndex(where: { $0.id == attachment.documentID }) {
            warranties[index].attachmentIDs.removeAll { $0 == id }
        }
        save()
        warrantyStorage.delete(attachment)
    }

    /// 写真の合計の大きさ（この iPhone の中で使っている容量）
    var warrantyAttachmentByteCount: Int64 {
        warrantyAttachments.reduce(0) { $0 + $1.byteCount }
    }

    /// 起動時：一時ファイルと、どの保証書からも参照されていない写真を消す
    func cleanUpWarrantyFiles() {
        warrantyStorage.clearStaging()
        warrantyStorage.removeOrphans(keeping: warrantyAttachments)
    }
}

/// 保証書を保存できなかった理由
enum WarrantySaveError: Error, Equatable {
    /// 製品名が空
    case missingTitle
}
