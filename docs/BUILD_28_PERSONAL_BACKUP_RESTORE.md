# Build 28：個人データのバックアップ・復元

2026-12-07。ブランチ `build28-personal-backup-restore`（`origin/main` の `bf62a22` から。Build 27 の取り込みのあと）。main には入れていません。
Firebase（Firestore のルール・索引・Functions・Hosting）への公開、TestFlight へのアップロード、Firebase Console・Apple Developer・App Store Connect の変更はしていません。

## 始める前に確かめたこと

| 確認 | 結果 |
| --- | --- |
| `git fetch origin` のあとの `origin/main` | `bf62a22`（予定どおり。Build 27） |
| 同じ名前の既存の作業ブランチ | なし（GitHub にも手元にも無かったので、保全するものは無かった） |
| commit していない変更・送っていない変更・stash | なし |

**Build 16 は欠番** です（`docs/BUILD_17_EVENT_DESTINATION_SWITCH.md`）。Build 17〜27 に続き、今回は Build 28 です。Version は 1.0、`ITSAppUsesNonExemptEncryption = NO`、署名（`CODE_SIGN_STYLE = Automatic`）はそのままです。

## 目的

機種変更のときに、「自分だけ」の記録を新しい iPhone へ引き継げるようにします。保存も復元も利用者が手で行い、ログインは要りません。
Build 27 の家計簿の CSV（確認・保管用。復元はできない）は、そのまま残しています。

## 画面の使い方

**場所**：プロフィール → 設定 → バックアップと復元

**バックアップを保存**
1. 「バックアップを保存」
2. 「バックアップには個人情報が入ります」の確認（予定・ToDo・買い物の名前、支出の店名・金額・商品名などが、暗号化されていない JSON のファイルに入る）→「保存先を選ぶ」
3. iOS の「ファイル」の画面で保存先を選ぶ（ファイル名は `kurashi-os-backup-2026-12-07.json`。個人名・わが家の名前は入れない）

**バックアップから復元**
1. 「バックアップから復元」→ iOS の「ファイル」の画面でバックアップを選ぶ
2. 「復元の確認」に、バックアップの作成日時と、種類ごとの「追加」「すでにある」「追加しない」の件数、追加しない理由が出る（この時点では何も足さない）
3. 「〇件を追加して復元」を押したときだけ、端末に保存する（追加するものが無いときは押せない）。「やめる」なら何も変えない

画面には「バックアップに入るもの」「入らないもの」を明記しています。

## バックアップに入るもの・入らないもの

**入るもの**（端末の中で「自分だけ」と判定できる、確定済みの記録）
- 予定・ToDo・買い物（`ownership` が「自分だけ」で、送信待ち・「自分だけ」へ切り替えている途中・同じ ID がわが家の共有にもあるもの、を除く）
- 自分だけの支出（共有へ切り替えている途中・同じ ID が共有にもあるもの、を除く）と、その商品明細
- 自分だけの月の予算
- 自分だけの定期支出の設定と、月ごとの実績（追加済み・今月は追加しない）

**入らないもの**
- 暮らしメモリー（メモ）・習慣・Inbox・家事／支払いの項目・リスト（リストには自分／共有の区別が無いため）
- 保証書と添付の写真
- プロフィール（名前・写真）・表示や通知の設定
- わが家で共有のデータとその写し（キャッシュ）・送信待ちや切り替えの途中の記録
- 以前の保存データで「共有」となっている端末の項目（自分だけに読み替えない）
- アカウントの識別子・UID・メールアドレス・グループの ID・認証や通知のトークン・端末の情報
- 暮らしメモリーとのつながり（`memoryID`）・登録した人の情報

## ファイルの形（版 1）

life-store.json の丸ごとの写しではなく、決まった項目だけの独立した形（`PersonalBackup`）です。日時は ISO 8601（ミリ秒まで）。

