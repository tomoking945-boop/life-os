import SwiftUI

struct MealPlanView: View {
    let viewModel: ShoppingViewModel

    @State private var pantryText = ""
    @State private var days = 3
    @State private var quickOnly = false
    @State private var plan: MealPlan?
    @State private var selected: Set<String> = []
    @State private var generation: Task<Void, Never>?
    @State private var planNotice: String?
    @State private var shoppingNotice: String?
    @State private var saved = true
    @FocusState private var isTyping: Bool

    private static let fileName = "meal-plan.json"

    init(viewModel: ShoppingViewModel) {
        self.viewModel = viewModel
        let stored = LocalStorage.load(MealPlan.self, from: Self.fileName)
        _plan = State(initialValue: stored)
        if let stored {
            _pantryText = State(initialValue: stored.pantry.joined(separator: "、"))
            _days = State(initialValue: stored.recipeIDs.count)
            _quickOnly = State(initialValue: stored.quickOnly)
            _selected = State(initialValue: Set(stored.missingIngredients))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LifeSpacing.sectionGap) {
                conditions
                if let plan {
                    planSection(plan)
                    shoppingSection(plan)
                }
            }
            .padding(.horizontal, LifeSpacing.screenHorizontal)
            .padding(.vertical, LifeSpacing.screenVertical)
        }
        .lifeScreenBackground()
        .navigationTitle("献立を考える")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .onDisappear { generation?.cancel() }
    }

    private var conditions: some View {
        VStack(alignment: .leading, spacing: LifeSpacing.sm) {
            LifeSectionTitle("手元にある食材")
            TextField("例：豆腐、卵、キャベツ", text: $pantryText, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...4)
                .focused($isTyping)
                .onChange(of: pantryText) { _, value in
                    if value.count > MealPlanning.inputLimit {
                        pantryText = String(value.prefix(MealPlanning.inputLimit))
                    }
                }
            Picker("今日から何日分", selection: $days) {
                ForEach(MealPlanning.dayCounts, id: \.self) { count in
                    Text("\(count)日分").tag(count)
                }
            }
            Toggle("20分以内の料理", isOn: $quickOnly)
                .tint(LifeColors.primary)
            if generation != nil {
                HStack {
                    ProgressView()
                    Text("献立を考えています")
                    Spacer()
                    Button("キャンセル") { generation?.cancel() }
                }
            } else {
                LifeButton("献立を提案", systemImage: "sparkles", action: generatePlan)
            }
            Text(OnDeviceMealSuggestions.isAvailable
                 ? "対応する端末では、端末内のApple Intelligenceが料理を選びます。"
                 : "この端末で使える料理候補から、入力した食材に合う献立を選びます。")
                .font(LifeTypography.footnote)
                .foregroundStyle(LifeColors.secondaryText)
        }
    }

    private func planSection(_ plan: MealPlan) -> some View {
        VStack(alignment: .leading, spacing: LifeSpacing.sm) {
            LifeSectionTitle("献立の候補")
            LifeGroupedSection {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(plan.recipes.enumerated()), id: \.offset) { index, recipe in
                        if index > 0 { LifeDivider() }
                        VStack(alignment: .leading, spacing: LifeSpacing.xxs) {
                            if let date = LifeCalendar.calendar.date(byAdding: .day, value: index, to: plan.startDate) {
                                Text(LifeFormatters.shortDate(date))
                                    .font(LifeTypography.footnote)
                                    .foregroundStyle(LifeColors.secondaryText)
                            }
                            HStack(alignment: .firstTextBaseline) {
                                Text(recipe.title).font(LifeTypography.bodyEmphasis)
                                Spacer(minLength: LifeSpacing.xs)
                                replacementMenu(for: plan, index: index)
                            }
                            Text("目安 \(recipe.minutes)分 ・ \(recipe.ingredients.joined(separator: "、"))")
                                .font(LifeTypography.footnote)
                                .foregroundStyle(LifeColors.secondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, LifeSpacing.xs)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if let planNotice {
                SettingsNote(text: planNotice)
            }
            LifeButton(saved ? "献立を保存済み" : "この献立を保存", systemImage: "checkmark", kind: .secondary) {
                if LocalStorage.save(plan, to: Self.fileName) {
                    saved = true
                    planNotice = "このiPhoneに献立を保存しました。"
                } else {
                    planNotice = "献立を保存できませんでした。もう一度お試しください。"
                }
            }
            .disabled(saved || generation != nil)
        }
    }

    private func replacementMenu(for plan: MealPlan, index: Int) -> some View {
        let alternatives = MealPlanning.candidates(pantry: plan.pantry, quickOnly: plan.quickOnly)
            .filter { !plan.recipeIDs.contains($0.id) }
        return Menu {
            ForEach(alternatives) { recipe in
                Button(recipe.title) {
                    guard let revised = plan.replacingMeal(at: index, with: recipe.id) else { return }
                    self.plan = revised
                    selected.formIntersection(revised.ingredients)
                    selected.formUnion(revised.missingIngredients.filter { !plan.ingredients.contains($0) })
                    saved = false
                    planNotice = nil
                    shoppingNotice = nil
                }
            }
        } label: {
            Label("変更", systemImage: "arrow.left.arrow.right")
                .labelStyle(.iconOnly)
                .frame(minWidth: LifeSpacing.minTapTarget, minHeight: LifeSpacing.minTapTarget)
        }
        .accessibilityLabel("この日の料理を変更")
        .disabled(generation != nil || alternatives.isEmpty)
    }

    private func shoppingSection(_ plan: MealPlan) -> some View {
        VStack(alignment: .leading, spacing: LifeSpacing.sm) {
            LifeSectionTitle("買い物に追加する材料")
            LifeGroupedSection {
                VStack(spacing: 0) {
                    ForEach(plan.ingredients, id: \.self) { name in
                        Toggle(name, isOn: Binding(
                            get: { selected.contains(name) },
                            set: { included in
                                if included { selected.insert(name) } else { selected.remove(name) }
                            }
                        ))
                        .tint(LifeColors.primary)
                        .frame(minHeight: LifeSpacing.minTapTarget)
                    }
                }
            }
            if viewModel.canChooseDestination || viewModel.destination == .household {
                SaveDestinationPicker(selection: Binding(
                    get: { viewModel.destination },
                    set: { viewModel.destination = $0 }
                ), note: "買い物リストへ追加する材料の保存先です。")
            }
            LifeButton("選んだ\(selected.count)件を買い物に追加", systemImage: "bag", kind: .primary) {
                addToShopping(plan)
            }
            .disabled(selected.isEmpty || generation != nil)

            if let shoppingNotice { SettingsNote(text: shoppingNotice) }
        }
    }

    private func generatePlan() {
        guard generation == nil else { return }
        isTyping = false
        let pantry = MealPlanning.pantry(from: pantryText)
        let quick = quickOnly
        let count = days
        let candidates = MealPlanning.candidates(pantry: pantry, quickOnly: quick)
        let start = LifeCalendar.startOfDay(LifeCalendar.now)
        generation = Task { @MainActor in
            defer { generation = nil }
            let ids = try? await OnDeviceMealSuggestions.rank(candidates: candidates, pantry: pantry, days: count)
            guard !Task.isCancelled else { return }
            let aiSelection = ids.flatMap { MealPlanning.proposedRecipes($0, among: candidates, days: count) }
            let recipes = aiSelection ?? Array(candidates.prefix(count))
            let proposal = MealPlan(startDate: start, recipeIDs: recipes.map(\.id), pantry: pantry, quickOnly: quick)
            plan = proposal
            selected = Set(proposal.missingIngredients)
            saved = false
            planNotice = aiSelection == nil ? "入力した食材と調理時間に合わせた候補です。" : "端末内AIが料理候補を選びました。"
            shoppingNotice = nil
        }
    }

    private func addToShopping(_ plan: MealPlan) {
        let names = plan.ingredients.filter { selected.contains($0) }
        guard !names.isEmpty else { return }
        guard viewModel.destination != .household || viewModel.canChooseDestination else {
            shoppingNotice = "共有できません。わが家の買い物の設定を確認してください。"
            return
        }
        let added = viewModel.addFromMealPlan(names)
        if added > 0 {
            shoppingNotice = added == names.count ? "\(added)件を追加しました。" : "買い物リストにある材料を除き、\(added)件を追加しました。"
        } else {
            shoppingNotice = "追加した材料はありません。買い物リストと保存先を確認してください。"
        }
    }
}
