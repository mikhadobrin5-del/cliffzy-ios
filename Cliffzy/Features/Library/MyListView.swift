import SwiftUI

struct MyListView: View {
    @Environment(AppModel.self) private var app

    @State private var selection: SeriesSelection?

    private var saved: [Series] {
        app.library.favoriteSeriesIDs.compactMap(app.series(id:))
    }

    private var history: [Series] {
        app.library.recentSeriesIDs.compactMap(app.series(id:))
    }

    var body: some View {
        NavigationStack {
            Group {
                if saved.isEmpty && history.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                            if !history.isEmpty { continueWatching }
                            savedGrid
                        }
                        .padding(.vertical, 8)
                    }
                    .refreshable { await app.library.refresh() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.Colors.bgBase)
            .navigationTitle("My List")
        }
        .fullScreenCover(item: $selection) { selection in
            SeriesPlayerView(series: selection.series, startEpisode: selection.episode)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Nothing here yet", systemImage: "bookmark")
        } description: {
            Text("Series you watch or save show up here.")
        } actions: {
            Button("Browse Discover") { app.selectedTab = .discover }
                .buttonStyle(CapsuleButtonStyle())
        }
    }

    private var continueWatching: some View {
        VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Continue watching")
            ForEach(history) { continueRow($0) }
        }
    }

    private func continueRow(_ series: Series) -> some View {
        let episode = app.resumeEpisode(for: series)
        return Button {
            open(series)
        } label: {
            HStack(spacing: 14) {
                PosterArt(series: series)
                    .frame(width: 62, height: 84)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.thumb))
                VStack(alignment: .leading, spacing: 5) {
                    Text(series.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("Episode \(episode) of \(series.episodeCount)")
                        .font(.footnote)
                        .foregroundStyle(Theme.Colors.textTertiary)
                    ProgressLine(value: Double(episode) / Double(max(series.episodeCount, 1)), track: Theme.Colors.bgElevated)
                        .padding(.top, 3)
                }
                Spacer(minLength: 0)
                Image(systemName: "play.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Theme.Colors.bgElevated, in: Circle())
            }
            .padding(.vertical, 8)
            .padding(.horizontal, Theme.Spacing.margin)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Continue \(series.title), episode \(episode) of \(series.episodeCount)")
        .accessibilityAddTraits(.isButton)
    }

    private var savedGrid: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.inCard) {
            SectionHeader(title: "Saved")
            if saved.isEmpty {
                Text("Tap Save on any series and it shows up here.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .padding(.horizontal, Theme.Spacing.margin)
            } else {
                PosterGrid(series: saved, meta: progressText, onOpen: open)
            }
        }
    }

    private func progressText(_ series: Series) -> String? {
        app.library.lastEpisode[series.id].map { "Episode \($0) of \(series.episodeCount)" }
    }

    private func open(_ series: Series) {
        selection = SeriesSelection(series: series, episode: app.resumeEpisode(for: series))
    }
}
