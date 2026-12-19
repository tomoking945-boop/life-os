import SwiftUI

struct ChoreBalanceCard: View {
    let model: TasksViewModel
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            VStack(alignment: .leading, spacing: LifeSpacing.xs) {
                HStack {
                    Label(model.balanceScope == .mine ? "家事の振り返り" : "家事の分担", systemImage: "chart.bar.fill")
                        .font(LifeTypography.bodyEmphasis)
                    Spacer()
                    Text("今週").font(LifeTypography.footnote)
                    Image(systemName: "chevron.right").font(LifeTypography.caption)
                }
                if model.balanceScope != .mine && !model.storeForEditing.chorePartnerJoined {
                    Text("わが家に2人がそろうと、分担を確認できます")
                        .foregroundStyle(LifeColors.secondaryText)
                } else if model.balanceScope != .mine {
                    let shared = model.choreBalance(shared: true, period: .week)
                    Text("わが家　自分 \(shared.count(mine: true))件 ・ パートナー \(shared.count(mine: false))件")
                    if shared.received > 0 {
                        Label("ありがとうが \(shared.received)件届きました", systemImage: "heart.fill")
                            .foregroundStyle(LifeColors.primary)
                    } else if shared.count(mine: false) > shared.sent {
                        Text("完了した家事に「ありがとう」を送れます")
                            .foregroundStyle(LifeColors.secondaryText)
                    }
                }
                if model.balanceScope != .shared {
                    Text("自分だけ　\(model.choreBalance(shared: false, period: .week).entries.count)件完了")
                }
            }
            .font(LifeTypography.callout).foregroundStyle(LifeColors.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(LifeSpacing.md)
            .lifeSurface(.sunken, cornerRadius: LifeRadius.band)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showing) {
            ChoreBalanceSheet(model: model, session: model.storeForEditing.choreHouseholdSession)
                .lifeSheetPresentation()
        }
    }
}

private struct ChoreBalanceSheet: View {
    let model: TasksViewModel
    let session: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var personal = false
    @State private var period: ChorePeriod = .week
    @State private var previous = false
    @State private var stale = false
    private var shared: Bool { model.balanceScope == .shared || (model.balanceScope == .all && !personal) }
    private var store: LifeStore { model.storeForEditing }

    var body: some View {
        let report = model.choreBalance(shared: shared, period: period, previous: previous)
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: LifeSpacing.md) {
                    if model.balanceScope == .all {
                        Picker("家事の範囲", selection: $personal) {
                            Text("わが家").tag(false)
                            Text("自分だけ").tag(true)
                        }.pickerStyle(.segmented)
                    }
                    Picker("集計期間", selection: $period) {
                        Text(previous ? "先週" : "今週").tag(ChorePeriod.week)
                        Text(previous ? "先月" : "今月").tag(ChorePeriod.month)
                    }.pickerStyle(.segmented)
                    HStack {
                        Text(LifeFormatters.shortDate(report.interval.start) + " 〜 " +
                             LifeFormatters.shortDate(report.interval.end.addingTimeInterval(-1)))
                            .font(LifeTypography.callout)
                        Spacer()
                        Button(previous ? period.rawValue + "に戻る" : (period == .week ? "先週を見る" : "先月を見る")) {
                            previous.toggle()
                        }.font(LifeTypography.callout).frame(minHeight: LifeSpacing.minTapTarget)
                    }
                    if shared && !store.chorePartnerJoined {
                        Label("2人が参加すると、参加後の家事を一緒に振り返れます。", systemImage: "person.2")
                    } else if report.entries.isEmpty {
                        LifeEmptyState(systemImage: "checkmark.circle", title: "この期間の完了記録はありません")
                    } else {
                        summary(report)
                        Text("完了した家事").font(LifeTypography.headline).accessibilityAddTraits(.isHeader)
                        ForEach(report.entries) { row in
                            activity(row)
                            Divider()
                        }
                    }
                    Text("完了を押した人の記録です。家事ごとに直近120回まで残ります。家事を削除すると記録も消えます。")
                        .font(LifeTypography.footnote).foregroundStyle(LifeColors.secondaryText)
                }.padding(LifeSpacing.md)
            }
            .lifeScreenBackground()
            .navigationTitle(shared ? "家事の分担" : "家事の振り返り")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("閉じる") { dismiss() } } }
            .onChange(of: store.choreHouseholdSession) { _, _ in dismiss() }
            .alert("記録が変わりました", isPresented: $stale) {
                Button("閉じる", role: .cancel) {}
            } message: { Text("最新の完了記録を確認してください。") }
        }
        .tint(LifeColors.primary)
    }

    private func summary(_ report: ChoreBalance) -> some View {
        VStack(alignment: .leading, spacing: LifeSpacing.md) {
            Text("合計 \(report.entries.count)件完了").font(LifeTypography.title)
            share(report, mine: true)
            if shared {
                share(report, mine: false)
                Label("ありがとう　送った \(report.sent)件 ・ 届いた \(report.received)件", systemImage: "heart")
                    .font(LifeTypography.footnoteEmphasis)
            }
            Text(shared ? "棒の長さは負担の目安です。軽めは1、ふつうは2、重めは3ポイントです。" : "自分だけの家事は、わが家の分担に含まれません。")
                .font(LifeTypography.footnote).foregroundStyle(LifeColors.secondaryText)
        }.padding(LifeSpacing.md)
        .lifeSurface(.sunken, cornerRadius: LifeRadius.band)
    }

    private func share(_ report: ChoreBalance, mine: Bool) -> some View {
        let points = report.points(mine: mine)
        return VStack(spacing: LifeSpacing.xs) {
            HStack {
                Text(mine ? "自分" : "パートナー")
                Spacer()
                Text("\(report.count(mine: mine))件 ・ \(points) pt").monospacedDigit()
            }
            if shared {
                ProgressView(value: Double(points), total: Double(max(1, points + report.points(mine: !mine))))
                    .tint(mine ? LifeColors.primary : LifeColors.accent)
                    .accessibilityHidden(true)
            }
        }.accessibilityElement(children: .combine)
    }

    private func activity(_ row: ChoreActivity) -> some View {
        let date = LifeFormatters.shortDate(row.record.at)
        return VStack(alignment: .leading, spacing: LifeSpacing.xs) {
            Text(row.title).font(LifeTypography.bodyEmphasis)
            Text("\(date) ・ \(row.mine ? "自分" : "パートナー") ・ \(row.record.points) pt")
                .foregroundStyle(LifeColors.secondaryText).font(LifeTypography.footnote)
            if row.shared {
                if store.pendingChoreIDs.contains(row.itemID) {
                    Label("同期中", systemImage: "arrow.triangle.2.circlepath").font(LifeTypography.footnote)
                } else if row.record.thanked {
                    Label(row.mine ? "ありがとうが届きました" : "ありがとうを送りました", systemImage: "heart.fill")
                        .font(LifeTypography.callout).foregroundStyle(LifeColors.primary)
                } else if !row.mine {
                    Button {
                        stale = !store.thankForChore(row, session: session)
                    } label: {
                        Label("ありがとう", systemImage: "heart").frame(minHeight: LifeSpacing.minTapTarget)
                            .padding(.horizontal, LifeSpacing.md)
                            .background(LifeColors.primarySubtle, in: Capsule())
                    }
                    .accessibilityLabel("\(date)の\(row.title)にありがとうを送る")
                }
            }
        }
    }
}
