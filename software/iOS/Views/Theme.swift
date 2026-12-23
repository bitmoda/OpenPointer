import SwiftUI
import UIKit

enum Theme {
    /// Field that follows the system appearance, matching the lockup.
    static let background = adaptive(
        light: UIColor(red: 0.969, green: 0.973, blue: 0.984, alpha: 1),
        dark: .black
    )
    /// Idle gray shared by resting buttons, the mic, and the scrollbar thumb.
    static let surfaceRaised = adaptive(
        light: UIColor.black.withAlphaComponent(0.08),
        dark: UIColor.white.withAlphaComponent(0.14)
    )
    static let hairline = adaptive(
        light: UIColor.black.withAlphaComponent(0.12),
        dark: UIColor.white.withAlphaComponent(0.16)
    )
    static let highlight = adaptive(
        light: UIColor.black.withAlphaComponent(0.14),
        dark: UIColor.white.withAlphaComponent(0.20)
    )
    static let text = adaptive(
        light: UIColor(red: 0.067, green: 0.067, blue: 0.067, alpha: 1),
        dark: .white
    )
    static let secondary = adaptive(
        light: UIColor(red: 0.361, green: 0.396, blue: 0.439, alpha: 1),
        dark: UIColor.white.withAlphaComponent(0.55)
    )
    static let row = adaptive(
        light: UIColor.black.withAlphaComponent(0.06),
        dark: UIColor.white.withAlphaComponent(0.08)
    )
    static let wash = adaptive(
        light: UIColor.black.withAlphaComponent(0.04),
        dark: UIColor.white.withAlphaComponent(0.06)
    )
    static let meterTrack = adaptive(
        light: UIColor.black.withAlphaComponent(0.10),
        dark: UIColor.white.withAlphaComponent(0.16)
    )
    static let shadow = adaptive(
        light: UIColor.black.withAlphaComponent(0.16),
        dark: UIColor.black.withAlphaComponent(0.55)
    )
    /// Official OpenPointer blue, the same color as the connecting spinner.
    static let accent = Color(red: 0.384, green: 0.659, blue: 0.941)
    static let connected = Color(red: 0.34, green: 0.86, blue: 0.58)
    static let warning = Color(red: 1.0, green: 0.76, blue: 0.28)
    static let mic = Color(red: 1.0, green: 0.38, blue: 0.42)

    static let backgroundUI = adaptiveUI(
        light: UIColor(red: 0.969, green: 0.973, blue: 0.984, alpha: 1),
        dark: .black
    )
    static let textUI = adaptiveUI(
        light: UIColor(red: 0.067, green: 0.067, blue: 0.067, alpha: 1),
        dark: .white
    )
    static let secondaryUI = adaptiveUI(
        light: UIColor(red: 0.361, green: 0.396, blue: 0.439, alpha: 1),
        dark: UIColor.white.withAlphaComponent(0.55)
    )
    static let surfaceRaisedUI = adaptiveUI(
        light: UIColor.black.withAlphaComponent(0.08),
        dark: UIColor.white.withAlphaComponent(0.14)
    )
    static let hairlineUI = adaptiveUI(
        light: UIColor.black.withAlphaComponent(0.12),
        dark: UIColor.white.withAlphaComponent(0.16)
    )

    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: adaptiveUI(light: light, dark: dark))
    }

    private static func adaptiveUI(light: UIColor, dark: UIColor) -> UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark ? dark : light
        }
    }
}

enum ThemeFont {
    static func display(_ size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .rounded)
    }

    static func body(_ size: CGFloat) -> Font {
        .system(size: size, weight: .medium, design: .rounded)
    }
}

struct GlassBackground: View {
    var body: some View {
        Theme.background
            .ignoresSafeArea()
    }
}

extension View {
    @ViewBuilder
    func glassPlate(radius: CGFloat, interactive: Bool = false) -> some View {
        glassSurface(RoundedRectangle(cornerRadius: radius, style: .continuous), interactive: interactive)
    }

    @ViewBuilder
    func glassCapsule() -> some View {
        glassSurface(Capsule(), interactive: false)
    }

    func glassSurface<S: Shape>(_ shape: S, interactive: Bool) -> some View {
        glassFill(shape, interactive: interactive)
            .overlay(shape.stroke(Theme.highlight, lineWidth: 0.9))
            .overlay(shape.stroke(Theme.hairline, lineWidth: 0.45))
    }

    @ViewBuilder
    private func glassFill<S: Shape>(_ shape: S, interactive: Bool) -> some View {
        if #available(iOS 26, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: shape)
            } else {
                self.glassEffect(.regular, in: shape)
            }
        } else {
            self.background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Theme.wash)
                }
            }
        }
    }
}
