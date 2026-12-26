import SwiftUI

/// VIP, opened from the crown in the feed and from Profile. A locked episode shows the same offer
/// in place (`LockedEpisodeView`), without this sheet.
struct PaywallSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ViewThatFits(in: .vertical) {
            content(posters: 200, title: 54)
            // iPhone SE: everything down to the legal links still fits on one page.
            content(posters: 90, title: 42)
            ScrollView { content(posters: 90, title: 42) }
                .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(alignment: .top) {
            PosterWall(series: app.allSeries)
                .ignoresSafeArea()
        }
        .background(Theme.Colors.bgBase)
        .overlay(alignment: .topTrailing) {
            SheetCloseButton().padding(16)
        }
        .onChange(of: app.account.isVIP) {
            if app.account.isVIP { dismiss() }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationBackground(Theme.Colors.bgBase)
    }

    private func content(posters: CGFloat, title: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: posters)
            Text("Every episode, unlocked")
                .posterLettering(title, relativeTo: .largeTitle)
                .foregroundStyle(.white)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
            Text("One VIP opens every series. Cancel anytime.")
                .font(.body)
                .foregroundStyle(Theme.Colors.textSecondary)
            VIPOfferView()
        }
        .padding(.horizontal, Theme.Spacing.margin)
        .padding(.bottom, 12)
    }
}

/// The catalog's own posters, tilted and fading into the page.
private struct PosterWall: View {
    let series: [Series]

    var body: some View {
        VStack(spacing: 6) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { column in
                        tile(row * 3 + column)
                    }
                }
            }
        }
        .rotationEffect(.degrees(-7))
        .scaleEffect(1.18)
        .frame(height: 420, alignment: .top)
        .clipped()
        .overlay {
            LinearGradient(
                stops: [
                    .init(color: Theme.Colors.bgBase.opacity(0.2), location: 0),
                    .init(color: Theme.Colors.bgBase.opacity(0.75), location: 0.6),
                    .init(color: Theme.Colors.bgBase, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func tile(_ index: Int) -> some View {
        if series.isEmpty {
            Theme.Colors.bgSurface.clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            PosterArt(series: series[index % series.count])
                .aspectRatio(0.62, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
    }
}
