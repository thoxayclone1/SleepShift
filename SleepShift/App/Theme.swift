import SwiftUI
import UIKit

struct AppPalette: Equatable, Sendable {
    let style: NightPaletteStyle
    let bgPrimary: Color
    let bgSecondary: Color
    let bgElevated: Color
    let cardStroke: Color

    let sleepPrimary: Color
    let sleepSecondary: Color
    let wakePrimary: Color
    let wakeSecondary: Color
    let napAccent: Color
    let healthy: Color
    let warning: Color
    let gentleAlert: Color

    let textPrimary: Color
    let textSecondary: Color
    let textMuted: Color
    let wakeButtonText: Color

    var sleepGradient: LinearGradient {
        LinearGradient(
            colors: [sleepPrimary, sleepSecondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var wakeGradient: LinearGradient {
        LinearGradient(
            colors: [wakePrimary, wakeSecondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    var backgroundGradient: LinearGradient {
        switch style {
        case .midnightIndigo:
            return LinearGradient(
                colors: [
                    Color(red: 0.031, green: 0.043, blue: 0.082),
                    Color(red: 0.052, green: 0.064, blue: 0.118),
                    Color(red: 0.028, green: 0.036, blue: 0.070)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        case .warmEmber:
            return LinearGradient(
                colors: [
                    Color(red: 0.042, green: 0.028, blue: 0.024),
                    Color(red: 0.068, green: 0.044, blue: 0.034),
                    Color(red: 0.036, green: 0.024, blue: 0.020)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    static let midnightIndigo = AppPalette(
        style: .midnightIndigo,
        bgPrimary: Color(red: 0.035, green: 0.047, blue: 0.086),
        bgSecondary: Color(red: 0.067, green: 0.086, blue: 0.145),
        bgElevated: Color(red: 0.104, green: 0.130, blue: 0.208),
        cardStroke: Color.white.opacity(0.08),
        sleepPrimary: Color(red: 0.494, green: 0.549, blue: 0.965),
        sleepSecondary: Color(red: 0.635, green: 0.535, blue: 0.955),
        wakePrimary: Color(red: 0.945, green: 0.690, blue: 0.275),
        wakeSecondary: Color(red: 0.945, green: 0.545, blue: 0.365),
        napAccent: Color(red: 0.310, green: 0.725, blue: 0.925),
        healthy: Color(red: 0.271, green: 0.769, blue: 0.588),
        warning: Color(red: 0.937, green: 0.725, blue: 0.255),
        gentleAlert: Color(red: 0.875, green: 0.478, blue: 0.545),
        textPrimary: Color(red: 0.933, green: 0.949, blue: 0.980),
        textSecondary: Color(red: 0.635, green: 0.686, blue: 0.796),
        textMuted: Color(red: 0.447, green: 0.502, blue: 0.616),
        wakeButtonText: Color(red: 0.12, green: 0.08, blue: 0.02)
    )

    static let warmEmber = AppPalette(
        style: .warmEmber,
        bgPrimary: Color(red: 0.043, green: 0.029, blue: 0.024),
        bgSecondary: Color(red: 0.086, green: 0.059, blue: 0.047),
        bgElevated: Color(red: 0.133, green: 0.092, blue: 0.075),
        cardStroke: Color(red: 1.0, green: 0.82, blue: 0.68).opacity(0.09),
        sleepPrimary: Color(red: 0.851, green: 0.467, blue: 0.271),
        sleepSecondary: Color(red: 0.710, green: 0.345, blue: 0.263),
        wakePrimary: Color(red: 0.910, green: 0.660, blue: 0.290),
        wakeSecondary: Color(red: 0.835, green: 0.502, blue: 0.243),
        napAccent: Color(red: 0.770, green: 0.555, blue: 0.365),
        healthy: Color(red: 0.515, green: 0.675, blue: 0.475),
        warning: Color(red: 0.865, green: 0.625, blue: 0.282),
        gentleAlert: Color(red: 0.792, green: 0.412, blue: 0.361),
        textPrimary: Color(red: 0.955, green: 0.905, blue: 0.855),
        textSecondary: Color(red: 0.718, green: 0.625, blue: 0.555),
        textMuted: Color(red: 0.498, green: 0.415, blue: 0.355),
        wakeButtonText: Color(red: 0.11, green: 0.06, blue: 0.02)
    )

    static func forStyle(_ style: NightPaletteStyle) -> AppPalette {
        switch style {
        case .midnightIndigo: return .midnightIndigo
        case .warmEmber: return .warmEmber
        }
    }
}

private struct SleepPaletteKey: EnvironmentKey {
    static let defaultValue: AppPalette = .midnightIndigo
}

extension EnvironmentValues {
    var sleepPalette: AppPalette {
        get { self[SleepPaletteKey.self] }
        set { self[SleepPaletteKey.self] = newValue }
    }
}

struct NightCardModifier: ViewModifier {
    @Environment(\.sleepPalette) private var palette
    var cornerRadius: CGFloat = 20
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(palette.bgSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(palette.cardStroke, lineWidth: 1)
                    )
            )
    }
}

extension View {
    func nightCard(cornerRadius: CGFloat = 20, padding: CGFloat = 16) -> some View {
        modifier(NightCardModifier(cornerRadius: cornerRadius, padding: padding))
    }
}

enum Haptics {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }

    static func softTap() {
        let generator = UIImpactFeedbackGenerator(style: .soft)
        generator.prepare()
        generator.impactOccurred(intensity: 0.55)
    }

    static func success() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
    }

    static func warning() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.warning)
    }
}
