import AppKit
import SwiftUI

enum Theme {
    static let canvas = adaptive(0xF2F1F6, 0x1F2230)
    static let sidebar = adaptive(0xF8F7FB, 0x252837)
    static let card = adaptive(0xFFFFFF, 0x2D3142)
    static let line = adaptive(0xE2DFE9, 0x44485B)
    static let ink = adaptive(0x2D3142, 0xF2F1F6)
    static let muted = adaptive(0x585967, 0xC6C8D8)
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
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(Theme.accentInk)
            .frame(width: size, height: size)
            .background(Theme.accentWash, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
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
    var prominent = true
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    func makeBody(configuration: Configuration) -> some View {
        let small = controlSize == .small
        let shape = RoundedRectangle(cornerRadius: small ? 8 : 10, style: .continuous)
        configuration.label
            .font(.system(size: small ? 12 : 13, weight: .semibold))
            .foregroundStyle(prominent ? Theme.onAccent : Theme.ink)
            .padding(.vertical, small ? 4 : 5.5)
            .padding(.horizontal, small ? 9 : 12)
            .background(prominent ? Theme.accent : Theme.card, in: shape)
            .overlay { shape.strokeBorder(prominent ? Color.clear : Theme.line, lineWidth: 1).allowsHitTesting(false) }
            .opacity(!isEnabled ? 0.46 : (configuration.isPressed ? 0.8 : 1))
            .contentShape(shape)
    }
}

struct PlannerSegments<Option: Hashable>: View {
    let label: String
    let options: [Option]
    @Binding var selection: Option
    let title: (Option) -> String
    var minHeight: CGFloat = 26

    init(_ label: String, options: [Option], selection: Binding<Option>, title: @escaping (Option) -> String, minHeight: CGFloat = 26) {
        self.label = label
        self.options = options
        self._selection = selection
        self.title = title
        self.minHeight = minHeight
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button { selection = option } label: {
                    Text(title(option))
                        .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: minHeight)
                        .foregroundStyle(selected ? Theme.accentInk : Theme.muted)
                        .background(selected ? Theme.accentWash : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.neutralWash, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line, lineWidth: 1).allowsHitTesting(false) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

extension View {
    func plannerSurface(_ radius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(Theme.card, in: shape)
            .overlay(shape.strokeBorder(Theme.line, lineWidth: 1).allowsHitTesting(false))
    }

    func plannerButton(prominent: Bool = false) -> some View {
        buttonStyle(BrandButtonStyle(prominent: prominent))
    }
}
