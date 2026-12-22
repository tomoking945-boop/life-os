import Foundation
import Observation

/// カレンダーから追加する予定の下書き（Build 12。docs/BUILD_12_CALENDAR_EVENT_AND_ICON.md）。
/// 保存すると、これまでと同じ `LifeItem(kind: .event)` の「自分」の予定になる。
/// Build 14：保存先で「わが家で共有」を選んだときだけ、わが家の共有の予定にする（初期値は自分だけ）
struct NewEventDraft: Equatable {
    /// 時刻を指定するときの初期の時刻
    static let defaultHour = 10

    var title = ""
    var eventColor: CalendarEventColor?
    var scheduleKind: CalendarScheduleKind?
    var additionalDates: Set<DateComponents> = []

    mutating func selectScheduleKind(_ kind: CalendarScheduleKind) {
        let previous = scheduleKind
        scheduleKind = kind
        if trimmedTitle.isEmpty || (previous != nil && previous != .regular && title == previous?.label) {
            title = kind == .regular ? "" : kind.label
        }
        if eventColor == nil || eventColor == previous?.suggestedColor {
            eventColor = kind.suggestedColor
        }
        if kind == .dayOff || kind == .afterNight { isAllDay = true }
    }

    var daysToAdd: [Date] {
        let extra = additionalDates.compactMap { LifeCalendar.calendar.date(from: $0) }
        return Set(([date] + extra).map(LifeCalendar.startOfDay)).sorted()
    }

    func makeItems() -> [LifeItem] {
        daysToAdd.compactMap { day in
            var occurrence = self
            occurrence.date = day
            return occurrence.makeItem()
        }
    }
    /// 日付（選んだ日が初期値）
    var date: Date
    var isAllDay = true
    /// 時刻（時と分だけを使う）
    var time: Date
    /// 保存先（Build 14）。初期値は必ず「自分だけ」。利用者が選んだときだけ「わが家で共有」
    var destination: SaveDestination = .initial

    init(day: Date) {
        let start = LifeCalendar.startOfDay(day)
        date = start
        time = LifeCalendar.date(on: start, hour: Self.defaultHour, minute: 0)
    }

    /// 既存の予定を編集するときの初期値（Build 15）。保存先の初期値は元の持ち主（Build 17 から編集画面に表示する）。
    init(item: LifeItem) {
        title = item.title
        eventColor = item.eventColor
        scheduleKind = item.scheduleKind
        date = LifeCalendar.startOfDay(item.date)
        isAllDay = !item.hasTime
        time = item.hasTime ? item.date : LifeCalendar.date(on: item.date, hour: Self.defaultHour, minute: 0)
        destination = item.ownership == .shared ? .household : .personal
    }

    var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// 保存できるか（タイトルが空なら保存しない）
    var canSave: Bool { !trimmedTitle.isEmpty }

    /// 保存する予定（保存できないときは nil）
    func makeItem() -> LifeItem? {
        guard canSave else { return nil }
        let day = LifeCalendar.startOfDay(date)
        return LifeItem(
            title: trimmedTitle,
            kind: .event,
            ownership: .personal,
            date: isAllDay ? day : ClockTime(date: time).date(on: day),
            hasTime: !isAllDay,
            assignee: .me,
            eventColor: eventColor,
            scheduleKind: scheduleKind
        )
    }

    /// 元の予定の ID・持ち主などを保ったまま、編集内容を反映する。
    func applying(to item: LifeItem) -> LifeItem? {
        guard canSave, item.kind == .event else { return nil }
        let day = LifeCalendar.startOfDay(date)
        var updated = item
        updated.title = trimmedTitle
        updated.date = isAllDay ? day : ClockTime(date: time).date(on: day)
        updated.hasTime = !isAllDay
        updated.eventColor = eventColor
        updated.scheduleKind = scheduleKind
        // 「あとで」で表示日が変わっていた場合も、利用者が選んだ新しい日を表示する。
        updated.deferredTo = nil
        return updated
    }
}

/// 編集中の予定と下書き。元の予定を識別するため ID を保つ。
/// Build 17：開いたときの保存先（`originalDestination`）を持ち、下書きの保存先の初期値にする
struct EventEditSession: Equatable {
    let original: LifeItem
    /// 開いたときの保存先（いま「わが家で共有」している予定なら household）
    let originalDestination: SaveDestination
    var draft: NewEventDraft

