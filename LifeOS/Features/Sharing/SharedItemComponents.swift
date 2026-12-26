import SwiftUI

// わが家で共有する ToDo・買い物の小さな部品（2026-10-28。docs/SHARED_TODO_SHOPPING_FOUNDATION.md）

/// わが家で共有している項目の小さな印（色だけに頼らず、読み上げでも伝える）
struct HouseholdSharedMark: View {
    static let label = "わが家で共有"

    var body: some View {
        Image(systemName: "person.2.fill")
            .font(LifeTypography.caption)
            .foregroundStyle(LifeColors.primary)
            .accessibilityLabel(Self.label)
    }
}

/// 保存先を選ぶ（自分だけ／わが家で共有）。初期値は呼ぶ側で必ず「自分だけ」にする
struct SaveDestinationPicker: View {
    @Binding var selection: SaveDestination
    var note: String = "ここでわが家で共有にできるのは ToDo・買い物・家計簿の支出だけです。予定は、カレンダーの「予定を追加」で共有を選べます。"

    var body: some View {
        VStack(alignment: .leading, spacing: LifeSpacing.xs) {
            LifeSectionTitle("保存先")
            LifeSegmentControl(SaveDestination.allCases, selection: $selection) { $0.title }
            Text(note)
                .font(LifeTypography.footnote)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// ToDo・買い物の編集（名前・ToDoの日付・保存先・削除）。Build 15でToDoの日付を追加。
///
/// - 自分だけの項目は「わが家で共有」に変えられる（わが家の設定でオンの種類だけ）。
///   端末の項目は、サーバーで保存が確かめられるまで消さない
/// - わが家で共有している項目を「自分だけ」に戻す機能は、次の段階（データを失わない手順を確かめてから）
/// - 削除：わが家で共有している項目は、相手の画面からも消える
struct LifeItemEditSheet: View {
    let item: LifeItem
    let store: LifeStore
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var destination: SaveDestination
    @State private var todoDate: Date
    @State private var reminderEnabled: Bool
    @State private var reminderDate: Date
    @State private var isConfirmingDelete = false
    @State private var errorMessage: String?
    @FocusState private var isNameFocused: Bool
    private let initiallyShared: Bool

    init(item: LifeItem, store: LifeStore) {
        self.item = item
        self.store = store
        _title = State(initialValue: item.title)
        let shared = store.isHouseholdItem(item.id)
        initiallyShared = shared
        _destination = State(initialValue: shared ? .household : .personal)
        _todoDate = State(initialValue: LifeCalendar.startOfDay(item.displayDate))
        let existing = item.todoReminderAt.flatMap { $0 > Date() ? $0 : nil }
        _reminderEnabled = State(initialValue: existing != nil)
        _reminderDate = State(initialValue: existing ?? Date().addingTimeInterval(3600))
    }

    private var isShared: Bool { store.isHouseholdItem(item.id) }
    /// 予定は、この画面からは共有に変えない（Build 14。予定の共有はカレンダーの「予定を追加」だけ）
    private var canConvert: Bool { !isShared && item.kind != .event && store.canShareInHousehold(item.kind) }
    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: LifeSpacing.lg) {
                    VStack(alignment: .leading, spacing: LifeSpacing.xs) {
                        LifeSectionTitle(item.kind == .shopping ? "品名" : "名前")
                        TextField(item.kind == .shopping ? "品名" : "名前", text: $title)
                            .font(LifeTypography.body)
                            .foregroundStyle(LifeColors.text)
                            .textFieldStyle(.roundedBorder)
                            .focused($isNameFocused)
                            .submitLabel(.done)
                            .onSubmit { isNameFocused = false }
                    }

                    if item.kind == .todo {
                        VStack(alignment: .leading, spacing: LifeSpacing.xs) {
                            LifeSectionTitle("日付")
                            DatePicker("日付", selection: $todoDate, displayedComponents: .date)
                                .environment(\.locale, Locale(identifier: "ja_JP"))
                                .environment(\.calendar, LifeCalendar.calendar)
                                .accessibilityLabel("ToDoの日付")
                                .accessibilityIdentifier("todo.dueDate")
                            SettingsNote(text: "選んだ日の「今日」と「やること」に表示します。先の日付も選べます。")
                        }
                    }

                    if item.kind == .todo && !isShared && destination == .personal {
                        VStack(alignment: .leading, spacing: LifeSpacing.xs) {
                            Toggle("リマインダー", isOn: $reminderEnabled)
                            if reminderEnabled {
                                DatePicker("通知日時", selection: $reminderDate, in: Date()...)
                            }
                            SettingsNote(text: "このiPhoneに指定した日時で通知します。共有するToDoには設定できません。")
                        }
                    }

                    if isShared {
                        VStack(alignment: .leading, spacing: LifeSpacing.xs) {
                            HStack(spacing: LifeSpacing.xs) {
                                HouseholdSharedMark()
                                Text("わが家で共有しています")
                                    .font(LifeTypography.bodyEmphasis)
                                    .foregroundStyle(LifeColors.text)
                            }
                            SettingsNote(text: "変更・完了・削除は、パートナーの画面にも反映されます。「自分だけ」に戻す機能は、今後対応します。")
                        }
                    } else if canConvert || destination == .household {
                        SaveDestinationPicker(selection: $destination, note: "「わが家で共有」にすると、パートナーの画面にも表示されます。共有の保存が終わるまで、この iPhone の項目は消しません。")
                    }

                    LifeButton("削除", systemImage: "trash", kind: .destructive) {
                        isConfirmingDelete = true
                    }
                }
                .padding(.horizontal, LifeSpacing.screenHorizontal)
                .padding(.vertical, LifeSpacing.lg)
            }
            .lifeScreenBackground()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(item.kind.label + "を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(trimmedTitle.isEmpty)
                }
            }
            .alert("保存できませんでした", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("閉じる", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .alert("削除しますか？", isPresented: $isConfirmingDelete) {
                Button("削除", role: .destructive) {
                    store.deleteItem(item.id)
                    dismiss()
                }
                Button("やめる", role: .cancel) {}
            } message: {
                Text(isShared ? "わが家で共有している項目です。パートナーの画面からも消えます。" : "この iPhone から消えます。")
            }
        }
    }

