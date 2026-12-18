import SwiftUI

/// 件数はいつでも確認できる。最後のチェックの演出は呼び出し元から合図する。
struct LifeTaskProgressSummary: View {
    let progress: DailyTaskProgress
    let label: String
    let completedTitle: String
    let celebrationCount: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var countText: String { "\(progress.total)件中\(progress.completed)件完了" }

    var body: some View {
        VStack(alignment: .leading, spacing: LifeSpacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: LifeSpacing.xs) {
                Image(systemName: progress.isComplete ? "checkmark.seal.fill" : "circle.dotted")
                    .foregroundStyle(progress.isComplete ? LifeColors.primary : LifeColors.secondaryText)
                    .symbolEffect(.bounce, value: reduceMotion ? 0 : celebrationCount)

                Text(progress.isComplete ? completedTitle : countText)
                    .font(progress.isComplete ? LifeTypography.callout : LifeTypography.footnote)
                    .foregroundStyle(progress.isComplete ? LifeColors.primary : LifeColors.secondaryText)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }

            ProgressView(value: Double(progress.completed), total: Double(progress.total))
                .tint(LifeColors.primary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress.isComplete ? "\(label)。\(completedTitle)" : label)
        .accessibilityValue(countText)
    }
}
