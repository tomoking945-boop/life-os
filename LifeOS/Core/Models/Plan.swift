import Foundation

/// 利用できる機能のプラン
enum PlanType: String, CaseIterable, Identifiable, Hashable, Codable {
    case free
    case premium

    var id: String { rawValue }

    var label: String {
        switch self {
        case .free: return "Free"
        case .premium: return "Premium"
        }
    }
}

/// Premium の支払い周期
enum PremiumBillingOption: String, CaseIterable, Identifiable, Hashable {
    case monthly
    case annual

    var id: String { rawValue }

    var label: String {
        switch self {
        case .monthly: return "月額"
        case .annual: return "年額"
        }
    }

    var productID: String {
        switch self {
        case .monthly: return "com.tomoking945boop.lifeos.premium.monthly"
        case .annual: return "com.tomoking945boop.lifeos.premium.annual"
        }
    }

    /// 日本向けの設定予定価格（購入画面の価格表示にはStoreKitの値を使う）
    var price: Int {
        switch self {
        case .monthly: return 480
        case .annual: return 5_280
        }
    }

    /// 補足表示
    var note: String? {
        switch self {
        case .monthly: return nil
        case .annual: return "年額なら1か月分お得"
        }
    }
}
