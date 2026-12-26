import StoreKit
import SwiftUI

/// Plans, the buy button, renewal terms and the legal links: one block shared by the VIP sheet and
/// the page of a locked episode, so buying is always one tap away. When the server confirms VIP,
/// the screen around it reacts to `account.isVIP`.
struct VIPOfferView: View {
    @Environment(AppModel.self) private var app

    @State private var selectedID: String?
    @State private var alert: String?

    private var selected: VIPPlan? {
        app.purchases.plans.first { $0.id == selectedID } ?? app.purchases.plans.first
    }

    var body: some View {
        VStack(spacing: 14) {
            if let selected {
                ForEach(app.purchases.plans) { plan in
                    planCard(plan, isSelected: plan.id == selected.id)
                }
                Button {
                    buy(selected)
                } label: {
                    if app.purchases.isPurchasing {
                        ProgressView().tint(Theme.Colors.vipInk)
                    } else {
                        Text(selected.buttonTitle)
                    }
                }
                .buttonStyle(.cliffzy(.vip))
                .disabled(app.purchases.isPurchasing)
                Text(selected.terms)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                unavailable
            }
            links
        }
        .task {
            if app.purchases.plans.isEmpty { await app.purchases.loadProducts() }
        }
        .alert("VIP", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alert ?? "")
        }
    }

    private func planCard(_ plan: VIPPlan, isSelected: Bool) -> some View {
        Button {
            selectedID = plan.id
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(plan.title).font(.headline)
                    Text(plan.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(plan.displayPrice).font(.title3.bold()).monospacedDigit()
                    Text(plan.priceCaption)
                        .font(.subheadline)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(Theme.Colors.vipSurface.opacity(0.9), in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.card)
                    .strokeBorder(isSelected ? Theme.Colors.vip : Theme.Colors.vip.opacity(0.25), lineWidth: 2)
            }
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var unavailable: some View {
        VStack(spacing: 12) {
            Text(app.purchases.storeError ?? "Loading VIP from the App Store…")
                .font(.subheadline)
                .foregroundStyle(Theme.Colors.textSecondary)
                .multilineTextAlignment(.center)
            if app.purchases.storeError != nil {
                Button("Try again") { Task { await app.purchases.loadProducts() } }
                    .buttonStyle(CapsuleButtonStyle())
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var links: some View {
        HStack(spacing: 22) {
            Button("Restore") { restore() }
                .disabled(app.purchases.isRestoring)
            Link("Terms of Use", destination: AppConfig.termsURL)
            Link("Privacy Policy", destination: AppConfig.privacyURL)
        }
        .buttonStyle(.plain)
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.Colors.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(minHeight: 32)
    }

    private func buy(_ plan: VIPPlan) {
        Task {
            do {
                switch try await app.purchases.purchase(plan) {
                case .active, .cancelled: break
                case .pending: alert = "Your purchase is waiting for approval. VIP turns on as soon as it's approved."
                case .confirming: alert = "Payment received. VIP turns on in a minute or two, no need to pay again."
                }
            } catch {
                alert = error.viewerMessage
            }
        }
    }

    private func restore() {
        Task { alert = await app.restorePurchases() }
    }
}
