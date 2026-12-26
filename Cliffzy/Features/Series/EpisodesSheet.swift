import SwiftUI

/// Episode picker: big cells that say what is free and what needs VIP, in tabs of 30 for long series.
/// Loads the episode list when it opens from the feed, where only the series card is known.
struct EpisodesSheet: View {
    @Environment(AppModel.self) private var app
    let series: Series
    let current: Int?
    let onSelect: (Int) -> Void

    @State private var rangeIndex = 0
    @State private var loaded: Series?

    private var shown: Series { loaded ?? series }

    private let pageSize = 30
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)

    private var ranges: [ClosedRange<Int>] {
        stride(from: 1, through: shown.episodeCount, by: pageSize).map { start in
            start...min(start + pageSize - 1, shown.episodeCount)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(shown.title)
                            .posterLettering(26, relativeTo: .title2)
                            .foregroundStyle(.white)
                            .accessibilityAddTraits(.isHeader)
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(Theme.Colors.textTertiary)
                    }
                    Spacer(minLength: 0)
                    SheetCloseButton()
                }
                if ranges.count > 1 { rangeTabs }
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(episodesInRange) { cell($0) }
                }
            }
            .padding(Theme.Spacing.margin)
        }
        .onAppear {
            if let current { rangeIndex = max(current - 1, 0) / pageSize }
        }
        .task {
            if !series.hasEpisodes { loaded = try? await app.detailedSeries(series) }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.Colors.bgSurface)
    }

    private var summary: String {
        if app.account.isVIP { return "\(shown.episodeCount) episodes, all open with VIP" }
        guard let free = shown.freeEpisodes else { return "\(shown.episodeCount) episodes" }
        return free >= shown.episodeCount ? "All \(shown.episodeCount) episodes are free" : "First \(free) free, the rest with VIP"
    }

    /// Before the list loads, plain numbered cells (free and VIP labels appear once the server answered).
    private var episodesInRange: [Episode] {
        let all = shown.hasEpisodes ? shown.episodes : (1...max(shown.episodeCount, 1)).map {
            Episode(seriesID: shown.id, number: $0, duration: 0, access: .free)
        }
        guard ranges.indices.contains(rangeIndex) else { return all }
        let range = ranges[rangeIndex]
        return all.filter { range.contains($0.number) }
    }

    private var rangeTabs: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(Array(ranges.enumerated()), id: \.offset) { index, range in
                    Button {
                        rangeIndex = index
                    } label: {
                        GenreChip(text: "\(range.lowerBound)–\(range.upperBound)", selected: index == rangeIndex)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func cell(_ episode: Episode) -> some View {
        let isCurrent = episode.number == current
        let access = app.access(for: episode)
        let gold = !access.isPlayable && !isCurrent
        let label = isCurrent ? "Playing" : !shown.hasEpisodes ? " " : access == .free ? "Free" : access == .vip ? "Open" : "VIP"
        return Button {
            onSelect(episode.number)
        } label: {
            VStack(spacing: 1) {
                Text("\(episode.number)").font(.headline).monospacedDigit()
                Text(label).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(isCurrent ? Theme.Colors.bgBase : gold ? Theme.Colors.vip : .white)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(
                isCurrent ? Color.white : gold ? Theme.Colors.vip.opacity(0.12) : Theme.Colors.bgElevated,
                in: RoundedRectangle(cornerRadius: 14)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Episode \(episode.number), \(label)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}
