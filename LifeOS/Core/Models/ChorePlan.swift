import Foundation

/// 家事は1系列1件。起動・同期・日付変更で次回の文書を作らない。
enum ChoreFrequency: String, CaseIterable, Codable {
    case once, daily, weekly, fortnightly, monthly

    var title: String {
        switch self {
        case .once: "1回だけ"
        case .daily: "毎日"
        case .weekly: "毎週"
        case .fortnightly: "隔週"
        case .monthly: "毎月"
        }
    }

    var intervalDays: Int? {
        switch self {
        case .daily: 1
        case .weekly: 7
        case .fortnightly: 14
        default: nil
        }
    }
}

/// わが家の役割を基準に保存する。見る人が変わっても担当が逆転しない。
enum ChoreDuty: String, Codable {
    case owner, member, either, ownerFirst, memberFirst

    var alternating: Bool { self == .ownerFirst || self == .memberFirst }

    func assignee(index: Int, viewerIsOwner: Bool) -> Assignee {
        guard self != .either else { return .either }
        let startsWithOwner = self == .owner || self == .ownerFirst
        let ownerTurn = alternating && !index.isMultiple(of: 2) ? !startsWithOwner : startsWithOwner
        return ownerTurn == viewerIsOwner ? .me : .partner
    }

    func title(viewerIsOwner: Bool) -> String {
        if self == .either { return "どちらでも" }
        let first = assignee(index: 0, viewerIsOwner: viewerIsOwner) == .me ? "自分" : "パートナー"
        return alternating ? "交代（" + first + "から）" : first
    }
}

struct ChorePlan: Hashable, Codable {
    var start: Date
    var frequency: ChoreFrequency
    var duty: ChoreDuty
    var effort: Int? = nil

    var isValid: Bool { (1...3).contains(effort ?? 2) && (frequency != .once || !duty.alternating) }

    /// 31日始まりなら2月は末日、3月は31日。前回の補正日を次の基準にしない。
    func date(at index: Int) -> Date? {
        guard index >= 0 else { return nil }
        if index == 0 { return start }
        let cal = LifeCalendar.calendar
        if let days = frequency.intervalDays {
            return cal.date(byAdding: .day, value: days * index, to: start)
        }
        guard frequency == .monthly else { return nil }
        return cal.date(byAdding: .month, value: index, to: start)
    }

    func index(on day: Date) -> Int {
        let cal = LifeCalendar.calendar
        if let step = frequency.intervalDays {
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: day)).day ?? 0
            return max(0, days / step)
        }
        guard frequency == .monthly else { return 0 }
        let months = cal.dateComponents([.month], from: LifeCalendar.startOfMonth(start),
                                         to: LifeCalendar.startOfMonth(day)).month ?? 0
        guard months > 0, let candidate = date(at: months) else { return 0 }
        return cal.startOfDay(for: candidate) > day ? months - 1 : months
    }
}

extension LifeItem {
    /// date は最後に操作した回、plan.start は初回。繰り越しが何日分も積み上がらないよう、最新の回だけを出す。
    func currentChore(at now: Date, viewerIsOwner: Bool) -> LifeItem {
        guard kind == .chore, let plan = chorePlan else { return self }
        var result = self
        let index = plan.index(on: now)
        // 延期先の日までは一つの家事として扱い、同じ日に二重に出さない。
        if let due = plan.date(at: index), LifeCalendar.startOfDay(due) > max(date, displayDate) {
            result.date = due
            result.isCompleted = choreHistory?[ChoreCompletion.key(due)] != nil
            result.deferredTo = nil
            result.droppedAt = nil
        }
        result.assignee = ownership == .personal ? .me :
            plan.duty.assignee(index: plan.index(on: result.date), viewerIsOwner: viewerIsOwner)
        return result
    }

    var nextChoreDate: Date? {
        guard let plan = chorePlan else { return nil }
        return plan.date(at: plan.index(on: max(date, displayDate)) + 1)
    }

    var choreAssigneeLabel: String {
        switch assignee {
        case .me: "自分"
        case .partner: "パートナー"
        case .either: "どちらでも"
        case nil: "未設定"
        }
    }
}

struct ChoreDraft: Identifiable {
    let id: UUID
    let original: LifeItem?
    // 編集中に別のわが家に移った場合は、以前の下書きを送らない。
    var householdSession: UUID?
    var title: String
    var start: Date
    var frequency: ChoreFrequency
    var duty: ChoreDuty
    var destination: SaveDestination
    var hasTime: Bool
    var effort: Int

    init(item: LifeItem? = nil, now: Date = LifeCalendar.now, householdSession: UUID? = nil) {
        self.householdSession = householdSession
        original = item
        id = item?.id ?? UUID()
        title = item?.title ?? ""
        start = item?.chorePlan?.start ?? item?.date ?? now
        frequency = item?.chorePlan?.frequency ?? .once
        duty = item?.chorePlan?.duty ?? .owner
        destination = item?.ownership == .shared ? .household : .personal
        hasTime = item?.hasTime ?? false
        effort = item?.chorePoints ?? 2
    }

    var name: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var validName: Bool { !name.isEmpty && name.unicodeScalars.count <= SharedItemPayload.maxTitleLength }

    func makeItem(current: LifeItem?, now: Date, viewerIsOwner: Bool) -> LifeItem? {
        guard validName else { return nil }
        let personal = destination == .personal
        let date = hasTime ? start : LifeCalendar.startOfDay(start)
        let plan = ChorePlan(start: date, frequency: frequency, duty: personal ? .owner : duty, effort: effort)
        guard plan.isValid else { return nil }
        var item = current ?? LifeItem(id: id, title: name, kind: .chore,
                                      ownership: personal ? .personal : .shared, date: date)
        if (item.chorePlan?.frequency ?? .once) != frequency || !LifeCalendar.isSameDay(item.chorePlan?.start ?? item.date, date) {
            item.date = date
            item.isCompleted = false
            item.droppedAt = nil
            item.deferredTo = nil
        } else if let occurrence = plan.date(at: plan.index(on: item.date)) {
            item.date = occurrence
        }
        item.title = name
        item.hasTime = hasTime
        item.chorePlan = plan
        var projected = item.currentChore(at: now, viewerIsOwner: viewerIsOwner)
        if projected.choreHistory?[ChoreCompletion.key(projected.date)] != nil {
            projected.isCompleted = true
        }
        return projected
    }
}
