import Foundation
import WidgetKit

extension LifeStore {
    func todayWidgetSnapshot(at now: Date) -> TodayWidgetSnapshot {
        let today = items(on: now, scope: .mine, asOf: now)
        let shifts = TodayFocusSelector.shifts(in: today)
        let shift = shifts.first.flatMap { item -> TodayWidgetSnapshot.Shift? in
            guard let kind = item.scheduleKind.flatMap({ TodayWidgetSnapshot.Shift.Kind(rawValue: $0.rawValue) }) else {
                return nil
            }
            let hour = LifeCalendar.calendar.component(.hour, from: item.displayDate)
            let minute = LifeCalendar.calendar.component(.minute, from: item.displayDate)
            return .init(kind: kind, startMinute: item.showsTime ? hour * 60 + minute : nil)
        }
        let focus = DailyTaskProgress(TodayFocusSelector.split(today).focus)
        let chores = today.filter { $0.kind == .chore && !$0.isCompleted && $0.assignee != .partner }
        return TodayWidgetSnapshot(
            dayStart: LifeCalendar.startOfDay(now),
            shift: shift,
            additionalShifts: max(0, shifts.count - 1),
            focusRemaining: focus.total - focus.completed,
            choresRemaining: chores.count
        )
    }

    func publishTodayWidget(isOnboarded: Bool) {
        guard let file = TodayWidgetHandoff.file else { return }
        let snapshot = isOnboarded ? todayWidgetSnapshot(at: LifeCalendar.now) : nil
        if (try? TodayWidgetHandoff.update(snapshot, at: file)) == true {
            WidgetCenter.shared.reloadTimelines(ofKind: TodayWidgetHandoff.kind)
        }
    }
}
