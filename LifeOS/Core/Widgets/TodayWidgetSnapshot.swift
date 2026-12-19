import Foundation

/// The handoff to the widget contains only calendar boundaries, shift kinds, times and counts.
struct TodayWidgetSnapshot: Codable, Equatable {
    struct Shift: Codable, Equatable {
        enum Kind: String, Codable {
            case work, dayOff, afterNight
        }

        let kind: Kind
        let startMinute: Int?
    }

    let dayStart: Date
    let shift: Shift?
    let additionalShifts: Int
    let focusRemaining: Int
    let choresRemaining: Int

    func isForToday(at date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Bool {
        dayStart == calendar.startOfDay(for: date)
    }
}

enum TodayWidgetHandoff {
    static let kind = "LifeOSTodayWidget"
    static let group = "group.com.tomoking945boop.lifeos.today"
    static let todayURL = URL(string: "com.tomoking945boop.lifeos://today")!

    static var file: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("today-widget.json", isDirectory: false)
    }

    static func read(from file: URL) -> TodayWidgetSnapshot? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(TodayWidgetSnapshot.self, from: data)
    }

    /// Returns whether the widget needs a reload. A failed write leaves the last complete file intact.
    static func update(_ snapshot: TodayWidgetSnapshot?, at file: URL) throws -> Bool {
        if let snapshot {
            guard read(from: file) != snapshot else { return false }
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } else {
            do {
                try FileManager.default.removeItem(at: file)
            } catch let error as CocoaError where error.code == .fileNoSuchFile {
                return false
            }
        }
        return true
    }
}
