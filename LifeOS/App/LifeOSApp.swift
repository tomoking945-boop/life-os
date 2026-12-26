import SwiftUI

@main
struct LifeOSApp: App {
    /// 共有の通知（2026-10-28 Build 8）：APNs のトークンの受け取りと、通知をタップしたとき（AppDelegate.swift）
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // 端末内に保存したデータを読み込んで始める。
    // はじめての設定（2026-10-09）：先に AppState を読み込み、初回設定が終わっていない（新しく使い始める）人は、
    // 保存データが無ければ空のデータから始める（見本の Mock データは入れない）。以前から使っている人は保存データをそのまま読む。
    @Environment(\.scenePhase) private var scenePhase
    @State private var appState: AppState
    @State private var store: LifeStore
    /// 招待リンクの受け取り（2026-10-21）。招待はメモリの中だけで持ち、保存しない
    @State private var inviteLinks = InviteLinkCoordinator()

    init() {
        // パートナー共有の土台（2026-10-19）：Firebase を安全に設定する。
        // 設定ファイルが無い・使えないときは設定しない（アプリはこれまでどおり起動し、共有用のサインインだけ「使えません」と表示）
        // 2026-10-20：App Check の仕組みは、この中で Firebase の設定より前に設定する（FirebaseBootstrap.swift）
        #if canImport(FirebaseCore) && canImport(FirebaseAppCheck)
        FirebaseBootstrap.configureIfPossible()
        #endif
        let state = AppState.persistent()
        _appState = State(initialValue: state)
        let lifeStore = LifeStore.persistent(startEmptyIfNoSavedData: !state.hasCompletedOnboarding)
        _store = State(initialValue: lifeStore)
        // 端末の中の Firestore に残った送信待ちの山（Build 8〜9 の通知の登録のくり返し）を1回だけ片付ける（2026-10-31 Build 10）。
        // 片付けが終わるまで、共有項目・通知の端末の文書は Firestore を使わない。まだ届いていない共有の新規作成は「自分だけ」に残す
        #if canImport(FirebaseCore) && canImport(FirebaseAppCheck) && canImport(FirebaseFirestore)
        if FirebaseBootstrap.result == .configured {
            FirestoreLocalCacheRepair.start(steps: LiveFirestoreCacheRepairSteps()) { unsent in
                _ = lifeStore.recoverUnsentHouseholdItems(unsent)
            }
        }
        #endif
        LifeAppearance.configure()
        // 保証書管理（2026-10-13）：前回の書き出しで残った一時ファイルを消す
        WarrantyExporter.clearTemporaryFiles()
    }

    var body: some Scene {
        WindowGroup {
            LifeThemedRoot()
                .environment(appState)
                .environment(store)
                .environment(inviteLinks)
                .task {
                    await appState.premiumStore.observeTransactions(in: appState)
                }
                .task {
                    await appState.premiumStore.observeSubscriptionChanges(in: appState)
                }
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    await appState.premiumStore.refreshEntitlement(in: appState)
                }
        }
    }
}

/// テーマとダークモード（2026-10-08）：アプリの一番外側でテーマとライト／ダークを反映する。
/// - ライト／ダーク：表示設定の選択（端末に合わせる／ライト／ダーク）
/// - テーマ：Premium で選んだテーマ（Free は Forest）。変わったときは画面を描き直して新しい色にする
///   （色はその場で決まるしくみのため、描き直しで全画面が新しいテーマになる。開いていた画面は最初の画面に戻る）
struct LifeThemedRoot: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppState.self) private var appState
    @Environment(LifeStore.self) private var store
    @Environment(InviteLinkCoordinator.self) private var inviteLinks

    var body: some View {
        let theme = apply(appState.effectiveTheme)
        Group {
            // はじめての設定（2026-10-09）：終わるまでは MainTabView を作らない（一瞬でも表示しない）
            if appState.hasCompletedOnboarding {
                MainTabView()
            } else {
                OnboardingView(appState: appState, store: store)
            }
        }
        .id(theme)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .onChange(of: appState.hasCompletedOnboarding, initial: true) { publishTodayWidget() }
        .onChange(of: store.items) { publishTodayWidget() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { publishTodayWidget() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            publishTodayWidget()
        }
        // 招待リンク（Universal Links。2026-10-21）：アプリが終了・バックグラウンド・起動中のどれでも、ここに届く。
        // 同じリンクが両方から届いても、確認画面は1つだけ（InviteLinkCoordinator が重複を見分ける）
        .onOpenURL { url in
            if appState.openTodayFromWidget(url) { return }
            _ = inviteLinks.receive(url, allowsNotice: appState.hasCompletedOnboarding)
        }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            guard let url = activity.webpageURL else { return }
            _ = inviteLinks.receive(url, allowsNotice: appState.hasCompletedOnboarding)
        }
        // はじめての設定が終わってから出す。「なんでも追加」を開いているときは、閉じてから出す
        .sheet(isPresented: Binding(
            get: { inviteLinks.isPresented && appState.hasCompletedOnboarding && !appState.isQuickAddPresented },
            set: { isPresented in if !isPresented { inviteLinks.close() } }
        )) {
            InviteLinkSheet(coordinator: inviteLinks, auth: AuthService.live, household: HouseholdService.live)
        }
        .alert("この招待リンクは使用できません", isPresented: Binding(
            get: { inviteLinks.isShowingInvalidNotice },
            set: { isPresented in if !isPresented { inviteLinks.dismissInvalidNotice() } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("リンクが正しくありません。招待した人に、もう一度送ってもらってください。")
        }
    }

    private func publishTodayWidget() {
        store.publishTodayWidget(isOnboarded: appState.hasCompletedOnboarding)
    }

    /// 色が参照するテーマを切り替える（描き直す前に反映する）
    private func apply(_ theme: LifeTheme) -> LifeTheme {
        if LifeThemeRuntime.theme != theme {
            LifeThemeRuntime.theme = theme
        }
        return theme
    }
}
