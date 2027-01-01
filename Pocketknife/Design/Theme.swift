import SwiftUI

/// Pocketknife's colors, in light and dark. Purple is the signature.
enum Theme {
    static let background = color(light: 0xF2F1F6, dark: 0x0E0C14)
    static let card = color(light: 0xFFFFFF, dark: 0x1E1B29)
    static let text = color(light: 0x17161C, dark: 0xF4F2FA)
    static let secondary = color(light: 0x5F5D69, dark: 0xABA7B8)
    /// Secondary text on glass, where the map shows through.
    static let glassSecondary = color(light: 0x4C4A55, dark: 0xC3BFD0)
    static let fill = color(light: 0x5B4BC4, dark: 0x6B5AD8)
    static let accent = color(light: 0x4A3BB0, dark: 0xB8ACFF)
    static let good = color(light: 0x1F7A45, dark: 0x2C8F55)
    static let bad = color(light: 0xB42318, dark: 0xD9483B)
    /// For text and symbols that warn. Orange on white is too pale to read.
    static let warning = color(light: 0xB45309, dark: 0xF0A04B)
    static let line = color(light: 0xE8E6EE, dark: 0x2F2B3D)
    static let chip = color(light: 0xE3E1EA, dark: 0x2A2637)
    static let glassButton = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.13) : UIColor(white: 0.09, alpha: 0.08)
    })

    private static func color(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat(hex >> 16 & 0xFF) / 255,
                green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

extension View {
    /// Real Liquid Glass on iOS 26 and later, Apple's blur before that.
    /// The whole shape takes touches, so they don't fall through to what is behind the glass.
    @ViewBuilder
    func glass(in shape: some InsettableShape, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
                .contentShape(shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.white.opacity(0.2), lineWidth: 1).allowsHitTesting(false))
                .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
                .contentShape(shape)
        }
    }

    func card(cornerRadius: CGFloat = 26) -> some View {
        background(Theme.card)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

extension View {
    /// Screens without a navigation bar lose iOS's swipe from the left edge to go back.
    /// This adds a plain one of its own, because iOS has no supported way to keep its version.
    func swipeBack(_ goBack: @escaping () -> Void) -> some View {
        overlay(alignment: .leading) {
            Color.clear
                .frame(width: 16)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 10).onEnded { drag in
                    if drag.predictedEndTranslation.width > 100, abs(drag.translation.height) < drag.translation.width { goBack() }
                })
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
    }
}

/// The wide purple button.
struct MainButtonStyle: ButtonStyle {
    var tint = Theme.fill
    var label = Color.white
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(label)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(tint, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
    }
}

/// The small button at the end of a row.
struct PillButtonStyle: ButtonStyle {
    var isProminent = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isProminent ? .white : Theme.text)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 18)
            .frame(minHeight: 40)
            .background(isProminent ? Theme.fill : Theme.chip, in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
    }
}

/// Small round button that sits on a panel or card.
struct RoundButtonStyle: ButtonStyle {
    var size: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.text)
            .frame(width: size, height: size)
            .background(Theme.glassButton, in: Circle())
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Round glass button that floats over a screen.
struct GlassRoundButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 48, height: 48)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(in: Circle(), interactive: true)
        .accessibilityLabel(label)
    }
}

struct CheckBadge: View {
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .resizable()
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, Theme.good)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
