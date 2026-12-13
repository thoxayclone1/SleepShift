import SwiftUI
import UIKit

enum SleepTheme {
    // Deep OLED-friendly night palette (comfortable in dark rooms on iPhone XS Max)
    static let bgPrimary = Color(red: 0.035, green: 0.047, blue: 0.086)      // #090C16
    static let bgSecondary = Color(red: 0.067, green: 0.086, blue: 0.145)    // #111625
    static let bgElevated = Color(red: 0.102, green: 0.129, blue: 0.208)     // #1A2135
    static let cardStroke = Color.white.opacity(0.08)

    static let sleepIndigo = Color(red: 0.494, green: 0.549, blue: 0.976)    // #7E8CF9
    static let sleepViolet = Color(red: 0.655, green: 0.545, blue: 0.980)    // #A78BFA
    static let wakeAmber = Color(red: 0.961, green: 0.694, blue: 0.243)      // #F5B13E
    static let wakeCoral = Color(red: 0.976, green: 0.533, blue: 0.349)      // #F98859
    static let napCyan = Color(red: 0.220, green: 0.741, blue: 0.973)        // #38BDF8
    static let healthyGreen = Color(red: 0.204, green: 0.827, blue: 0.600)   // #34D399
    static let warningYellow = Color(red: 0.984, green: 0.749, blue: 0.141)  // #FBBF24
    static let alertRose = Color(red: 0.957, green: 0.447, blue: 0.537)      // #F47289

    static let textPrimary = Color(red: 0.945, green: 0.957, blue: 0.988)
    static let textSecondary = Color(red: 0.635, green: 0.686, blue: 0.796)
    static let textMuted = Color(red: 0.447, green: 0.502, blue: 0.616)

    static let sleepGradient = LinearGradient(
        colors: [sleepIndigo, sleepViolet],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let wakeGradient = LinearGradient(
        colors: [wakeAmber, wakeCoral],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let backgroundGradient = LinearGradient(
        colors: [
            Color(red: 0.031, green: 0.043, blue: 0.082),
            Color(red: 0.055, green: 0.067, blue: 0.125),
            Color(red: 0.031, green: 0.039, blue: 0.075)
        ],
        startPoint: .top,
        endPoint: .bottom
    )
}

struct NightCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(SleepTheme.bgSecondary)
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(SleepTheme.cardStroke, lineWidth: 1)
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
