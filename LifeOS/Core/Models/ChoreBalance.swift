import Foundation

/// 1回分だけを保持。担当、家事名、個人を特定できる情報は記録に複製しない。
struct ChoreCompletion: Codable, Hashable {
    static let limit = 120
    let at: Date
    let owner: Bool
    let points: Int
    var thanked: Bool

    // 同じ予定日の時刻を直しても同一の回。両端末のタイムゾーンによらず同じキーを作る。
    static func key(_ date: Date) -> String {
        String(Int(floor((date.timeIntervalSince1970 + 9 * 3600) / 86400)))
    }

    static func parse(_ raw: Any?) -> [String: Self]? {
        guard let map = raw as? [String: Any], !map.isEmpty, map.count <= limit else { return nil }
        var output: [String: Self] = [:]
        for (key, value) in map {
            guard Int(key) != nil, let row = value as? [String: Any],
                  let at = row["at"] as? Date, let owner = row["owner"] as? Bool,
                  let points = row["points"] as? Int, (1...3).contains(points),
                  let thanked = row["thanked"] as? Bool else { continue }
            output[key] = Self(at: at, owner: owner, points: points, thanked: thanked)
        }
        return output.isEmpty ? nil : output
    }
}

extension LifeItem {
    var chorePoints: Int { chorePlan?.effort ?? 2 }

    mutating func toggleChoreRecord(at now: Date, owner: Bool) {
        isCompleted.toggle()
        guard chorePlan != nil else { return }
        let key = ChoreCompletion.key(date)
        var records = choreHistory ?? [:]
        if isCompleted {
            if records[key] == nil {
                if records.count >= ChoreCompletion.limit,
                   let oldest = records.min(by: { $0.value.at < $1.value.at }) {
                    records[oldest.key] = nil
                }
                records[key] = ChoreCompletion(at: now, owner: owner, points: chorePoints, thanked: false)
            }
        } else {
            records[key] = nil
        }
        choreHistory = records.isEmpty ? nil : records
    }
}

enum ChorePeriod: String, CaseIterable {
    case week = "今週", month = "今月"

    func interval(now: Date, previous: Bool) -> DateInterval {
        let calendar = LifeCalendar.calendar
        let unit: Calendar.Component = self == .week ? .weekOfYear : .month
        let start = calendar.dateInterval(of: unit, for: now)?.start ?? calendar.startOfDay(for: now)
        let from = previous ? calendar.date(byAdding: unit, value: -1, to: start) ?? start : start
        return DateInterval(start: from, end: calendar.date(byAdding: unit, value: 1, to: from) ?? start)
    }
}

struct ChoreActivity: Identifiable {
    let itemID: UUID
    let key: String
    let title: String
    let shared: Bool
    let mine: Bool
    let record: ChoreCompletion
    var id: String { itemID.uuidString + "/" + key }
}

struct ChoreBalance {
    let entries: [ChoreActivity]
    let interval: DateInterval
    var received: Int { entries.filter { $0.mine && $0.record.thanked }.count }
    var sent: Int { entries.filter { !$0.mine && $0.record.thanked }.count }
    func count(mine: Bool) -> Int { entries.filter { $0.mine == mine }.count }
    func points(mine: Bool) -> Int {
        entries.reduce(0) { $0 + ($1.mine == mine ? $1.record.points : 0) }
    }

    init(items: [LifeItem], scope: ScopeFilter, viewerIsOwner: Bool, now: Date,
         period: ChorePeriod, previous: Bool = false, joined: Date = .distantPast) {
        let range = period.interval(now: now, previous: previous)
        interval = range
        var rows: [ChoreActivity] = []
        for item in items where item.kind == .chore && item.chorePlan != nil && scope.includes(item.ownership) {
            let shared = item.ownership == .shared
            for (key, entry) in item.choreHistory ?? [:] {
                guard entry.at >= range.start, entry.at < range.end,
                      !shared || entry.at >= joined else { continue }
                rows.append(ChoreActivity(itemID: item.id, key: key, title: item.title, shared: shared,
                                          mine: !shared || entry.owner == viewerIsOwner, record: entry))
            }
        }
        entries = rows.sorted { $0.record.at == $1.record.at ? $0.id < $1.id : $0.record.at > $1.record.at }
    }
}
