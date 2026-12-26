import Foundation
import Observation
import StoreKit

/// VIP subscription through StoreKit 2. The app never opens episodes by itself: every transaction
/// goes to the server (`POST /v1/billing/apple/verify`), which checks Apple's signature and turns
/// VIP on for the account. Renewals and refunds also reach the server from Apple directly.
///
/// A transaction is finished only after the server accepted it. If the server can't be reached right
/// after the payment, the app keeps sending it for a few minutes, and StoreKit brings it back on the
/// next launch.
@MainActor
@Observable
final class PurchaseService {
    nonisolated static let weeklyID = "com.cliffzy.vip.weekly"
    /// Offered only once it exists in App Store Connect; no app update needed to turn it on.
    nonisolated static let yearlyID = "com.cliffzy.vip.yearly"
    nonisolated static let vipProductIDs = [weeklyID, yearlyID]

    enum Outcome: Equatable {
        case active
        case cancelled
        /// Ask to Buy or a bank check: Apple finishes the purchase later.
        case pending
        /// Paid, but the server has not confirmed it yet; the app keeps trying.
        case confirming
    }

    enum PurchaseError: LocalizedError {
        case unavailable, unverified, rejected

        var errorDescription: String? {
            switch self {
            case .unavailable: "VIP isn't available in the App Store right now. Try again later."
            case .unverified: "The App Store couldn't confirm this purchase. Try Restore in a minute."
            case .rejected: "The payment went through, but VIP didn't turn on. Tap Restore, or write to \(AppConfig.supportEmail)."
            }
        }
    }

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
    /// Pauses between attempts to confirm a paid purchase with the server.
    @ObservationIgnored var retryDelays: [Duration] = [.seconds(3), .seconds(10), .seconds(30), .seconds(60), .seconds(120)]

    init(api: any CliffzyAPI, account: AccountStore, previewStore: Bool) {
        self.api = api
        self.account = account
        self.previewStore = previewStore
        plans = previewStore ? [.preview] : []
        if previewStore { return }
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
        // The demo store sells without Apple, also on a device where StoreKit testing left its products.
        if previewStore { return }
        do {
            products = try await Product.products(for: Self.vipProductIDs).sorted { $0.price < $1.price }
            storeError = products.isEmpty ? "VIP isn't available in the App Store right now." : nil
            await refreshPlans()
        } catch {
            storeError = error.viewerMessage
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

    func purchase(_ plan: VIPPlan) async throws -> Outcome {
        isPurchasing = true
        defer { isPurchasing = false }

        guard let product = products.first(where: { $0.id == plan.id }) else {
            guard previewStore else { throw PurchaseError.unavailable }
            account.apply(try await api.verifyAppleTransaction("preview"))
            return .active
        }
        // Asked first: without the account there is no point in taking the money.
        let accountID = try await api.accountID()
        switch try await product.purchase(options: [.appAccountToken(accountID)]) {
        case .success(let verification):
            guard case .verified = verification else { throw PurchaseError.unverified }
            return try await confirm(verification)
        case .userCancelled:
            return .cancelled
        case .pending:
            return .pending
        @unknown default:
            return .cancelled
        }
    }

    /// The money is taken: VIP has to turn on now or as soon as the server answers.
    private func confirm(_ result: VerificationResult<Transaction>) async throws -> Outcome {
        do {
            try await upload(result)
        } catch APIError.server(let status, _) where (400..<500).contains(status) {
            throw PurchaseError.rejected
        } catch {
            keepConfirming(result)
            return .confirming
        }
        await refreshPlans()
        guard account.isVIP else { throw PurchaseError.rejected }
        return .active
    }

    private func keepConfirming(_ result: VerificationResult<Transaction>) {
        Task {
            for delay in retryDelays {
                try? await Task.sleep(for: delay)
                if account.isVIP { return }
                if (try? await upload(result)) != nil { return }
            }
        }
    }

    /// "Restore purchases": asks the App Store for this Apple ID's subscriptions and sends them to the server.
    func restore() async throws {
        isRestoring = true
        defer { isRestoring = false }
        if !previewStore { try await AppStore.sync() }
        if let error = await syncWithServer(), !account.isVIP { throw error }
    }

    /// At launch: active subscriptions go to the server (covers a missed notification or a new device),
    /// then the account's VIP status is read back. Returns the error if a subscription could not be sent.
    @discardableResult
    func syncWithServer() async -> Error? {
        var failure: Error?
        if !previewStore {
            for await result in Transaction.currentEntitlements {
                guard case .verified(let transaction) = result, Self.vipProductIDs.contains(transaction.productID) else { continue }
                do { try await upload(result) } catch { failure = error }
            }
        }
        do { account.apply(try await api.me()) } catch { failure = failure ?? error }
        return failure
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
