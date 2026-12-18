import Foundation

/// 「今日の流れ」での項目の置き場所。
enum TimelineSlot: Hashable {
    case allDay
    case time(Date)
    case soft(SoftTime)

    var eyebrow: String {
        switch self {
        case .allDay: return "終日"
        case let .time(date): return LifeFormatters.time(date)
        case let .soft(softTime): return softTime.eyebrow
        }
    }

    var japaneseLabel: String? {
        if case let .soft(softTime) = self { return softTime.label }
        return nil
    }

    var spokenLabel: String { japaneseLabel ?? eyebrow }
}

struct TimelineSection: Identifiable, Hashable {
    let slot: TimelineSlot
    var items: [LifeItem]

    var id: String {
        switch slot {
        case .allDay: return "all-day"
        case let .time(date): return "time-\(date.timeIntervalSince1970)"
        case let .soft(softTime): return "soft-\(softTime.rawValue)"
        }
    }
}

/// 上部に表示する勤務予定とやることを除いた、今日の流れを組み立てる。
enum LivingTimelineBuilder {
    struct Timeline: Hashable {
        var sections: [TimelineSection]
        var extra: [LifeItem]
    }

    static func build(items: [LifeItem], now: Date) -> Timeline {
        let nowMinutes = minutes(of: now)
        var sections: [TimelineSection] = []
        var extra: [LifeItem] = []

        for item in items {
            guard let slot = slot(for: item) else {
                extra.append(item)
                continue
            }
            if let index = sections.firstIndex(where: { $0.slot == slot }) {
                sections[index].items.append(item)
            } else {
                sections.append(TimelineSection(slot: slot, items: [item]))
            }
        }

        let sorted = sections.sorted { sortKey($0.slot, nowMinutes: nowMinutes) < sortKey($1.slot, nowMinutes: nowMinutes) }
        return Timeline(sections: sorted, extra: extra)
    }

    private static func slot(for item: LifeItem) -> TimelineSlot? {
        if item.showsTime { return .time(item.displayDate) }
        if item.kind == .event { return .allDay }
        if let softTime = item.softTime, softTime != .ifYouHaveTime { return .soft(softTime) }
        return nil
    }

    private static func sortKey(_ slot: TimelineSlot, nowMinutes: Int) -> (anchor: Int, rank: Int) {
        switch slot {
        case .allDay: return (-1, 0)
        case let .time(date): return (minutes(of: date), 1)
        case let .soft(softTime): return (max(softTime.anchorMinutes, nowMinutes + 1), 2)
        }
    }

    private static func minutes(of date: Date) -> Int {
        let components = LifeCalendar.calendar.dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }
}
