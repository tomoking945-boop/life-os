import Foundation

struct MealRecipe: Identifiable, Equatable {
    let id: Int
    let title: String
    let minutes: Int
    let ingredients: [String]

    static let catalog: [MealRecipe] = [
        .init(id: 1, title: "鶏とキャベツのみそ炒め", minutes: 20, ingredients: ["鶏もも肉", "キャベツ", "しめじ", "みそ"]),
        .init(id: 2, title: "鮭ときのこのホイル焼き", minutes: 25, ingredients: ["鮭", "玉ねぎ", "しめじ", "バター"]),
        .init(id: 3, title: "豚と小松菜のうどん", minutes: 15, ingredients: ["豚こま肉", "小松菜", "うどん", "めんつゆ"]),
        .init(id: 4, title: "豆腐とわかめのみそ汁と卵焼き", minutes: 15, ingredients: ["豆腐", "わかめ", "卵", "みそ", "だし"]),
        .init(id: 5, title: "鶏とじゃがいものカレー", minutes: 35, ingredients: ["鶏もも肉", "じゃがいも", "玉ねぎ", "にんじん", "カレールー"]),
        .init(id: 6, title: "ツナとトマトのパスタ", minutes: 15, ingredients: ["ツナ缶", "トマト", "パスタ", "オリーブオイル"]),
        .init(id: 7, title: "牛肉とごぼうの甘辛煮", minutes: 25, ingredients: ["牛こま肉", "ごぼう", "にんじん", "しょうゆ", "みりん"]),
        .init(id: 8, title: "豚とキャベツのしょうが焼き", minutes: 20, ingredients: ["豚こま肉", "キャベツ", "しょうが", "しょうゆ", "みりん"]),
        .init(id: 9, title: "鮭と小松菜の混ぜごはん", minutes: 20, ingredients: ["鮭", "小松菜", "ごはん", "ごま", "しょうゆ"]),
        .init(id: 10, title: "豆腐とひき肉のあんかけ", minutes: 20, ingredients: ["豆腐", "豚ひき肉", "長ねぎ", "しょうゆ", "片栗粉"]),
        .init(id: 11, title: "鶏と卵の親子丼", minutes: 20, ingredients: ["鶏もも肉", "卵", "玉ねぎ", "ごはん", "めんつゆ"]),
        .init(id: 12, title: "さば缶とトマトの煮込み", minutes: 20, ingredients: ["さば缶", "トマト", "玉ねぎ", "オリーブオイル"]),
        .init(id: 13, title: "豚肉と白菜の重ね蒸し", minutes: 25, ingredients: ["豚バラ肉", "白菜", "ポン酢"]),
        .init(id: 14, title: "きのこと卵のチャーハン", minutes: 15, ingredients: ["しめじ", "卵", "長ねぎ", "ごはん", "しょうゆ"]),
        .init(id: 15, title: "肉じゃが", minutes: 35, ingredients: ["牛こま肉", "じゃがいも", "玉ねぎ", "にんじん", "しょうゆ", "みりん"]),
        .init(id: 16, title: "ささみときゅうりのごまだれ和え", minutes: 15, ingredients: ["鶏ささみ", "きゅうり", "ごま", "しょうゆ", "酢"]),
        .init(id: 17, title: "ひよこ豆と野菜のスープ", minutes: 25, ingredients: ["ひよこ豆", "トマト", "玉ねぎ", "にんじん", "コンソメ"]),
        .init(id: 18, title: "卵とトマトの炒めもの", minutes: 15, ingredients: ["卵", "トマト", "ごま油", "しょうゆ"])
    ]
}

struct MealPlan: Codable, Equatable {
    let startDate: Date
    var recipeIDs: [Int]
    let pantry: [String]
    let quickOnly: Bool

    var recipes: [MealRecipe] {
        recipeIDs.compactMap { id in MealRecipe.catalog.first { $0.id == id } }
    }

    func replacingMeal(at index: Int, with recipeID: Int) -> MealPlan? {
        guard recipeIDs.indices.contains(index), !recipeIDs.contains(recipeID),
              MealPlanning.candidates(pantry: pantry, quickOnly: quickOnly).contains(where: { $0.id == recipeID }) else { return nil }
        var revised = self
        revised.recipeIDs[index] = recipeID
        return revised
    }

    var ingredients: [String] {
        var seen = Set<String>()
        return recipes.flatMap(\.ingredients).filter { seen.insert($0).inserted }
    }

    var missingIngredients: [String] {
        ingredients.filter { ingredient in
            !pantry.contains(where: { MealPlanning.ingredientKey($0) == MealPlanning.ingredientKey(ingredient) })
        }
    }
}

enum MealPlanning {
    static let dayCounts = [3, 5, 7]
    static let inputLimit = 200

    static func ingredientKey(_ value: String) -> String {
        ExpenseSearchText.normalized(value)
    }

    static func pantry(from text: String) -> [String] {
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "、,，・/／"))
        var seen = Set<String>()
        return String(text.prefix(inputLimit)).components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert(ingredientKey($0)).inserted }
    }

    static func candidates(pantry: [String], quickOnly: Bool) -> [MealRecipe] {
        let existing = Set(pantry.map(ingredientKey))
        return MealRecipe.catalog.filter { !quickOnly || $0.minutes <= 20 }
            .map { recipe in (recipe, Set(recipe.ingredients.map(ingredientKey)).intersection(existing).count) }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                if lhs.0.minutes != rhs.0.minutes { return lhs.0.minutes < rhs.0.minutes }
                return lhs.0.id < rhs.0.id
            }
            .map(\.0)
    }

    /// AIが返した番号は候補表との一致を検証し、全日分の異なる候補がそろった時だけ使う。
    static func proposedRecipes(_ ids: [Int], among candidates: [MealRecipe], days: Int) -> [MealRecipe]? {
        guard ids.count == days, Set(ids).count == days else { return nil }
        let recipes = ids.compactMap { id in candidates.first { $0.id == id } }
        return recipes.count == days ? recipes : nil
    }
}
