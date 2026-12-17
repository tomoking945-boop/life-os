import SwiftUI

struct MonthlyShiftEntryView: View {
    let viewModel: CalendarViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var draft: MonthlyShiftDraft
    @State private var activeKind: CalendarScheduleKind? = .work
    @State private var isReviewing = false
    @State private var receipt: MonthlyShiftReceipt?
    @State private var saveError: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    init(viewModel: CalendarViewModel, receipt: MonthlyShiftReceipt?) {
        self.viewModel = viewModel
        _draft = State(initialValue: MonthlyShiftDraft(month: viewModel.displayedMonth))
        _receipt = State(initialValue: receipt)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let receipt {
                    result(receipt)
                } else if isReviewing {
                    review
                } else {
                    entry
                }
            }
            .navigationTitle(receipt != nil ? "登録結果" : isReviewing ? "登録内容を確認" : "勤務予定をまとめて登録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if isReviewing, receipt == nil {
                        Button("入力に戻る") {
                            saveError = nil
                            isReviewing = false
                        }
                    } else {
                        Button("閉じる") { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if receipt == nil {
                        if isReviewing {
                            Button("登録する", action: save)
                                .accessibilityIdentifier("calendar.monthlyShifts.save")
                        } else {
                            Button("確認する") { isReviewing = true }
                                .disabled(draft.selections.isEmpty)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var entry: some View {
        Section {
            Picker("勤務区分", selection: $activeKind) {
                ForEach(MonthlyShiftDraft.shiftKinds, id: \.self) { kind in
                    Text(kind.label).tag(Optional(kind))
                }
                Text("消す").tag(nil as CalendarScheduleKind?)
            }
            .pickerStyle(.segmented)

            LazyVGrid(columns: columns, spacing: LifeSpacing.xxs) {
                ForEach(viewModel.weekdaySymbols.indices, id: \.self) { index in
                    Text(viewModel.weekdaySymbols[index])
                        .font(LifeTypography.caption)
                        .accessibilityHidden(true)
                }
                ForEach(viewModel.dayCells(in: draft.month)) { cell in
                    if let day = cell.date {
                        dayButton(day)
                    } else {
                        Color.clear.frame(height: LifeSpacing.minTapTarget)
                            .accessibilityHidden(true)
                    }
                }
            }
        } header: {
            Text(LifeFormatters.month(draft.month))
        } footer: {
            Text("区分を選んでから日付をタップします。\(draft.selections.count)日を選択中。")
        }

        Section("保存先") {
            if viewModel.eventSharingBlock == nil {
                Picker("保存先", selection: $draft.destination) {
                    ForEach(SaveDestination.allCases) { destination in
                        Text(destination.title).tag(destination)
                    }
                }
                .pickerStyle(.segmented)
            } else {
                Text(draft.destination.title)
                if draft.destination == .household {
                    Button("自分だけに変更") { draft.destination = .personal }
                }
                if viewModel.showsScopeFilter {
                    Text("わが家で共有するには、サインインとわが家への参加、「予定」の共有設定が必要です。")
                        .font(LifeTypography.footnote)
                        .foregroundStyle(LifeColors.secondaryText)
                }
            }
        }
    }

    private func dayButton(_ day: Date) -> some View {
        let kind = draft.selections[day]
        return Button {
            draft.assign(activeKind, to: day)
        } label: {
            VStack(spacing: 0) {
                Text("\(viewModel.dayNumber(of: day))")
                    .font(LifeTypography.body)
                    .monospacedDigit()
                Text(kind.map { String($0.label.prefix(1)) } ?? " ")
                    .font(LifeTypography.caption)
                    .fontWeight(.semibold)
            }
            .foregroundStyle(LifeColors.text)
            .frame(maxWidth: .infinity, minHeight: LifeSpacing.minTapTarget)
            .background((kind?.suggestedColor.tint ?? .clear).opacity(0.25), in: RoundedRectangle(cornerRadius: LifeSpacing.xs))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(LifeFormatters.spokenDate(day))
        .accessibilityValue(kind?.label ?? "未入力")
        .accessibilityHint(activeKind.map { "この日を\($0.label)にします" } ?? "この日の入力を消します")
    }

    @ViewBuilder
    private var review: some View {
        Section("保存先") {
            Text(draft.destination.title)
            Text("予定は終日で登録します。時刻は登録後に各予定から編集できます。")
                .font(LifeTypography.footnote)
                .foregroundStyle(LifeColors.secondaryText)
        }

        Section("登録する内容") {
            ForEach(viewModel.monthlyShiftPreview(for: draft)) { row in
                shiftRow(row.entry, status: row.isAlreadyRegistered ? "登録済み" : "追加する")
            }
        }

        if let saveError {
            Section {
                Text(saveError)
                    .foregroundStyle(LifeColors.text)
            }
        }
    }

    @ViewBuilder
    private func result(_ receipt: MonthlyShiftReceipt) -> some View {
        Section("保存先") {
            Text(receipt.destination.title)
            if receipt.hasPendingDays {
                Text("送信待ちの予定は、通信が戻ると送信されます。")
            }
            if receipt.hasFailedDays {
                Text("共有できなかった日は、通信や共有設定を確認してから、もう一度登録できます。")
            }
        }

        Section("日ごとの結果") {
            ForEach(receipt.entries) { entry in
                shiftRow(entry, status: receipt.status(for: entry).title)
            }
        }
    }

    private func shiftRow(_ entry: MonthlyShiftEntry, status: String) -> some View {
        VStack(alignment: .leading, spacing: LifeSpacing.xxs) {
            Text("\(LifeFormatters.headerDate(entry.day))　\(entry.kind.label)")
                .font(LifeTypography.body)
            Text(status)
                .font(LifeTypography.footnote)
                .foregroundStyle(LifeColors.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    private func save() {
        guard receipt == nil else { return }
        do {
            receipt = try viewModel.saveMonthlyShifts(draft)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }
}
