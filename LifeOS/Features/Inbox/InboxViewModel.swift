import Foundation
import Observation

struct InboxTidyUpRequest: Identifiable {
    let id = UUID()
    let memoIDs: Set<InboxItem.ID>
}

/// Inbox（Calm Future 第2段階：生活メモを一時的に置く静かなワークスペース）
@Observable
final class InboxViewModel {
    private let store: LifeStore
    private let now: Date

    var tidyUpRequest: InboxTidyUpRequest?
    var query = "" {
        didSet { keepVisibleSelections() }
    }
    private(set) var isSelecting = false
    private(set) var selectedIDs: Set<InboxItem.ID> = []
    /// 修正中のメモ
    var editingEntry: TidyUpEntry?
    /// 「修正」で変えた理解（メモごと）。
    /// 「入力をもっと賢く」（2026-10-07）：メモ（`InboxItem.edit`）に保存し、アプリを閉じても残す。まとめて整理にも引き継ぐ。
    var edits: [InboxItem.ID: InboxSuggestion] {
        var result: [InboxItem.ID: InboxSuggestion] = [:]
        for memo in store.inbox {
            if let edit = memo.edit { result[memo.id] = edit }
        }
        return result
    }
    /// 操作のあとの一言と「元に戻す」
    var feedback: LifeFeedback?

    init(store: LifeStore, now: Date = LifeCalendar.now) {
        self.store = store
        self.now = now
    }

    /// 新しいものが上
    var items: [InboxItem] {
        store.inbox.sorted { $0.createdAt > $1.createdAt }
    }

    var countText: String { "未整理 \(store.inbox.count)件" }

    var isSearching: Bool { !ExpenseSearchText.normalized(query).isEmpty }

    var visibleItems: [InboxItem] {
        let needle = ExpenseSearchText.normalized(query)
        guard !needle.isEmpty else { return items }
        return items.filter { item in
            ExpenseSearchText.normalized(item.text).contains(needle)
                || item.edit.map { ExpenseSearchText.normalized($0.title).contains(needle) } == true
        }
    }

    /// おまかせ整理に出せる件数（「後で」にしたものは除く）
    var readyCount: Int {
        store.inbox.filter { $0.isReady(at: now) }.count
    }

    private var visibleReadyIDs: Set<InboxItem.ID> {
        Set(visibleItems.filter { $0.isReady(at: now) }.map(\.id))
    }

    var tidyUpIDs: Set<InboxItem.ID> {
        isSelecting ? visibleReadyIDs.intersection(selectedIDs) : visibleReadyIDs
    }

    var canSelectItems: Bool { !visibleReadyIDs.isEmpty }

    var canTidyUp: Bool { !tidyUpIDs.isEmpty }

    var tidyUpButtonTitle: String {
        let count = tidyUpIDs.count
        if isSelecting { return "選んだ\(count)件を整理" }
        if isSearching { return "検索結果を整理（\(count)件）" }
        return "まとめて整理（\(count)件）"
    }

    func toggleSelectionMode() {
        isSelecting.toggle()
        selectedIDs.removeAll()
    }

    func toggleSelection(_ id: InboxItem.ID) {
        guard isSelecting, visibleReadyIDs.contains(id) else { return }
        if !selectedIDs.insert(id).inserted { selectedIDs.remove(id) }
    }

    func openTidyUp() {
        let ids = tidyUpIDs
        guard !ids.isEmpty else { return }
        tidyUpRequest = InboxTidyUpRequest(memoIDs: ids)
    }

    func keepVisibleSelections() {
        if !selectedIDs.isEmpty { selectedIDs.formIntersection(visibleReadyIDs) }
    }

    // MARK: - LifeOSの理解

    /// メモごとの理解（修正していればその内容）
    func suggestion(for item: InboxItem) -> InboxSuggestion {
        edits[item.id] ?? InboxClassifier.suggest(for: item.text)
    }

    func suggestionText(for item: InboxItem) -> String {
        "候補：\(suggestion(for: item).summary)"
    }

    func timingText(for item: InboxItem) -> String {
        suggestion(for: item).timingText(now: now)
    }

    func isEdited(_ item: InboxItem) -> Bool {
        edits[item.id] != nil
    }

    func isPostponed(_ item: InboxItem) -> Bool {
        !item.isReady(at: now)
    }

    // MARK: - 追加・削除

    func add(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        store.addToInbox(trimmed, now: now)
        return true
    }

    /// 1件削除（元に戻せる）
    func delete(_ item: InboxItem) {
        let store = self.store
        store.removeFromInbox([item.id])
        notify("「\(item.text)」を削除しました") {
            store.restoreInbox([item])
        }
    }

    // MARK: - メモごとの操作

    /// このまま追加：理解どおりに追加して Inbox から外す（元に戻せる）。
    /// 一人モードでは共有を前面に出さないため「自分」として追加する。
    func addAsIs(_ item: InboxItem, usageStyle: UsageStyle = .shared) {
        var adjusted = suggestion(for: item)
        if !usageStyle.showsScopeFilter { adjusted.ownership = .personal }
        let newItem = adjusted.makeItem(today: now)
        let store = self.store
        store.add([newItem])
        store.removeFromInbox([item.id])
        notify("「\(newItem.title)」を追加しました") {
            store.removeItems(withIDs: [newItem.id])
            store.restoreInbox([item])
        }
    }

    /// 後で：明日の整理まで出さない（Inbox には残る。元に戻せる）
    func postpone(_ item: InboxItem) {
        let store = self.store
        store.postponeInbox([item.id], until: PostponeOption.tomorrow.date(from: now))
        notify("「\(item.text)」は明日の整理に回しました") {
            store.restoreInbox([item])
        }
    }

    func startEditing(_ item: InboxItem) {
        editingEntry = TidyUpEntry(inboxID: item.id, originalText: item.text, suggestion: suggestion(for: item))
    }

    /// 修正の内容を反映する（タイトルが空なら元のまま）
    func update(_ id: InboxItem.ID, with suggestion: InboxSuggestion) {
        var updated = suggestion
        updated.applyUserEdit()
        updated.title = updated.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if updated.title.isEmpty, let current = store.inbox.first(where: { $0.id == id }) {
            updated.title = self.suggestion(for: current).title
        }
        store.saveInboxEdit(id, suggestion: updated)
        editingEntry = nil
    }

    // MARK: - 元に戻す

    private func notify(_ message: String, undo: @escaping () -> Void) {
        feedback = LifeFeedback(message: message, undo: undo)
    }

    func performUndo() {
        guard let undo = feedback?.undo else { return }
        undo()
        feedback = LifeFeedback(message: "元に戻しました", undo: nil)
    }
}
