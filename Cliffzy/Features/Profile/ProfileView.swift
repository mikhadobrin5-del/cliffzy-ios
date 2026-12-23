import StoreKit
import SwiftUI

/// VIP status, the one setting, and the links App Review expects. No sign-in: the account belongs
/// to the device, and VIP comes back through "Restore purchases".
struct ProfileView: View {
    @Environment(AppModel.self) private var app

    @AppStorage("settings.autoplay") private var autoplay = true
    @State private var showManage = false
    @State private var confirmDelete = false
    @State private var working = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.margin) {
                    if app.account.isVIP { activeCard } else { offerCard }
                    rows
                    Text("Cliffzy \(appVersion)")
                        .font(.footnote)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
                .padding(.horizontal, Theme.Spacing.margin)
                .padding(.vertical, 8)
            }
            .background(Theme.Colors.bgBase)
            .navigationTitle("Profile")
            .manageSubscriptionsSheet(isPresented: $showManage)
            .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete account", role: .destructive) { deleteAccount() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your watch history and My List are deleted from Cliffzy's servers. An App Store subscription is not cancelled: use Manage subscription first.")
            }
            .alert("Cliffzy", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
    }

    private var appVersion: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return "\(version) (\(build))"
    }

    // MARK: VIP

    private var offerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Watch every episode")
                .posterLettering(40, relativeTo: .largeTitle)
                .accessibilityAddTraits(.isHeader)
            Text("One VIP opens every series on Cliffzy.")
                .font(.callout.weight(.medium))
            Button("Get VIP") { app.paywallPresented = true }
                .buttonStyle(.cliffzy(.dark))
        }
        .foregroundStyle(Theme.Colors.vipInk)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.vip, in: RoundedRectangle(cornerRadius: 24))
    }

    private var activeCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("VIP is on")
                .posterLettering(40, relativeTo: .largeTitle)
                .foregroundStyle(Theme.Colors.vip)
                .accessibilityAddTraits(.isHeader)
            Text(activeText)
                .font(.callout)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.vipSurface, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Theme.Colors.vip.opacity(0.4)))
    }

    private var activeText: String {
        guard let until = app.account.vipUntil else { return "Every episode is open." }
        return "Every episode is open. This period ends \(until.formatted(.dateTime.month(.wide).day()))."
    }

    // MARK: Rows

    private var rows: some View {
        VStack(spacing: 0) {
            Toggle("Autoplay next episode", isOn: $autoplay)
                .tint(Theme.Colors.accent)
                .padding(.horizontal, 16)
                .frame(minHeight: 54)
            if app.account.isVIP {
                button("Manage subscription") { showManage = true }
            }
            button("Restore purchases") { restore() }
            link("Help and support", URL(string: "mailto:\(AppConfig.supportEmail)")!)
            link("Terms of Use", AppConfig.termsURL)
            link("Privacy Policy", AppConfig.privacyURL)
            // Account deletion inside the app (App Review Guideline 5.1.1(v)).
            button("Delete account", color: Theme.Colors.destructive) { confirmDelete = true }
        }
        .disabled(working)
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .background(Theme.Colors.bgSurface, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
    }

    private func button(_ title: String, color: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) { row(title, color: color) }
    }

    private func link(_ title: String, _ url: URL) -> some View {
        Link(destination: url) { row(title, color: .white) }
    }

    private func row(_ title: String, color: Color) -> some View {
        HStack {
            Text(title).foregroundStyle(color)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.Colors.textTertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
        .overlay(alignment: .top) {
            Theme.Colors.borderSubtle.frame(height: 1)
        }
    }

    private func restore() {
        working = true
        Task {
            message = await app.restorePurchases()
            working = false
        }
    }

    private func deleteAccount() {
        working = true
        Task {
            do {
                try await app.deleteAccount()
                message = "Your account and its data were deleted."
            } catch {
                message = error.localizedDescription
            }
            working = false
        }
    }
}
