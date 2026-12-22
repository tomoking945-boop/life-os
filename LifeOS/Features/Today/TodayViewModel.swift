import Foundation
import Observation

@Observable
final class TodayViewModel {
    private let store: LifeStore
    private let appState: AppState
    private(set) var now: Date

    /// 「あとで」シートの対象
    var postponingItem: LifeItem?
    /// 「共有用アカウント・わが家」のシートを出しているか（招待のカードから）
    var isShowingInvite = false
    /// 「今日これだけ」の残りを開いているか
    var isShowingRest = false
    /// 操作のあとに短く出す一言（例：明日に回しました）と「元に戻す」
    var feedback: LifeFeedback?

    init(store: LifeStore, appState: AppState, now: Date = LifeCalendar.now) {
        self.store = store
        self.appState = appState
        self.now = now
    }

    /// 今日画面の基準時刻を更新する。テストでは固定時刻を渡せる。
    func refreshNow(_ now: Date = LifeCalendar.now) {
        self.now = now
    }

    // MARK: - ヘッダー

    /// Editorial Living：英語の日付をセリフ体で（例：Saturday, October 3）
    var dateTitle: String { LifeFormatters.editorialDate(now) }
    /// 日本語の日付（小さく添える）
    var japaneseDateTitle: String { LifeFormatters.headerDate(now) }
    var spokenDateTitle: String { LifeFormatters.spokenDate(now) }

    /// 時間帯（背景の空気感と挨拶）。開発用設定で切り替えたときはそちらを使う。
    var timeOfDay: LifeTimeOfDay {
        appState.ambientPreview ?? LifeTimeOfDay(date: now)
    }

    /// 挨拶（時間帯で変わる。Mock の現在時刻 9:10 では従来どおり Good morning.）
    var greeting: String { timeOfDay.greeting }
    /// v2 の目標イメージに合わせたキャッチコピー（Ambient Header に一言が無いときに使う）
    let subtitle = "今日も、無理なく。"

    // MARK: - Ambient Header（Calm Future）

    /// いちばん上に出す一言。
    /// 次の予定があれば「10:30の歯医者まで1時間20分」、無ければ余白を伝える。
    var ambientMessage: String {
        if let next = nextEvent, let duration = LifeFormatters.duration(from: now, to: next.displayDate) {
            return "\(timeText(for: next))の\(next.title)まで\(duration)"
        }
        if hasNoSchedule {
            return "今日は少し余白があります"
        }
        return subtitle
    }

    /// 二つ目の一言（今日これだけ の件数・余力）。責めない言い方だけを使う。
    var ambientSubMessage: String {
        if energy == .low {
            return "今日は軽めで大丈夫です"
        }
        let progress = focusProgress
        let open = progress.total - progress.completed
        if open > 0 {
            return "今日は\(open)つだけで十分です"
        }
        if !extraItems.isEmpty {
            return "ほかは、余力があればで大丈夫です"
        }
        return subtitle
    }

    var ambientSpokenText: String {
        "\(greeting)。\(ambientMessage)。\(ambientSubMessage)"
    }

    // MARK: - フィルター

    var scope: ScopeFilter {
        get { appState.scope }
        set { appState.scope = newValue }
    }

    /// 一人モードでは「すべて / 自分 / 共有」を出さない
    var showsScopeFilter: Bool { appState.usageStyle.showsScopeFilter }

    private var todaysItems: [LifeItem] {
        store.items(on: now, scope: appState.effectiveScope, asOf: now)
    }

    // MARK: - 一人 / 家族・パートナー

    var usageCopy: String { appState.usageStyle.copy }

    /// 招待のカードを出すか（2026-10-28）：家族・パートナーモードで、Firebase の「わが家」がまだ自分1人のときだけ。
    /// 端末の中の Mock の「参加済み」の値は使わない。わが家が無い・サインインしていないときは、プロフィールから始める
    var showsInviteCard: Bool {
        appState.usageStyle == .shared && appState.householdMemberCount == 1
    }

    /// 招待のカードから、プロフィールと同じ「共有用アカウント・わが家」を開く（別の招待の画面は作らない）
    func startInvite() {
        isShowingInvite = true
    }

    // MARK: - 今日の勤務予定と今日これだけ

