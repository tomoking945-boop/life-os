import XCTest
@testable import LifeOS

// Firebase App Check の基礎（2026-10-20）のテスト
// 実際のネットワーク・Firebase には接続しない（起動の手順を偽物に差し替えて、順番を確かめる）。

/// 起動の手順の偽物（呼ばれた順番を記録する）
final class FakeFirebaseStartupSteps: FirebaseStartupSteps {
    var isAlreadyConfigured = false
    var hasFile = true
    var optionsAreValid = true
    var configureSucceeds = true
    private(set) var calls: [String] = []

    func hasConfigurationFile(in bundle: Bundle) -> Bool {
        calls.append("hasConfigurationFile")
        return hasFile
    }

    func loadValidOptions(from bundle: Bundle) -> Bool {
        calls.append("loadValidOptions")
        return optionsAreValid
    }

    func installAppCheckProviderFactory(_ kind: AppCheckProviderKind) {
        calls.append("installAppCheck(\(kind == .debug ? "debug" : "appAttest"))")
    }

    func configure() -> Bool {
        calls.append("configure")
        return configureSucceeds
    }
}

final class AppCheckBootstrapTests: XCTestCase {
    private func run(_ steps: FakeFirebaseStartupSteps, isDebugBuild: Bool = false, isRunningTests: Bool = false) -> FirebaseBootstrap.Result {
        FirebaseBootstrap.run(steps: steps, bundle: .main, isRunningTests: isRunningTests, isDebugBuild: isDebugBuild)
    }

    /// App Check の Provider Factory は、Firebase の設定（configure）より前に設定される
    func testProviderFactoryIsInstalledBeforeConfigure() {
        let steps = FakeFirebaseStartupSteps()
        XCTAssertEqual(run(steps), .configured)
        XCTAssertEqual(steps.calls, ["hasConfigurationFile", "loadValidOptions", "installAppCheck(appAttest)", "configure"])
        let install = steps.calls.firstIndex { $0.hasPrefix("installAppCheck") }
        let configure = steps.calls.firstIndex(of: "configure")
        XCTAssertNotNil(install)
        XCTAssertNotNil(configure)
        if let install, let configure {
            XCTAssertLessThan(install, configure)
        }
    }

    /// Debug ビルドは Debug Provider
    func testDebugBuildUsesDebugProvider() {
        XCTAssertEqual(AppCheckProviderPolicy.kind(isDebugBuild: true), .debug)
        let steps = FakeFirebaseStartupSteps()
        _ = run(steps, isDebugBuild: true)
        XCTAssertTrue(steps.calls.contains("installAppCheck(debug)"))
        XCTAssertFalse(steps.calls.contains("installAppCheck(appAttest)"))
    }

    /// Release ビルド（TestFlight・実機）は App Attest
    func testReleaseBuildUsesAppAttest() {
        XCTAssertEqual(AppCheckProviderPolicy.kind(isDebugBuild: false), .appAttest)
        let steps = FakeFirebaseStartupSteps()
        _ = run(steps, isDebugBuild: false)
        XCTAssertTrue(steps.calls.contains("installAppCheck(appAttest)"))
    }

    /// 設定ファイルが無い：App Check も Firebase も設定せず、アプリは止まらない
    func testMissingConfigurationFileDoesNotCrash() {
        let steps = FakeFirebaseStartupSteps()
        steps.hasFile = false
        XCTAssertEqual(run(steps), .missingConfiguration)
        XCTAssertEqual(steps.calls, ["hasConfigurationFile"])
    }

    /// 設定ファイルが使えない（別のアプリ用など）：設定しない
    func testInvalidConfigurationDoesNotConfigure() {
        let steps = FakeFirebaseStartupSteps()
        steps.optionsAreValid = false
        XCTAssertEqual(run(steps), .invalidConfiguration)
        XCTAssertFalse(steps.calls.contains("configure"))
        XCTAssertFalse(steps.calls.contains { $0.hasPrefix("installAppCheck") })
    }

    /// 設定に失敗しても止まらず「使えない」になる
    func testConfigureFailureIsReported() {
        let steps = FakeFirebaseStartupSteps()
        steps.configureSucceeds = false
        XCTAssertEqual(run(steps), .invalidConfiguration)
    }

