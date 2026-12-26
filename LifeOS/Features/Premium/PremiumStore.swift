import Foundation
import Observation
import StoreKit

@Observable
final class PremiumStore {
    private(set) var products: [PremiumBillingOption: Product] = [:]
    private(set) var hasCheckedEntitlement = false
    private(set) var isLoading = false
    private(set) var isBusy = false
    private(set) var message: String?

    @ObservationIgnored private var refreshVersion = 0

    @MainActor
    func loadProducts() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let available = try await Product.products(for: PremiumBillingOption.allCases.map(\.productID))
            guard !Task.isCancelled else { return }
            products = Dictionary(uniqueKeysWithValues: PremiumBillingOption.allCases.compactMap { option in
                guard let product = available.first(where: { option.matches($0) }) else { return nil }
                return (option, product)
            })
        } catch {
            guard !Task.isCancelled else { return }
            products = [:]
        }
    }

    @MainActor
    func purchase(_ option: PremiumBillingOption, appState: AppState) async {
        guard hasCheckedEntitlement, !isBusy, !appState.isPremium, let product = products[option] else { return }
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result, Self.isPremiumTransaction(transaction) else {
                    message = "購入を確認できませんでした。「購入を復元」をお試しください。"
                    return
                }
                await refreshEntitlement(in: appState)
                await transaction.finish()
                message = appState.isPremium ? "Premiumが有効になりました。" : "購入状況を反映できませんでした。「購入を復元」をお試しください。"
            case .pending:
                message = "購入は承認待ちです。Appleでの手続きが完了すると反映されます。"
            case .userCancelled:
                break
            @unknown default:
                message = "購入状況を確認できませんでした。"
            }
        } catch {
            message = "購入を完了できませんでした。時間をおいて再度お試しください。"
        }
    }

    @MainActor
    func restore(in appState: AppState) async {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        defer { isBusy = false }
        do {
            try await AppStore.sync()
            await refreshEntitlement(in: appState)
            message = appState.isPremium ? "Premiumの購入を復元しました。" : "このApple Accountに有効なPremiumの購入が見つかりませんでした。"
        } catch {
            message = "購入を復元できませんでした。通信状況をご確認ください。"
        }
    }

    /// StoreKitが有効とみなす購読（請求猶予期間を含む）だけを使う。
    @MainActor
    func refreshEntitlement(in appState: AppState) async {
        refreshVersion += 1
        let version = refreshVersion
        var hasPremium = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, Self.isPremiumTransaction(transaction),
               transaction.revocationDate == nil, !transaction.isUpgraded {
                hasPremium = true
                break
            }
        }
        guard !Task.isCancelled, version == refreshVersion else { return }
        appState.applyVerifiedPremium(hasPremium)
        hasCheckedEntitlement = true
    }

    @MainActor
    func observeTransactions(in appState: AppState) async {
        for await result in Transaction.updates {
            guard case .verified(let transaction) = result, Self.isPremiumTransaction(transaction) else { continue }
            await refreshEntitlement(in: appState)
            await transaction.finish()
        }
    }

    @MainActor
    func observeSubscriptionChanges(in appState: AppState) async {
        for await status in Product.SubscriptionInfo.Status.updates {
            guard case .verified(let transaction) = status.transaction, Self.isPremiumTransaction(transaction) else { continue }
            await refreshEntitlement(in: appState)
        }
    }

    private static func isPremiumTransaction(_ transaction: Transaction) -> Bool {
        transaction.productType == .autoRenewable
            && PremiumBillingOption.allCases.contains { $0.productID == transaction.productID }
    }
}

private extension PremiumBillingOption {
    func matches(_ product: Product) -> Bool {
        guard product.id == productID, product.type == .autoRenewable,
              let period = product.subscription?.subscriptionPeriod, period.value == 1 else { return false }
        return period.unit == (self == .monthly ? .month : .year)
    }
}
