import SwiftUI

/// 下部5タブ＋全画面共通の「なんでも追加」
struct MainTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(LifeStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    /// Firebase の「わが家」（招待・参加・設定はすべてここ。2026-10-28）
    private let household = HouseholdService.live
    /// わが家で共有する ToDo・買い物（2026-10-28 Build 7）
    private let sharedItems = SharedItemsService.live
    /// わが家で共有する家計簿の支出（2026-11-01 Build 13）
    private let sharedExpenses = SharedExpensesService.live
    /// サインインの状態（サインイン・サインアウト・アカウント削除で、わが家を読み直す）
    private let auth = AuthService.live
    /// 共有の通知（2026-10-28 Build 8）：端末の登録と、通知をタップしたときの行き先
    private let push = SharedPushService.live
    private let pushRouter = SharedPushRouter.shared

    /// 通知を予約し直すきっかけ（予定・タスク・保証書・プラン・通知設定が変わったとき）。
    /// Build 14：わが家で共有している予定（届いた・消えた）も含める。同じ内容なら変わらない（予約し直しのループを作らない）
    private struct NotificationSyncKey: Equatable {
        let items: [LifeItem]
        let warranties: [WarrantyDocument]
        let isPremium: Bool
        let settings: NotificationSettings
    }

    private var notificationSyncKey: NotificationSyncKey {
        NotificationSyncKey(
            items: store.notificationItems,
            warranties: store.warranties,
            isPremium: appState.isPremium,
            settings: appState.notificationSettings
        )
    }

    var body: some View {
        @Bindable var appState = appState

        TabView(selection: $appState.selectedTab) {
            NavigationStack {
                TodayView(store: store, appState: appState)
            }
            .tabItem { Label(AppTab.today.title, systemImage: AppTab.today.systemImage) }
            .tag(AppTab.today)

            NavigationStack {
                CalendarView(store: store, appState: appState)
            }
            .tabItem { Label(AppTab.calendar.title, systemImage: AppTab.calendar.systemImage) }
            .tag(AppTab.calendar)

            NavigationStack {
                TasksView(store: store, appState: appState)
            }
            .tabItem { Label(AppTab.tasks.title, systemImage: AppTab.tasks.systemImage) }
            .tag(AppTab.tasks)

            NavigationStack {
                ListsView(store: store)
            }
            .tabItem { Label(AppTab.lists.title, systemImage: AppTab.lists.systemImage) }
            .tag(AppTab.lists)

            NavigationStack {
                MoneyView(store: store, appState: appState)
            }
            .tabItem { Label(AppTab.money.title, systemImage: AppTab.money.systemImage) }
            .tag(AppTab.money)
        }
        .tint(LifeColors.primary)
        // Free/Premium と通知設定は画面のスイッチで直接変わるため、変わったときに保存する
        .onChange(of: appState.plan) { appState.save() }
        .onChange(of: appState.notificationSettings) { appState.save() }
        .onChange(of: appState.usageStyle) { appState.save() }
        // Build 22：別のタブへ移ったら、入力中のキーボードを閉じる（入力した文字はそのまま）
        .onChange(of: appState.selectedTab) { LifeKeyboard.dismiss() }
        // Firebase の「わが家」（2026-10-28）：人数は「今日」の招待のカードに、groupID と種類は共有 ToDo・買い物の見張りに使う。
        // 退出・削除・サインアウトでわが家が無くなったら、共有項目の表示だけを消す（端末の個人データは消さない）
        .onAppear {
            sharedItems.attach(store)
            sharedExpenses.attach(store)
        }
        .onChange(of: household.state) { applyHousehold() }
        // 共有の保存がうまくいかなかったとき：「共有できなかったため、自分だけに保存しました」などを上に出す（2026-10-28 Build 9）
        .overlay(alignment: .top) {
            if let notice = sharedItems.notice {
                SharedSyncNoticeBanner(message: notice) { sharedItems.dismissNotice() }
                    .padding(.top, LifeSpacing.xs)
                    .transition(.opacity)
            } else if let notice = sharedExpenses.notice {
                // 共有の支出（Build 13）：「共有できなかったため、自分だけに保存しました（理由）」など
                SharedSyncNoticeBanner(message: notice) { sharedExpenses.dismissNotice() }
                    .padding(.top, LifeSpacing.xs)
                    .transition(.opacity)
            }
        }
        // 共有の通知をタップしたら、対象の画面を開く。項目は変えない
        .onAppear { openPendingPushRoute() }
        .onChange(of: pushRouter.pending) { openPendingPushRoute() }
        .task(id: auth.account != nil) {
            await household.refresh()
            applyHousehold()
        }
        // 起動時・予定やタスクや保証書の変更時・プランや通知設定の変更時に、通知を予約し直す（2026-10-13・10-17）
        .task(id: notificationSyncKey) {
            await LifeNotificationService.shared.resync(store: store, appState: appState)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await LifeNotificationService.shared.resync(store: store, appState: appState) }
        }
        .onChange(of: scenePhase) { _, phase in
            // アプリに戻ったとき、わが家の設定（パートナーが変えた共有する種類など）を読み直す
            guard phase == .active, auth.account != nil else { return }
            Task { await household.refresh() }
        }
        .sheet(isPresented: $appState.isQuickAddPresented) {
            QuickAddSheet(store: store)
                .presentationDetents([.medium, .large])
                .lifeSheetPresentation()
        }
    }
}

extension MainTabView {
    /// わが家の情報を、招待のカードと共有項目の見張りへ伝える
    private func applyHousehold() {
        // 予定を「わが家で共有」にできない理由の表示に使う（Build 14。見張りには使わない）
        sharedItems.updateSignIn(auth.account != nil)
        switch household.state {
        case .loaded(let summary):
            appState.householdMemberCount = summary.members.count
            sharedItems.apply(household: summary)
            sharedExpenses.apply(household: summary, isSignedIn: auth.account != nil)
            updatePushContext(isJoined: summary.groupID != nil)
        case .none, .signedOut, .unavailable:
            appState.householdMemberCount = nil
            sharedItems.apply(household: nil)
            sharedExpenses.apply(household: nil, isSignedIn: auth.account != nil)
            updatePushContext(isJoined: false)
        case .idle, .loading, .failed:
            // 読み込み中・通信できないときは、いまの表示のまま（勝手に消さない）
            break
        }
    }

    /// 共有の通知：サインインしていて、わが家に参加しているときだけ端末を登録する（抜けたら消す）
    private func updatePushContext(isJoined: Bool) {
        let isSignedIn = auth.account != nil
        Task { await push.updateContext(isSignedIn: isSignedIn, isJoined: isJoined) }
    }

    /// 通知をタップしたときの行き先を開く（項目が消えていても、画面を開くだけ）
    private func openPendingPushRoute() {
        guard let route = pushRouter.takePending() else { return }
        switch route {
        case .tasks(let segment):
            appState.pendingTasksSegment = segment
            appState.selectedTab = .tasks
        case .calendar:
            if appState.scope == .mine { appState.scope = .all }
            appState.selectedTab = .calendar
        }
    }
}

#Preview {
    MainTabView()
        .environment(AppState())
        .environment(LifeStore())
}