    var todayShifts: [LifeItem] {
        TodayFocusSelector.shifts(in: todaysItems)
    }

    private var focusSplit: (focus: [LifeItem], rest: [LifeItem]) {
        TodayFocusSelector.split(todaysItems)
    }

    /// 目立つ位置に出す最大3件。完了したものは下へ移動する（入れ替えはしない）。
    var focusItems: [LifeItem] {
        let focus = focusSplit.focus
        return focus.filter { !$0.isCompleted } + focus.filter(\.isCompleted)
    }

    func focusDetail(for item: LifeItem) -> String? {
        let timing = item.showsTime ? nil : (item.softTime ?? (item.kind == .shopping ? .onTheWayHome : nil))
        let parts = [timing?.label, detailText(for: item)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "・")
    }

    /// 勤務予定も含む、優先欄以外の今日の項目。
    var restItems: [LifeItem] { focusSplit.rest }

    // MARK: - 今日の流れ

    private var timeline: LivingTimelineBuilder.Timeline {
        LivingTimelineBuilder.build(items: restItems.filter { $0.scheduleLabel == nil }, now: now)
    }

    var timelineSections: [TimelineSection] { timeline.sections }

    /// 「余力があれば」に折りたたむ項目
    var extraItems: [LifeItem] { timeline.extra }

    var restToggleTitle: String {
        isShowingRest ? "閉じる" : "あと\(extraItems.count)件"
    }

    /// 区間の点の色に使う種類（最初の項目の種類）
    func markerKind(for section: TimelineSection) -> LifeItemKind {
        section.items.first?.kind ?? .todo
    }

    func isTime(_ section: TimelineSection) -> Bool {
        if case .time(_) = section.slot { return true }
        return false
    }

    /// タイムラインの行の補足（予定は残り時間、それ以外は従来の補足）
    func timelineDetail(for item: LifeItem) -> String? {
        if item.chorePlan != nil { return detailText(for: item) }
        if item.kind == .event && item.showsTime && item.displayDate > now {
            var parts = [remainingText(for: item)]
            if let assignee = item.assignee, assignee != .me {
                parts.append("担当：\(appState.profile.displayName(for: assignee))")
            }
            return parts.joined(separator: "・")
        }
        if item.showsTime {
            // 時刻はタイムラインの見出しに出ているので、補足には種類と担当だけ
            var parts: [String] = []
            if item.kind != .todo && item.kind != .event { parts.append(item.kind.label) }
            if let assignee = item.assignee, assignee != .me {
                parts.append("担当：\(appState.profile.displayName(for: assignee))")
            }
            return parts.isEmpty ? nil : parts.joined(separator: "・")
        }
        return detailText(for: item)
    }

    /// 次の予定（タイムラインで「パートナーと共有」を出す項目）か
    func isNextEvent(_ item: LifeItem) -> Bool {
        nextEvent?.id == item.id
    }

    var focusProgress: DailyTaskProgress { DailyTaskProgress(focusSplit.focus) }

    var isFocusCompleted: Bool { focusProgress.isComplete }

    let focusCompletedMessage = "今日の大事なこと、完了。おつかれさまでした。"

    // MARK: - 予定を登録した人（Build 19）

    /// 予定を最初に登録した人（予定でなければ nil）。カレンダーと同じ決まり（自分だけの予定は「自分」）
    func registrant(for item: LifeItem) -> ItemRegistrant? {
        item.kind == .event ? store.registrant(of: item) : nil
    }

    /// 予定の行の補足の前に「自分／パートナー／共有」を付ける（予定以外はそのまま）
    func registrantDetail(_ detail: String?, for item: LifeItem) -> String? {
        guard let registrant = registrant(for: item) else { return detail }
        return [registrant.label, item.scheduleLabel, detail].compactMap { $0 }.joined(separator: "・")
    }

