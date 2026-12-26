import SwiftUI

/// The series' key art filling whatever frame it is given, or a dark gradient while it loads.
/// Built on `Color.clear` so a wide or tall image never pushes the layout around it.
struct PosterArt: View {
    let series: Series
    var alignment: Alignment = .center

    private static let palettes: [[Color]] = [
        [Color(hex: 0x7A1636), Color(hex: 0x1A0712)],
        [Color(hex: 0x2B3A8C), Color(hex: 0x0B0F26)],
        [Color(hex: 0x8C5A12), Color(hex: 0x1F1206)],
        [Color(hex: 0x1E6B5C), Color(hex: 0x061A16)],
        [Color(hex: 0x5B1E8C), Color(hex: 0x140726)],
        [Color(hex: 0x8C1E1E), Color(hex: 0x200606)],
    ]

    var body: some View {
        Color.clear
            .overlay(alignment: alignment) {
                if let url = series.posterURL {
                    RemoteImage(url: url) { gradient }
                } else {
                    gradient
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }

    private var gradient: some View {
        LinearGradient(
            colors: Self.palettes[abs(series.paletteIndex) % Self.palettes.count],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// AsyncImage that tries again: a poster cut off by a fast swipe or a lost connection would otherwise
/// stay a gradient until the next launch.
private struct RemoteImage<Placeholder: View>: View {
    let url: URL
    @ViewBuilder let placeholder: Placeholder

    @State private var attempt = 0

    var body: some View {
        AsyncImage(url: url) { phase in
            switch phase {
            case .success(let image):
                image.resizable().scaledToFill()
            case .failure:
                placeholder.task {
                    guard attempt < 4 else { return }
                    try? await Task.sleep(for: .seconds(1 + attempt * 3))
                    if !Task.isCancelled { attempt += 1 }
                }
            default:
                placeholder
            }
        }
        .id(attempt)
    }
}

/// Poster with its title set over the art, used on every shelf and grid.
struct PosterTile: View {
    let series: Series
    var meta: String?
    var titleSize: CGFloat = 20
    var aspectRatio: CGFloat = 0.69
    var radius: CGFloat = Theme.Radius.poster

    var body: some View {
        PosterArt(series: series)
            .aspectRatio(aspectRatio, contentMode: .fit)
            .overlay { Theme.Gradients.poster }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(series.title)
                        .posterLettering(titleSize, relativeTo: .title3)
                        .foregroundStyle(.white)
                        .lineLimit(4)
                        .minimumScaleFactor(0.7)
                    Text(meta ?? "\(series.episodeCount) episodes")
                        .font(.caption)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                }
                .multilineTextAlignment(.leading)
                .padding(titleSize > 24 ? 18 : 12)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .contentShape(RoundedRectangle(cornerRadius: radius))
            .accessibilityElement(children: .combine)
    }
}

/// Two-column grid of posters.
struct PosterGrid: View {
    let series: [Series]
    var meta: (Series) -> String? = { _ in nil }
    let onOpen: (Series) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 2)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(series) { item in
                Button { onOpen(item) } label: { PosterTile(series: item, meta: meta(item)) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Theme.Spacing.margin)
    }
}