    private func save() {
        isNameFocused = false
        guard !trimmedTitle.isEmpty else { return }
        guard initiallyShared == isShared,
              let current = store.visibleItems.first(where: { $0.id == item.id && $0.kind == item.kind }) else {
            errorMessage = "項目が移動または削除されました。開き直してください。"
            return
        }
        if destination == .household {
            guard trimmedTitle.unicodeScalars.count <= SharedItemPayload.maxTitleLength else {
                errorMessage = "共有する名前は200文字以内にしてください。"
                return
            }
            guard initiallyShared || canConvert else {
                errorMessage = "共有先を確認するか、「自分だけ」を選んでください。"
                return
            }
        }

        let canSetReminder = item.kind == .todo && !initiallyShared && destination == .personal
        if canSetReminder, reminderEnabled, reminderDate <= Date() {
            errorMessage = "通知日時は現在より後にしてください。"
            return
        }

        let titleChanged = trimmedTitle != item.title
        let dateChanged = item.kind == .todo && !LifeCalendar.isSameDay(todoDate, item.displayDate)
        var saved = true
        let reminder = reminderEnabled ? reminderDate : nil
        if canSetReminder, dateChanged || titleChanged || reminder != current.todoReminderAt {
            var updated = current
            if titleChanged { updated.title = trimmedTitle }
            if dateChanged { updated.date = todoDate }
            updated.todoReminderAt = reminder
            saved = store.updateTodo(updated, changesDate: dateChanged)
        } else if dateChanged {
            var updated = current
            if titleChanged { updated.title = trimmedTitle }
            updated.date = todoDate
            saved = store.updateTodo(updated)
        } else if titleChanged {
            saved = store.rename(item.id, to: trimmedTitle)
        }
        guard saved else {
            errorMessage = "項目を保存できませんでした。もう一度お試しください。"
            return
        }
        if destination == .household, !initiallyShared, !store.convertToHousehold(item.id) {
            errorMessage = "わが家で共有できませんでした。共有設定を確認してください。"
            return
        }
        if canSetReminder, reminder != nil {
            Task {
                await LifeNotificationService.shared.requestAuthorizationIfNeeded()
                await LifeNotificationService.shared.resync(store: store, appState: appState)
            }
        }
        dismiss()
    }
}
