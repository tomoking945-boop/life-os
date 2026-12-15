import Foundation

/// 支出カテゴリー
enum ExpenseCategory: String, CaseIterable, Identifiable, Hashable, Codable {
    case food
    case dailyGoods
    case diningOut
    case transport
    case subscription
    case other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .food: return "食費"
        case .dailyGoods: return "日用品"
        case .diningOut: return "外食"
        case .transport: return "交通"
        case .subscription: return "サブスク"
        case .other: return "その他"
        }
    }
}

/// 自分で追加する小カテゴリー。既存の予算は親カテゴリーで集計する。
struct CustomExpenseCategory: Hashable, Codable, Identifiable {
    static let maxLength = 30
    let name: String
    let parent: ExpenseCategory
    var id: Self { self }
    var label: String { "\(parent.label) › \(name)" }

    static func normalizedName(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...maxLength).contains(trimmed.unicodeScalars.count),
              !trimmed.unicodeScalars.contains(where: {
                  $0.properties.generalCategory == .control || CharacterSet.newlines.contains($0)
              }) else { return nil }
        return trimmed
    }

    var normalizedIdentity: Self {
        Self(name: ExpenseSearchText.normalized(name), parent: parent)
    }
}

enum CustomExpenseCategoryError: Error {
    case invalidName, duplicate, saveFailed

    var message: String {
        switch self {
        case .invalidName: return "カテゴリー名を1行・30文字以内で入力してください。"
        case .duplicate: return "同じ名前のカテゴリーが既にあります。"
        case .saveFailed: return "カテゴリーを保存できませんでした。もう一度お試しください。"
        }
    }
}

/// 支出1件
struct Expense: Identifiable, Hashable, Codable {
    let id: UUID
    var title: String
    var amount: Int
    var category: ExpenseCategory
    var date: Date
    /// 自分だけ（端末の中の life-store.json）か、わが家で共有（Firestore の groups/{groupID}/expenses）か（Build 13）。
    /// 端末に保存するのは「自分だけ」の支出だけ。以前の保存データには無いため、読むときに無ければ「自分だけ」
    var ownership: Ownership
    /// 用途（任意。2026-12-08 Build 29）。「旅行」「子どもの学用品」など、利用者が自分で決める自由入力の1行。
    /// 店名・タイトルやカテゴリーとは別。自動では入れない。nil は未設定（以前の保存データ・空欄・空白だけ）。
    /// 自分だけの支出は端末の中だけ、わが家で共有の支出はその支出の文書の purpose（同じわが家のメンバーだけ）
    var purpose: String?
    /// カテゴリーを一覧から削除した後も過去の支出に名前を残す。
    var customCategoryName: String?

    var categoryDisplayName: String {
        guard let customCategoryName else { return category.label }
        return CustomExpenseCategory(name: customCategoryName, parent: category).label
    }

    // 2026-10-01：支出は「自分 / 共有」で分けないと決めていた。
    // 2026-11-01（Build 13）：利用者が「わが家で共有」を選んだ支出だけを共有する（初期値は必ず「自分だけ」）

    init(id: UUID = UUID(), title: String, amount: Int, category: ExpenseCategory, date: Date, ownership: Ownership = .personal,
         purpose: String? = nil, customCategoryName: String? = nil) {
        self.id = id
        self.title = title
        self.amount = amount
        self.category = category
        self.date = date
        self.ownership = ownership
        self.purpose = purpose
        self.customCategoryName = customCategoryName.flatMap(CustomExpenseCategory.normalizedName)
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, amount, category, date, ownership, purpose, customCategoryName
    }

    /// 以前の保存データ（ownership が無い）も読める。無ければ「自分だけ」。
    /// Build 29：用途が無い（以前の保存データ）・文字でない・空白だけなら未設定
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        amount = try container.decode(Int.self, forKey: .amount)
        category = try container.decode(ExpenseCategory.self, forKey: .category)
        date = try container.decode(Date.self, forKey: .date)
        ownership = try container.decodeIfPresent(Ownership.self, forKey: .ownership) ?? .personal
        let storedCategory = (try? container.decodeIfPresent(String.self, forKey: .customCategoryName)) ?? nil
        customCategoryName = storedCategory.flatMap(CustomExpenseCategory.normalizedName)
        let storedPurpose = (try? container.decodeIfPresent(String.self, forKey: .purpose)) ?? nil
        purpose = storedPurpose.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    var isShared: Bool { ownership == .shared }
}

/// 用途の入力で保存できない理由（日本語。2026-12-08 Build 29）
enum ExpensePurposeProblem: Error, Equatable {
    /// 長すぎる（数えた文字数）
    case tooLong(Int)
    /// 改行・制御文字がある（1行だけ）
    case hasLineBreak

    var message: String {
        switch self {
        case .tooLong(let count):
            return "用途は\(ExpensePurpose.maxLength)文字までです（いま\(count)文字）。短くすると保存できます。"
        case .hasLineBreak:
            return "用途は1行で入力してください（改行は使えません）。"
        }
    }
}

/// 用途の決まり（端末と Firestore の Security Rules で同じ判定にする。Build 29）
/// - 前後の空白・改行を除く。空・空白だけは未設定（nil）
/// - 1行だけ（改行・制御文字は使えない）。60文字まで（Unicode のスカラーで数える。Rules の正規表現と同じ数え方）
/// - Rules は「制御文字が無い1〜60文字で、空白だけではない」を確かめる。端末の判定はそれより厳しいので、端末で通った値は Rules に断られない
enum ExpensePurpose {
    static let maxLength = 60

    /// 入力を、保存する値にする（空なら nil）。保存できなければ理由
    static func normalized(_ text: String) -> Result<String?, ExpensePurposeProblem> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .success(nil) }
        if trimmed.unicodeScalars.contains(where: { $0.properties.generalCategory == .control || CharacterSet.newlines.contains($0) }) {
            return .failure(.hasLineBreak)
        }
        let count = trimmed.unicodeScalars.count
        guard count <= maxLength else { return .failure(.tooLong(count)) }
        return .success(trimmed)
    }

    /// 受け取った・読み込んだ用途として受け入れられるか（Security Rules と同じ：ASCII の制御文字が無い1〜60文字で、空白だけではない）
    static func isAcceptable(_ text: String) -> Bool {
        let count = text.unicodeScalars.count
        return (1...maxLength).contains(count)
            && !text.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F })
            && !text.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\r\u{0B}\u{0C}")).isEmpty
    }
}

/// 月の予算と支出
struct MonthlyBudget: Hashable, Codable {
    var month: Date
    /// 今月の支出合計（Mock では仕様どおり固定値 ¥82,450）
    var spent: Int
    var budget: Int

    var remaining: Int { budget - spent }

    /// 予算に対する使用率（0〜1）
    var usageRatio: Double {
        guard budget > 0 else { return 0 }
        return min(max(Double(spent) / Double(budget), 0), 1)
    }
}
