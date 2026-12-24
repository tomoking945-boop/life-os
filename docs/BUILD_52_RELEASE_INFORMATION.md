# Build 52 ヘルプ・利用条件とApp Store公開ページの準備

## アプリ

プロフィールの「設定」に「ヘルプと利用条件」を追加した。招待・共有予定の通知・機種変更の手順を、アプリ内で開いて読める。App Store標準使用許諾契約はAppleのページで確認できる。問い合わせ時に伝えられるよう、インストール済みのアプリのバージョンとビルド番号を表示する。

アプリと「今日」ウィジェットのバージョンは1.0、Buildは52。データの保存、通知、共有、削除の処理は従来の仕組みを使う。Firebase Rules・Functions・Indexes・Hostingの変更は今回のビルドに含まれない。

## 公開前の原稿

- [プライバシーポリシー](app-store-pages/privacy/index.html)には、端末内処理とクラウドで扱う情報、利用目的、FirebaseとAppleの利用、バックアップや共有用アカウントの削除後に残る情報を記載した。
- [サポート](app-store-pages/support/index.html)には、招待、通知、機種変更、共有用アカウント削除の手順と、問い合わせ時に伝える項目を記載した。
- 両ページはレビュー用として `docs/app-store-pages/` にある。Firebase Hostingの公開フォルダに移す前に、実際の運営者名、受け取れる問い合わせ先、関連する事業者情報と適用開始日、問い合わせの受付方法、ポリシーの文面を確定する。公開時には確認用の表示を取り除く。
- 既存ホスト上の予定パスは `/privacy/` と `/support/`。公開後は両方がログインなしで開くことと、サポート窓口で受信できることを確かめる。公開したプライバシーポリシーへのリンクをアプリ内に追加し、App Store Connect の「プライバシーポリシーURL」と「サポートURL」にそれぞれの公開URLを設定する。
- 使用許諾はAppleの標準契約を使う前提で案内を用意した。独自の使用許諾を登録する場合は、アプリとサポートページの案内をそろえる。

参照先は [App Reviewガイドライン 5.1.1](https://developer.apple.com/app-store/review/guidelines/#privacy)、[App Store ConnectのプライバシーURL](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)、[サポートURLの要件](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)、[Appleの標準使用許諾と独自契約](https://developer.apple.com/help/app-store-connect/manage-app-information/provide-a-custom-license-agreement)、[個人情報保護委員会のガイドライン](https://www.ppc.go.jp/personalinfo/legal/guidelines_tsusoku/)。

## TestFlight の実機確認

1. プロフィールの「ヘルプと利用条件」を開き、3つの質問を開閉できることを確認する。
2. 「App Store標準使用許諾契約」でAppleのページが開き、アプリに戻れることを確認する。
3. バージョン1.0・ビルド52が表示されることと、プロフィールから「プライバシーとデータ」「バックアップと復元」を開けることを確認する。

## Mac での確認結果

- Xcode 27.3 のシミュレーターで1,049件を確認。成功1,048件、失敗0件、スキップ1件。スキップは既存の保証書ファイル保護の実機用テスト。
- 署名なしのReleaseビルドに成功。アプリと「今日」ウィジェットはともに1.0（52）。配布用アプリにヘルプとAppleの標準使用許諾契約へのリンクが含まれることを確認した。
- 公開ページ原稿の相互リンク、問い合わせ欄へのリンク、共通スタイルの参照が解決することを確認した。配布用署名、TestFlight、公開ページのデプロイは未実施。
