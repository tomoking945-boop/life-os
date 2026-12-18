import Foundation
import Observation

struct MonthlyShiftEntry: Identifiable, Hashable {
    let day: Date
    let kind: CalendarScheduleKind

    var id: Date { day }

    func makeEvent() -> LifeItem {
        LifeItem(title: kind.label, kind: .event, ownership: .personal, date: day,
                 assignee: .me, eventColor: kind.suggestedColor, scheduleKind: kind)
    }
}

struct MonthlyShiftDraft {
    static let shiftKinds: [CalendarScheduleKind] = [.work, .dayOff, .afterNight]

    let month: Date
    private(set) var selections: [Date: CalendarScheduleKind] = [:]
    var destination: SaveDestination = .initial

    init(month: Date) {
        self.month = LifeCalendar.startOfMonth(month)
    }

    mutating func assign(_ kind: CalendarScheduleKind?, to date: Date) {
        guard LifeCalendar.startOfMonth(date) == month, kind != .regular else { return }
        selections[LifeCalendar.startOfDay(date)] = kind
    }

    var entries: [MonthlyShiftEntry] {
        selections.map { MonthlyShiftEntry(day: $0.key, kind: $0.value) }.sorted { $0.day < $1.day }
    }
}

struct MonthlyShiftPreview: Identifiable {
    let entry: MonthlyShiftEntry
    let isAlreadyRegistered: Bool

    var id: Date { entry.id }
}

enum MonthlyShiftStatus: Equatable {
    case alreadyRegistered, personal, pending, shared, shareFailed

    var title: String {
        switch self {
        case .alreadyRegistered: return "登録済み"
        case .personal: return "自分だけに登録済み"
        case .pending: return "送信待ち"
        case .shared: return "わが家で共有済み"
        case .shareFailed: return "共有できませんでした"
        }
    }
}

@Observable
final class MonthlyShiftReceipt {
    let destination: SaveDestination
    let entries: [MonthlyShiftEntry]
    private var statuses: [Date: MonthlyShiftStatus]

    init(destination: SaveDestination, rows: [MonthlyShiftPreview]) {
        self.destination = destination
        entries = rows.map(\.entry)
        statuses = Dictionary(uniqueKeysWithValues: rows.map { row in
            let status: MonthlyShiftStatus = row.isAlreadyRegistered ? .alreadyRegistered :
                (destination == .personal ? .personal : .pending)
            return (row.id, status)
        })
    }

    func status(for entry: MonthlyShiftEntry) -> MonthlyShiftStatus {
        statuses[entry.id] ?? .shareFailed
    }

    var hasPendingDays: Bool { statuses.values.contains(.pending) }
    var hasFailedDays: Bool { statuses.values.contains(.shareFailed) }

    func finishSharing(day: Date, didSave: Bool) {
        statuses[day] = didSave ? .shared : .shareFailed
    }
}

enum MonthlyShiftSaveError: Error, LocalizedError {
    case empty, unavailable, deviceStorage

    var errorDescription: String? {
        switch self {
        case .empty: return "登録する日を選んでください。"
        case .unavailable: return "現在、わが家で予定を共有できません。共有設定を確認するか、保存先を選び直してください。"
        case .deviceStorage: return "このiPhoneに予定を保存できませんでした。空き容量を確認してもう一度お試しください。"
        }
    }
}
