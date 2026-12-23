import SwiftUI

// MARK: - Buttons

/// The one big action on a screen: white over video, gold for VIP, glass for a quiet second choice.
struct CliffzyButtonStyle: ButtonStyle {
    enum Kind {
        case primary, vip, dark, glass
    }

    var kind: Kind = .primary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: kind == .vip ? 56 : 50)
            .background(background, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.6)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary: Theme.Colors.bgBase
        case .vip: Theme.Colors.vipInk
        case .dark, .glass: .white
        }
    }

    private var background: AnyShapeStyle {
        switch kind {
        case .primary: AnyShapeStyle(Color.white)
        case .vip: AnyShapeStyle(Theme.Colors.vip)
        case .dark: AnyShapeStyle(Theme.Colors.vipInk)
        case .glass: AnyShapeStyle(.ultraThinMaterial)
        }
    }
}

extension ButtonStyle where Self == CliffzyButtonStyle {
    static func cliffzy(_ kind: CliffzyButtonStyle.Kind = .primary) -> CliffzyButtonStyle {
        CliffzyButtonStyle(kind: kind)
    }
}

/// Small capsule button ("Try again", "Browse Discover").
struct CapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.Colors.bgBase)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(.white, in: Capsule())
            .opacity(configuration.isPressed ? 0.85 : 1)
            .contentShape(Capsule())
    }
}

// MARK: - VIP

/// Gold crown in the feed header; hidden once VIP is on.
struct VIPButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if !app.account.isVIP {
            Button {
                app.paywallPresented = true
            } label: {
                Label("VIP", systemImage: "crown.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.Colors.vip)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(.ultraThinMaterial, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Get VIP")
        }
    }
}

struct GenreChip: View {
    let text: String
    var selected = false

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(selected ? Theme.Colors.bgBase : .white)
            .padding(.horizontal, 17)
            .frame(minHeight: 44)
            .background(selected ? Color.white : Theme.Colors.bgSurface, in: Capsule())
            .contentShape(Capsule())
    }
}

/// Genre filter: "All" plus the genres the catalog really has.
struct GenreChips: View {
    let genres: [String]
    @Binding var selection: String?
    var showsAll = true

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if showsAll { chip("All", value: nil) }
                ForEach(genres, id: \.self) { chip($0, value: $0) }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Theme.Spacing.margin)
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func chip(_ text: String, value: String?) -> some View {
        Button { selection = value } label: { GenreChip(text: text, selected: selection == value) }
            .accessibilityAddTraits(selection == value ? .isSelected : [])
    }
}

// MARK: - Player chrome

struct RailLabel: View {
    let systemImage: String
    let label: String
    var tint: Color = .white

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: systemImage)
                .font(.system(size: 27, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 56, height: 36)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
        .contentShape(Rectangle())
    }
}

/// Like, Save, Episodes and Share over the video, the same in the feed and in the player.
/// It sits above the line where the series burn in their subtitles.
struct ActionRail: View {
    @Environment(AppModel.self) private var app
    let series: Series
    let shareText: String
    let onEpisodes: () -> Void

    var body: some View {
        let liked = app.library.isLiked(series.id)
        let saved = app.library.isFavorite(series.id)
        VStack(spacing: 14) {
            button("heart.fill", liked ? "Liked" : "Like", tint: liked ? Theme.Colors.accent : .white) {
                app.library.toggleLike(series.id)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: liked)
            button(saved ? "bookmark.fill" : "bookmark", saved ? "Saved" : "Save") {
                app.library.toggleFavorite(series.id)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: saved)
            button("rectangle.stack", "\(series.episodeCount) eps", action: onEpisodes)
                .accessibilityLabel("Episodes")
            ShareLink(item: AppConfig.shareURL(for: series.id), message: Text(shareText)) {
                RailLabel(systemImage: "square.and.arrow.up", label: "Share")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share")
        }
        .padding(.trailing, 10)
        .background(alignment: .trailing) {
            LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .trailing, endPoint: .leading)
                .frame(width: 120)
                .padding(.vertical, -40)
                .blur(radius: 20)
                .allowsHitTesting(false)
        }
    }

    private func button(_ systemImage: String, _ label: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            RailLabel(systemImage: systemImage, label: label, tint: tint)
        }
        .buttonStyle(.plain)
    }
}

struct SectionHeader: View {
    let title: String
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title3.bold())
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let action {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text("See all")
                        Image(systemName: "chevron.right")
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.margin)
    }
}

/// Round close button for sheets.
struct SheetCloseButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Theme.Colors.bgElevated.opacity(0.9), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}

/// Thin progress bar with an accent fill.
struct ProgressLine: View {
    let value: Double
    var height: CGFloat = 4
    var track: Color = .white.opacity(0.2)

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule()
                    .fill(Theme.Colors.accent)
                    .frame(width: proxy.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct LoadErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Couldn't load", systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try again", action: retry)
                .buttonStyle(CapsuleButtonStyle())
        }
    }
}
