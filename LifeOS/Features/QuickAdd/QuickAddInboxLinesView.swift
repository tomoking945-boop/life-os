import SwiftUI

struct QuickAddInboxLinesView: View {
    @State private var draft: QuickAddInboxDraft
    @State private var showsSaveError = false
    let onSave: ([String]) -> Bool
    let onComplete: () -> Void

    init(lines: [String], onSave: @escaping ([String]) -> Bool, onComplete: @escaping () -> Void) {
        _draft = State(initialValue: QuickAddInboxDraft(lines: lines))
        self.onSave = onSave
        self.onComplete = onComplete
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LifeSpacing.lg) {
                Text("選んだ行だけをInboxに預けます。同じ用件は、行のメニューから「上の行とまとめる」を選べます。")
                    .font(LifeTypography.callout)
                    .foregroundStyle(LifeColors.secondaryText)
                Button(draft.allSelected ? "選択をすべて解除" : "すべて選択") {
                    draft.setAllSelected(!draft.allSelected)
                }
                .font(LifeTypography.callout)
                .foregroundStyle(LifeColors.primary)
                .frame(minHeight: LifeSpacing.minTapTarget)

                LazyVStack(alignment: .leading, spacing: LifeSpacing.sm) {
                    ForEach($draft.rows) { $row in
                        HStack(alignment: .top, spacing: LifeSpacing.sm) {
                            Button {
                                row.isSelected.toggle()
                            } label: {
                                Image(systemName: row.isSelected ? "checkmark.square.fill" : "square")
                                    .font(LifeTypography.body)
                                    .foregroundStyle(row.isSelected ? LifeColors.primary : LifeColors.secondaryText)
                                    .frame(width: LifeSpacing.minTapTarget, height: LifeSpacing.minTapTarget)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(row.trimmedText.isEmpty ? "空の行" : row.trimmedText)
                            .accessibilityValue(row.isSelected ? "選択中" : "未選択")

                            TextField("メモ", text: $row.text, axis: .vertical)
                                .font(LifeTypography.body)
                                .foregroundStyle(LifeColors.text)
                                .lineLimit(1...5)
                                .frame(minHeight: LifeSpacing.minTapTarget)
                                .accessibilityLabel("行の内容を編集")

                            if row.id != draft.rows.first?.id {
                                Menu {
                                    Button("上の行とまとめる", systemImage: "arrow.up") {
                                        draft.mergeWithPrevious(row.id)
                                    }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .foregroundStyle(LifeColors.primary)
                                        .frame(width: LifeSpacing.minTapTarget, height: LifeSpacing.minTapTarget)
                                        .contentShape(Rectangle())
                                }
                                .accessibilityLabel("行の操作")
                            }
                        }
                        .padding(.horizontal, LifeSpacing.xs)
                        .lifeSurface(.normal, cornerRadius: LifeRadius.field)
                    }
                }
            }
            .padding(.horizontal, LifeSpacing.screenHorizontal)
            .padding(.vertical, LifeSpacing.lg)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(LifeColors.background.ignoresSafeArea())
        .navigationTitle("行ごとにInboxへ")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            LifeButton("\(draft.selectedTexts.count)件をInboxに預ける", systemImage: "tray.and.arrow.down") {
                if onSave(draft.selectedTexts) {
                    onComplete()
                } else {
                    showsSaveError = true
                }
            }
            .disabled(draft.selectedTexts.isEmpty)
            .padding(.horizontal, LifeSpacing.screenHorizontal)
            .padding(.vertical, LifeSpacing.sm)
            .background(LifeColors.background)
        }
        .alert("Inboxに保存できませんでした", isPresented: $showsSaveError) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text("入力と選択は残っています。もう一度お試しください。")
        }
    }
}