| 項目 | 中身 |
| --- | --- |
| `app` | `kurashi-os`（アプリの識別子） |
| `kind` | `personal-backup` |
| `formatVersion` | `1`（形式の版） |
| `createdAt` | 作成日時 |
| `items` | id・title・kind（event／todo／shopping）・date・hasTime・assignee・isCompleted・deferredTo・droppedAt・softTime |
| `expenses` | id・title・amount・category・date |
| `lineItems` | id・expenseID・name・quantity（"1.5" など）・unitPrice・amount・sortOrder |
| `monthlyBudgets` | month（YYYY-MM）・totalAmount・categoryAmounts |
| `recurringTemplates` | id・title・expectedAmount・category・dueDay・startMonthKey・isActive |
| `recurringOccurrences` | templateID・monthKey・status（created／skipped）・expenseID |

## 読み込むときの確かめ方

1. ファイルは **大きさの上限（10MB）を決めて読む**（上限＋1バイトまでしか読まない。上限を超えたら読み続けない）
2. JSON でない・空・途中で切れている → 「壊れている」
3. JSON だが `app`・`kind` が違う（ほかのアプリの JSON・Build 27 の CSV など）→ 「くらしOS のバックアップではない」
4. `formatVersion` が 1 でない → 「対応していない形式」（新しい版なら「アプリを最新に」と案内）
5. **取り込むすべての値を先に確かめる**：UUID・重複した ID・種類（予定・ToDo・買い物だけ）・名前（空・前後の空白・200文字超え）・日時（1900〜2200年）・担当・時間帯・金額（1〜999,999,999）・カテゴリー・明細（Build 21 の決まり。50件まで）・予算（Build 24 の決まり。2000〜2099年）・定期支出（Build 25 の決まり）・実績（状態・月・支出の ID の重複）。**ひとつでも正しくなければ、何も足さない**

理由はすべて日本語で出し、「端末のデータは変わっていません」と伝えます。中身・名前・金額はログに出しません。

## 復元の決まり（足りない分を足すだけ）

| 競合 | 決まり |
| --- | --- |
| 同じ ID の予定・ToDo・買い物・支出・定期支出の設定が端末にある | 端末の内容を残す（上書きしない）。「すでにある」と数える |
| 同じ月の予算が端末にある | 端末の予算を残す |
| 同じ定期支出の同じ月の実績が端末にある | 端末の実績を残す。**バックアップのその月の支出も足さない**（二重に数えない） |
| すでにある支出の商品明細 | **古い明細を差し込まない**（「すでにある」と数える） |
| どの支出の明細か分からない（支出がバックアップに無い） | 足さない（理由と件数を出す） |
| どの定期支出の実績か分からない（設定がバックアップに無い）・同じ ID の定期支出がわが家で共有にある・「追加済み」の支出が見つからない・支出がほかの実績にひも付いている | ひも付けず足さない（理由と件数を出す） |
| 同じファイルをもう一度取り込む | すべて「すでにある」で、追加 0件 |

- 足すものはすべて「自分だけ」。共有・送信には何も頼まない（Firestore へは書かない）
- **確定のときに、端末の今の状態で競合をもう一度調べる**（確認のあとで端末に同じ記録ができても二重にしない）。「追加して復元」を続けて押しても1回だけ
- **足したあとの候補を、先に端末のファイルへ保存できたときだけ画面の状態に入れる**。保存できなければ、ファイルも画面も変えない（部分的に足さない）

## プライバシー

- バックアップは端末の中で作り、保存先は利用者が「ファイル」の画面で選ぶ。アプリによる自動のクラウド同期・外部への送信はしない
- 保存の前に「個人情報が入る」ことを出す
- **アプリは一時ファイルを作らない**：保存は SwiftUI の `fileExporter`（JSON のバイト列を持つ `FileDocument`）で、iOS が選ばれた場所へ書く。復元は選ばれたファイルを直接、上限つきで読む（コピーを作らない）。そのため片付ける一時ファイルも無い
- 中身・名前・金額はログに出さない

