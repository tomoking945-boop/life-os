import Foundation

/// 暮らしメモリー：生活の周期や忘れやすいことを覚えておく。
/// このiPhoneに保存する、個人の繰り返しの目安。
///
/// Calm Future 第3段階で、記録（前回・誰が対応したか）・季節による変化・提案を採用／スキップした履歴を
/// 持てるようにした。どれも以前の保存データには無いため Optional（無ければ従来どおりの動き）。
struct LifeMemory: Identifiable, Hashable, Codable {
    let id: UUID
    var title: String
    var rule: MemoryRule
    var action: MemoryAction
    /// 「この日時までは今日画面に出さない」（対応済み・スキップ後）
    var hiddenUntil: Date?
    /// 実施・購入した記録（新しい順とは限らない。前回の日・平均周期・誰が対応したかに使う）
    var history: [MemoryRecord]?
    /// 提案を採用／スキップした履歴
    var decisions: [MemoryDecision]?
    /// 季節による変化（例：冷暖房を使う季節はエアコン掃除の周期を短くする）
    var seasonal: SeasonalCycle?

    init(
        id: UUID = UUID(),
        title: String,
        rule: MemoryRule,
        action: MemoryAction,
        hiddenUntil: Date? = nil,
        history: [MemoryRecord]? = nil,
        decisions: [MemoryDecision]? = nil,
        seasonal: SeasonalCycle? = nil
    ) {
        self.id = id
        self.title = title
        self.rule = rule
        self.action = action
        self.hiddenUntil = hiddenUntil
        self.history = history
        self.decisions = decisions
        self.seasonal = seasonal
    }
}

/// いつ知らせるか
enum MemoryRule: Hashable, Codable {
    /// 前回から一定日数たったら（例：シャンプー 前回購入から7週間）
    case sinceLast(lastDate: Date, dueAfterDays: Int)
    /// 毎月決まった日の数日前から（例：家賃 毎月27日）
    case monthlyDay(day: Int, noticeDaysBefore: Int)
    /// 決まった曜日（例：ゴミ 火曜・金曜。日=1 … 土=7）
    case weekdays([Int])
}

/// 今日画面のボタンでできること
enum MemoryAction: Hashable, Codable {
    /// 買い物に追加（タイトル）
    case addToShopping(String)
    /// 土曜日の家事に追加（タイトル）
    case addOnSaturday(String)
    /// やることに追加（タイトル）
    case addToTodo(String)
    /// お知らせだけ
    case notifyOnly
}

struct LifeMemoryDraft {
    enum Frequency: String, CaseIterable {
        case interval, monthly, weekly

        var title: String {
            switch self {
            case .interval: "前回からの日数"
            case .monthly: "毎月の決まった日"
            case .weekly: "毎週の決まった曜日"
            }
        }
    }

    enum Action: String, CaseIterable {
        case notice, todo, shopping, saturday

        var title: String {
            switch self {
            case .notice: "今日に表示するだけ"
            case .todo: "やることに追加できる"
            case .shopping: "買い物に追加できる"
            case .saturday: "土曜日の家事に追加できる"
            }
        }
    }

    var title = ""
    var frequency: Frequency = .interval
    var startDate: Date
    var intervalDays = 30
    var monthDay = 1
    var noticeDays = 0
    var weekdays: Set<Int> = []
    var action: Action = .notice
    var actionTitle = ""

    init(memory: LifeMemory? = nil, now: Date) {
        startDate = LifeCalendar.startOfDay(now)
        guard let memory else { return }
        title = memory.title

        switch memory.rule {
        case let .sinceLast(lastDate, dueAfterDays):
            startDate = lastDate
            intervalDays = dueAfterDays
        case let .monthlyDay(day, noticeDaysBefore):
            frequency = .monthly
            monthDay = day
            noticeDays = noticeDaysBefore
        case let .weekdays(values):
            frequency = .weekly
            weekdays = Set(values.filter { (1...7).contains($0) })
        }

        switch memory.action {
        case .notifyOnly: break
        case let .addToTodo(name): (action, actionTitle) = (.todo, name)
        case let .addToShopping(name): (action, actionTitle) = (.shopping, name)
        case let .addOnSaturday(name): (action, actionTitle) = (.saturday, name)
        }
        if actionTitle == title { actionTitle = "" }
    }

    var validationMessage: String? {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return "名前を入力してください。" }
        if frequency == .weekly, !weekdays.contains(where: (1...7).contains) {
            return "曜日を1つ以上選んでください。"
        }
        if frequency == .interval, !(1...3_650).contains(intervalDays) { return "日数は1〜3,650日で指定してください。" }
        if frequency == .monthly, !(1...31).contains(monthDay) || !(0...7).contains(noticeDays) {
            return "日付と何日前に表示するかを確認してください。"
        }
        return nil
    }

    func applying(to existing: LifeMemory?) -> LifeMemory? {
        guard validationMessage == nil else { return nil }
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let itemTitle = actionTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = itemTitle.isEmpty ? name : itemTitle
        let rule: MemoryRule
        switch frequency {
        case .interval: rule = .sinceLast(lastDate: startDate, dueAfterDays: intervalDays)
        case .monthly: rule = .monthlyDay(day: monthDay, noticeDaysBefore: noticeDays)
        case .weekly: rule = .weekdays(weekdays.filter { (1...7).contains($0) }.sorted())
        }
        let resultAction: MemoryAction
        switch action {
        case .notice: resultAction = .notifyOnly
        case .todo: resultAction = .addToTodo(label)
        case .shopping: resultAction = .addToShopping(label)
        case .saturday: resultAction = .addOnSaturday(label)
        }
        var memory = existing ?? LifeMemory(title: name, rule: rule, action: resultAction)
        if memory.rule != rule { memory.hiddenUntil = nil }
        memory.title = name
        memory.rule = rule
        memory.action = resultAction
        return memory
    }
}

/// 実施・購入した記録（暮らしメモリーから追加した項目を完了したときに残す）
struct MemoryRecord: Identifiable, Hashable, Codable {
    let id: UUID
    /// 実施・購入した日時
    var date: Date
    /// 誰が対応したか（分からなければ nil）
    var by: Assignee?
    /// この記録のもとになった項目（完了を取り消したときに記録も消すため）
    var itemID: LifeItem.ID?

    init(id: UUID = UUID(), date: Date, by: Assignee? = nil, itemID: LifeItem.ID? = nil) {
        self.id = id
        self.date = date
        self.by = by
        self.itemID = itemID
    }
}

/// 提案を採用／スキップした記録
struct MemoryDecision: Identifiable, Hashable, Codable {
    let id: UUID
    var decidedAt: Date
    var choice: SuggestionChoice

    init(id: UUID = UUID(), decidedAt: Date, choice: SuggestionChoice) {
        self.id = id
        self.decidedAt = decidedAt
        self.choice = choice
    }
}

/// 季節による周期の変化（指定した月のあいだは周期を変える）
struct SeasonalCycle: Hashable, Codable {
    /// 対象の月（1〜12）
    var months: [Int]
    /// その月のあいだの周期（日）
    var dueAfterDays: Int
    /// 画面に出す説明（例：冷暖房を使う季節）
    var note: String
}
