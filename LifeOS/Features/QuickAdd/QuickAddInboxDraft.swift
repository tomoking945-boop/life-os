import Foundation

struct QuickAddInboxDraft {
    static let lineLimit = 50

    struct Row: Identifiable {
        let id = UUID()
        var text: String
        var isSelected = false

        var trimmedText: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    var rows: [Row]

    /// 上限判定に必要な分まで数える。空行は候補にしない。
    static func lines(from text: String) -> [String] {
        Array(text.split(whereSeparator: \.isNewline).lazy
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(lineLimit + 1))
    }

    init(lines: [String]) {
        rows = lines.map { Row(text: $0) }
    }

    var selectedTexts: [String] {
        rows.filter(\.isSelected).map(\.trimmedText).filter { !$0.isEmpty }
    }

    var allSelected: Bool { rows.allSatisfy(\.isSelected) }

    mutating func setAllSelected(_ isSelected: Bool) {
        for index in rows.indices { rows[index].isSelected = isSelected }
    }

    mutating func mergeWithPrevious(_ id: Row.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), index > 0 else { return }
        let current = rows.remove(at: index)
        let previous = index - 1
        rows[previous].text = [rows[previous].trimmedText, current.trimmedText].filter { !$0.isEmpty }.joined(separator: "\n")
        // 選ばれていない文章が、行をまとめただけで保存の対象にならないようにする。
        rows[previous].isSelected = rows[previous].isSelected && current.isSelected
    }
}
