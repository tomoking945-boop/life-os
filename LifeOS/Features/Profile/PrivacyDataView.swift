import SwiftUI

struct PrivacyDataView: View {
    let auth: AuthService
    let store: LifeStore

    var body: some View {
        SettingsScreen(title: "プライバシーとデータ") {
            LifeGroupedSection {
                SettingsWebLink(
                    title: "プライバシーポリシー",
                    address: "https://kurashi-os-production.web.app/privacy/"
                )
            }

            LifeGroupedSection("データの保存先") {
                VStack(alignment: .leading, spacing: LifeSpacing.md) {
                    explanation(
                        "このiPhone",
                        "「自分だけ」で登録した予定ややること、家計簿などは、このiPhoneに保存します。"
                    )
                    explanation(
                        "わが家",
                        "「わが家で共有」を選んだ予定や支出などは、Firebaseで同期し、参加しているメンバーから見られます。共有に必要なアカウント情報や、共有通知を受け取るための端末登録もFirebaseで管理します。"
                    )
                }
                .padding(.vertical, LifeSpacing.sm)
            }

            LifeGroupedSection("写真・PDF・音声の読み取り") {
                explanation(
                    "iPhoneの中で処理",
                    "「なんでも追加」で選んだ写真やPDFの文字、マイクで入力した音声、レシートの文字は端末内で読み取ります。入力内容を確認し、保存先を選んで登録できます。保証書に添付した写真は端末内に保存します。"
                )
                .padding(.vertical, LifeSpacing.sm)
            }

            LifeGroupedSection("データの管理") {
                VStack(alignment: .leading, spacing: LifeSpacing.sm) {
                    ProfileLinkRow(title: "バックアップと復元") {
                        BackupRestoreView(store: store)
                    }
                    SettingsNote(text: "対応する「自分だけ」の記録を、保存先を選んで書き出せます。")
                    LifeDivider()
                    ProfileLinkRow(title: "共有用アカウントの管理") {
                        PartnerAccountView(auth: auth)
                    }
                    SettingsNote(text: "サインインした状態で共有用アカウントを削除できます。端末内の個人データは残ります。わが家にほかのメンバーが残る場合、共有データはそのメンバーが引き続き使えます。")
                }
            }
        }
    }

    private func explanation(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: LifeSpacing.xs) {
            Text(title)
                .font(LifeTypography.bodyEmphasis)
                .foregroundStyle(LifeColors.text)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(LifeTypography.callout)
                .foregroundStyle(LifeColors.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
