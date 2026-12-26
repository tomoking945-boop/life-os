import StoreKit
import SwiftUI

/// Premium。Calm Future 第4段階：時間帯の背景・共通の見出し・紙色の面の機能一覧・選択中の面のプラン。
struct PremiumView: View {
    @State private var viewModel: PremiumViewModel
    @State private var showsManageSubscriptions = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(appState: AppState) {
        _viewModel = State(initialValue: PremiumViewModel(appState: appState))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LifeSpacing.sectionGap) {
                header
                featureCard
                subscriptionSection
                themeSection
            }
            .padding(.horizontal, LifeSpacing.screenHorizontal)
            .padding(.vertical, LifeSpacing.screenVertical)
        }
        .lifeScreenBackground()
        .navigationTitle("Premium")
        .navigationBarTitleDisplayMode(.inline)
        .quickAddAccessory()
        .task { await viewModel.premiumStore.loadProducts() }
        .manageSubscriptionsSheet(isPresented: $showsManageSubscriptions)
        .onChange(of: showsManageSubscriptions) { _, isPresented in
            if !isPresented { Task { await viewModel.refreshEntitlement() } }
        }
    }

    private var header: some View {
        LifeScreenHeader(eyebrow: viewModel.title, title: viewModel.catchCopy)
    }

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

    private var subscriptionSection: some View {
        let store = viewModel.premiumStore
        return LifeGroupedSection {
            VStack(alignment: .leading, spacing: LifeSpacing.sm) {
                if viewModel.isPremium {
                    Label("Premium利用中", systemImage: "checkmark.circle.fill")
                        .font(LifeTypography.bodyEmphasis)
                } else if store.isLoading || !store.hasCheckedEntitlement {
                    ProgressView("プランを確認しています")
                } else {
                    ForEach(PremiumBillingOption.allCases) { option in
                        if let product = store.products[option] {
                            LifeButton("\(option.label) \(product.displayPrice)で登録") {
                                Task { await viewModel.purchase(option) }
                            }
                            .disabled(store.isBusy)
                            .accessibilityIdentifier("premium.purchase.\(option.rawValue)")
                        }
                    }
                    if store.products.count < PremiumBillingOption.allCases.count {
                        Text(store.products.isEmpty ? "現在、申し込めるプランはありません。" : "一部のプランを表示できません。")
                            .font(LifeTypography.footnote)
                        Button("再読み込み") { Task { await store.loadProducts() } }
                            .disabled(store.isBusy)
                    }
                }

                if store.isBusy { ProgressView("Appleで手続き中…") }

                if let message = store.message {
                    Text(message)
                        .font(LifeTypography.footnote)
                        .accessibilityAddTraits(.updatesFrequently)
                }

                Text("購読はApple Accountに請求され、自動更新されます。更新の確認・変更・解約は「サブスクリプションを管理」から行えます。")
                    .font(LifeTypography.footnote)
                    .foregroundStyle(LifeColors.secondaryText)

                Button("購入を復元") { Task { await viewModel.restore() } }
                    .disabled(store.isBusy)
                Button("サブスクリプションを管理") { showsManageSubscriptions = true }
                    .disabled(store.isBusy)

                Link("プライバシーポリシー", destination: Self.privacyPolicy)
                Link("利用条件（Apple標準使用許諾契約）", destination: Self.termsOfUse)
            }
            .padding(.vertical, LifeSpacing.sm)
        }
    }

    private static let privacyPolicy = URL(string: "https://kurashi-os-production.web.app/privacy/")!
    private static let termsOfUse = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}

#Preview {
    let appState = AppState()
    return NavigationStack {
        PremiumView(appState: appState)
    }
    .environment(appState)
}