## 既存機能への影響

- life-store.json の保存の形は変えていない（`LifeStore` の保存の処理を、値を差し替えて作れる形にまとめただけ。`LocalStorage` は変えていない）
- Firestore のデータの形・Rules・Functions・索引・Hosting・共有の機能・通知は変えていない
- 復元で足した予定・ToDo は、ほかの「自分だけ」の記録と同じく、アプリが前に戻ったときの通知の組み直し（今までの動き）の対象になる。復元のときに通知の許可は求めない・通知を新しく出さない
- 共有の同期：復元は共有の項目・支出・定期支出を変えず、共有への送信も始めない（テストで確認）
- Build 27 の CSV・Build 26 の月次レポート・Build 25 の定期支出は今までどおり（復元した支出も入る）

## テスト

この作業環境では Xcode・Firestore Emulator を動かせないため、**Xcode のテスト・Release ビルドは実行していません**。Firebase 側（ルール・Functions）のテストも変えていないため、件数は Build 27 と同じ予定です。

| 種類 | 前 | 後（予定） | この環境での結果 |
| --- | --- | --- | --- |
| サーバーの単体テスト | 128 | 128 | 128件すべて成功 |
| Rules | 120 | 120 | 未実行（変更なし） |
| Functions | 49 | 49 | 未実行（変更なし） |
| アカウント削除 | 39 | 39 | 未実行（変更なし） |
| サーバーの合計 | 336 | 336 | — |
| Swift（Xcode） | 872（予定。Build 27 の Mac 検証では 871 成功・1 スキップ） | 895（予定。+23） | **未実行** |

新しいテスト：`LifeOSTests/Build28PersonalBackupRestoreTests.swift`（23件。すべてテスト用のデータ）

| 確認項目 | 確かめるテスト |
| --- | --- |
| 形（識別子・版・作成日時・決まった項目だけ） | `testHeaderAndAllowedFieldsOnly` |
| 入れないもの（共有・以前の「共有」・家事／支払い／習慣・メモ・Inbox・リスト・共有の家計簿） | `testExcludesSharedPendingAndOtherData` |
| 送信待ち・切り替えの途中を入れない | `testExcludesInFlightConversions` |
| 正常な保存と復元 | `testSaveAndRestoreRoundTrip` |
| 既存の記録を残した追加 | `testRestoreKeepsExistingRecords` |
| 同じファイルの2回目で追加0件 | `testSecondImportAddsNothing` |
| 明細の親子関係 | `testLineItemParentsAreRespected` |
| 定期支出の同じ月の二重計上を防ぐ | `testRecurringSameMonthIsNotCountedTwice` |
| 定期支出の親子関係・共有と同じ ID | `testRecurringParentsAreRespected` |
| 混在する個人と共有の分離・通知／同期への影響 | `testPersonalAndSharedStaySeparate` |
| 無関係・壊れたファイル | `testUnrelatedAndCorruptedFiles` |
| 非対応の形式の版 | `testUnsupportedVersion` |
| 大きさの上限 | `testSizeLimit` |
| 不正な値・識別子（すべてを先に確かめる） | `testInvalidValuesRejectEverything` |
| 途中でやめる | `testCancelLeavesDeviceUnchanged` |
| 保存できないとき（ファイルも画面も変えない） | `testSaveFailureChangesNothing` |
| 確定のときの再確認・二重の確定 | `testConfirmRechecksConflictsAndRunsOnce` |
| 保存の流れ（個人情報の確認・やめる・失敗） | `testExportFlow` |
| 旧版の保存データ | `testOldSavedDataStillLoads` |
| Build 27 の CSV・月次レポートの回帰 | `testCSVAndReportStillWork` |
| 画面（入口・入る／入らないもの・注意・識別子） | `testScreenAndEntryPoint` |
| 送らない・ログに出さない・Firebase を変えない | `testNoNetworkLogsOrFirebaseChanges` |
| Build 番号・Version・暗号化・署名 | `testBuildNumberIs28` |

