import AppKit
import SwiftUI

enum Theme {
    static let canvas = adaptive(0xF2F1F6, 0x1F2230)
    static let sidebar = adaptive(0xF9F8FB, 0x262939)
    static let card = adaptive(0xFFFFFF, 0x2D3142)
    static let line = adaptive(0xE2DFE9, 0x44485B)
    static let ink = adaptive(0x2D3142, 0xF2F1F6)
    static let muted = adaptive(0x585967, 0xCECAD9)
    static let accent = fixed(0xEF8354)
    static let onAccent = fixed(0x2D3142)
    static let accentInk = adaptive(0x864128, 0xFFB496)
    static let accentWash = adaptive(0xFCE6DD, 0x503A3B)
    static let neutralWash = adaptive(0xECE9F2, 0x3B4055)

    private static func fixed(_ hex: Int) -> Color { Color(nsColor: rgb(hex)) }

    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return rgb(isDark ? dark : light)
        })
    }

    private static func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: Double((hex >> 16) & 255) / 255,
                green: Double((hex >> 8) & 255) / 255,
                blue: Double(hex & 255) / 255, alpha: 1)
    }
}

struct PlannerIcon: View {
    let symbol: String
    let size: CGFloat

    init(_ symbol: String, size: CGFloat = 34) {
        self.symbol = symbol
        self.size = size
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(Theme.accentInk)
            .frame(width: size, height: size)
            .background(Theme.accentWash, in: RoundedRectangle(cornerRadius: size * 0.32, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct PlannerSectionTitle: View {
    private let title: String
    private let icon: String
    private let subtitle: String?

    init(_ title: String, icon: String, subtitle: String? = nil) {
        self.title = title
        self.icon = icon
        self.subtitle = subtitle
    }

    var body: some View {
        HStack(spacing: 12) {
            PlannerIcon(icon, size: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).font(.callout).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct BrandButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.onAccent)
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.78 : 1),
                        in: RoundedRectangle(cornerRadius: 9))
            .opacity(isEnabled ? 1 : 0.46)
    }
}

extension View {
    func plannerSurface(_ radius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Theme.card, in: shape)
            .overlay(shape.strokeBorder(Theme.line, lineWidth: 1).allowsHitTesting(false))
    }

    @ViewBuilder
    func plannerButton(prominent: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
                    .tint(Theme.accent)
                    .foregroundStyle(Theme.onAccent)
            } else {
                buttonStyle(.glass)
            }
        } else if prominent {
            buttonStyle(BrandButtonStyle())
        } else {
            buttonStyle(.bordered)
        }
    }
}
