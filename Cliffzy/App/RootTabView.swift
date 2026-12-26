import StoreKit
import SwiftUI

struct RootTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.requestReview) private var requestReview

    var body: some View {
        @Bindable var app = app

        TabView(selection: $app.selectedTab) {
            FeedView()
                .solidTabBarBeforeLiquidGlass()
                .tag(AppTab.forYou)
                .tabItem { Label("For You", systemImage: "play.rectangle.fill") }
            DiscoverView()
                .solidTabBarBeforeLiquidGlass()
                .tag(AppTab.discover)
                .tabItem { Label("Discover", systemImage: "square.grid.2x2.fill") }
            MyListView()
                .solidTabBarBeforeLiquidGlass()
                .tag(AppTab.myList)
                .tabItem { Label("My List", systemImage: "bookmark.fill") }
            ProfileView()
                .solidTabBarBeforeLiquidGlass()
                .tag(AppTab.profile)
                .tabItem { Label("Profile", systemImage: "person.fill") }
        }
        .tint(.white)
        .sheet(isPresented: $app.paywallPresented) { PaywallSheet() }
        .fullScreenCover(item: $app.presentedSeries) { selection in
            SeriesPlayerView(series: selection.series, startEpisode: selection.episode, showsEpisodesOnAppear: selection.showsEpisodes)
        }
        .onChange(of: app.selectedTab) {
            if app.selectedTab != .forYou { app.players.pauseAll() }
        }
        .onChange(of: app.account.isVIP) { app.vipDidChange() }
        .onChange(of: app.ratingMoment) { requestReview() }
    }
}

private extension View {
    /// iOS 26 floats a glass tab bar over the video by itself. Earlier versions would leave the bar
    /// see-through over a paging feed, so it gets the system material.
    @ViewBuilder
    func solidTabBarBeforeLiquidGlass() -> some View {
        if #available(iOS 26.0, *) {
            self
        } else {
            toolbarBackground(.visible, for: .tabBar)
        }
    }
}
