import SwiftUI

struct ReleaseHelpView: View {
    private var versionText: String? {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return nil }
        return "バージョン \(version)（ビルド \(build)）"
    }

    var body: some View {
        SettingsScreen(title: "ヘルプと利用条件") {
            LifeGroupedSection("よくある質問") {
                VStack(alignment: .leading, spacing: 0) {
                    answer(
                        "共有の招待が開けない",
                        "招待された方は、アプリの「プロフィール」→「共有用アカウント・わが家」からAppleでサインインし、招待リンクを開いてください。有効期限が過ぎていたら、招待した方に再発行を依頼してください。"
                    )
                    LifeDivider()
                    answer(
                        "共有予定の通知が届かない",
                        "受け取るiPhoneで通知を許可し、「わが家の設定」の「共有の通知を受け取る」と「共有予定の通知を受け取る」をオンにしてください。操作した本人にはこの通知は届きません。"
                    )
                    LifeDivider()
                    answer(
                        "機種変更で記録を引き継ぎたい",
                        "旧端末の「バックアップと復元」で「自分だけ」の対象データを書き出し、新しい端末でそのファイルから復元します。共有の記録は共有用アカウントでサインインして確認してください。"
                    )
                }
            }

            LifeGroupedSection("利用条件") {
                if let url = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") {
                    Link(destination: url) {
                        HStack {
                            Text("App Store標準使用許諾契約")
                                .font(LifeTypography.body)
                            Spacer(minLength: LifeSpacing.xs)
                            Image(systemName: "arrow.up.right")
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(LifeColors.primary)
                        .frame(minHeight: LifeSpacing.buttonHeight)
                    }
                    .accessibilityHint("Appleのウェブサイトを開きます")
                }
            }

            if let versionText {
                SettingsNote(text: versionText)
            }
        }
    }

    private func answer(_ title: String, _ text: String) -> some View {
        DisclosureGroup {
            Text(text)
                .font(LifeTypography.callout)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, LifeSpacing.sm)
        } label: {
            Text(title)
                .font(LifeTypography.body)
                .foregroundStyle(LifeColors.text)
                .frame(minHeight: LifeSpacing.buttonHeight, alignment: .leading)
        }
        .tint(LifeColors.primary)
    }
}
