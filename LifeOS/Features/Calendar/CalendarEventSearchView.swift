import SwiftUI

struct CalendarEventSearchView: View {
    let viewModel: CalendarViewModel
    let onSelect: (LifeItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let isSearching = !ExpenseSearchText.normalized(query).isEmpty
        let results = viewModel.searchEvents(matching: query)

        NavigationStack {
            List {
                if viewModel.showsScopeFilter {
                    Text("検索範囲：\(viewModel.eventSearchScope.title)")
                        .font(LifeTypography.footnote)
                        .foregroundStyle(LifeColors.secondaryText)
                }

                if !isSearching {
                    LifeEmptyState(systemImage: "magnifyingglass", title: "予定を探す",
                                   message: "予定名や「休み」「夜勤明け」などで検索できます。")
                } else if results.isEmpty {
                    LifeEmptyState(systemImage: "calendar", title: "該当する予定はありません",
                                   message: "予定名の一部や勤務区分で探せます。")
                } else {
                    resultSection("今日以降", items: results.upcoming)
                    resultSection("過去", items: results.past)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("予定検索")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "予定名・勤務区分")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func resultSection(_ title: String, items: [LifeItem]) -> some View {
        if !items.isEmpty {
            Section(title) {
                ForEach(items) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        let when = LifeFormatters.dateWithYear(item.displayDate)
                        let time = viewModel.timeText(for: item) ?? "終日"
                        VStack(alignment: .leading, spacing: LifeSpacing.xxs) {
                            Text(item.title)
                                .font(LifeTypography.body)
                                .foregroundStyle(LifeColors.text)
                            Text("\(when) \(time)")
                                .font(LifeTypography.footnote)
                                .foregroundStyle(LifeColors.secondaryText)
                            Text(viewModel.detailText(for: item))
                                .font(LifeTypography.footnote)
                                .foregroundStyle(LifeColors.secondaryText)
                        }
                        .frame(maxWidth: .infinity, minHeight: LifeSpacing.minTapTarget, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint("この日のカレンダーを開きます")
                }
            }
        }
    }
}
