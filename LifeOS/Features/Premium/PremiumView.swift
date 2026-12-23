import SwiftUI

/// Premium。Calm Future 第4段階：時間帯の背景・共通の見出し・紙色の面の機能一覧・選択中の面のプラン。
struct PremiumView: View {
    @State private var viewModel: PremiumViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(appState: AppState) {
        _viewModel = State(initialValue: PremiumViewModel(appState: appState))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LifeSpacing.sectionGap) {
                header
                #if DEBUG
                featureCard
                themeSection
                planOptions

                LifeButton(viewModel.ctaTitle) {
                    withLifeAnimation(LifeMotion.quick, reduceMotion: reduceMotion) {
                        viewModel.enablePremiumPreview()
                    }
                }
                .disabled(viewModel.isPremium)

                Text("開発用のプレビューです。料金は発生しません。")
                    .font(LifeTypography.footnote)
                    .foregroundStyle(LifeColors.secondaryText)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
                #else
                LifeGroupedSection {
                    Text("Premium の申し込みは準備中です。")
                        .font(LifeTypography.body)
                        .foregroundStyle(LifeColors.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, LifeSpacing.sm)
                }
                themeSection
                #endif
            }
            .padding(.horizontal, LifeSpacing.screenHorizontal)
            .padding(.vertical, LifeSpacing.screenVertical)
        }
        .lifeScreenBackground()
        .navigationTitle("Premium")
        .navigationBarTitleDisplayMode(.inline)
        .quickAddAccessory()
    }

    private var header: some View {
        LifeScreenHeader(eyebrow: viewModel.title, title: viewModel.catchCopy)
    }

    #if DEBUG
    private var featureCard: some View {
        LifeGroupedSection {
            VStack(alignment: .leading, spacing: LifeSpacing.sm) {
                ForEach(viewModel.features, id: \.self) { feature in
                    HStack(spacing: LifeSpacing.sm) {
                        Image(systemName: "checkmark")
                            .font(LifeTypography.footnote.weight(.semibold))
                            .foregroundStyle(LifeColors.accent)
                            .accessibilityHidden(true)
                        Text(feature)
                            .font(LifeTypography.body)
                            .foregroundStyle(LifeColors.text)
                    }
                    .frame(minHeight: LifeSpacing.minTapTarget - LifeSpacing.xs)
                }
            }
            .padding(.vertical, LifeSpacing.sm)
        }
    }

    #endif

    // MARK: - LifeOS Themes

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: LifeSpacing.sm) {
            Text("THEMES")
                .font(LifeTypography.label)
                .tracking(LifeTypography.labelTracking)
                .foregroundStyle(LifeColors.secondaryText)
                .accessibilityHidden(true)
            Text(viewModel.themeSectionTitle)
                .font(LifeTypography.editorialHeadline)
                .foregroundStyle(LifeColors.text)
                .accessibilityAddTraits(.isHeader)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: LifeSpacing.sm) {
                    ForEach(viewModel.themes) { theme in
                        themePreview(theme)
                    }
                }
                .padding(.vertical, LifeSpacing.xxs)
            }

            if viewModel.isPremium {
                LifeButton(viewModel.applyThemeTitle, systemImage: "paintpalette", kind: .secondary) {
                    viewModel.applyTheme()
                }
                .disabled(!viewModel.canApplyTheme)
            }

            Text(viewModel.themeNote)
                .font(LifeTypography.footnote)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func themePreview(_ theme: LifeTheme) -> some View {
        let isSelected = viewModel.previewTheme == theme
        return Button {
            withLifeAnimation(LifeMotion.quick, reduceMotion: reduceMotion) {
                viewModel.previewTheme = theme
            }
        } label: {
            VStack(alignment: .leading, spacing: LifeSpacing.xs) {
                VStack(alignment: .leading, spacing: LifeSpacing.xxs) {
                    RoundedRectangle(cornerRadius: LifeRadius.small, style: .continuous)
                        .fill(theme.primary)
                        .frame(height: LifeSpacing.xxl)
                        .overlay(alignment: .bottomLeading) {
                            Text("Good morning.")
                                .font(LifeTypography.themePreviewTitle)
                                .foregroundStyle(theme.background)
                                .padding(LifeSpacing.xs)
                        }
                    HStack(spacing: LifeSpacing.xxs) {
                        LifeCategoryDot(color: theme.accent)
                        RoundedRectangle(cornerRadius: LifeSpacing.categoryBar)
                            .fill(theme.text.opacity(0.25))
                            .frame(height: LifeSpacing.xxs)
                    }
                    RoundedRectangle(cornerRadius: LifeSpacing.categoryBar)
                        .fill(theme.text.opacity(0.15))
                        .frame(width: LifeSpacing.xxl, height: LifeSpacing.xxs)
                }
                .padding(LifeSpacing.xs)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(
                    RoundedRectangle(cornerRadius: LifeRadius.medium, style: .continuous)
                        .fill(theme.background)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: LifeRadius.medium, style: .continuous)
                        .stroke(isSelected ? LifeColors.primary : LifeColors.divider, lineWidth: isSelected ? 2 : 1)
                )

                Text(theme.name)
                    .font(LifeTypography.bodyEmphasis)
                    .foregroundStyle(LifeColors.text)
                Text(theme.caption)
                    .font(LifeTypography.caption)
                    .foregroundStyle(LifeColors.secondaryText)
            }
            .frame(width: LifeSpacing.themePreviewWidth, height: LifeSpacing.themePreviewHeight + LifeSpacing.xxl)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("テーマ \(theme.name)、\(theme.caption)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }

    #if DEBUG
    private var planOptions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: LifeSpacing.sm) {
                ForEach(viewModel.options) { option in
                    planCard(option)
                }
            }
            VStack(spacing: LifeSpacing.sm) {
                ForEach(viewModel.options) { option in
                    planCard(option)
                }
            }
        }
    }

    private func planCard(_ option: PremiumBillingOption) -> some View {
        let isSelected = viewModel.selectedOption == option
        return Button {
            withLifeAnimation(LifeMotion.quick, reduceMotion: reduceMotion) {
                viewModel.selectedOption = option
            }
        } label: {
            VStack(alignment: .leading, spacing: LifeSpacing.xs) {
                HStack {
                    Text(option.label)
                        .font(LifeTypography.callout)
                        .foregroundStyle(LifeColors.secondaryText)
                    Spacer(minLength: LifeSpacing.xs)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? LifeColors.primary : LifeColors.divider)
                        .accessibilityHidden(true)
                }
                Text(viewModel.priceText(for: option))
                    .font(LifeTypography.amountLarge)
                    .foregroundStyle(LifeColors.text)
                if let note = option.note {
                    Text(note)
                        .font(LifeTypography.footnote)
                        .foregroundStyle(LifeColors.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(LifeSpacing.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            // 選択中は Deep Forest をごく薄く敷いた面（DesignSystem の「選択」の面）
            .lifeSurface(isSelected ? .selected : .normal, cornerRadius: LifeRadius.medium)
            .contentShape(RoundedRectangle(cornerRadius: LifeRadius.medium, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([option.label, viewModel.spokenPrice(for: option), option.note].compactMap { $0 }.joined(separator: "、"))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }
    #endif
}

#Preview {
    let appState = AppState()
    return NavigationStack {
        PremiumView(appState: appState)
    }
    .environment(appState)
}
