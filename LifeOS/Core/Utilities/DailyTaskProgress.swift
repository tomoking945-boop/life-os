import Foundation

struct DailyTaskProgress: Equatable {
    let completed: Int
    let total: Int

    init(_ tasks: [LifeItem]) {
        completed = tasks.count(where: \.isCompleted)
        total = tasks.count
    }

    var isComplete: Bool { total > 0 && completed == total }

    /// 完了チェックで最後の1件が終わったときだけ。項目数の変化による達成は祝わない。
    func reachedCompletion(from previous: DailyTaskProgress) -> Bool {
        isComplete && total == previous.total && completed == previous.completed + 1
    }
}
