import AppKit
import SwiftUI

/// TickBar's palette, type and shapes. Every color, font and radius in the views comes from here.
enum Theme {
    // Ink is semantic so it stays legible on frosted glass in light and dark mode.
    static let ink = Color.primary
    static let inkSoft = Color.secondary
    static let rule = Color.primary.opacity(0.1)
    static let card = Color.primary.opacity(0.05)
    static let cardHover = Color.primary.opacity(0.09)

    /// The one accent: deep ultramarine, used as a fill under white content.
    static let accent = dynamic(light: 0x2B3590, dark: 0x3845B8)
    static let overdue = dynamic(light: 0xC8384F, dark: 0xF0687E)
    static let done = dynamic(light: 0x2F8A66, dark: 0x5CC49A)
    static let amber = dynamic(light: 0xC67A12, dark: 0xF0A846)
    /// Low priority as a stroke: ultramarine, lifted to a clear blue on dark glass for contrast.
    static let lowPriority = dynamic(light: 0x2B3590, dark: 0x5B8DEF)

    // Shapes: one radius scale.
    static let panelInset: CGFloat = 10
    static let panelRadius: CGFloat = 18
    static let cardRadius: CGFloat = 12
    static let controlRadius: CGFloat = 9

    /// Display: SF Pro Expanded, used for the page title and the timer only.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight).width(.expanded)
    }
    /// Utility: SF Mono for dates, counts and labels.
    static func mono(_ size: CGFloat = 10.5, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    static let body = Font.system(size: 13)

    static func priority(_ p: Int?) -> Color {
        switch p ?? 0 {
        case 5: overdue
        case 3: amber
        case 1: lowPriority
        default: inkSoft
        }
    }

    private static func dynamic(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

/// Small caps label in the utility face, e.g. "OVERDUE".
struct Eyebrow: View {
    let text: String
    var color: Color = Theme.inkSoft
    var body: some View {
        Text(text.uppercased()).font(Theme.mono(10, .semibold)).tracking(1.2).foregroundStyle(color)
    }
}

/// The one card style: a rounded tint that lifts a point on hover.
struct CardBackground: ViewModifier {
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .background(hovering ? Theme.cardHover : Theme.card,
                        in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .offset(y: hovering && !reduceMotion ? -1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: hovering)
            .onHover { hovering = $0 }
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}

/// Buttons that dip slightly when pressed.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// The one filled button: ultramarine capsule, white label.
struct AccentButtonStyle: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11.5 : 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 10 : 16)
            .padding(.vertical, compact ? 4 : 8)
            .background(Theme.accent.opacity(isEnabled ? 1 : 0.4), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}
