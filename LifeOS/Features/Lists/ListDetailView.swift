import SwiftUI

/// リスト詳細で項目を編集・チェックし、表示順を調整できる。
/// Calm Future 第4段階：List の白い面をやめ、時間帯の背景の上に細い線で並べる（左スワイプの削除はそのまま）。
struct ListDetailView: View {
    let listID: LifeList.ID
    @Bindable var viewModel: ListsViewModel

    @State private var newItemTitle = ""
    @State private var editingItem: LifeListItem?
    @State private var editedTitle = ""
    @State private var showsSaveError = false
    @State private var editMode: EditMode = .inactive
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        Group {
            if let list = viewModel.list(id: listID) {
                List {
                    Section {
                        addItemRow
                            .listRowSeparator(.hidden)
                    }
                    .listRowBackground(Color.clear)

                    Section {
                        if list.items.isEmpty {
                            LifeEmptyState(systemImage: "list.bullet", title: "まだ項目がありません")
                        } else {
                            ForEach(list.items) { item in
                                LifeTaskRow(title: item.title, isCompleted: item.isChecked,
                                            onEdit: { startEditing(item) }) {
                                    if !viewModel.toggle(item, in: listID) { showsSaveError = true }
                                }
                            }
                            .onMove { offsets, destination in
                                if !viewModel.move(from: offsets, to: destination, in: listID) { showsSaveError = true }
                            }
                            .onDelete { offsets in
                                withAnimation {
                                    viewModel.deleteItems(at: offsets, fromList: listID)
                                }
                            }
                        }
                    } header: {
                        LifeSectionTitle("項目", trailing: viewModel.itemCountText(for: list))
                    } footer: {
                        if !list.items.isEmpty {
                            Text("左にスワイプで削除。「並べ替え」で順番を変更できます。")
                                .font(LifeTypography.footnote)
                                .foregroundStyle(LifeColors.secondaryText)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparatorTint(LifeColors.divider)
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .environment(\.editMode, $editMode)
                .navigationTitle(list.title)
                .toolbar {
                    if list.items.count > 1 || editMode.isEditing {
                        ToolbarItem(placement: .primaryAction) {
                            Button(editMode.isEditing ? "完了" : "並べ替え") {
                                withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                            }
                        }
                    }
                }
            } else {
                LifeEmptyState(systemImage: "exclamationmark.circle", title: "リストが見つかりません")
            }
        }
        .lifeScreenBackground()
        .navigationBarTitleDisplayMode(.large)
        .tint(LifeColors.primary)
        .quickAddAccessory()
        .alert("項目を編集", isPresented: Binding(
            get: { editingItem != nil },
            set: { if !$0 { editingItem = nil } }
        ), presenting: editingItem) { item in
            TextField("名前", text: $editedTitle)
            Button("保存") {
                if !viewModel.rename(item, in: listID, to: editedTitle) { showsSaveError = true }
            }
            .disabled(editedTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("キャンセル", role: .cancel) {}
        }
        .alert("項目を保存できませんでした", isPresented: $showsSaveError) {
            Button("閉じる", role: .cancel) {}
        }
    }

    private func startEditing(_ item: LifeListItem) {
        isFieldFocused = false
        editedTitle = item.title
        editingItem = item
    }

    private var addItemRow: some View {
        HStack(spacing: LifeSpacing.sm) {
            TextField("項目を追加", text: $newItemTitle)
                .font(LifeTypography.body)
                .foregroundStyle(LifeColors.text)
                .focused($isFieldFocused)
                .submitLabel(.done)
                .onSubmit(addItem)
            Button(action: addItem) {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(LifeColors.primary)
                    .frame(width: LifeSpacing.minTapTarget, height: LifeSpacing.minTapTarget)
            }
            .buttonStyle(.plain)
            .disabled(newItemTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityLabel("項目を追加")
        }
        .padding(.leading, LifeSpacing.md)
        .frame(minHeight: LifeSpacing.buttonHeight)
        .lifeSurface(.normal, cornerRadius: LifeRadius.field)
    }

    private func addItem() {
        if viewModel.addItem(newItemTitle, toList: listID) {
            withAnimation {
                newItemTitle = ""
            }
            isFieldFocused = true
        }
    }
}

#Preview {
    let store = LifeStore()
    let viewModel = ListsViewModel(store: store)
    return NavigationStack {
        ListDetailView(listID: store.lists[0].id, viewModel: viewModel)
    }
    .environment(AppState())
}
