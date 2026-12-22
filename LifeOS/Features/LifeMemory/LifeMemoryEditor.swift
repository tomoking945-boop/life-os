import SwiftUI

struct LifeMemoryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: LifeMemoryDraft
    @State private var intervalText: String
    @State private var confirmsDeletion = false
    @State private var showsSaveError = false

    private let memoryID: LifeMemory.ID?
    private let onSave: (LifeMemoryDraft, LifeMemory.ID?) -> Bool
    private let onDelete: (LifeMemory.ID) -> Bool

    init(memory: LifeMemory?, onSave: @escaping (LifeMemoryDraft, LifeMemory.ID?) -> Bool,
         onDelete: @escaping (LifeMemory.ID) -> Bool) {
        memoryID = memory?.id
        self.onSave = onSave
        self.onDelete = onDelete
        let initialDraft = LifeMemoryDraft(memory: memory, now: LifeCalendar.now)
        _draft = State(initialValue: initialDraft)
        _intervalText = State(initialValue: String(initialDraft.intervalDays))
    }

    private var draftToSave: LifeMemoryDraft {
        var value = draft
        value.intervalDays = Int(intervalText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("覚えておくこと") {
                    TextField("例：ゴミの日、フィルター交換", text: $draft.title)
                        .accessibilityLabel("メモリーの名前")
                }
                Section("今日に表示するタイミング") {
                    Picker("繰り返し", selection: $draft.frequency) {
                        ForEach(LifeMemoryDraft.Frequency.allCases, id: \.self) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    scheduleFields
                }
                Section("表示されたとき") {
                    Picker("できること", selection: $draft.action) {
                        ForEach(LifeMemoryDraft.Action.allCases, id: \.self) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }
                    if draft.action != .notice {
                        TextField("追加する項目名（省略可）", text: $draft.actionTitle)
                    }
                }
                if let message = draftToSave.validationMessage, !draft.title.isEmpty {
                    Text(message).foregroundStyle(LifeColors.secondaryText)
                }
                if memoryID != nil {
                    Section {
                        Button("このメモリーを削除", role: .destructive) { confirmsDeletion = true }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .navigationTitle(memoryID == nil ? "メモリーを追加" : "メモリーを編集")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if onSave(draftToSave, memoryID) { dismiss() } else { showsSaveError = true }
                    }
                    .disabled(draftToSave.validationMessage != nil)
                }
            }
            .alert("このメモリーを削除しますか？", isPresented: $confirmsDeletion) {
                Button("削除", role: .destructive) {
                    if let memoryID, onDelete(memoryID) { dismiss() } else { showsSaveError = true }
                }
                Button("キャンセル", role: .cancel) {}
            } message: {
                Text("このメモリーと対応履歴を削除します。すでに追加したやることや買い物は残ります。")
            }
            .alert("変更を保存できませんでした", isPresented: $showsSaveError) {
                Button("閉じる", role: .cancel) {}
            } message: {
                Text("前の設定が残っています。もう一度お試しください。")
            }
        }
    }

    @ViewBuilder
    private var scheduleFields: some View {
        switch draft.frequency {
        case .interval:
            DatePicker("数え始める日", selection: $draft.startDate, displayedComponents: .date)
            LabeledContent("表示するまでの日数") {
                TextField("例：30", text: $intervalText)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel("表示するまでの日数")
            }
        case .monthly:
            Picker("何日", selection: $draft.monthDay) {
                ForEach(1...31, id: \.self) { day in Text("\(day)日").tag(day) }
            }
            Picker("表示を始める日", selection: $draft.noticeDays) {
                Text("当日").tag(0)
                ForEach(1...7, id: \.self) { days in Text("\(days)日前").tag(days) }
            }
            if draft.monthDay > 28 {
                Text("指定した日がない月は、月末に合わせます。")
                    .font(LifeTypography.footnote)
                    .foregroundStyle(LifeColors.secondaryText)
            }
        case .weekly:
            let names = LifeCalendar.calendar.weekdaySymbols
            ForEach(1...7, id: \.self) { weekday in
                Toggle(names[weekday - 1], isOn: Binding(
                    get: { draft.weekdays.contains(weekday) },
                    set: { selected in
                        if selected { draft.weekdays.insert(weekday) } else { draft.weekdays.remove(weekday) }
                    }
                ))
            }
        }
    }
}