    /// - Parameter isShared: わが家で共有している予定か（nil なら予定の持ち主から決める）
    init(item: LifeItem, isShared: Bool? = nil) {
        original = item
        originalDestination = (isShared ?? (item.ownership == .shared)) ? .household : .personal
        draft = NewEventDraft(item: item)
        draft.destination = originalDestination
    }
}

/// 日付のマスの下の小さな点（Build 19）。予定は登録した人の色、ほかはカテゴリー色
enum CalendarDayMarker: Hashable {
    case eventColor(CalendarEventColor)
    case registrant(ItemRegistrant)
    case kind(LifeItemKind)
}

struct CalendarEventSearchResults {
    let upcoming: [LifeItem]
    let past: [LifeItem]

    static let empty = CalendarEventSearchResults(upcoming: [], past: [])
    var isEmpty: Bool { upcoming.isEmpty && past.isEmpty }
}

/// 月表示の1マス（前月分の空白は date が nil）
struct CalendarDayCell: Identifiable, Hashable {
    let id: Int
    let date: Date?
}

enum CalendarDisplayMode: CaseIterable {
    case month
    case week

    var title: String {
        switch self {
        case .month: return "月"
        case .week: return "週"
        }
    }
}

struct CalendarWeekDay: Identifiable {
    let date: Date
    let events: [LifeItem]
    let isSharedDayOff: Bool
    var id: Date { date }
}

@Observable
final class CalendarViewModel {
    private let store: LifeStore
    private let appState: AppState
    private let calendar = LifeCalendar.calendar
    let today: Date

    var displayedMonth: Date
    var selectedDate: Date
    var displayMode: CalendarDisplayMode = .month {
        didSet {
            // 月を移動して日付を選び直していなければ、表示中の月の最初の週を開く。
            if oldValue != displayMode, displayMode == .week,
               LifeCalendar.startOfMonth(selectedDate) != displayedMonth {
                showDay(displayedMonth)
            }
        }
    }
    /// 選んだ日から予定を追加するシートの下書き（開いていなければ nil。Build 12）
    var eventDraft: NewEventDraft?
    /// 編集中の既存予定（Build 15）。追加とは別に持つ。Build 17 から保存先も変えられる
    var eventEditSession: EventEditSession?
    /// 「自分だけの予定に変更しますか？」の確認を出している下書き（Build 17。確認するまで何も変えない）
    var pendingPersonalConversionDraft: NewEventDraft?
    /// 予定の編集で、保存先を変えられなかった理由（Build 17。編集画面に出す）
    var eventEditError: String?
    /// 削除の確認を出している予定（Build 13）
    var eventPendingDeletion: LifeItem?
    private(set) var latestMonthlyShiftReceipt: MonthlyShiftReceipt?

    init(store: LifeStore, appState: AppState, now: Date = LifeCalendar.now) {
        self.store = store
        self.appState = appState
        self.today = LifeCalendar.startOfDay(now)
        self.displayedMonth = LifeCalendar.startOfMonth(now)
        self.selectedDate = LifeCalendar.startOfDay(now)
    }

    // MARK: - フィルター

    var scope: ScopeFilter {
        get { appState.scope }
        set { appState.scope = newValue }
    }

    /// 一人モードでは「すべて / 自分 / 共有」を出さない
    var showsScopeFilter: Bool { appState.usageStyle.showsScopeFilter }

    // MARK: - 月表示

    var monthTitle: String { LifeFormatters.month(displayedMonth) }

    var weekStart: CalendarWeekStart {
        get { appState.calendarWeekStart }
        set { appState.setCalendarWeekStart(newValue) }
    }

