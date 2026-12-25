import SwiftUI

/// "For You": swipe through the series; the first episode of each plays at once and runs on into
/// the second one in the series player.
struct FeedView: View {
    @Environment(AppModel.self) private var app

    @State private var currentID: String?
    @State private var episodesFor: Series?
    /// Picked in the episode sheet; the player opens once the sheet is gone.
    @State private var picked: (series: Series, episode: Int)?
    @AppStorage("settings.autoplay") private var autoplay = true

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Theme.Colors.bgBase.ignoresSafeArea()

                switch app.catalogState {
                case .failed(let message):
                    LoadErrorView(message: message) { Task { await app.retry() } }
                case .loaded where app.allSeries.isEmpty:
                    LoadErrorView(message: "There are no series right now. Come back a little later.") { Task { await app.retry() } }
                case .loaded:
                    feed(insets: proxy.safeAreaInsets)
                default:
                    ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                header
            }
        }
        .sheet(item: $episodesFor, onDismiss: openPicked) { series in
            EpisodesSheet(series: series, current: nil) { number in
                picked = (series, number)
                episodesFor = nil
            }
        }
    }

    private func feed(insets: EdgeInsets) -> some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(app.allSeries) { series in
                    EpisodePlayerView(
                        pool: app.players,
                        episode: series.firstEpisode,
                        isActive: isActive(series),
                        backdrop: series,
                        loops: !autoplay || series.episodeCount < 2,
                        onFinished: {
                            app.episodeFinished()
                            app.open(series, episode: 2)
                        }
                    ) { info, _ in
                        FeedOverlay(
                            series: series,
                            watchTitle: app.watchTitle(for: series),
                            progress: info.progress,
                            bottomInset: insets.bottom,
                            onWatch: { app.open(series) },
                            onEpisodes: { episodesFor = series }
                        )
                    }
                    .containerRelativeFrame([.horizontal, .vertical])
                    .id(series.id)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentID)
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
        .onAppear {
            if currentID == nil { currentID = app.allSeries.first?.id }
        }
        .task(id: currentID) { await prepareNeighbours() }
    }

    private var header: some View {
        HStack {
            Text("cliffzy")
                .font(.system(.title2, weight: .black).width(.expanded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 4)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            VIPButton()
        }
        .frame(minHeight: 44)
        .padding(.leading, Theme.Spacing.margin)
        .padding(.trailing, 16)
        .background(alignment: .top) {
            Theme.Gradients.scrimTop
                .frame(height: 170)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private func isActive(_ series: Series) -> Bool {
        currentID == series.id
            && app.selectedTab == .forYou
            && episodesFor == nil
            && !app.paywallPresented
            && app.presentedSeries == nil
    }

    private func openPicked() {
        guard let picked else { return }
        self.picked = nil
        app.open(picked.series, episode: picked.episode)
    }

    /// The next two series, then episode 2 of this one, so both directions start without a wait.
    private func prepareNeighbours() async {
        guard let currentID, let index = app.allSeries.firstIndex(where: { $0.id == currentID }) else { return }
        await app.players.waitForStart(of: app.allSeries[index].firstEpisode)
        guard !Task.isCancelled else { return }
        app.players.preload(app.allSeries.dropFirst(index + 1).prefix(2).map(\.firstEpisode))
        // Only for a viewer who stays on the page, not one swiping past.
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled,
              let detailed = try? await app.detailedSeries(app.allSeries[index]),
              !Task.isCancelled,
              let second = detailed.episode(number: 2), app.access(for: second).isPlayable
        else { return }
        app.players.preload([second])
    }
}

private struct FeedOverlay: View {
    let series: Series
    let watchTitle: String
    let progress: Double
    let bottomInset: CGFloat
    let onWatch: () -> Void
    let onEpisodes: () -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.Gradients.scrimBottom
                .frame(height: bottomInset + 250)
                .allowsHitTesting(false)
            ActionRail(series: series, shareText: "Watch \"\(series.title)\" on Cliffzy", onEpisodes: onEpisodes)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.bottom, bottomInset + 190)
            VStack(alignment: .leading, spacing: 12) {
                Text(series.title)
                    .posterLettering(30, relativeTo: .title)
                    .foregroundStyle(.white)
                    .lineLimit(3)
                    .allowsHitTesting(false)
                Button(action: onWatch) {
                    Label(watchTitle, systemImage: "play.fill")
                }
                .buttonStyle(.cliffzy())
                ProgressLine(value: progress, height: 3)
            }
            .padding(.horizontal, Theme.Spacing.margin)
            .padding(.bottom, bottomInset + 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    }
}
