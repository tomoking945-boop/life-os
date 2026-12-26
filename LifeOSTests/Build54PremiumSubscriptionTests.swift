import StoreKitTest
import XCTest
@testable import LifeOS

final class Build54PremiumSubscriptionTests: XCTestCase {
    @MainActor
    func testBothSubscriptionsUseVerifiedStoreKitAccessUntilExpiration() async throws {
        let config = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "PremiumTesting", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: config)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }

        let state = AppState()
        let store = state.premiumStore
        await store.refreshEntitlement(in: state)
        XCTAssertFalse(state.isPremium)
        await store.loadProducts()
        let monthly = try XCTUnwrap(store.products[.monthly], "Xcode did not load the monthly test product")
        XCTAssertEqual(monthly.price, 480)
        XCTAssertEqual(store.products[.annual]?.price, 5_280)

        for option in PremiumBillingOption.allCases {
            await store.purchase(option, appState: state)
            XCTAssertTrue(state.isPremium, store.message ?? option.productID)

            let restarted = AppState()
            XCTAssertFalse(restarted.isPremium)
            await restarted.premiumStore.refreshEntitlement(in: restarted)
            XCTAssertTrue(restarted.isPremium)

            try session.expireSubscription(productIdentifier: option.productID)
            for _ in 0..<40 {
                await store.refreshEntitlement(in: state)
                if !state.isPremium { break }
                try await Task.sleep(for: .milliseconds(250))
            }
            XCTAssertFalse(state.isPremium, option.productID)
            guard !state.isPremium else { return }
            session.clearTransactions()
        }
    }

    func testLegacyPreviewPlanCannotGrantPaidAccess() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let previous = LocalStorage.directoryOverride
        LocalStorage.directoryOverride = temp
        defer {
            LocalStorage.directoryOverride = previous
            try? FileManager.default.removeItem(at: temp)
        }
        let old = AppState.persistent()
        let url = temp.appendingPathComponent("app-settings.json")
        let settings = try JSONSerialization.jsonObject(with: Data(contentsOf: url))
        var legacySettings = try XCTUnwrap(settings as? [String: Any])
        legacySettings["plan"] = "premium"
        try JSONSerialization.data(withJSONObject: legacySettings).write(to: url)

        let loaded = AppState.persistent()
        XCTAssertFalse(loaded.isPremium)
        XCTAssertEqual(loaded.hasCompletedOnboarding, old.hasCompletedOnboarding)
    }
}
