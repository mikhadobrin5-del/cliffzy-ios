import Foundation
import Observation
import StoreKit

/// VIP subscription through StoreKit 2. The app never opens episodes by itself: every transaction
/// goes to the server (`POST /v1/billing/apple/verify`), which checks Apple's signature and turns
/// VIP on for the account. Renewals and refunds also reach the server from Apple directly.
///
/// A transaction is finished only after the server accepted it, so a failed upload is retried
/// by StoreKit on the next launch.
@MainActor
@Observable
final class PurchaseService {
    nonisolated static let weeklyID = "com.cliffzy.vip.weekly"
    /// Offered only once it exists in App Store Connect; no app update needed to turn it on.
    nonisolated static let yearlyID = "com.cliffzy.vip.yearly"
    nonisolated static let vipProductIDs = [weeklyID, yearlyID]

    /// What the paywall offers, cheapest first; empty until the App Store answers.
    private(set) var plans: [VIPPlan]
    private(set) var products: [Product] = []
    private(set) var isPurchasing = false
    private(set) var isRestoring = false
    private(set) var storeError: String?

    @ObservationIgnored private let api: any CliffzyAPI
    @ObservationIgnored private let account: AccountStore
    /// Demo server and DEBUG builds without the App Store: "buying" is simulated.
    @ObservationIgnored let previewStore: Bool
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    init(api: any CliffzyAPI, account: AccountStore, previewStore: Bool) {
        self.api = api
        self.account = account
        self.previewStore = previewStore
        plans = previewStore ? [.preview] : []
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    func loadProducts() async {
        do {
            products = try await Product.products(for: Self.vipProductIDs).sorted { $0.price < $1.price }
            storeError = products.isEmpty && !previewStore ? "VIP isn't available in the App Store right now." : nil
            await refreshPlans()
        } catch {
            storeError = error.localizedDescription
        }
    }

    /// The intro price disappears for an Apple Account that has already used it.
    private func refreshPlans() async {
        guard !products.isEmpty else { return }
        var updated: [VIPPlan] = []
        for product in products {
            let eligible = await product.subscription?.isEligibleForIntroOffer ?? false
            updated.append(VIPPlan(product: product, eligibleForIntro: eligible))
        }
        plans = updated
    }

    /// Returns true when VIP is on after the purchase (not cancelled, not pending).
    @discardableResult
    func purchase(_ plan: VIPPlan) async throws -> Bool {
        isPurchasing = true
        defer { isPurchasing = false }

        guard let product = products.first(where: { $0.id == plan.id }) else {
            guard previewStore else { return false }
            account.apply(try await api.verifyAppleTransaction("preview"))
            return account.isVIP
        }
        let accountID = try await api.accountID()
        switch try await product.purchase(options: [.appAccountToken(accountID)]) {
        case .success(let verification):
            try await upload(verification)
            await refreshPlans()
            return account.isVIP
        case .userCancelled, .pending:
            return false
        @unknown default:
            return false
        }
    }

    /// "Restore purchases": asks the App Store for this Apple ID's subscriptions and sends them to the server.
    func restore() async throws {
        isRestoring = true
        defer { isRestoring = false }
        if !previewStore { try await AppStore.sync() }
        await syncWithServer()
    }

    /// At launch: active subscriptions go to the server (covers a missed notification or a new device),
    /// then the account's VIP status is read back.
    func syncWithServer() async {
        if !previewStore || !products.isEmpty {
            for await result in Transaction.currentEntitlements {
                guard case .verified(let transaction) = result, Self.vipProductIDs.contains(transaction.productID) else { continue }
                try? await upload(result)
            }
        }
        if let me = try? await api.me() { account.apply(me) }
    }

    private func handle(_ result: VerificationResult<Transaction>) async {
        do {
            try await upload(result)
        } catch {
            print("[Purchases] server did not accept the transaction yet: \(error)")
        }
    }

    private func upload(_ result: VerificationResult<Transaction>) async throws {
        guard case .verified(let transaction) = result else {
            print("[Purchases] unverified transaction ignored")
            return
        }
        guard Self.vipProductIDs.contains(transaction.productID) else {
            await transaction.finish()
            return
        }
        let me = try await api.verifyAppleTransaction(result.jwsRepresentation)
        account.apply(me)
        await transaction.finish()
    }
}