    /// テスト中・設定済みのときは何もしない
    func testSkipsWhenRunningTestsOrAlreadyConfigured() {
        let testing = FakeFirebaseStartupSteps()
        XCTAssertEqual(run(testing, isRunningTests: true), .skippedForTests)
        XCTAssertTrue(testing.calls.isEmpty)

        let configured = FakeFirebaseStartupSteps()
        configured.isAlreadyConfigured = true
        XCTAssertEqual(run(configured), .configured)
        XCTAssertTrue(configured.calls.isEmpty, "二重に設定しない")
    }

    /// このテストを動かしているビルド（Debug）では Debug Provider が選ばれる
    func testCurrentBuildConfiguration() {
        #if DEBUG
        XCTAssertTrue(FirebaseBootstrap.isDebugBuild)
        XCTAssertEqual(AppCheckProviderPolicy.kind(isDebugBuild: FirebaseBootstrap.isDebugBuild), .debug)
        #else
        XCTAssertFalse(FirebaseBootstrap.isDebugBuild)
        #endif
        XCTAssertTrue(FirebaseBootstrap.isRunningTests)
    }

    /// Firebase に接続していなくても、今までの機能は使える
    func testLocalFeaturesWorkWithoutFirebase() {
        let auth = AuthService(backend: nil, unavailableReason: .missingConfiguration, apple: FakeAppleSignIn())
        XCTAssertFalse(auth.isAvailable)
        let store = LifeStore()
        let before = store.items.count
        store.add([LifeItem(title: "牛乳を買う", kind: .shopping, ownership: .personal, date: TestDates.friday)])
        XCTAssertEqual(store.items.count, before + 1)
    }
}

