import Foundation
import Observation

@Observable
final class PremiumViewModel {
    private let appState: AppState

    #if DEBUG
    var selectedOption: PremiumBillingOption = .monthly
    #endif

    init(appState: AppState) {
        self.appState = appState
        self.previewTheme = appState.selectedTheme
    }

    let title = "くらしOS Premium"
    let catchCopy = "プランのご案内"

    #if DEBUG
    let features = ["大切な書類（保証書の管理）", "カラーテーマ"]
    let options = PremiumBillingOption.allCases
    #endif

    // MARK: - LifeOS Themes（テーマとダークモード 2026-10-08：Premium で選んだテーマをアプリ全体に反映）

    let themeSectionTitle = "自分らしいくらしOSに"
    let themes = LifeTheme.allCases
    /// プレビューで選んでいるテーマ（最初は今のテーマ）
    var previewTheme: LifeTheme

    /// いまアプリで使っているテーマ（Free は Forest）
    var currentTheme: LifeTheme { appState.effectiveTheme }

    /// 「このテーマを使う」を押せるか（Premium で、今と違うテーマを選んでいるとき）
    var canApplyTheme: Bool { isPremium && previewTheme != currentTheme }

    var applyThemeTitle: String {
        previewTheme == currentTheme ? "\(currentTheme.name) を使用中" : "\(previewTheme.name) を使う"
    }

    var themeNote: String {
        isPremium
            ? "選んだテーマはアプリ全体の色になります（反映すると、最初の画面に戻ります）。ライト／ダークはプロフィール →「表示設定」で選べます。"
            : "各テーマの配色をプレビューできます。現在は Forest を使用しています。"
    }

    /// 選んだテーマをアプリ全体に反映する（Premium のときだけ）
    func applyTheme() {
        guard canApplyTheme else { return }
        appState.selectTheme(previewTheme)
    }

    var isPremium: Bool { appState.isPremium }

    #if DEBUG
    var ctaTitle: String {
        isPremium ? "Premium の表示を確認中" : "Premium の表示を試す"
    }

    func priceText(for option: PremiumBillingOption) -> String {
        LifeFormatters.yen(option.price)
    }

    func spokenPrice(for option: PremiumBillingOption) -> String {
        LifeFormatters.yenSpoken(option.price)
    }

    /// 開発時に Premium の画面と機能を確認するための切り替え。
    func enablePremiumPreview() {
        appState.plan = .premium
    }
    #endif
}
