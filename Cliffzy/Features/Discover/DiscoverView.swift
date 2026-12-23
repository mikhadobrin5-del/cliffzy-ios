import SwiftUI

/// Search, genres and the catalog. A small catalog is one row of big posters, each series once;
/// from ten series on, the server's shelves and the full grid follow below.
struct DiscoverView: View {
    @Environment(AppModel.self) private var app

    @State private var selection: SeriesSelection?
    @State private var genre: String?
    @State private var searchText = ""
    @State private var searchPresented = false
    @State private var path: [Shelf] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if searchPresented || !searchText.isEmpty {
                    SearchResultsView(query: $searchText, genres: genres, onOpen: open)
                } else {
                    content
                }
            }
            .background(Theme.Colors.bgBase)
            .navigationTitle("Discover")
            .searchable(text: $searchText, isPresented: $searchPresented, prompt: "Search series or genres")
            .navigationDestination(for: Shelf.self) { shelf in
                ScrollView {
                    PosterGrid(series: shelf.series, onOpen: open).padding(.vertical, 8)
                }
                .background(Theme.Colors.bgBase)
                .navigationTitle(shelf.title)
                .navigationBarTitleDisplayMode(.inline)
            }
        }
        .fullScreenCover(item: $selection) { selection in
            SeriesPlayerView(series: selection.series, startEpisode: selection.episode)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch app.catalogState {
        case .failed(let message):
            LoadErrorView(message: message) { Task { await app.reloadCatalog() } }
        case .loaded:
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.section) {
                    VStack(spacing: 16) {
                        GenreChips(genres: genres, selection: $genre)
                        HeroCarousel(series: hero, onOpen: open)
                            .id(genre)
                    }
                    ContinueWatchingRow(onOpen: open)
                    if !app.isSmallCatalog { shelves }
                }
                .padding(.vertical, 8)
            }
            .refreshable { await app.reloadCatalog() }
        default:
            ScrollView {
                HeroCarousel(series: Series.placeholders, onOpen: { _ in })
                    .redacted(reason: .placeholder)
                    .padding(.top, 68)
            }
            .disabled(true)
        }
    }

    private var genres: [String] {
        if !app.genres.isEmpty { return app.genres }
        var seen: [String] = []
        for genre in app.allSeries.flatMap(\.genres) where !seen.contains(genre) {
            seen.append(genre)
        }
        return seen
    }

    /// The whole small catalog, or the first shelf of a big one; a chosen genre always shows everything in it.
    private var hero: [Series] {
        if let genre { return app.allSeries.filter { $0.genres.contains(genre) } }
        if app.isSmallCatalog { return app.allSeries }
        return Array((app.shelves.first?.series ?? app.allSeries).prefix(6))
    }

    @ViewBuilder
    private var shelves: some View {
        ForEach(app.shelves.dropFirst()) { shelf in
            VStack(alignment: .leading, spacing: Theme.Spacing.inCard) {
                SectionHeader(title: shelf.title) { path.append(shelf) }
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(shelf.series) { series in
                            Button { open(series) } label: { PosterTile(series: series).frame(width: 158) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.margin)
                }
                .scrollIndicators(.hidden)
            }
        }
        VStack(alignment: .leading, spacing: Theme.Spacing.inCard) {
            SectionHeader(title: "All series")
            PosterGrid(series: app.allSeries, onOpen: open)
        }
    }

    private func open(_ series: Series) {
        guard series.episodeCount > 0 else { return }
        selection = SeriesSelection(series: series, episode: app.resumeEpisode(for: series))
    }
}

struct SeriesSelection: Identifiable {
    let series: Series
    let episode: Int
    var showsEpisodes = false

    var id: String { "\(series.id)-\(episode)" }
}

// MARK: - Pieces

/// Big posters, one and a bit per screen.
private struct HeroCarousel: View {
    let series: [Series]
    let onOpen: (Series) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 12) {
                ForEach(series) { item in
                    Button { onOpen(item) } label: {
                        PosterTile(
                            series: item,
                            meta: ([("\(item.episodeCount) episodes")] + item.genres).joined(separator: " · "),
                            titleSize: 32,
                            aspectRatio: 0.76,
                            radius: Theme.Radius.hero
                        )
                    }
                    .buttonStyle(.plain)
                    .containerRelativeFrame(.horizontal, count: 5, span: 4, spacing: 12)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, Theme.Spacing.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
    }
}

/// Series in progress, most recent first; nothing at all for a new viewer.
private struct ContinueWatchingRow: View {
    @Environment(AppModel.self) private var app
    let onOpen: (Series) -> Void

    var body: some View {
        let recent = app.library.recentSeriesIDs.compactMap(app.series(id:))
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.inCard) {
                SectionHeader(title: "Continue watching")
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(recent) { series in
                            Button { onOpen(series) } label: { card(series) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.margin)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func card(_ series: Series) -> some View {
        let episode = app.resumeEpisode(for: series)
        return VStack(alignment: .leading, spacing: 6) {
            PosterArt(series: series)
                .frame(height: 104)
                .overlay(alignment: .bottom) {
                    ProgressLine(value: Double(episode) / Double(max(series.episodeCount, 1)))
                }
                .clipShape(RoundedRectangle(cornerRadius: 14))
            Text(series.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            Text("Episode \(episode) of \(series.episodeCount)")
                .font(.footnote)
                .foregroundStyle(Theme.Colors.textTertiary)
        }
        .frame(width: 158)
        .accessibilityElement(children: .combine)
    }
}

/// Before typing: the genres the catalog has and every series. Then matches by title, genre or description.
private struct SearchResultsView: View {
    @Environment(AppModel.self) private var app
    @Binding var query: String
    let genres: [String]
    let onOpen: (Series) -> Void

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    private var results: [Series] {
        guard !trimmed.isEmpty else { return app.allSeries }
        return app.allSeries.filter { series in
            ([series.title, series.synopsis] + series.genres).contains { $0.localizedCaseInsensitiveContains(trimmed) }
        }
    }

    var body: some View {
        ScrollView {
            if results.isEmpty {
                ContentUnavailableView.search(text: trimmed)
                    .padding(.top, 60)
            } else {
                VStack(spacing: 16) {
                    if trimmed.isEmpty {
                        GenreChips(genres: genres, selection: Binding(get: { nil }, set: { query = $0 ?? "" }), showsAll: false)
                    }
                    PosterGrid(series: results, onOpen: onOpen)
                }
                .padding(.vertical, 8)
            }
        }
        .scrollDismissesKeyboard(.immediately)
    }
}
