# life-os
くらしOS（旧称：生活OS）アプリ開発プロジェクト

アプリの表示名は「くらしOS」。Swift の型名・プロジェクト名・内部のファイル名は `LifeOS` のまま。

## ドキュメント

- [生活OS UIプロトタイプ実装指示](docs/LIFE_OS_UI_PROTOTYPE_IMPLEMENTATION.md)
- [Claude Code送信用メッセージ](docs/CLAUDE_CODE_MESSAGE.md)
- [生活OS v2 仕様（Editorial Living・ズボラ継続機能）](docs/LIFE_OS_V2_SPEC.md)
- [UIプロトタイプ 実装メモ（動かし方・TODO）](docs/IMPLEMENTATION_NOTES.md)
- [Repository 設計（Firestore 移行の準備）](docs/REPOSITORY_DESIGN.md)
- [v2 改修の報告](docs/V2_REPORT.md)
- [Calm Future Living OS デザイン改修 仕様](docs/CALM_FUTURE_SPEC.md)
- [Calm Future 改修の報告](docs/CALM_FUTURE_REPORT.md)
- [Calm Future のあと：計画と報告](docs/AFTER_CALM_FUTURE.md)
- [はじめての設定 仕様](docs/ONBOARDING_SPEC.md)
- [パートナー共有・通知 実装仕様（正本）](docs/PARTNER_NOTIFICATIONS_IMPLEMENTATION.md)
- [パートナー共有・通知 実装の報告](docs/PARTNER_NOTIFICATIONS_REPORT.md)
- [Apple / Firebase の設定手順](docs/FIREBASE_SETUP.md)
- [保証書管理 MVP 仕様（正本）](docs/WARRANTY_MANAGEMENT_MVP_SPEC.md)
- [保証書管理 実装の報告](docs/WARRANTY_MANAGEMENT_REPORT.md)
- [保証書管理 確認の手順](docs/WARRANTY_MANUAL_CHECK.md)
- [確定済みの変更の統合（2026-10-17）](docs/INTEGRATION_2026-10-17.md)
- [TestFlight ビルド1](docs/TESTFLIGHT_BUILD_1.md)
- [TestFlight ビルド2（実際の現在時刻）](docs/TESTFLIGHT_BUILD_2.md)
- [TestFlight ビルド3](docs/TESTFLIGHT_BUILD_3.md)
- [Firebase App Check の基礎](docs/FIREBASE_APP_CHECK_FOUNDATION.md)
- [TestFlight ビルド4（App Check）](docs/TESTFLIGHT_BUILD_4.md)
- [TestFlight ビルド5（わが家の作成・招待・参加）](docs/TESTFLIGHT_BUILD_5.md)
- [招待リンクが案内ページのままになる問題の対策（Build 6）](docs/INVITE_OPEN_BUTTON_FIX.md)
- [パートナー共有の土台：Firebase 接続と Appleでサインイン](docs/FIREBASE_APPLE_AUTH_FOUNDATION.md)
- [Firestore 共有ルールの監査（2026-10-20）](docs/FIRESTORE_SHARING_RULES_AUDIT.md)
- [アカウント削除のあとの Firestore の整理](docs/FIREBASE_ACCOUNT_DELETION_CLEANUP.md)
- [招待リンクの土台（Associated Domains と受け取り）](docs/FIREBASE_INVITE_LINK_FOUNDATION.md)
- [わが家の作成・招待・参加](docs/FIREBASE_INVITE_JOIN_MEMBERSHIP.md)
- [わが家の管理と、共有 ToDo・買い物（Build 7）](docs/SHARED_TODO_SHOPPING_FOUNDATION.md)
- [共有 ToDo・買い物のプッシュ通知（Build 8）](docs/SHARED_PUSH_NOTIFICATIONS.md)
- [パートナーの共有 ToDo が消える・届かない不具合の修正（Build 9）](docs/PARTNER_SHARED_ITEM_SYNC_FIX.md)
- [使っているうちに重くなる不具合と、「今日」と「やること」の食い違いの修正（Build 10）](docs/BUILD_10_PERFORMANCE_AND_TODO_CONSISTENCY.md)
- [新しいアプリアイコン・カレンダーから予定を追加・なんでも追加で先の予定（Build 12）](docs/BUILD_12_CALENDAR_EVENT_AND_ICON.md)
- [家計簿の支出を「自分だけ／わが家で共有」から選ぶ・カレンダーの予定の削除（Build 13）](docs/BUILD_13_SHARED_HOUSEHOLD_BUDGET_AND_EVENT_DELETE.md)
- [予定の削除の不具合を直す・カレンダーから予定を「わが家で共有」にする（Build 14）](docs/BUILD_14_SHARED_CALENDAR_AND_DELETE_FIX.md)
- [カレンダーの予定を編集する・ToDoの日付を指定する（Build 15）](docs/BUILD_15_EVENT_EDIT.md)
- [予定の編集で保存先（自分だけ／わが家で共有）を変える（Build 17）](docs/BUILD_17_EVENT_DESTINATION_SWITCH.md)
- [レシートを読み取って家計簿に入れる（Build 18）](docs/BUILD_18_RECEIPT_TO_BUDGET.md)
- [レシートの店名候補を選ぶ・予定を登録した人の色で表示する（Build 19）](docs/BUILD_19_RECEIPT_STORE_SELECTION_AND_CALENDAR_COLORS.md)
- [レシートの店名・合計金額の読み取り精度の改善と商品明細（確認用）（Build 20）](docs/BUILD_20_RECEIPT_ACCURACY_AND_LINE_ITEM_PREVIEW.md)
- [商品明細を支出と一緒に保存し、あとから見返す（Build 21）](docs/BUILD_21_RECEIPT_LINE_ITEM_HISTORY.md)
- [キーボードを閉じやすくする・レシートの数字の読み取りを正確にする（Build 22）](docs/BUILD_22_KEYBOARD_AND_RECEIPT_NUMBER_ACCURACY.md)
- [家計簿の検索・商品の購入履歴・過去の参考価格（Build 23）](docs/BUILD_23_EXPENSE_SEARCH_AND_PRICE_HISTORY.md)
- [月の予算・カテゴリー別の予算・今日画面の MONEY（Build 24）](docs/BUILD_24_MONTHLY_BUDGET_AND_CATEGORY_SUMMARY.md)
- [固定費・定期支出（Build 25）](docs/BUILD_25_RECURRING_EXPENSES.md)
- [月次レポート・支出推移（Build 26）](docs/BUILD_26_MONTHLY_SPENDING_REPORT.md)
- [家計簿の CSV の書き出し（Build 27）](docs/BUILD_27_EXPENSE_CSV_EXPORT.md)
- [個人データのバックアップ・復元（Build 28）](docs/BUILD_28_PERSONAL_BACKUP_RESTORE.md)
- [家計簿の用途欄（Build 29）](docs/BUILD_29_EXPENSE_PURPOSE.md)
- [予定ごとの色・勤務予定・家計簿の自作カテゴリー（Build 30）](docs/BUILD_30_CALENDAR_AND_CUSTOM_CATEGORIES.md)
- [家計簿の用途・カテゴリー検索（Build 31）](docs/BUILD_31_EXPENSE_PURPOSE_CATEGORY_SEARCH.md)
- [カレンダーの予定検索（Build 32）](docs/BUILD_32_CALENDAR_EVENT_SEARCH.md)
- [1か月分の勤務予定の一括登録（Build 33）](docs/BUILD_33_MONTHLY_SHIFT_ENTRY.md)
- [今日の勤務予定と優先するやること（Build 34）](docs/BUILD_34_TODAY_SHIFTS_AND_PRIORITIES.md)
- [今日のやることの達成（Build 35）](docs/BUILD_35_DAILY_TASK_CELEBRATION.md)
- [家事の繰り返しと担当・交代制（Build 36）](docs/BUILD_36_RECURRING_HOUSEHOLD_CHORES.md)
- [家事の分担と「ありがとう」（Build 37）](docs/BUILD_37_CHORE_BALANCE_AND_THANKS.md)
- [「今日」のホーム画面ウィジェット（Build 38）](docs/BUILD_38_TODAY_WIDGET.md)
- [カレンダーの週の始まり（Build 39）](docs/BUILD_39_CALENDAR_WEEK_START.md)
- [カレンダーの週表示（Build 40）](docs/BUILD_40_WEEKLY_CALENDAR.md)
- [買い物・ToDoの編集と献立（Build 41）](docs/BUILD_41_EDITING_AND_MEAL_PLANNING.md)
- [なんでも追加の音声入力（Build 42）](docs/BUILD_42_QUICK_ADD_VOICE.md)
- [暮らしメモリーの登録・編集・削除（Build 43）](docs/BUILD_43_LIFE_MEMORY.md)
- [なんでも追加の写真・スクリーンショット読み取り（Build 44）](docs/BUILD_44_QUICK_ADD_PHOTO.md)
- [なんでも追加のPDF取り込み（Build 45）](docs/BUILD_45_QUICK_ADD_PDF.md)
- [なんでも追加から行ごとにInboxへ（Build 46）](docs/BUILD_46_QUICK_ADD_MULTIPLE_LINES.md)
- [Inboxの検索と選んだメモの整理（Build 47）](docs/BUILD_47_INBOX_SEARCH_AND_SELECTION.md)
- [共有カレンダーでふたりの休みが合う日を見る（Build 48）](docs/BUILD_48_SHARED_DAYS_OFF.md)
- [配布版の Premium 案内と試作表示の整理（Build 49）](docs/BUILD_49_RELEASE_UI_CLEANUP.md)
- [共有カレンダーの予定の通知（Build 50）](docs/BUILD_50_SHARED_CALENDAR_NOTIFICATIONS.md)
- [プロフィールのプライバシーとデータ（Build 51）](docs/BUILD_51_PRIVACY_AND_DATA.md)
- [ヘルプ・利用条件とApp Store公開ページの準備（Build 52）](docs/BUILD_52_RELEASE_INFORMATION.md)
- [Premiumの月額・年額購読（Build 54）](docs/BUILD_54_PREMIUM_SUBSCRIPTIONS.md)

## UIプロトタイプの動かし方

Xcode 16 以降で `LifeOS.xcodeproj` を開き、iPhone Simulator（iOS 17 以降）を選んで実行してください。
外部サービスには接続していません。データは端末内にだけ保存します。
パートナー共有・通知のサーバー側（`firestore.rules`・`firebase/functions`）は準備中で、iPhone アプリはまだ Firebase につながっていません（[設定手順](docs/FIREBASE_SETUP.md)）。

- はじめて起動したとき（保存データが無いとき）は「はじめての設定」が出ます。見本（Mock）データは入らず、空のデータから始まります。
- 以前から使っている端末（保存データがある）では、はじめての設定は出ず、保存データをそのまま読み込みます。
- SwiftUI のプレビューと、開発用設定の「データを初期化」では、これまでどおり Mock データを使います。
- Premium の「大切な書類」（保証書）：リストタブの一番上から。写真と読み取った文字は端末内だけで扱い、外部へは送りません。保証終了前の通知は、この iPhone の中のローカル通知です。
- はじめての設定をもう一度見るには、プロフィール → 開発用設定 →「はじめての設定を再表示」（データは消えません）。
