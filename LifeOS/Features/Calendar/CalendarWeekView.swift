import SwiftUI

/// 7日分の予定を日付順に並べ、日付を押すと既存の詳細一覧を開く。
struct CalendarWeekView: View {
    let viewModel: CalendarViewModel
    let onSelectDay: (Date) -> Void

    var body: some View {
        let days = viewModel.weekDays
        let sharedDaysOff = days.filter(\.isSharedDayOff)
        return VStack(alignment: .leading, spacing: LifeSpacing.sm) {
            HStack {
                weekNavigationButton("前の週", symbol: "chevron.left", action: viewModel.showPreviousWeek)
                Text(viewModel.weekTitle)
                    .font(LifeTypography.callout)
                    .foregroundStyle(LifeColors.text)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("calendar.weekRange")
                weekNavigationButton("次の週", symbol: "chevron.right", action: viewModel.showNextWeek)
            }

            if !sharedDaysOff.isEmpty {
                sharedDaysOffSummary(sharedDaysOff)
            }

            LazyVStack(alignment: .leading, spacing: LifeSpacing.xs) {
                ForEach(days) { day in
                    LifeDivider()
                    daySection(day)
                }
            }
        }
        .padding(LifeSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeSurface(.sunken, cornerRadius: LifeRadius.band)
        .accessibilityIdentifier("calendar.week")
    }

    private func sharedDaysOffSummary(_ days: [CalendarWeekDay]) -> some View {
        VStack(alignment: .leading, spacing: LifeSpacing.xxs) {
            Label("ふたりの休みが合う日", systemImage: "person.2")
                .font(LifeTypography.bodyEmphasis)
                .foregroundStyle(LifeColors.text)
                .accessibilityAddTraits(.isHeader)
            Text(days.map { LifeFormatters.shortDate($0.date) }.joined(separator: "、"))
                .font(LifeTypography.callout)
                .foregroundStyle(LifeColors.secondaryText)
                .accessibilityLabel(days.map { LifeFormatters.spokenDate($0.date) }.joined(separator: "、"))
        }
        .padding(LifeSpacing.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lifeSurface(.normal, cornerRadius: LifeRadius.field)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("calendar.sharedDaysOff")
    }

    private func weekNavigationButton(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: LifeSpacing.minTapTarget, height: LifeSpacing.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(LifeColors.primary)
        .accessibilityLabel(label)
    }

    private func daySection(_ day: CalendarWeekDay) -> some View {
        let isToday = viewModel.isToday(day.date)
        let isSelected = viewModel.isSelected(day.date)

        return VStack(alignment: .leading, spacing: LifeSpacing.xxs) {
            Button {
                onSelectDay(day.date)
            } label: {
                HStack(spacing: LifeSpacing.xs) {
                    VStack(alignment: .leading, spacing: LifeSpacing.xxs) {
                        HStack(spacing: LifeSpacing.xs) {
                            Text(LifeFormatters.headerDate(day.date))
                                .font(LifeTypography.bodyEmphasis)
                            if isToday {
                                Text("今日")
                                    .font(LifeTypography.caption)
                            }
                        }
                        if day.isSharedDayOff {
                            Label("ふたりとも休み", systemImage: "person.2")
                                .font(LifeTypography.caption)
                        }
                    }
                    Spacer(minLength: LifeSpacing.xs)
                    Image(systemName: "chevron.right")
                        .font(LifeTypography.caption)
                }
                .foregroundStyle(isSelected ? LifeColors.primary : LifeColors.text)
                .frame(minHeight: LifeSpacing.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(LifeFormatters.spokenDate(day.date) + (isToday ? "、今日" : "")
                                + (day.isSharedDayOff ? "、ふたりとも休み" : ""))
            .accessibilityHint("その日の予定一覧を開きます")
            .accessibilityAddTraits(isSelected ? [.isSelected, .isHeader] : [.isHeader])

            if day.events.isEmpty {
                Text("予定なし")
                    .font(LifeTypography.footnote)
                    .foregroundStyle(LifeColors.secondaryText)
                    .padding(.bottom, LifeSpacing.xs)
            } else {
                ForEach(day.events) { item in
                    CalendarEventRow(
                        time: viewModel.timeText(for: item),
                        title: item.title,
                        detail: item.title == item.scheduleLabel ? nil : item.scheduleLabel,
                        registrant: viewModel.registrant(for: item),
                        eventColor: item.eventColor,
                        isShared: viewModel.isShared(item)
                    )
                }
                .padding(.bottom, LifeSpacing.xxs)
            }
        }
    }
}
