# Build 54 Premiumの月額・年額購読

アプリのダウンロード価格は無料。既存のPremium機能（保証書の新規登録・編集などとカラーテーマ）を、Appleの自動更新サブスクリプションで利用できるようにした。購読はApple Accountで管理する。くらしOSの共有アカウントとの紐づけやFirebaseへの購入データ送信は行わない。

| App Store Connectの商品 | 商品ID | 日本の設定価格 |
| --- | --- | --- |
| くらしOS Premium（月額） | `com.tomoking945boop.lifeos.premium.monthly` | 月額480円 |
| くらしOS Premium（年額） | `com.tomoking945boop.lifeos.premium.annual` | 年額5,280円 |

2商品は自動更新で、同じサブスクリプショングループ・同じレベルに置く。日本向け価格はApp Store Connectで設定する。アプリはStoreKitから取得した購入時の価格を表示する。商品の取得・利用資格の確認が終わるまで購入操作は出さない。アプリ内に購入の復元、Appleの購読管理、プライバシーポリシー、Appleの標準使用許諾への入口を設けた。

旧版の開発用Premium設定は読み込まず、検証済みの有効な購読を確認する。解約後は有効期限まで利用可能で、期限切れや返金後はFreeになる。保存済みの保証書は既存の方針どおり閲覧・書き出し・削除ができる。体験期間・ファミリー共有はこのビルドのテスト設定に含めていない。

## 本番の準備

確認時点のApp Store Connectでは無料アプリ契約は「有効」、有料アプリ契約は「新規」。税務情報・振込先口座の欄は表示されていなかった。契約締結と支払い情報の登録はアカウント所有者が行う。公開課金商品は作成していない。

1. 有料アプリ契約を確認・同意し、App Store Connectの「ビジネス」で税務情報と振込先口座の状態を確認する。
2. 上表の商品を同一グループ・同一レベルで作成し、日本の価格を設定する。審査用スクリーンショットなどを登録する。
3. Firebase Hostingにあるプライバシーポリシーの追記を課金提供に合わせて反映し、App Store Connectのプライバシー申告との整合を確認する。このビルドはFirestore Rules・Functions・索引の変更を含まない。
4. TestFlightで両商品の価格とテスト購入、購入の復元、更新・解約を実機確認する。初回のサブスクリプションはアプリのバージョンと一緒に審査に提出する。

[Appleの有料契約・価格設定](https://developer.apple.com/help/app-store-connect/manage-app-pricing/set-a-price) ／ [初回のアプリ内課金の審査](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-in-app-purchase/)

## Xcodeの購入テスト

`LifeOSTests/PremiumTesting.storekit` は開発用で、月額480円・年額5,280円の商品を使って実際の請求なしでテストする。テストでは両商品の購入、有効期限切れ、新しいアプリ状態での利用資格の再確認、旧プレビュー設定からの移行を確認する。公開先の価格・決済設定はTestFlightで別途確認する。

### Macでの確認結果

- Xcode 27.3のiPhoneシミュレーターで1,053件を確認。成功1,052件、失敗0件、スキップ1件（既存の保証書ファイル保護の実機専用テスト）。
- ローカルのStoreKitで、両商品の価格、購入による有効化、アプリ状態を作り直したときの利用資格の読み直し、期限切れ後のFreeへの切り替えを確認した。本番商品とTestFlightでの購入・復元は未確認。
- 署名なしのiPhone向けReleaseビルド成功。アプリとウィジェットの両方で1.0（54）を確認し、配布用アプリにテスト用のストア設定が入っていないことを確認した。
