import Foundation

/// 今日の、自分が取りかかれるやることを最大3件選ぶ。
enum TodayFocusSelector {
    static let maxCount = 3

    static func shifts(in items: [LifeItem]) -> [LifeItem] {
        items.filter { $0.scheduleLabel != nil }
    }

    /// 時刻のあるものが先。同じ条件なら生活上の区分と日付で並べる。
    /// 完了した項目も同じ候補に残すので、完了操作だけで別の項目に入れ替わらない。
    static func split(_ items: [LifeItem]) -> (focus: [LifeItem], rest: [LifeItem]) {
        let candidates = items.filter { !$0.isHabit }
        let focus = candidates.filter {
            $0.isTask && $0.assignee != .partner && $0.softTime != .ifYouHaveTime
        }
        .sorted { lhs, rhs in
            if lhs.showsTime != rhs.showsTime { return lhs.showsTime }
            if lhs.showsTime, lhs.displayDate != rhs.displayDate { return lhs.displayDate < rhs.displayDate }
            let left = kindRank(lhs.kind)
            let right = kindRank(rhs.kind)
            if left != right { return left < right }
            if lhs.displayDate != rhs.displayDate { return lhs.displayDate < rhs.displayDate }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        .prefix(maxCount)
        let focusedIDs = Set(focus.map(\.id))
        return (Array(focus), candidates.filter { !focusedIDs.contains($0.id) })
    }

    private static func kindRank(_ kind: LifeItemKind) -> Int {
        switch kind {
        case .chore: return 0
        case .shopping: return 1
        case .payment: return 2
        case .todo: return 3
        case .event, .habit: return 4
        }
    }
}