    /// 行の補足（時刻・種類・担当）
    func detailText(for item: LifeItem) -> String? {
        if let plan = item.chorePlan {
            return [item.showsTime ? LifeFormatters.time(item.displayDate) : nil, plan.frequency.title,
                    "担当：" + item.choreAssigneeLabel].compactMap { $0 }.joined(separator: "・")
        }
        var parts: [String] = []
        if item.showsTime {
            let hour = LifeCalendar.calendar.component(.hour, from: item.displayDate)
            parts.append(item.deferredTo != nil && hour >= 18 ? "今夜" : LifeFormatters.time(item.displayDate))
        } else if item.kind != .todo {
            parts.append(item.kind.label)
        }
        if let assignee = item.assignee, assignee != .me {
            parts.append("担当：\(appState.profile.displayName(for: assignee))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "・")
    }

    func toggle(_ item: LifeItem) {
        store.toggleCompletion(of: item.id, at: now)
    }

    /// 優先欄で最後の1件をチェックしたときだけ、演出の合図を返す。
    func toggleFocusItem(_ item: LifeItem) -> Bool {
        let previous = focusProgress
        toggle(item)
        return focusProgress.reachedCompletion(from: previous) && appState.claimDailyTaskCelebration(on: now)
    }

    // MARK: - あとで

    func startPostponing(_ item: LifeItem) {
        postponingItem = item
    }

    func postpone(_ item: LifeItem, to option: PostponeOption) {
        let before = snapshot(of: item)
        expandedLeftoverID = nil
        store.reschedule(item.id, to: option.date(from: now), now: now)
        notify("「\(item.title)」を\(option.doneMessage)", undo: undoRestoring(before))
    }

    // MARK: - 元に戻す（Calm Future）

    private func notify(_ message: String, undo: (() -> Void)?) {
        feedback = LifeFeedback(message: message, undo: undo)
    }

    /// 「元に戻す」を押したとき
    func performUndo() {
        guard let undo = feedback?.undo else { return }
        undo()
        notify("元に戻しました", undo: nil)
    }

    /// 変更前の状態（保存されている最新のもの）
    private func snapshot(of item: LifeItem) -> LifeItem {
        store.visibleItems(asOf: now).first(where: { $0.id == item.id }) ?? item
    }

    /// わが家で共有している項目か（共有マーク。2026-10-28）
    func isShared(_ item: LifeItem) -> Bool {
        store.isHouseholdItem(item.id)
    }

    private func undoRestoring(_ before: LifeItem) -> () -> Void {
        let store = self.store
        return { store.restore(before) }
    }

    // MARK: - 未完了救済（昨日残ったもの）

    /// 責めないための見出し（赤字・警告は使わない）
    /// 昨日の分だけなら「昨日残ったもの」、2日以上前の分もあれば「残っているもの」
    var leftoverTitle: String {
        let yesterday = LifeCalendar.calendar.date(byAdding: .day, value: -1, to: LifeCalendar.startOfDay(now)) ?? now
        let onlyYesterday = leftovers.allSatisfy { LifeCalendar.isSameDay($0.displayDate, yesterday) }
        return onlyYesterday ? "昨日残ったもの" : "残っているもの"
    }

    /// 最初に見せる件数（多い日も詰め込みすぎない）
    let leftoverPreviewLimit = 3

    /// 残りをすべて開いているか
    var isShowingAllLeftovers = false

    /// 画面に出す分（ふだんは3件まで）
    var visibleLeftovers: [LifeItem] {
        isShowingAllLeftovers ? leftovers : Array(leftovers.prefix(leftoverPreviewLimit))
    }

    /// 「あと◯件」を出すか
    var hasHiddenLeftovers: Bool { leftovers.count > leftoverPreviewLimit }

    var leftoverToggleTitle: String {
        isShowingAllLeftovers ? "閉じる" : "あと\(leftovers.count - leftoverPreviewLimit)件"
    }

    /// 選択肢を開いている行（ふだんは1行だけ表示して、押したときだけ選択肢を出す）
    var expandedLeftoverID: LifeItem.ID?

    func toggleLeftoverExpansion(_ item: LifeItem) {
        expandedLeftoverID = expandedLeftoverID == item.id ? nil : item.id
    }

    var leftovers: [LifeItem] {
        store.leftovers(before: now, scope: appState.effectiveScope)
    }

    func leftoverDetail(for item: LifeItem) -> String {
        "\(LifeFormatters.shortDate(item.displayDate))の分"
    }

    func showToday(_ item: LifeItem) {
        let before = snapshot(of: item)
        expandedLeftoverID = nil
        store.reschedule(item.id, to: LifeCalendar.startOfDay(now), now: now)
        notify("「\(item.title)」を今日に表示します", undo: undoRestoring(before))
    }

    func moveToThisWeek(_ item: LifeItem) {
        postpone(item, to: .thisWeek)
    }

    func dropLeftover(_ item: LifeItem) {
        let before = snapshot(of: item)
        expandedLeftoverID = nil
        store.drop(item.id, at: now)
        let message = item.nextChoreDate == nil ? "「\(item.title)」はもうやらないことにしました" : "「\(item.title)」は今回だけお休みします"
        notify(message, undo: undoRestoring(before))
    }

    // MARK: - NEXT

    /// 現在時刻より後の今日の予定（時刻順）
    private var upcomingEvents: [LifeItem] {
        todaysItems
            .filter { $0.kind == .event && $0.showsTime && $0.displayDate > now }
            .sorted { $0.displayDate < $1.displayDate }
    }

    /// 現在時刻より後で最も近い予定
    var nextEvent: LifeItem? { upcomingEvents.first }

    /// NEXT の後に続く今日の予定（「このあと」として NEXT カードの下に小さく表示）
    /// 決定済み：NEXT 以外の今日の予定は NEXT カードの下に並べる（2026-09-28）。
    var laterEvents: [LifeItem] { Array(upcomingEvents.dropFirst()) }

    func timeText(for item: LifeItem) -> String {
        LifeFormatters.time(item.displayDate)
    }

    func remainingText(for item: LifeItem) -> String {
        LifeFormatters.remaining(from: now, to: item.displayDate)
    }

    // MARK: - 暮らしメモリー

    /// 今日画面に出す件数の上限（情報を詰め込みすぎない）
    private let memoryLimit = 2

    var showsMemorySection: Bool { appState.effectiveScope.includes(.personal) }

    private var dueMemories: [LifeMemory] {
        guard showsMemorySection else { return [] }
        return store.memories.filter { LifeMemoryEvaluator.isDue($0, now: now) }
    }

    var visibleMemories: [LifeMemory] { Array(dueMemories.prefix(memoryLimit)) }

    var hasMoreMemories: Bool { dueMemories.count > memoryLimit }

    func memoryMessage(_ memory: LifeMemory) -> String {
        LifeMemoryEvaluator.message(memory, now: now)
    }

    func memoryCycle(_ memory: LifeMemory) -> String {
        LifeMemoryEvaluator.cycleText(memory, now: now)
    }

    /// ボタンの文言（なければボタンを出さない）
    func memoryActionTitle(_ memory: LifeMemory) -> String? {
        switch memory.action {
        case .addToShopping(_): return "買い物に追加"
        case .addOnSaturday(_): return "土曜日に追加"
        case .addToTodo(_): return "やることに追加"
        case .notifyOnly: return nil
        }
    }

    /// カードの細い光の色に使う種類（買い物・家事・やること）
    func memoryKind(_ memory: LifeMemory) -> LifeItemKind {
        switch memory.action {
        case .addToShopping(_): return .shopping
        case .addOnSaturday(_): return .chore
        case .addToTodo(_): return .todo
        case .notifyOnly: return .event
        }
    }

    /// 「今回はスキップ」を出すか（前回からの周期のものだけ）
    func canSkipMemory(_ memory: LifeMemory) -> Bool {
        if case .sinceLast(_, _) = memory.rule { return true }
        return false
    }

    func performMemoryAction(_ memory: LifeMemory) {
        let today = LifeCalendar.startOfDay(now)
        let tomorrow = PostponeOption.tomorrow.date(from: now)
        let memoryBefore = memory
        let store = self.store

        /// 追加した項目を取り除き、メモリーを前の状態に戻す
        func undo(removing item: LifeItem?) -> () -> Void {
            let ids: Set<LifeItem.ID> = item.map { Set([$0.id]) } ?? Set<LifeItem.ID>()
            return {
                store.removeItems(withIDs: ids)
                store.restoreMemory(memoryBefore)
            }
        }

        switch memory.action {
        case let .addToShopping(title):
            let item = LifeItem(title: title, kind: .shopping, ownership: .personal, date: today, assignee: .me, memoryID: memory.id)
            store.add([item])
            store.hideMemory(memory.id, until: tomorrow)
            store.recordMemoryDecision(memory.id, choice: .accepted, at: now)
            notify("「\(title)」を買い物に追加しました", undo: undo(removing: item))
        case let .addOnSaturday(title):
            let saturday = PostponeOption.weekend.date(from: now)
            let item = LifeItem(title: title, kind: .chore, ownership: .personal, date: saturday, assignee: .me, memoryID: memory.id)
            store.add([item])
            store.hideMemory(memory.id, until: tomorrow)
            store.recordMemoryDecision(memory.id, choice: .accepted, at: now)
            notify("「\(title)」を\(LifeFormatters.shortDate(saturday))に追加しました", undo: undo(removing: item))
        case let .addToTodo(title):
            let item = LifeItem(title: title, kind: .todo, ownership: .personal, date: today, assignee: .me, memoryID: memory.id)
            store.add([item])
            store.hideMemory(memory.id, until: tomorrow)
            store.recordMemoryDecision(memory.id, choice: .accepted, at: now)
            notify("「\(title)」をやることに追加しました", undo: undo(removing: item))
        case .notifyOnly:
            store.hideMemory(memory.id, until: tomorrow)
        }
    }

    /// 今回はスキップ：周期を今日から数え直す
    /// TODO: 「今回はスキップ」で周期を数え直すか、一定期間だけ隠すかは仕様に明記がない。現状は数え直す。
    func skipMemory(_ memory: LifeMemory) {
        let memoryBefore = memory
        let store = self.store
        store.restartMemoryCycle(memory.id, from: now)
        store.recordMemoryDecision(memory.id, choice: .skipped, at: now)
        notify("「\(memory.title)」は今回スキップしました", undo: { store.restoreMemory(memoryBefore) })
    }

    // MARK: - 家事オートパイロット

    private var autopilotDay: AutopilotDay { store.autopilotDay(for: now) }

    var energy: EnergyLevel? { autopilotDay.energy }

    func selectEnergy(_ energy: EnergyLevel) {
        store.setEnergy(energy, now: now)
    }

    var autopilotChores: [ChoreTemplate] {
        guard let energy else { return [] }
        return ChoreTemplate.chores(for: energy, from: store.choreTemplates)
    }

    func isChoreDone(_ chore: ChoreTemplate) -> Bool {
        autopilotDay.doneChoreIDs.contains(chore.id)
    }

    func toggleChore(_ chore: ChoreTemplate) {
        store.toggleChore(chore.id, now: now)
    }

    var autopilotSummary: String {
        let total = autopilotChores.reduce(0) { $0 + $1.minutes }
        return "\(autopilotChores.count)つ・合計\(total)分"
    }

    // MARK: - 習慣（Calm Future 第3段階：生活リズム）

    /// 余力が少ない日に、軽くない習慣も開いているか
    var isShowingAllHabits = false

    /// 今日の習慣（毎日くり返す。できていなくても警告などは出さない）
    var todaysHabits: [Habit] {
        store.habits(on: now)
    }

    /// 余力が「少ない」日か
    private var isLowEnergy: Bool { energy == .low }

    /// 画面に出す習慣（余力が少ない日は軽い習慣だけ。開けば全部）
    var visibleHabits: [Habit] {
        guard isLowEnergy && !isShowingAllHabits else { return todaysHabits }
        return todaysHabits.filter(\.isLight)
    }

    /// 余力が少ない日に、軽くない習慣を開閉するボタンを出すか
    var canToggleHabits: Bool {
        isLowEnergy && todaysHabits.contains { !$0.isLight }
    }

    var habitToggleTitle: String {
        let hidden = todaysHabits.filter { !$0.isLight }.count
        return isShowingAllHabits ? "閉じる" : "ほかの習慣 \(hidden)件"
    }

    /// 第3段階より前に、日付つきの項目として追加した習慣（同じ名前のくり返す習慣が無いもの）。従来どおり表示する。
    var legacyHabitItems: [LifeItem] {
        let titles = Set(store.habits.map(\.title))
        return todaysItems.filter { $0.isHabit && !titles.contains($0.title) }
    }

    var hasHabits: Bool {
        !todaysHabits.isEmpty || !legacyHabitItems.isEmpty
    }

    func isHabitDone(_ habit: Habit) -> Bool {
        habit.isDone(on: now)
    }

    func toggleHabit(_ habit: Habit) {
        store.toggleHabit(habit.id, on: now)
    }

    /// 直近7日の点
    func rhythmDays(_ habit: Habit) -> [HabitRhythmDay] {
        HabitRhythm.days(for: habit, now: now)
    }

    /// 責めない一言（最近、自然に続いています など）
    func rhythmMessage(_ habit: Habit) -> String {
        HabitRhythm.message(for: habit, now: now)
    }

    var habitFootnote: String {
        isLowEnergy ? "今日は軽い習慣だけで十分です。" : "できた日だけ、チェックすれば十分です。"
    }

    // MARK: - LifeOSからの提案（Calm Future 第3段階）

    /// 今日出す提案（無ければ nil）。自動では変えず、「移動する」を押したときだけ変える。
    var suggestion: LifeSuggestion? {
        LifeSuggestionEngine.suggestion(
            todayItems: todaysItems,
            extraItems: extraItems,
            energy: energy,
            decisions: store.suggestionDecisions,
            now: now
        )
    }

    /// 「移動する」：提案どおりに移し、理由と「元に戻す」を出す
    func acceptSuggestion(_ suggestion: LifeSuggestion) {
        let store = self.store
        guard let item = store.visibleItems.first(where: { $0.id == suggestion.itemID }) else { return }
        let before = snapshot(of: item)
        let decision = SuggestionDecision(kind: suggestion.kind, subject: suggestion.itemTitle, decidedAt: now, choice: .accepted)
        store.reschedule(item.id, to: suggestion.targetDate)
        store.recordSuggestion(decision)
        notify(
            "「\(suggestion.itemTitle)」を\(suggestion.targetText)へ移しました。今日に少し余裕ができます",
            undo: {
                store.restore(before)
                store.removeSuggestionDecision(decision.id)
            }
        )
    }

    /// 「今日はそのまま」：何も変えず、今日はもう出さない
    func keepSuggestion(_ suggestion: LifeSuggestion) {
        let store = self.store
        let decision = SuggestionDecision(kind: suggestion.kind, subject: suggestion.itemTitle, decidedAt: now, choice: .kept)
        store.recordSuggestion(decision)
        notify("今日はこのままにします", undo: { store.removeSuggestionDecision(decision.id) })
    }

    // MARK: - Inbox

    var inboxCount: Int { store.inbox.count }

    var inboxSummary: String { "未整理 \(inboxCount)件・今日の整理は30秒" }

    var hasRemainingTimeline: Bool { !timelineSections.isEmpty || !extraItems.isEmpty }

    var hasNoSchedule: Bool {
        todayShifts.isEmpty && focusItems.isEmpty && !hasRemainingTimeline
    }

    // MARK: - MONEY（Build 24：「お金」の画面と同じ数え方。docs/BUILD_24_MONTHLY_BUDGET_AND_CATEGORY_SUMMARY.md）
    //
    // 2026-10-01 の決定（お金は「自分／共有」で分けない）は、Build 13 で家計簿を「自分だけ／わが家で共有」に分けたため、
    // Build 24 で「お金」の画面と同じ範囲（すべて／自分／共有）に合わせた。以前の見本の固定値（今月 ¥82,450 など）は使わない

    /// 今の範囲の予算（「お金」の画面のカードと同じ。「すべて」は自分だけ・わが家で共有の2つ。一人で使う設定は自分だけ）
    var moneyScopes: [BudgetScope] {
        BudgetScope.cards(showsScopeFilter: appState.usageStyle.showsScopeFilter, effectiveScope: appState.effectiveScope)
    }

    /// 今月の予算と実績（「お金」の画面の budgetSummary と同じ計算）
    var moneySummaries: [MonthlyBudgetSummary] {
        let month = BudgetMonth(date: now)
        return moneyScopes.map { scope in
            MonthlyBudgetCalculator.summary(
                month: month,
                scope: scope,
                plan: store.monthlyBudget(for: month, scope: scope),
                expenses: store.visibleExpenses(scope: scope.expenseScope),
                today: now
            )
        }
    }

    /// 今日の支出（今の範囲。支出の日付で数える）
    var todaySpending: Int {
        moneyScopes.reduce(0) { total, scope in
            store.visibleExpenses(scope: scope.expenseScope)
                .filter { LifeCalendar.isSameDay($0.date, now) }
                .reduce(total) { MonthlyBudgetCalculator.saturatingAdd($0, $1.amount) }
        }
    }

    /// 今月の支出（今の範囲。「すべて」は自分だけと共有の支出の合計。予算は足さない）
    var monthSpending: Int {
        moneySummaries.reduce(0) { MonthlyBudgetCalculator.saturatingAdd($0, $1.spent) }
    }

    /// 予算の細い線（予算が1つで、設定してあるときだけ。「すべて」では予算を混ぜないので出さない）
    var budgetRatio: Double? {
        guard moneySummaries.count == 1, let summary = moneySummaries.first, summary.hasBudget else { return nil }
        return summary.barRatio
    }

    /// 予算の一言（1行。「すべて」は自分と共有を分けて短く。足して「総予算」にしない）
    var budgetText: String {
        let summaries = moneySummaries
        if summaries.count == 1, let summary = summaries.first {
            return summary.hasBudget ? "予算 \(summary.statusText)" : "今月の予算は未設定"
        }
        return summaries.map { summary in
            let name = summary.scope == .personal ? "自分" : "共有"
            guard summary.hasBudget else { return "\(name) 予算未設定" }
            if let overAmount = summary.overAmount { return "\(name) \(LifeFormatters.yen(overAmount))上回り" }
            return "\(name) 残り \(LifeFormatters.yen(summary.remaining ?? 0))"
        }.joined(separator: "・")
    }

    /// VoiceOver（今日・今月・予算の一言）
    var moneySpokenLabel: String {
        var parts = ["お金", "今日の支出 \(LifeFormatters.yenSpoken(todaySpending))", "今月の支出 \(LifeFormatters.yenSpoken(monthSpending))"]
        let summaries = moneySummaries
        for summary in summaries {
            let name = summaries.count == 1 ? "予算" : summary.scope.budgetTitle
            if let overAmount = summary.overAmount {
                parts.append("\(name)を\(LifeFormatters.yenSpoken(overAmount))上回っています")
            } else if let remaining = summary.remaining {
                parts.append("\(name) 残り \(LifeFormatters.yenSpoken(remaining))")
            } else {
                parts.append("\(name)は未設定")
            }
        }
        return parts.joined(separator: "、")
    }

    /// MONEY をタップしたとき：「お金」の画面を開く
    func openMoney() {
        appState.selectedTab = .money
    }

    // MARK: - 定期支出を確認（2026-11-11 Build 25。docs/BUILD_25_RECURRING_EXPENSES.md）
    //
    // 今月の「未確認」で、支払予定日を過ぎた・今日・7日以内のものだけ。自動で保存しない・通知を出さない（通知の許可も求めない）

    /// 確認したい定期支出（今の範囲。「お金」の画面の候補と同じ決まり）
    var recurringToReview: [RecurringCandidate] {
        let month = BudgetMonth(date: now)
        return moneyScopes.flatMap { scope in
            RecurringExpenseSchedule.needsReview(
                RecurringExpenseSchedule.candidates(
                    templates: store.recurringTemplates(scope: scope),
                    occurrences: store.recurringOccurrences(scope: scope),
                    month: month
                ),
                today: now
            )
        }
    }

    /// 「定期支出を確認」の一言（名前・金額は出さず、件数だけ）
    var recurringReviewText: String? {
        let candidates = recurringToReview
        guard !candidates.isEmpty else { return nil }
        let today = LifeCalendar.startOfDay(now)
        let overdue = candidates.filter { LifeCalendar.startOfDay($0.dueDate) < today }.count
        let dueToday = candidates.filter { LifeCalendar.isSameDay($0.dueDate, now) }.count
        var parts = ["未確認 \(candidates.count)件"]
        if overdue > 0 { parts.append("支払日を過ぎた \(overdue)件") }
        if dueToday > 0 { parts.append("今日が支払日 \(dueToday)件") }
        return parts.joined(separator: "・")
    }

    // MARK: - 広告

    var showsAd: Bool { !appState.isPremium }
}