    /// 曜日の見出し（日 月 火 …）
    var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let offset = weekStart.firstWeekday - 1
        return Array(symbols[offset...] + symbols[..<offset])
    }

    var dayCells: [CalendarDayCell] { dayCells(in: displayedMonth) }

    func dayCells(in month: Date) -> [CalendarDayCell] {
        let start = LifeCalendar.startOfMonth(month)
        let leadingBlanks = weekdayOffset(for: start)
        let dayCount = calendar.range(of: .day, in: .month, for: start)?.count ?? 0

        let blanks = (0..<leadingBlanks).map { CalendarDayCell(id: -($0 + 1), date: nil) }
        let days = (0..<dayCount).map { offset in
            CalendarDayCell(
                id: offset + 1,
                date: calendar.date(byAdding: .day, value: offset, to: start)
            )
        }
        return blanks + days
    }

    // MARK: - 週表示

    private func weekdayOffset(for date: Date) -> Int {
        (calendar.component(.weekday, from: date) - weekStart.firstWeekday + 7) % 7
    }

    private var weekDates: [Date] {
        let day = LifeCalendar.startOfDay(selectedDate)
        guard let start = calendar.date(byAdding: .day, value: -weekdayOffset(for: day), to: day) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    var weekTitle: String {
        let dates = weekDates
        guard let first = dates.first, let last = dates.last else { return "" }
        let year = calendar.component(.year, from: first)
        if year != calendar.component(.year, from: last) {
            return LifeFormatters.dateWithYear(first) + " 〜 " + LifeFormatters.dateWithYear(last)
        }
        return "\(year)年 " + LifeFormatters.shortDate(first) + " 〜 " + LifeFormatters.shortDate(last)
    }

    /// 週の一覧には予定だけを出す。その日の詳しい一覧は、従来どおりToDoなども表示する。
    var weekDays: [CalendarWeekDay] {
        let scope = appState.effectiveScope
        let dates = weekDates
        let daysOff = sharedDaysOff(in: dates)
        return dates.map { date in
            let events = store.items(on: date, scope: scope).filter { $0.kind == .event }
            return CalendarWeekDay(date: date, events: events, isSharedDayOff: daysOff.contains(date))
        }
    }

    /// ふたりがそれぞれ共有した、同期済みの終日の「休み」を数える。
    private func sharedDaysOff(in dates: [Date]) -> Set<Date> {
        guard showsScopeFilter, appState.effectiveScope.includes(.shared) else { return [] }
        let days = Set(dates)
        let confirmed = store.confirmedHouseholdEventIDs
        let registrants = store.householdRegistrants
        var daysOff: [Date: Set<ItemRegistrant>] = [:]
        var workDays: Set<Date> = []

        for event in store.householdEvents {
            guard event.ownership == .shared, let kind = event.scheduleKind, kind != .regular else { continue }
            let day = LifeCalendar.startOfDay(event.displayDate)
            guard days.contains(day) else { continue }
            if kind == .work || kind == .afterNight {
                workDays.insert(day)
            } else if kind == .dayOff, !event.hasTime, confirmed.contains(event.id),
                      let registrant = registrants[event.id], registrant != .unknown {
                daysOff[day, default: []].insert(registrant)
            }
        }

        return Set(daysOff.keys.filter { daysOff[$0] == [.me, .partner] && !workDays.contains($0) })
    }

    func showPreviousWeek() {
        moveWeek(by: -1)
    }

    func showNextWeek() {
        moveWeek(by: 1)
    }

    private func moveWeek(by offset: Int) {
        guard let target = calendar.date(byAdding: .day, value: 7 * offset, to: selectedDate) else { return }
        showDay(target)
    }

    func dayNumber(of date: Date) -> Int {
        calendar.component(.day, from: date)
    }

    func isToday(_ date: Date) -> Bool {
        LifeCalendar.isSameDay(date, today)
    }

    func isSelected(_ date: Date) -> Bool {
        LifeCalendar.isSameDay(date, selectedDate)
    }

    func itemCount(on date: Date) -> Int {
        store.items(on: date, scope: appState.effectiveScope).count
    }

    /// その日の項目の種類（カテゴリー色の点に使う。多い順ではなく種類の並び順で最大3つ）
    /// Calm Future 第4段階：これまでの1色の点を、低彩度のカテゴリー色の点にした。
    func markerKinds(on date: Date) -> [LifeItemKind] {
        let kinds = Set(store.items(on: date, scope: appState.effectiveScope).map(\.kind))
        return Array(LifeItemKind.allCases.filter { kinds.contains($0) }.prefix(Self.maxMarkerCount))
    }

    /// 1日に出す点の数の上限
    static let maxMarkerCount = 3

    /// 日付のマスの下の点（Build 19）。予定は登録した人の色（自分・パートナー・不明の順に1つずつ）、
    /// そのあとに予定以外の種類のカテゴリー色。同じ色は1日に1つ、最大3つ。「すべて／自分／共有」の絞り込みに従う
    func dayMarkers(on date: Date) -> [CalendarDayMarker] {
        let items = store.items(on: date, scope: appState.effectiveScope)
        let events = items.filter { $0.kind == .event }
        let colors = Set(events.compactMap(\.eventColor))
        let customMarkers = CalendarEventColor.allCases
            .filter { $0 != .automatic && colors.contains($0) }.map(CalendarDayMarker.eventColor)
        let registrants = Set(events.filter { $0.eventColor == nil || $0.eventColor == .automatic }
            .map { store.registrant(of: $0) })
        let eventMarkers = ItemRegistrant.allCases.filter { registrants.contains($0) }.map(CalendarDayMarker.registrant)
        let kinds = Set(items.map(\.kind))
        let kindMarkers = LifeItemKind.allCases.filter { $0 != .event && kinds.contains($0) }.map(CalendarDayMarker.kind)
        return Array((customMarkers + eventMarkers + kindMarkers).prefix(Self.maxMarkerCount))
    }

    /// 予定を最初に登録した人（Build 19。予定でなければ nil）。自分だけの予定は「自分」
    func registrant(for item: LifeItem) -> ItemRegistrant? {
        item.kind == .event ? store.registrant(of: item) : nil
    }

    /// 選んだ日の大きな見出し（例：10月7日（水））
    var selectedDateHeadline: String { LifeFormatters.headerDate(selectedDate) }

    /// 選んだ日の小さな見出し（今日なら TODAY）
    var selectedDateEyebrow: String { isToday(selectedDate) ? "TODAY" : "SELECTED DAY" }

    func select(_ date: Date) {
        selectedDate = LifeCalendar.startOfDay(date)
    }

    func showPreviousMonth() {
        moveMonth(by: -1)
    }

    func showNextMonth() {
        moveMonth(by: 1)
    }

    private func moveMonth(by value: Int) {
        guard let month = calendar.date(byAdding: .month, value: value, to: displayedMonth) else { return }
        displayedMonth = month
    }

    func hasDayOff(on date: Date) -> Bool {
        store.items(on: date, scope: appState.effectiveScope).contains {
            $0.kind == .event && $0.scheduleKind == .dayOff
        }
    }

    func accessibilityLabel(for date: Date) -> String {
        let count = itemCount(on: date)
        var parts = [LifeFormatters.spokenDate(date)]
        if isToday(date) { parts.append("今日") }
        if hasDayOff(on: date) { parts.append("休みあり") }
        parts.append(count > 0 ? "\(count)件" : "予定なし")
        return parts.joined(separator: "、")
    }

    // MARK: - 予定の検索

    var eventSearchScope: ScopeFilter { appState.effectiveScope }

    /// カレンダーに表示できる予定を、読み込み済みのデータから探す。
    func searchEvents(matching query: String, now: Date = LifeCalendar.now) -> CalendarEventSearchResults {
        let needle = ExpenseSearchText.normalized(query)
        guard !needle.isEmpty else { return .empty }

        let scope = eventSearchScope
        let matching = store.visibleItems.filter { item in
            guard item.kind == .event, !item.isDropped, scope.includes(item.ownership) else { return false }
            let title = ExpenseSearchText.normalized(item.title)
            let schedule = ExpenseSearchText.normalized(item.scheduleLabel ?? "")
            return title.contains(needle) || schedule.contains(needle)
        }
        .sorted { lhs, rhs in
            if lhs.displayDate != rhs.displayDate { return lhs.displayDate < rhs.displayDate }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        let today = LifeCalendar.startOfDay(now)
        return CalendarEventSearchResults(
            upcoming: matching.filter { $0.displayDate >= today },
            past: matching.reversed().filter { $0.displayDate < today }
        )
    }

    func showDay(_ date: Date) {
        select(date)
        displayedMonth = LifeCalendar.startOfMonth(date)
    }

    // MARK: - 選択日の項目

    var selectedDateTitle: String { LifeFormatters.shortDate(selectedDate) }

    var selectedItems: [LifeItem] {
        store.items(on: selectedDate, scope: appState.effectiveScope)
    }

    func timeText(for item: LifeItem) -> String? {
        item.showsTime ? LifeFormatters.time(item.displayDate) : nil
    }

    func detailText(for item: LifeItem) -> String {
        var parts = [item.scheduleLabel ?? item.kind.label, item.ownership.label]
        if let assignee = item.assignee {
            parts.append("担当：\(appState.profile.displayName(for: assignee))")
        }
        return parts.joined(separator: "・")
    }

    // MARK: - 選んだ日から予定を追加（Build 12）

    /// 「予定を追加」：選んだ日を初期値にしてシートを開く
    func startAddingEvent() {
        eventDraft = NewEventDraft(day: selectedDate)
    }

    func cancelAddingEvent() {
        eventDraft = nil
    }

    /// 予定を「わが家で共有」にできない理由（できるなら nil。Build 14）
    var eventSharingBlock: EventSharingBlock? {
        showsScopeFilter ? store.eventSharingBlock : .soloMode
    }

    /// 予定を保存する。保存した日を選び、その月を表示して、一覧にすぐ出す。タイトルが空なら保存しない。
    /// 保存先は、利用者が「わが家で共有」を選び、共有できるときだけ共有（Build 14）。それ以外は自分だけ。
    /// 共有の保存に失敗したときは、自分だけの予定として1件だけ端末に残る（LifeStore・SharedItemsService）
    /// - Returns: 保存したら true
    @discardableResult
    func saveEvent(_ draft: NewEventDraft) -> Bool {
        let items = draft.makeItems()
        guard let item = items.first, items.count <= 31 else { return false }
        let destination: SaveDestination = draft.destination == .household && eventSharingBlock == nil ? .household : .personal
        let existingScope: ScopeFilter = destination == .household ? .shared : .mine
        let newItems = items.count == 1 ? items : items.filter { occurrence in
            !store.items(on: occurrence.date, scope: existingScope).contains {
                $0.kind == .event && $0.date == occurrence.date && $0.title == occurrence.title
                    && $0.hasTime == occurrence.hasTime && $0.scheduleKind == occurrence.scheduleKind
            }
        }
        let sharedCount = store.add(newItems, destination: destination)
        let ownership: Ownership = destination == .household && (newItems.isEmpty || sharedCount > 0) ? .shared : .personal
        select(item.date)
        displayedMonth = LifeCalendar.startOfMonth(item.date)
        // 表示している範囲で見えないときは「すべて」に戻す（自分の予定を「共有」だけで、共有の予定を「自分」だけで見ていたとき）
        if !appState.effectiveScope.includes(ownership) {
            scope = .all
        }
        eventDraft = nil
        return true
    }

    // MARK: - 勤務予定の一括登録（Build 33）

    func monthlyShiftPreview(for draft: MonthlyShiftDraft) -> [MonthlyShiftPreview] {
        let existing = Set(store.visibleItems.compactMap { item -> MonthlyShiftEntry? in
            guard !item.isDropped, item.kind == .event, let kind = item.scheduleKind,
                  MonthlyShiftDraft.shiftKinds.contains(kind) else { return nil }
            let isSameOwner = draft.destination == .personal
                ? item.ownership == .personal
                : item.ownership == .shared && store.registrant(of: item) == .me
            guard isSameOwner else { return nil }
            return MonthlyShiftEntry(day: LifeCalendar.startOfDay(item.displayDate), kind: kind)
        })
        return draft.entries.map { MonthlyShiftPreview(entry: $0, isAlreadyRegistered: existing.contains($0)) }
    }

    func saveMonthlyShifts(_ draft: MonthlyShiftDraft) throws -> MonthlyShiftReceipt {
        let rows = monthlyShiftPreview(for: draft)
        guard let firstDay = rows.first?.entry.day else { throw MonthlyShiftSaveError.empty }
        if draft.destination == .household, eventSharingBlock != nil { throw MonthlyShiftSaveError.unavailable }

        let receipt = MonthlyShiftReceipt(destination: draft.destination, rows: rows)
        let events = rows.filter { !$0.isAlreadyRegistered }.map { $0.entry.makeEvent() }
        try store.addMonthlyShiftEvents(events, destination: draft.destination) { [weak receipt] day, didSave in
            receipt?.finishSharing(day: day, didSave: didSave)
        }
        latestMonthlyShiftReceipt = receipt
        showDay(firstDay)
        let ownership: Ownership = draft.destination == .personal ? .personal : .shared
        if !appState.effectiveScope.includes(ownership) { scope = .all }
        return receipt
    }

    // MARK: - 予定の編集（Build 15）

    /// 編集できるのは予定だけ。個人・共有のどちらも同じ画面を使う。
    func canEditEvent(_ item: LifeItem) -> Bool {
        item.kind == .event
    }

    /// 編集画面を開く。タイトル・日付・終日／時刻・保存先を元の値で始める。
    /// 保存先は、わが家で共有している予定（Firestore から届いたもの）かどうかで決める（Build 17）
    func startEditingEvent(_ item: LifeItem) {
        guard canEditEvent(item) else { return }
        eventEditSession = EventEditSession(item: item, isShared: store.isHouseholdItem(item.id))
        pendingPersonalConversionDraft = nil
        eventEditError = nil
    }

    func cancelEditingEvent() {
        eventEditSession = nil
        pendingPersonalConversionDraft = nil
        eventEditError = nil
    }

    /// 編集画面で「わが家で共有」を選べない理由（Build 17）。
    /// - 自分だけの予定：新しく共有するときと同じ条件（サインイン・参加・設定で予定がオン）
    /// - 共有している予定：nil（「自分だけ」へ戻すのは、予定がオフでもできる。共有のままにもできる）
    var editSharingBlock: EventSharingBlock? {
        guard let session = eventEditSession, session.originalDestination == .personal else { return nil }
        return eventSharingBlock
    }

    /// 編集を保存する。共有の予定なら相手の端末にも反映される。
    /// Build 17：保存先も変えられる。「わが家で共有」→「自分だけ」は、確認を出してから（ここでは何も変えずに false）
    /// - Returns: 保存してシートを閉じたら true
    @discardableResult
    func saveEditedEvent(_ draft: NewEventDraft) -> Bool {
        guard let session = eventEditSession else { return false }
        if session.originalDestination == .household, draft.destination == .personal {
            pendingPersonalConversionDraft = draft
            return false
        }
        return commitEditedEvent(draft)
    }

    /// 確認の「自分だけに変更」
    @discardableResult
    func confirmPersonalConversion() -> Bool {
        guard let draft = pendingPersonalConversionDraft else { return false }
        pendingPersonalConversionDraft = nil
        return commitEditedEvent(draft)
    }

    /// 確認の「キャンセル」：何も変えない（編集画面はそのまま）
    func cancelPersonalConversion() {
        pendingPersonalConversionDraft = nil
    }

    func dismissEventEditError() {
        eventEditError = nil
    }

    private func commitEditedEvent(_ draft: NewEventDraft) -> Bool {
        guard let session = eventEditSession,
              let updated = draft.applying(to: session.original) else { return false }
        // 共有できないのに「わが家で共有」になっていたら、何も変えずに理由を出す（画面では選べない）
        if session.originalDestination == .personal, draft.destination == .household, let block = editSharingBlock {
            eventEditError = block.message
            return false
        }
        let outcome = store.saveEvent(updated, destination: draft.destination)
        let ownership: Ownership
        switch outcome {
        case .failed(let reason):
            eventEditError = reason
            return false
        case .saved:
            ownership = session.originalDestination == .household ? .shared : .personal
        case .sharingStarted:
            ownership = .shared
        case .madePersonal:
            ownership = .personal
        }
        select(updated.date)
        displayedMonth = LifeCalendar.startOfMonth(updated.date)
        if !appState.effectiveScope.includes(ownership) {
            scope = .all
        }
        eventEditError = nil
        eventEditSession = nil
        return true
    }

    // MARK: - 予定の削除（Build 13）

    /// 消せる予定か（予定だけ。自分だけの予定も、わが家で共有している予定も。ToDo・買い物・家事は、ここからは消さない）
    func canDeleteEvent(_ item: LifeItem) -> Bool {
        item.kind == .event
    }

    /// 「削除」を押した：確認を出す（まだ消さない）
    func requestDeleteEvent(_ item: LifeItem) {
        guard canDeleteEvent(item) else { return }
        eventPendingDeletion = item
    }

    /// 「キャンセル」：何も変えない
    func cancelDeleteEvent() {
        eventPendingDeletion = nil
    }

    /// 「予定を削除」：選んだ予定1件だけを消す（保存する。通知は MainTabView が予約し直す）
    @discardableResult
    func confirmDeleteEvent() -> Bool {
        guard let item = eventPendingDeletion else { return false }
        eventPendingDeletion = nil
        return store.deleteEvent(item.id)
    }

    // 予定の「パートナーと共有」ボタン（端末の中で印を付けるだけの Mock）は 2026-10-28 になくした。
    // Build 14 から、カレンダーの「予定を追加」で保存先「わが家で共有」を選ぶと、ToDo・買い物と同じ
    // groups/{groupID}/items/{予定のUUID} に保存する（docs/BUILD_14_SHARED_CALENDAR_AND_DELETE_FIX.md）

    func toggle(_ item: LifeItem) {
        store.toggleCompletion(of: item.id)
    }

    /// わが家で共有している項目か（共有マーク。2026-10-28）
    func isShared(_ item: LifeItem) -> Bool {
        store.isHouseholdItem(item.id)
    }
}
