import SwiftUI

/// プロフィール（「今日」画面右上のプロフィール画像から開く）
/// Calm Future 第4段階：白いカードをやめ、紙色の面で行をまとめる。背景は時間帯の背景。
struct ProfileView: View {
    @State private var viewModel: ProfileViewModel
    @Environment(AppState.self) private var appState
    /// Build 28：バックアップと復元で使う（自分だけの記録を読む・足す）
    @Environment(LifeStore.self) private var store
    /// パートナー共有用のサインイン（Firebase SDK は直接使わない）
    private let auth = AuthService.live

    init(appState: AppState) {
        _viewModel = State(initialValue: ProfileViewModel(appState: appState))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LifeSpacing.sectionGap) {
                photoSection

                LifeGroupedSection("わが家") {
                    ProfileLinkRow(title: "共有用アカウント・わが家", value: auth.status.shortLabel) {
                        PartnerAccountView(auth: auth)
                    }
                }

                LifeGroupedSection("設定") {
                    VStack(spacing: 0) {
                        ProfileLinkRow(title: "端末プロフィール") {
                            AccountSettingsView()
                        }
                        LifeDivider()
                        ProfileLinkRow(title: "通知") {
                            NotificationSettingsView()
                        }
                        LifeDivider()
                        ProfileLinkRow(title: "表示設定") {
                            DisplaySettingsView()
                        }
                        LifeDivider()
                        // Build 28：機種変更のときに「自分だけ」の記録を引き継ぐ（docs/BUILD_28_PERSONAL_BACKUP_RESTORE.md）
                        ProfileLinkRow(title: "バックアップと復元") {
                            BackupRestoreView(store: store)
                        }
                        LifeDivider()
                        ProfileLinkRow(title: "プライバシーとデータ") {
                            PrivacyDataView(auth: auth, store: store)
                        }
                        LifeDivider()
                        ProfileLinkRow(title: "ヘルプと利用条件") {
                            ReleaseHelpView()
                        }
                    }
                }

                LifeGroupedSection("プラン") {
                    VStack(spacing: 0) {
                        #if DEBUG
                        ProfileLinkRow(title: "Premium", value: viewModel.planLabel) {
                            PremiumView(appState: appState)
                        }
                        LifeDivider()
                        ProfileLinkRow(title: "開発用設定", value: "Free / Premium 切替") {
                            DeveloperSettingsView()
                        }
                        #else
                        ProfileLinkRow(title: "Premium") {
                            PremiumView(appState: appState)
                        }
                        #endif
                    }
                }
            }
            .padding(.horizontal, LifeSpacing.screenHorizontal)
            .padding(.vertical, LifeSpacing.screenVertical)
        }
        .lifeScreenBackground()
        .navigationTitle("プロフィール")
        .navigationBarTitleDisplayMode(.inline)
        .quickAddAccessory()
    }

    private var photoSection: some View {
        VStack(spacing: LifeSpacing.md) {
            LifeAvatar(name: viewModel.name, image: appState.profileImage, size: .extraLarge)
            Text(viewModel.name)
                .font(LifeTypography.editorialTitle)
                .foregroundStyle(LifeColors.text)
            NavigationLink {
                PhotoChangeView()
            } label: {
                Text("写真を変更")
                    .font(LifeTypography.callout)
                    .foregroundStyle(LifeColors.primary)
                    .padding(.horizontal, LifeSpacing.md)
                    .frame(minHeight: LifeSpacing.minTapTarget)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// プロフィールの1行（タップで遷移）
struct ProfileLinkRow<Destination: View>: View {
    let title: String
    var value: String?
    let destination: () -> Destination

    init(title: String, value: String? = nil, @ViewBuilder destination: @escaping () -> Destination) {
        self.title = title
        self.value = value
        self.destination = destination
    }

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            HStack(spacing: LifeSpacing.sm) {
                Text(title)
                    .font(LifeTypography.body)
                    .foregroundStyle(LifeColors.text)
                Spacer(minLength: LifeSpacing.xs)
                if let value {
                    Text(value)
                        .font(LifeTypography.callout)
                        .foregroundStyle(LifeColors.secondaryText)
                }
                Image(systemName: "chevron.right")
                    .font(LifeTypography.footnote)
                    .foregroundStyle(LifeColors.secondaryText)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, LifeSpacing.xs)
            .frame(minHeight: LifeSpacing.buttonHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    let appState = AppState()
    return NavigationStack {
        ProfileView(appState: appState)
    }
    .environment(appState)
    .environment(LifeStore())
}
