import Foundation

/// 買い物のカテゴリー（v2 仕様 11）
enum ShoppingCategory: String, CaseIterable, Identifiable, Hashable, Codable {
    case food
    case chilled
    case dailyGoods
    case drinks
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .food: return "食品"
        case .chilled: return "冷蔵"
        case .dailyGoods: return "日用品"
        case .drinks: return "飲料"
        case .other: return "その他"
        }
    }
}

/// よく買うもの（共有スターター・買い物の再購入候補で使う）
struct FrequentPurchase: Identifiable, Hashable, Codable {
    let id: UUID
    var title: String
    var categories: [ShoppingCategory]
    /// 前回買った日と、購入周期を求めるために使う直近の購入日。
    var lastPurchasedAt: Date?
    var recentPurchaseDays: [Date]?

    mutating func recordPurchase(on date: Date) {
        let previous = recentPurchaseDays ?? lastPurchasedAt.map { [$0] } ?? []
        let days = Set((previous + [date]).map(LifeCalendar.startOfDay))
        recentPurchaseDays = Array(days.sorted().suffix(6))
        lastPurchasedAt = max(lastPurchasedAt ?? date, date)
    }

    /// 購入日が3日以上あれば、間隔の中央値を使う。記録が少ないときは従来の7日。
    var suggestedInterval: Int {
        let days = Array(Set((recentPurchaseDays ?? []).map(LifeCalendar.startOfDay))).sorted()
        guard days.count >= 3 else { return 7 }
        let gaps = zip(days, days.dropFirst()).map { LifeMemoryEvaluator.daysBetween($0, $1) }.sorted()
        let middle = gaps.count / 2
        if gaps.count.isMultiple(of: 2) {
            let lower = gaps[middle - 1]
            return lower + (gaps[middle] - lower) / 2
        }
        return gaps[middle]
    }

    init(id: UUID = UUID(), title: String, categories: [ShoppingCategory], lastPurchasedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.categories = categories
        self.lastPurchasedAt = lastPurchasedAt
    }

    /// 「食品 / 冷蔵」
    var categoryText: String {
        categories.map(\.label).joined(separator: " / ")
    }
}
