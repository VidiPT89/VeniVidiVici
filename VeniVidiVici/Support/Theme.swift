import AppKit
import SwiftUI

extension NSColor {
    convenience init(hex: UInt32, alpha: Double = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: CGFloat(alpha)
        )
    }
}

extension Color {
    /// A colour that follows the window appearance.
    init(light: UInt32, dark: UInt32, lightAlpha: Double = 1, darkAlpha: Double = 1) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? dark : light, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}

enum Theme {
    static let background = Color(light: 0xF5F1E8, dark: 0x0D0A1C)
    static let backgroundDeep = Color(light: 0xE9E3D3, dark: 0x070512)
    static let surface = Color(light: 0xFFFFFF, dark: 0x18132E)
    static let surfaceRaised = Color(light: 0xFBF8F1, dark: 0x221B41)
    static let sidebar = Color(light: 0xEFEADD, dark: 0x120E26)
    static let text = Color(light: 0x1A1530, dark: 0xF4F1FF)
    static let muted = Color(light: 0x66607F, dark: 0xA39CC8)
    static let border = Color(light: 0x1A1530, dark: 0xFFFFFF, lightAlpha: 0.11, darkAlpha: 0.10)
    static let hairline = Color(light: 0x1A1530, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.06)
    static let accent = Color(light: 0x5B3DF5, dark: 0x8B74FF)
    static let accentDeep = Color(light: 0x3B22BE, dark: 0x5A41DB)
    static let onAccent = Color.white
    static let gold = Color(light: 0xD99400, dark: 0xFFC93D)
    static let pink = Color(light: 0xE0407B, dark: 0xFF6B9D)
    static let mint = Color(light: 0x0C9C85, dark: 0x4FE3C8)
    static let danger = Color(light: 0xD23A3A, dark: 0xFF7373)
    static let pixelShadow = Color(light: 0x1A1530, dark: 0x000000, lightAlpha: 0.85, darkAlpha: 0.7)

    static func title(_ size: CGFloat) -> Font {
        .system(size: size, weight: .heavy, design: .rounded)
    }

    static func body(_ size: CGFloat = 14, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Small capital labels with a terminal feel.
    static func label(_ size: CGFloat = 10.5) -> Font {
        .system(size: size, weight: .bold, design: .monospaced)
    }

    /// Colour of an agent, bright enough to read on both themes.
    static func agentColor(hue: Double) -> Color {
        Color(hue: hue, saturation: 0.62, brightness: 0.92)
    }
}

// MARK: - Shared building blocks

/// Chunky button that sits on a hard pixel shadow and sinks when pressed.
struct PixelButtonStyle: ButtonStyle {
    var color: Color = Theme.accent
    var foreground: Color = Theme.onAccent
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        let depth: CGFloat = compact ? 3 : 4
        let pressed = configuration.isPressed
        return configuration.label
            .font(Theme.body(compact ? 12.5 : 14, weight: .bold))
            .foregroundStyle(foreground)
            .padding(.horizontal, compact ? 12 : 18)
            .padding(.vertical, compact ? 7 : 10)
            .background(color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .offset(y: pressed ? depth : 0)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Theme.pixelShadow)
                    .offset(y: depth)
            )
            .padding(.bottom, depth)
            .animation(.spring(response: 0.18, dampingFraction: 0.6), value: pressed)
            .contentShape(Rectangle())
    }
}

/// Quiet button for secondary actions.
struct SoftButtonStyle: ButtonStyle {
    var tint: Color = Theme.text

    func makeBody(configuration: Configuration) -> some View {
        SoftButtonBody(configuration: configuration, tint: tint)
    }

    private struct SoftButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let tint: Color
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(Theme.body(12.5, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(tint.opacity(configuration.isPressed ? 0.18 : hovering ? 0.11 : 0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Theme.border)
                )
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
                .onHover { hovering = $0 }
                .contentShape(Rectangle())
        }
    }
}

/// Small rounded tag.
struct Chip: View {
    let text: String
    var symbol: String?
    var tint: Color = Theme.muted

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 9, weight: .bold))
            }
            Text(text).font(Theme.label(9.5)).textCase(.uppercase).lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.label(10.5))
            .textCase(.uppercase)
            .tracking(1.2)
            .foregroundStyle(Theme.muted)
    }
}

extension View {
    func card(cornerRadius: CGFloat = 16, raised: Bool = false) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(raised ? Theme.surfaceRaised : Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.border)
        )
    }
}