**仕様に合わせて変えた既存のテスト**（消した・飛ばしたテストはありません）：

| テスト | 変更前 | 変更後 | 理由 |
| --- | --- | --- | --- |
| `Build27ExpenseCSVExportTests.testBuildNumberIs27` | 4か所とも `CURRENT_PROJECT_VERSION = 27;` | 4か所とも同じで 27 以上（Version 1.0・暗号化 NO・Build 16 欠番の確認はそのまま） | Build 番号を 28 に上げたため（Build 24〜26 と同じ移行のしかた）。28 ちょうどは `testBuildNumberIs28` で確かめる |

## Firebase の再公開の要否

**Build 28 では Firebase の再公開は要りません。** Firestore のデータの形・Rules・Functions・索引・Hosting を変えていないためです（`firestore.rules`・`firestore.indexes.json`・`firebase/` の差分は0件）。バックアップ・復元は端末の中だけで行い、Firestore を読み書きしません。

## Mac での手順

1. `git fetch origin` → `git switch build28-personal-backup-restore`
2. `cd firebase/functions` → `npm test`（予定は合計336件）
3. Xcode で全テスト（予定は895件）→ Release ビルド
4. 結果を教えてください（この文書に記録します）。main への取り込み・TestFlight は、そのあとの指示で行います

## 実機確認手順（テスト用のデータだけを使う。本物の利用者のデータには触れない）

完了の条件：**「ファイルに保存 → 別のテスト環境で復元の確認 → 確定 → 再取り込みしても増えない」**

1. テスト用の端末（またはシミュレーター）A に、テスト用の予定・ToDo・買い物・自分だけの支出（明細つき）・月の予算・定期支出（今月分を追加済み・来月は追加しない）を作る。わが家で共有の記録も少し作る
2. A：プロフィール → 設定 → バックアップと復元。「入るもの」「入らないもの」が出ている
3. A：「バックアップを保存」→ 個人情報の確認 →「保存先を選ぶ」→「ファイル」に保存。キャンセルしても何も変わらない
4. 別のテスト環境 B（別のテスト用の端末・シミュレーター・テスト用のアカウント）：「バックアップから復元」→ 保存したファイルを選ぶ
5. B：「復元の確認」に作成日時と、種類ごとの「追加」「すでにある」の件数が出る（この時点では何も増えない）
6. B：「〇件を追加して復元」→ 予定・ToDo・買い物・支出・明細・予算・定期支出（実績つき）が「自分だけ」として出る。共有の記録は入っていない
7. B：同じファイルをもう一度選ぶ → 追加 0件（押せない）。記録は増えない
8. B：別の JSON・壊れたファイル・CSV を選ぶ → 理由が出て、何も変わらない
9. 月次レポート・家計簿の CSV（Build 27）が今までどおり動く

## 既知の制限

- 入るのは「自分だけ」の予定・ToDo・買い物と家計簿だけ（メモ・習慣・Inbox・保証書・リスト・プロフィール・共有のデータは入らない）
- 復元は足りない分を足すだけ（端末の記録を書き換える・消す・置き換えることはできない）
- バックアップのファイルは暗号化しない（保存先の管理は利用者が行う）
- 日時はミリ秒までで保存する（それより細かい差は残らない）
- 自動のバックアップ・クラウドへの自動保存は無い

## リスク

- `fileExporter`・`fileImporter`（iOS 17 の SwiftUI）の画面の動きは、実機・シミュレーターでの確認が必要
- 復元した予定・ToDo は、今までの通知の組み直しの対象になる（通知の許可がある端末では、次にアプリが前に戻ったときに予定の通知が組まれる）
- 保存の処理を「値を差し替えて保存の形を作る」形にまとめた（保存する中身は前と同じ。旧版の保存データの読み込みはテストで確認）
- Xcode でのコンパイル・テストは、この環境では行っていません（Mac での確認が必要です）
