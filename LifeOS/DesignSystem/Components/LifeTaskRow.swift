import SwiftUI
import UIKit

/// チェックできるタスク行。
/// 完了状態はアイコンの形と取り消し線でも示し、色だけに依存しない。
/// `onLater` を渡すと、右側に「あとで」ボタンが付く（v2 仕様 5）。
struct LifeTaskRow: View {
    let title: String
    var detail: String?
    var trailing: String?
    var assigneeName: String?
    var assigneeImage: UIImage?
    let isCompleted: Bool
    /// カテゴリー色（左の小さなドット）。nil なら出さない。
    var tint: Color?
    /// わが家で共有している項目か（小さな共有マークを出す。2026-10-28）
    var isShared: Bool = false
    var onLater: (() -> Void)?
    var onEdit: (() -> Void)?
    let onToggle: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: LifeSpacing.xs) {
            Button(action: onToggle) {
                HStack(alignment: .center, spacing: LifeSpacing.sm) {
                    Image(systemName: isCompleted ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isCompleted ? LifeColors.primary : LifeColors.secondaryText)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)

                    if let dotColor = tint {
                        LifeCategoryDot(color: dotColor)
                    }

                    VStack(alignment: .leading, spacing: LifeSpacing.xxs) {
                        HStack(spacing: LifeSpacing.xxs) {
                            Text(title)
                                .font(LifeTypography.body)
                                .foregroundStyle(isCompleted ? LifeColors.secondaryText : LifeColors.text)
                                .strikethrough(isCompleted, color: LifeColors.secondaryText)
                            if isShared {
                                HouseholdSharedMark()
                            }
                        }
                        if let detail {
                            Text(detail)
                                .font(LifeTypography.footnote)
                                .foregroundStyle(LifeColors.secondaryText)
                        }
                    }

                    Spacer(minLength: LifeSpacing.xs)

                    if let trailing {
                        Text(trailing)
                            .font(LifeTypography.caption)
                            .foregroundStyle(LifeColors.secondaryText)
                    }
                    if let assigneeName {
                        LifeAvatar(name: assigneeName, image: assigneeImage, size: .small)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: LifeSpacing.minTapTarget, alignment: .leading)
                .contentShape(Rectangle())
                // 完了したら少しフェード（取り消し線と合わせて、色だけに頼らない）
                .opacity(isCompleted ? 0.6 : 1)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([title, isShared ? HouseholdSharedMark.label : nil, detail, trailing].compactMap { $0 }.joined(separator: "、"))
            .accessibilityValue(isCompleted ? "完了" : "未完了")
            .accessibilityHint("ダブルタップで完了と未完了を切り替えます")
            .accessibilityAddTraits(.isButton)

            if let laterAction = onLater, !isCompleted {
                Button(action: laterAction) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(LifeTypography.callout)
                        .foregroundStyle(LifeColors.secondaryText)
                        .frame(width: LifeSpacing.minTapTarget, height: LifeSpacing.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(title)をあとでにする")
            }

            if let onEdit {
                LifeItemEditButton(title: title, action: onEdit)
            }
        }
    }
}

struct LifeItemEditButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "pencil")
                .font(LifeTypography.body)
                .foregroundStyle(LifeColors.primary)
                .frame(width: LifeSpacing.minTapTarget, height: LifeSpacing.minTapTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title)を編集")
    }
}

#Preview {
    VStack {
        LifeTaskRow(title: "牛乳を買う", detail: "担当：どちらでも", isCompleted: false, onLater: {}) {}
        LifeTaskRow(title: "電気代を払う", detail: "担当：自分", assigneeName: "池上", isCompleted: true) {}
    }
    .padding()
    .background(LifeColors.background)
}
