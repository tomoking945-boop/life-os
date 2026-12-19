import SwiftUI

struct ChoreRow: View {
    let item: LifeItem
    let detail: String
    let edit: () -> Void
    let postpone: () -> Void
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: LifeSpacing.xs) {
            LifeTaskRow(title: item.title, detail: detail, isCompleted: item.isCompleted,
                        tint: item.kind.tint, isShared: item.ownership == .shared,
                        onLater: postpone, onToggle: toggle)
            if item.chorePlan != nil || item.ownership == .personal {
                Button(action: edit) {
                    Image(systemName: "pencil")
                        .frame(width: LifeSpacing.minTapTarget, height: LifeSpacing.minTapTarget)
                }
                .buttonStyle(.plain)
                .foregroundStyle(LifeColors.primary)
                .accessibilityLabel(item.title + "を編集")
            }
        }
        .padding(.vertical, LifeSpacing.xxs)
    }
}

struct ChoreEditor: View {
    @State var draft: ChoreDraft
    let store: LifeStore
    let sharedMode: Bool
    let didSave: (ChoreDraft) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingDelete = false
    @State private var error: String?
    @FocusState private var typing: Bool

    private var shared: Bool { draft.destination == .household }
    private var owner: Bool { store.choreViewerIsOwner }
    private var available: Bool { sharedMode && store.canShareInHousehold(.chore) }
    private var duties: [ChoreDuty] {
        var choices: [ChoreDuty] = [owner ? .owner : .member, owner ? .member : .owner, .either]
        if draft.frequency != .once { choices += owner ? [.ownerFirst, .memberFirst] : [.memberFirst, .ownerFirst] }
        return choices
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("家事の名前") {
                    TextField("例：洗濯物をたたむ", text: $draft.title)
                        .focused($typing)
                        .submitLabel(.done)
                    if draft.name.unicodeScalars.count > SharedItemPayload.maxTitleLength {
                        Text("名前は200文字以内にしてください。").font(.footnote)
                    }
                    if draft.original == nil {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(["ゴミ出し", "洗濯", "食器洗い", "お風呂掃除", "掃除機", "シーツ交換"], id: \.self) { title in
                                    Button(title) { draft.title = title; typing = false }
                                        .buttonStyle(.bordered)
                                        .buttonBorderShape(.capsule)
                                }
                            }
                        }
                    }
                }
                Section {
                    DatePicker(draft.frequency == .once ? "日付" : "開始日", selection: $draft.start, displayedComponents: .date)
                    Toggle("時刻を指定", isOn: $draft.hasTime)
                    if draft.hasTime { DatePicker("時刻", selection: $draft.start, displayedComponents: .hourAndMinute) }
                    Picker("繰り返し", selection: $draft.frequency) {
                        ForEach(ChoreFrequency.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 5) {
                        if draft.frequency == .monthly { Text("同じ日がない月は、月末に予定します。") }
                        if draft.frequency != .once { Text("次の予定日には新しい回に切り替わります。未完了の回は重ねて表示しません。") }
                        if draft.original != nil { Text("開始日や繰り返しを変えると延期は解除され、同じ予定日の完了記録は引き継ぎます。") }
                    }
                }
                Section {
                    Picker("家事の負担", selection: $draft.effort) {
                        Text("軽め・1 pt").tag(1)
                        Text("ふつう・2 pt").tag(2)
                        Text("重め・3 pt").tag(3)
                    }
                } footer: {
                    Text("完了時のポイントで分担を振り返れます。変更しても過去のポイントはそのままです。")
                }
                Section {
                    if draft.original == nil && available {
                        Picker("保存先", selection: $draft.destination) {
                            ForEach(SaveDestination.allCases) { Text($0.title).tag($0) }
                        }
                    } else {
                        LabeledContent("保存先", value: draft.destination.title)
                    }
                    if shared {
                        Picker(draft.duty.alternating ? "担当の順番" : "担当", selection: $draft.duty) {
                            ForEach(duties, id: \.self) { duty in
                                Text(duty.title(viewerIsOwner: owner)).tag(duty)
                            }
                        }
                    } else {
                        LabeledContent("担当", value: "自分")
                    }
                } footer: {
                    if shared {
                        Text("わが家の2人で編集・完了できます。交代制は開始日を1回目として、予定日ごとに交代します。")
                        if !store.chorePartnerJoined { Text("パートナーは参加待ちです。") }
                    } else if !available && draft.original == nil {
                        Text("共有するには、わが家に参加して「わが家の設定」で「家事」をオンにしてください。")
                    }
                }
                if draft.frequency != .once, let item = draft.makeItem(current: draft.original, now: LifeCalendar.now, viewerIsOwner: owner),
                   let plan = item.chorePlan {
                    Section("担当の予定") {
                        ForEach(0..<3, id: \.self) { offset in
                            let index = plan.index(on: item.date) + offset
                            if let date = plan.date(at: index) {
                                let role = plan.duty.assignee(index: index, viewerIsOwner: !shared || owner)
                                LabeledContent(LifeFormatters.shortDate(date), value: role == .either ? "どちらでも" : role == .me ? "自分" : "パートナー")
                            }
                        }
                    }
                }
                if draft.original != nil {
                    Button("家事を削除", role: .destructive) { confirmingDelete = true }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(draft.original == nil ? "家事を追加" : "家事を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("キャンセル") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        if let problem = store.saveChore(draft) {
                            error = problem
                        } else {
                            didSave(draft)
                            dismiss()
                        }
                    }
                    .disabled(!draft.validName || (draft.original == nil && shared && !available))
                }
            }
            .onChange(of: draft.destination) { _, value in
                draft.duty = value == .household ? .either : .owner
            }
            .onChange(of: draft.frequency) { _, frequency in
                if frequency == .once && draft.duty.alternating { draft.duty = .either }
            }
            .confirmationDialog("この家事と今後の繰り返し、完了記録とありがとうを削除しますか？", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button(shared ? "わが家から削除" : "削除", role: .destructive) {
                    guard shared == store.isHouseholdItem(draft.id),
                          !shared || draft.householdSession == store.choreHouseholdSession else {
                        error = "保存先が変わりました。もう一度開いてください。"
                        return
                    }
                    store.deleteItem(draft.id)
                    dismiss()
                }
                Button("キャンセル", role: .cancel) {}
            }
            .alert("保存できませんでした", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("閉じる") { error = nil }
            } message: { Text(error ?? "") }
        }
        .tint(LifeColors.primary)
        .environment(\.locale, Locale(identifier: "ja_JP"))
    }
}
