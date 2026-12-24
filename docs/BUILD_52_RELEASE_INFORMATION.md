# Build 52 ヘルプ・利用条件とApp Store公開ページの準備

## アプリ

プロフィールの「設定」に「ヘルプと利用条件」を追加した。招待・共有予定の通知・機種変更の手順を、アプリ内で開いて読める。App Store標準使用許諾契約はAppleのページで確認できる。問い合わせ時に伝えられるよう、インストール済みのアプリのバージョンとビルド番号を表示する。

アプリと「今日」ウィジェットのバージョンは1.0、Buildは52。データの保存、通知、共有、削除の処理は従来の仕組みを使う。既存のプライバシー案内やデータ処理を再利用し、Rules・Functions・Indexesの公開は不要。公開ページはFirebase Hostingで配信する。

## App Store 向けの公開ページ

- [プライバシーポリシー](../firebase/hosting/privacy/index.html)には、端末内処理とクラウドで扱う情報、利用目的、FirebaseとAppleの利用、保存・削除、問い合わせ窓口を記載した。運営者の住所は問い合わせを受けた際に専用メールで遅滞なく案内する。
- [サポート](../firebase/hosting/support/index.html)には、招待、通知、機種変更、共有用アカウント削除の手順と、問い合わせ時に伝える項目を記載した。
- 公開先は [プライバシーポリシー](https://kurashi-os-production.web.app/privacy/) と [サポート](https://kurashi-os-production.web.app/support/)。プロフィールの「プライバシーとデータ」「ヘルプと利用条件」から、それぞれのページを開ける。App Store Connect の「プライバシーポリシーURL」と「サポートURL」には各ページを登録する。
- 使用許諾はAppleの標準契約を使う前提で案内を用意した。独自の使用許諾を登録する場合は、アプリとサポートページの案内をそろえる。

参照先は [App Reviewガイドライン 5.1.1](https://developer.apple.com/app-store/review/guidelines/#privacy)、[App Store ConnectのプライバシーURL](https://developer.apple.com/help/app-store-connect/manage-app-information/manage-app-privacy/)、[サポートURLの要件](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)、[Appleの標準使用許諾と独自契約](https://developer.apple.com/help/app-store-connect/manage-app-information/provide-a-custom-license-agreement)、[個人情報保護委員会のガイドライン](https://www.ppc.go.jp/personalinfo/legal/guidelines_tsusoku/)。

## TestFlight の実機確認

1. プロフィールの「ヘルプと利用条件」を開き、3つの質問を開閉できることを確認する。
2. 「App Store標準使用許諾契約」でAppleのページが開き、アプリに戻れることを確認する。
3. バージョン1.0・ビルド52が表示されることと、プロフィールから「プライバシーとデータ」「バックアップと復元」を開けることを確認する。
4. 「プライバシーとデータ」→「プライバシーポリシー」で公開ポリシーが開くことを確認する。「ヘルプと利用条件」→「サポート・お問い合わせ」では、公開サポートページで問い合わせ先を確認できることを確かめる。

## Mac での確認結果

- Xcode 27.3 のシミュレーターで1,049件を確認。成功1,048件、失敗0件、スキップ1件。スキップは既存の保証書ファイル保護の実機用テスト。
- 署名なしのReleaseビルドに成功。アプリと「今日」ウィジェットはともに1.0（52）。配布用アプリにヘルプとAppleの標準使用許諾契約へのリンクが含まれることを確認した。
- 公開ページの相互リンク、問い合わせ欄、共通スタイルの参照が解決することを確認した。
- アプリ内リンクの追加後に全テストを再実行し、1,048件成功、失敗0件、スキップ1件を確認した。アプリと「今日」ウィジェットの配布用署名・共通のApp Groupを確認した。署名済みのTestFlight提出用IPAに、公開ページへの2つのリンクが含まれることを確認した。
- Firebase Hostingのローカルプレビューで `/privacy/`・`/support/` と共通スタイルが表示でき、既存の招待ページとユニバーサルリンク用のファイルにもアクセスできることを確認した。

## 本番公開の確認

- 2026年12月24日、`kurashi-os-production` の Firebase Hosting にプライバシーポリシーとサポートを公開した（Hosting バージョン `01090bd1a79b2c8f`）。
- 2ページが認証なしで開き、本番のHTMLとスタイルが作業ブランチの内容に一致することを確認した。
- 本番の招待ページ、招待用スクリプト、アプリ連携用のJSONは、今回の公開前と同じ内容でアクセスできる。既存のルーティング設定も一致した。

## 実機での確認結果

- Build 52の実機での動作確認が完了したとの報告を受けた。
- 公開ページやAppleの標準使用許諾契約への遷移など、各確認項目の結果と端末の機種・台数・iOSバージョンは未報告。
