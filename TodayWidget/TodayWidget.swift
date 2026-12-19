import SwiftUI
import WidgetKit

private struct TodayEntry: TimelineEntry {
    let date: Date
    let snapshot: TodayWidgetSnapshot?
}

private struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        let now = Date()
        return TodayEntry(date: now, snapshot: .init(
            dayStart: Calendar(identifier: .gregorian).startOfDay(for: now),
            shift: .init(kind: .work, startMinute: 9 * 60),
            additionalShifts: 0,
            focusRemaining: 2,
            choresRemaining: 1
        ))
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date()
        let current = entry(at: now)
        if current.snapshot != nil,
           let nextDay = Calendar(identifier: .gregorian).dateInterval(of: .day, for: now)?.end {
            // Schedule the empty state even if the app does not wake up at midnight.
            completion(Timeline(entries: [current, TodayEntry(date: nextDay, snapshot: nil)], policy: .never))
        } else {
            completion(Timeline(entries: [current], policy: .never))
        }
    }

    private func entry(at date: Date) -> TodayEntry {
        let snapshot = TodayWidgetHandoff.file.flatMap { TodayWidgetHandoff.read(from: $0) }
        return TodayEntry(date: date, snapshot: snapshot.flatMap { $0.isForToday(at: date) ? $0 : nil })
    }
}

private struct TodayWidgetView: View {
    let entry: TodayEntry
    @Environment(\.colorScheme) private var colorScheme

    private var background: Color {
        colorScheme == .dark
            ? Color(red: 0.10, green: 0.17, blue: 0.15)
            : Color(red: 0.94, green: 0.97, blue: 0.93)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("今日", systemImage: "sun.max")
                .font(.subheadline.weight(.semibold))
                .widgetAccentable()
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let snapshot = entry.snapshot {
                ViewThatFits(in: .vertical) {
                    summary(snapshot)
                    summary(snapshot)
                        .dynamicTypeSize(...DynamicTypeSize.large)
                }
                .privacySensitive()
            } else {
                Text("今日を開く")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { background }
        .widgetURL(TodayWidgetHandoff.todayURL)
    }

    private func summary(_ snapshot: TodayWidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let shift = snapshot.shift {
                Text("\(shiftLabel(shift.kind)) \(timeLabel(shift.startMinute))")
                    .font(.system(.headline, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if snapshot.additionalShifts > 0 {
                    Text("ほか\(snapshot.additionalShifts)件")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("勤務予定なし")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Divider()
            count("今日これだけ", snapshot.focusRemaining)
            count("家事", snapshot.choresRemaining)
        }
    }

    private func count(_ label: String, _ value: Int) -> some View {
        HStack(spacing: 3) {
            Text(label).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
            Text("\(value)件").monospacedDigit()
        }
        .font(.caption.weight(.medium))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label)、残り\(value)件")
    }

    private func shiftLabel(_ kind: TodayWidgetSnapshot.Shift.Kind) -> String {
        switch kind {
        case .work: return "勤務"
        case .dayOff: return "休み"
        case .afterNight: return "夜勤明け"
        }
    }

    private func timeLabel(_ minute: Int?) -> String {
        guard let minute else { return "終日" }
        return String(format: "%02d:%02d", minute / 60, minute % 60)
    }
}

@main
struct LifeOSTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TodayWidgetHandoff.kind, provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("今日")
        .description("自分の勤務予定と、今日これだけ・家事の残り件数を確認できます。")
        .supportedFamilies([.systemSmall])
    }
}