/// Firestore を使うのは、わが家の共有 ToDo・買い物の窓口（FirestoreSharedItemsBackend.swift）だけ（2026-10-28 Build 7。以前は「まったく使わない」）
final class NoFirestoreWritesTests: XCTestCase {
    func testAppSourceDoesNotUseFirestore() throws {
        let testFile = URL(fileURLWithPath: #filePath)
        let appSource = testFile.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("LifeOS", isDirectory: true)
        guard let enumerator = FileManager.default.enumerator(at: appSource, includingPropertiesForKeys: nil) else {
            throw XCTSkip("アプリのソースを読めない環境のため、確認を省きます")
        }
        var swiftFiles = 0
        var offenders: [String] = []
        var backendText: String?
        var deviceRegistryText: String?
        var cacheRepairText: String?
        var expensesBackendText: String?
        var lineItemsBackendText: String?
        var budgetsBackendText: String?
        var recurringBackendText: String?
        let forbidden = ["import FirebaseFirestore", "Firestore.firestore(", ".setData(", ".addDocument(", ".updateData("]
        // 2026-10-28（Build 7）：Firestore を使ってよいのは、わが家の共有 ToDo・買い物の窓口のファイルだけ
        // 2026-10-28（Build 8）：共有の通知の端末の文書（自分の users/{uid}/devices）の窓口も
        let allowedFile = "FirestoreSharedItemsBackend.swift"
        let deviceRegistryFile = "FirestoreDeviceRegistry.swift"
        // 2026-10-31（Build 10・11）：端末の中の Firestore の送信待ちの山を1回だけ片付ける処理も（サーバーには書かない。下で確かめる）
        let cacheRepairFile = "FirestoreLocalCacheRepair.swift"
        // 2026-11-01（Build 13）：わが家の共有の支出（groups/{groupID}/expenses だけ。下で確かめる）
        let expensesBackendFile = "FirestoreSharedExpensesBackend.swift"
        // 2026-11-08（Build 21）：わが家の共有の支出の商品明細（groups/{groupID}/expenseLineItems だけ。下で確かめる）
        let lineItemsBackendFile = "FirestoreSharedExpenseLineItemsBackend.swift"
        // 2026-11-10（Build 24）：わが家の共有予算（groups/{groupID}/monthlyBudgets だけ。下で確かめる）
        let budgetsBackendFile = "FirestoreSharedMonthlyBudgetsBackend.swift"
        // 2026-11-11（Build 25）：わが家で共有の定期支出（groups/{groupID}/recurringExpenses・recurringExpenseOccurrences と、
        // 「今月分を追加」の共有の支出だけ。下で確かめる）
        let recurringBackendFile = "FirestoreSharedRecurringExpensesBackend.swift"
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            swiftFiles += 1
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            if url.lastPathComponent == allowedFile {
                backendText = text
                continue
            }
            if url.lastPathComponent == deviceRegistryFile {
                deviceRegistryText = text
                continue
            }
            if url.lastPathComponent == cacheRepairFile {
                cacheRepairText = text
                continue
            }
            if url.lastPathComponent == expensesBackendFile {
                expensesBackendText = text
                continue
            }
            if url.lastPathComponent == lineItemsBackendFile {
                lineItemsBackendText = text
                continue
            }
            if url.lastPathComponent == budgetsBackendFile {
                budgetsBackendText = text
                continue
            }
            if url.lastPathComponent == recurringBackendFile {
                recurringBackendText = text
                continue
            }
            for word in forbidden where text.contains(word) {
                offenders.append("\(url.lastPathComponent): \(word)")
            }
        }
        try XCTSkipIf(swiftFiles == 0, "アプリのソースを読めない環境のため、確認を省きます")
        XCTAssertEqual(offenders, [], "Firestore を使うのは FirestoreSharedItemsBackend.swift・FirestoreDeviceRegistry.swift・FirestoreLocalCacheRepair.swift・FirestoreSharedExpensesBackend.swift・FirestoreSharedExpenseLineItemsBackend.swift・FirestoreSharedMonthlyBudgetsBackend.swift・FirestoreSharedRecurringExpensesBackend.swift だけ")

        // 共有の支出の窓口（Build 13）：groups/{groupID}/expenses だけ。文書の ID は支出の UUID。一括・グループまたぎ・ログなし
        let expensesBackend = try XCTUnwrap(expensesBackendText, "FirestoreSharedExpensesBackend.swift が見つからない")
        XCTAssertEqual(Self.matches(of: #"\.collection\("([^"]+)"\)"#, in: expensesBackend), ["groups", "expenses"], "使うコレクション")
        XCTAssertTrue(expensesBackend.contains("document(id.uuidString)"), "文書の ID は支出の UUID")
        for word in [".addDocument(", "collectionGroup", "WriteBatch", ".batch()", "runTransaction", "\"items\"", "\"users\"",
                     "print(", "NSLog", "os_log", "Logger(", "localizedDescription"] {
            XCTAssertFalse(expensesBackend.contains(word), "共有の支出の窓口：\(word)")
        }
        XCTAssertEqual(expensesBackend.components(separatedBy: "FirestoreAccessGate.shared.whenOpen").count - 1, 4, "見張り・作成・変更・削除は片付けを待つ")

        // 共有の支出の商品明細の窓口（Build 21）：groups/{groupID}/expenseLineItems だけ。文書の ID は支出の UUID。
        // 書くのは schemaVersion と rows だけ。一括・グループまたぎ・ログ・UID の書き込みなし
        let lineItemsBackend = try XCTUnwrap(lineItemsBackendText, "FirestoreSharedExpenseLineItemsBackend.swift が見つからない")
        XCTAssertEqual(Self.matches(of: #"\.collection\("([^"]+)"\)"#, in: lineItemsBackend), ["groups", "expenseLineItems"], "使うコレクション")
        XCTAssertTrue(lineItemsBackend.contains("document(expenseID.uuidString)"), "文書の ID は支出の UUID")
        XCTAssertTrue(lineItemsBackend.contains("\"schemaVersion\": SharedExpenseLineItemsPayload.schemaVersion,\n            \"rows\": rows,"), "書くのは2項目だけ")
        for word in [".addDocument(", ".updateData(", "collectionGroup", "WriteBatch", ".batch()", "runTransaction", "\"items\"", "\"users\"", "\"expenses\"",
                     "currentUser?.uid", "createdBy", "updatedBy", "email", "fcmToken",
                     "print(", "NSLog", "os_log", "Logger(", "localizedDescription"] {
            XCTAssertFalse(lineItemsBackend.contains(word), "商品明細の窓口：\(word)")
        }
        XCTAssertEqual(lineItemsBackend.components(separatedBy: "FirestoreAccessGate.shared.whenOpen").count - 1, 3, "見張り・置く・消すは片付けを待つ")

        // わが家の共有予算の窓口（Build 24）：groups/{groupID}/monthlyBudgets だけ。文書の ID は月のキー（YYYY-MM）。
        // 書くのは決まった項目と、本人の UID（updatedBy）・サーバーの時刻（updatedAt）だけ。一括・グループまたぎ・ログなし
        let budgetsBackend = try XCTUnwrap(budgetsBackendText, "FirestoreSharedMonthlyBudgetsBackend.swift が見つからない")
        XCTAssertEqual(Self.matches(of: #"\.collection\("([^"]+)"\)"#, in: budgetsBackend), ["groups", "monthlyBudgets"], "使うコレクション")
        XCTAssertTrue(budgetsBackend.contains("document(month.key)"), "文書の ID は月のキー")
        XCTAssertTrue(budgetsBackend.contains("data[\"updatedBy\"] = uid"))
        XCTAssertTrue(budgetsBackend.contains("data[\"updatedAt\"] = FieldValue.serverTimestamp()"))
        for word in [".addDocument(", ".updateData(", "collectionGroup", "WriteBatch", ".batch()", "runTransaction", "\"items\"", "\"users\"", "\"expenses\"",
                     "\"expenseLineItems\"", "createdBy", "email", "fcmToken", "displayName",
                     "print(", "NSLog", "os_log", "Logger(", "localizedDescription"] {
            XCTAssertFalse(budgetsBackend.contains(word), "共有予算の窓口：\(word)")
        }
        XCTAssertEqual(budgetsBackend.components(separatedBy: "FirestoreAccessGate.shared.whenOpen").count - 1, 3, "見張り・置く・消すは片付けを待つ")

        // わが家で共有の定期支出の窓口（Build 25）：groups/{groupID} の recurringExpenses・recurringExpenseOccurrences と、
        // 「今月分を追加」のときの expenses だけ。共有の支出と「追加済み」は1回の書き込み（batch）で一緒に送る。
        // グループまたぎ・トランザクション以外の一括・ログ・メール・通知のトークンなし
        let recurringBackend = try XCTUnwrap(recurringBackendText, "FirestoreSharedRecurringExpensesBackend.swift が見つからない")
        XCTAssertEqual(Set(Self.matches(of: #"\.collection\("([^"]+)"\)"#, in: recurringBackend)),
                       ["groups", "recurringExpenses", "recurringExpenseOccurrences", "expenses"], "使うコレクション")
        XCTAssertEqual(recurringBackend.components(separatedBy: ".batch()").count - 1, 1, "一括で書くのは「今月分を追加」の1か所だけ")
        XCTAssertTrue(recurringBackend.contains("batch.commit"))
        for word in [".addDocument(", "collectionGroup", "runTransaction", "\"items\"", "\"users\"", "\"expenseLineItems\"", "\"monthlyBudgets\"",
                     "email", "fcmToken", "displayName",
                     "print(", "NSLog", "os_log", "Logger(", "localizedDescription"] {
            XCTAssertFalse(recurringBackend.contains(word), "定期支出の窓口：\(word)")
        }
        XCTAssertEqual(recurringBackend.components(separatedBy: "FirestoreAccessGate.shared.whenOpen").count - 1, 6, "見張り・作る・変える・今月は追加しない・未確認に戻す・今月分を追加は片付けを待つ")

        // 片付けの処理：サーバーには書かない・聞かない。端末の中の共有項目を読み、止めて、端末の中の保存を消すだけ
        let repair = try XCTUnwrap(cacheRepairText, "FirestoreLocalCacheRepair.swift が見つからない")
        for word in [".setData(", ".updateData(", ".addDocument(", ".delete(", "WriteBatch", ".batch()", "runTransaction",
                     "source: .server", "addSnapshotListener", ".collection(", ".document(",
                     "print(", "NSLog", "os_log", "Logger(", "localizedDescription"] {
            XCTAssertFalse(repair.contains(word), "片付けの処理：\(word)")
        }
        XCTAssertEqual(Self.matches(of: #"collectionGroup\("([^"]+)"\)"#, in: repair), ["items"], "読むのは共有項目だけ")
        XCTAssertEqual(repair.components(separatedBy: "getDocuments(").count - 1, 1)
        XCTAssertTrue(repair.contains("getDocuments(source: .cache)"), "端末の中だけを読む")
        for step in ["disableNetwork()", "enableNetwork()", "terminate()", "clearPersistence()"] {
            XCTAssertTrue(repair.contains(step), step)
        }

        // 端末の窓口が読み書きするのは、自分の users/{uid}/devices/{deviceID} だけ。決まった項目だけを書く
        let registry = try XCTUnwrap(deviceRegistryText, "FirestoreDeviceRegistry.swift が見つからない")
        XCTAssertEqual(Set(Self.matches(of: #"\.collection\("([^"]+)"\)"#, in: registry)), ["users", "devices"])
        XCTAssertTrue(registry.contains("collection(\"users\").document(uid).collection(\"devices\")"), "自分の UID の下だけ")
        XCTAssertTrue(registry.contains("Auth.auth().currentUser?.uid"), "UID はサインインの情報から読む（ほかの人を指定できない）")
        let fieldKeys = Set(Self.matches(of: #"^\s*"([A-Za-z]+)": "#, in: registry, options: [.anchorsMatchLines]))
        XCTAssertEqual(fieldKeys, ["fcmToken", "platform", "notificationsEnabled", "sharedUpdatesEnabled", "showsPreview", "updatedAt"], "端末の文書は決まった項目だけ")
        for word in ["print(", "NSLog", "os_log", "Logger(", "localizedDescription", "collectionGroup", ".addDocument(", "identifierForVendor", "advertisingIdentifier"] {
            XCTAssertFalse(registry.contains(word), "端末の窓口：\(word)")
        }

        // その窓口が読み書きするのは groups/{groupID}/items だけ（ほかの場所・一括の追加・別のコレクションは使わない）
        let backend = try XCTUnwrap(backendText, "FirestoreSharedItemsBackend.swift が見つからない")
        let collections = Self.matches(of: #"\.collection\("([^"]+)"\)"#, in: backend)
        // 2026-10-28（Build 9）：共有の状態の確認で、自分のメンバー文書を読む（members は読み取りだけ）
        XCTAssertEqual(Set(collections), ["groups", "items", "members"], "使うコレクション")
        XCTAssertEqual(backend.components(separatedBy: ".collection(\"members\")").count - 1, 2, "members は診断と家事の参加日時の読み取りだけ")
        XCTAssertTrue(backend.contains(".collection(\"members\").addSnapshotListener"))
        XCTAssertTrue(backend.contains(".collection(\"members\").document(user.uid).getDocument(source: .server)"), "自分のメンバー文書を読むだけ（書かない）")
        XCTAssertFalse(backend.contains(".addDocument("), "文書の ID は項目の UUID（自動の ID で二重に作らない）")
        XCTAssertFalse(backend.contains("collectionGroup"), "グループをまたいで探さない")
        XCTAssertFalse(backend.contains("WriteBatch") || backend.contains(".batch()"), "まとめて送らない（既存データの一括アップロードをしない）")
        XCTAssertTrue(backend.contains("document(id.uuidString)"), "文書の ID は項目の UUID")
        for word in ["print(", "NSLog", "os_log", "Logger(", "localizedDescription"] {
            XCTAssertFalse(backend.contains(word), "ログ・エラー文を出さない：\(word)")
        }
    }

    private static func matches(of pattern: String, in text: String, options: NSRegularExpression.Options = []) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: 1), in: text).map { String(text[$0]) }
        }
    }

    /// Debug Token の実値をソースや設定に書かない（環境変数で渡す設定も使わない）
    func testNoDebugTokenInSource() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        guard let enumerator = FileManager.default.enumerator(at: root.appendingPathComponent("LifeOS"), includingPropertiesForKeys: nil) else {
            throw XCTSkip("アプリのソースを読めない環境のため、確認を省きます")
        }
        var checked = 0
        for case let url as URL in enumerator where ["swift", "plist", "entitlements", "xcconfig"].contains(url.pathExtension) {
            checked += 1
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            XCTAssertFalse(text.contains("FIRAAppCheckDebugToken"), url.lastPathComponent)
        }
        try XCTSkipIf(checked == 0, "アプリのソースを読めない環境のため、確認を省きます")

        // Scheme（GitHub に入る）の環境変数にも Debug Token を入れない
        let scheme = root.appendingPathComponent("LifeOS.xcodeproj/xcshareddata/xcschemes/LifeOS.xcscheme")
        if let text = try? String(contentsOf: scheme, encoding: .utf8) {
            XCTAssertFalse(text.contains("FIRAAppCheckDebugToken"), "Scheme に Debug Token を入れない")
        }
    }
}
