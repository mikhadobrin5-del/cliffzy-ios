import Foundation
import StoreKit

/// A VIP plan as the paywall shows it. Prices, periods and offers all come from App Store Connect,
/// so a price change or a new offer needs no app update.
struct VIPPlan: Identifiable, Hashable {
    /// First-period price for people who have not had VIP before.
    struct IntroOffer: Hashable {
        /// nil = free trial.
        let displayPrice: String?
        /// "week", "3 days", "2 weeks".
        let length: String
    }

    let id: String
    let displayPrice: String
    /// "week", "month", "year".
    let period: String
    /// Set only when this Apple Account can still use the offer.
    var intro: IntroOffer?

    var title: String {
        guard let intro else {
            switch period {
            case "week": return "Weekly"
            case "month": return "Monthly"
            case "year": return "Yearly"
            default: return "VIP"
            }
        }
        guard let price = intro.displayPrice else { return "First \(intro.length) free" }
        return "First \(intro.length) \(price)"
    }

    var subtitle: String {
        intro == nil ? "Renews every \(period)" : "For new subscribers"
    }

    var priceCaption: String {
        intro == nil ? "per \(period)" : "per \(period) after"
    }

    var buttonTitle: String {
        guard let intro else { return "Get VIP for \(displayPrice) per \(period)" }
        guard let price = intro.displayPrice else { return "Start VIP for free" }
        return "Start VIP for \(price)"
    }

    /// Price, length and renewal in one place next to the button (App Review Guideline 3.1.2).
    var terms: String {
        let renewal = "Renews automatically until you cancel in Settings."
        guard let intro else { return "\(displayPrice) per \(period). \(renewal)" }
        guard let price = intro.displayPrice else {
            return "Free for the first \(intro.length), then \(displayPrice) per \(period). \(renewal)"
        }
        return "\(price) for the first \(intro.length), then \(displayPrice) per \(period). \(renewal)"
    }
}

extension VIPPlan {
    init(product: Product, eligibleForIntro: Bool) {
        id = product.id
        displayPrice = product.displayPrice
        period = product.subscription.map { Self.unitName($0.subscriptionPeriod.unit) } ?? "period"
        // An offer billed over several periods needs its own wording; the app only uses one-period offers.
        if eligibleForIntro, let offer = product.subscription?.introductoryOffer, offer.periodCount == 1 {
            intro = IntroOffer(
                displayPrice: offer.paymentMode == .freeTrial ? nil : offer.displayPrice,
                length: Self.length(value: offer.period.value, unit: Self.unitName(offer.period.unit))
            )
        } else {
            intro = nil
        }
    }

    static func length(value: Int, unit: String) -> String {
        value == 1 ? unit : "\(value) \(unit)s"
    }

    private static func unitName(_ unit: Product.SubscriptionPeriod.Unit) -> String {
        switch unit {
        case .day: "day"
        case .week: "week"
        case .month: "month"
        case .year: "year"
        @unknown default: "period"
        }
    }

    /// Stand-in for demo screens, where there is no App Store.
    static let preview = VIPPlan(
        id: PurchaseService.weeklyID,
        displayPrice: "$9.99",
        period: "week",
        intro: IntroOffer(displayPrice: "$2.99", length: "week")
    )
}
