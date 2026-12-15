import SwiftUI

struct ExpenseCategoriesView: View {
    let viewModel: MoneyViewModel
    let onAdd: (CustomExpenseCategory) -> Void
    let onRemove: (CustomExpenseCategory) -> Void

    @State private var name = ""
    @State private var parent: ExpenseCategory = .other
    @State private var pendingRemoval: CustomExpenseCategory?
    @State private var message: String?

    var body: some View {
        Form {
            Section("新しいカテゴリー") {
                TextField("例：旅行、ペット、学用品", text: $name)
                    .accessibilityLabel("カテゴリー名")
                Picker("親カテゴリー", selection: $parent) {
                    ForEach(ExpenseCategory.allCases) { category in
                        Text(category.label).tag(category)
                    }
                }
                Button("カテゴリーを追加", action: add)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section {
                if viewModel.customExpenseCategories.isEmpty {
                    Text("自分で追加したカテゴリーはありません")
                        .foregroundStyle(.secondary)
                }
                ForEach(viewModel.customExpenseCategories) { category in
                    HStack {
                        Text(category.label)
                        Spacer()
                        Button(role: .destructive) {
                            pendingRemoval = category
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("\(category.name)をカテゴリー一覧から削除")
                    }
                }
            } header: {
                Text("登録済みのカテゴリー")
            } footer: {
                Text("登録したカテゴリーは次の支出でも使えます。家計簿の予算と月次レポートは親カテゴリーで集計します。")
            }
            if let message {
                Section { Text(message) }
            }
        }
        .navigationTitle("カテゴリーを管理")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "カテゴリーを一覧から削除しますか？",
            isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }),
            titleVisibility: .visible,
            presenting: pendingRemoval
        ) { category in
            Button("削除", role: .destructive) {
                if viewModel.removeCustomExpenseCategory(category) {
                    onRemove(category)
                    message = nil
                } else {
                    message = CustomExpenseCategoryError.saveFailed.message
                }
            }
            Button("キャンセル", role: .cancel) {}
        } message: { category in
            Text("「\(category.name)」は新しい支出の候補から消えます。過去の支出には残ります。")
        }
    }

    private func add() {
        switch viewModel.addCustomExpenseCategory(name: name, parent: parent) {
        case .success(let category):
            name = ""
            message = "「\(category.name)」を追加しました。"
            onAdd(category)
        case .failure(let error):
            message = error.message
        }
    }
}
