import SwiftUI

/// Brand tokens. Full-bleed key art carries the color; the UI stays near-black with one pink
/// accent for progress and one gold for everything VIP.
enum Theme {
    enum Colors {
        static let bgBase = Color(hex: 0x0A0A0D)
        static let bgSurface = Color(hex: 0x17171E)
        static let bgElevated = Color(hex: 0x2B2B36)
        static let accent = Color(hex: 0xFF2D55)
        static let vip = Color(hex: 0xF0C05A)
        /// Text on gold.
        static let vipInk = Color(hex: 0x171003)
        /// Card behind gold text and borders.
        static let vipSurface = Color(hex: 0x1B1710)
        static let textSecondary = Color(hex: 0xD5D5DE)
        static let textTertiary = Color(hex: 0xA9A9B8)
        static let destructive = Color(hex: 0xFF7A90)
        static let borderSubtle = Color(hex: 0x262631)
    }

    enum Gradients {
        static let scrimTop = LinearGradient(
            stops: [
                .init(color: .black.opacity(0.75), location: 0),
                .init(color: .black.opacity(0.4), location: 0.55),
                .init(color: .clear, location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        static let scrimBottom = LinearGradient(
            stops: [
                .init(color: Colors.bgBase.opacity(0), location: 0),
                .init(color: Colors.bgBase.opacity(0.82), location: 0.55),
                .init(color: Colors.bgBase.opacity(0.96), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        /// Bottom of a poster card, behind its title.
        static let poster = LinearGradient(
            colors: [Colors.bgBase.opacity(0), Colors.bgBase.opacity(0.92)],
            startPoint: UnitPoint(x: 0.5, y: 0.4),
            endPoint: .bottom
        )
    }

    enum Spacing {
        static let margin: CGFloat = 20
        static let section: CGFloat = 28
        static let inCard: CGFloat = 12
    }

    enum Radius {
        static let thumb: CGFloat = 10
        static let poster: CGFloat = 16
        static let hero: CGFloat = 22
        static let card: CGFloat = 20
    }
}

/// Movie-poster lettering: heavy condensed capitals that still follow Dynamic Type.
private struct PosterLettering: ViewModifier {
    @ScaledMetric private var size: CGFloat

    init(size: CGFloat, relativeTo style: Font.TextStyle) {
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
    }

    func body(content: Content) -> some View {
        content
            .font(.system(size: size, weight: .heavy).width(.condensed).leading(.tight))
            .textCase(.uppercase)
    }
}

extension View {
    func posterLettering(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> some View {
        modifier(PosterLettering(size: size, relativeTo: style))
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

extension TimeInterval {
    /// 75 → "1:15"
    var clockFormatted: String {
        guard isFinite, self >= 0 else { return "0:00" }
        let total = Int(self)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
