import AppIntents
import SwiftUI
import WidgetKit

private struct WidgetColors {
    let bgTop: Color
    let bgBottom: Color
    let sleepStart: Color
    let sleepEnd: Color
    let wakeStart: Color
    let wakeEnd: Color
    let healthy: Color
    let nap: Color
    let textPrimary: Color
    let textSecondary: Color
    let wakeText: Color

    static func forStyle(_ style: NightPaletteStyle) -> WidgetColors {
        switch style {
        case .midnightIndigo:
            return WidgetColors(
                bgTop: Color(red: 0.055, green: 0.071, blue: 0.133),
                bgBottom: Color(red: 0.031, green: 0.039, blue: 0.078),
                sleepStart: Color(red: 0.494, green: 0.549, blue: 0.965),
                sleepEnd: Color(red: 0.635, green: 0.535, blue: 0.955),
                wakeStart: Color(red: 0.945, green: 0.690, blue: 0.275),
                wakeEnd: Color(red: 0.945, green: 0.545, blue: 0.365),
                healthy: Color(red: 0.271, green: 0.769, blue: 0.588),
                nap: Color(red: 0.310, green: 0.725, blue: 0.925),
                textPrimary: Color(red: 0.933, green: 0.949, blue: 0.980),
                textSecondary: Color(red: 0.65, green: 0.70, blue: 0.82),
                wakeText: Color(red: 0.12, green: 0.08, blue: 0.02)
            )
        case .warmEmber:
            return WidgetColors(
                bgTop: Color(red: 0.075, green: 0.049, blue: 0.039),
                bgBottom: Color(red: 0.039, green: 0.025, blue: 0.021),
                sleepStart: Color(red: 0.851, green: 0.467, blue: 0.271),
                sleepEnd: Color(red: 0.710, green: 0.345, blue: 0.263),
                wakeStart: Color(red: 0.910, green: 0.660, blue: 0.290),
                wakeEnd: Color(red: 0.835, green: 0.502, blue: 0.243),
                healthy: Color(red: 0.515, green: 0.675, blue: 0.475),
                nap: Color(red: 0.770, green: 0.555, blue: 0.365),
                textPrimary: Color(red: 0.955, green: 0.905, blue: 0.855),
                textSecondary: Color(red: 0.72, green: 0.63, blue: 0.55),
                wakeText: Color(red: 0.11, green: 0.06, blue: 0.02)
            )
        }
    }
}

struct SleepWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SleepWidgetEntry

    private var colors: WidgetColors {
        WidgetColors.forStyle(entry.paletteStyle)
    }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallHomeView
            case .systemMedium:
                mediumHomeView
            case .accessoryCircular:
                circularLockView
            case .accessoryRectangular:
                rectangularLockView
            case .accessoryInline:
                inlineLockView
            default:
                smallHomeView
            }
        }
        .containerBackground(for: .widget) {
            switch family {
            case .systemSmall, .systemMedium:
                LinearGradient(
                    colors: [colors.bgTop, colors.bgBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            default:
                Color.clear
            }
        }
    }

    // MARK: - Home Screen Small (1-Tap Interactive + SOL Aware)

    private var smallHomeView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(entry.isSleeping ? (entry.isFallingAsleepPhase ? colors.nap : colors.sleepEnd) : colors.healthy)
                    .frame(width: 7, height: 7)
                Text(entry.isSleeping
                     ? (entry.isFallingAsleepPhase ? "VÀO GIẤC" : "ĐANG NGỦ")
                     : "NHỊP NGỦ")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(colors.textSecondary)
                Spacer()
            }

            if let onset = entry.activeEstimatedOnset, let inBed = entry.activeInBedTime {
                VStack(alignment: .leading, spacing: 2) {
                    Text(onset, style: .timer)
                        .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(colors.textPrimary)
                        .multilineTextAlignment(.leading)
                        .minimumScaleFactor(0.7)
                    Text(entry.isFallingAsleepPhase
                         ? "Ngủ ~\(SleepFormatting.formatTime(onset)) (+\(entry.activeOnsetDelayMinutes)p)"
                         : "Từ \(SleepFormatting.formatTime(inBed)) (+\(entry.activeOnsetDelayMinutes)p)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(colors.textSecondary)
                        .lineLimit(1)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.lastActualSleepSeconds.map { SleepFormatting.formatDuration($0, compact: true) } ?? "Sẵn sàng")
                        .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(colors.textPrimary)
                        .minimumScaleFactor(0.75)

                    let subtext: String = {
                        if entry.sevenDayAvgHours > 0 {
                            return "TB 7n: \(SleepFormatting.formatHours(entry.sevenDayAvgHours, compact: true))"
                        }
                        return "Tự cộng +\(entry.defaultSOLMinutes)p vào giấc"
                    }()
                    Text(subtext)
                        .font(.caption2)
                        .foregroundStyle(colors.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 2)

            Button(intent: ToggleSleepIntent()) {
                HStack(spacing: 6) {
                    Image(systemName: entry.isSleeping ? "sun.horizon.fill" : "moon.stars.fill")
                        .font(.caption.weight(.bold))
                    Text(entry.isSleeping ? "Đã dậy" : "Đi ngủ")
                        .font(.caption.weight(.bold))
                }
                .foregroundStyle(entry.isSleeping ? colors.wakeText : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            entry.isSleeping
                                ? LinearGradient(colors: [colors.wakeStart, colors.wakeEnd], startPoint: .leading, endPoint: .trailing)
                                : LinearGradient(colors: [colors.sleepStart, colors.sleepEnd], startPoint: .leading, endPoint: .trailing)
                        )
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Home Screen Medium (TST + SE% + 7-Day Sparkline + Interactive SOL Control)

    private var mediumHomeView: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(entry.isSleeping ? (entry.isFallingAsleepPhase ? colors.nap : colors.sleepEnd) : colors.healthy)
                        .frame(width: 7, height: 7)
                    Text(entry.isSleeping
                         ? (entry.isFallingAsleepPhase ? "ĐANG VÀO GIẤC" : "ĐANG NGỦ THỰC")
                         : "7 NGÀY GẦN NHẤT")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(colors.textSecondary)
                }

                if let onset = entry.activeEstimatedOnset, let inBed = entry.activeInBedTime {
                    Text(onset, style: .timer)
                        .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(colors.textPrimary)
                        .multilineTextAlignment(.leading)
                        .minimumScaleFactor(0.75)

                    Text("Lên giường \(SleepFormatting.formatTime(inBed)) → Vào giấc ~\(SleepFormatting.formatTime(onset))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(colors.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(entry.lastActualSleepSeconds.map { SleepFormatting.formatDuration($0, compact: true) } ?? "Sẵn sàng")
                            .font(.system(size: 23, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(colors.textPrimary)
                            .minimumScaleFactor(0.75)
                        if let se = entry.lastSleepEfficiency {
                            Text("SE \(Int(se.rounded()))%")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(colors.healthy)
                        }
                    }

                    if let bed = entry.lastInBedTime, let wake = entry.lastWakeTime {
                        Text("\(SleepFormatting.formatTime(bed)) → \(SleepFormatting.formatTime(wake)) • TB \(SleepFormatting.formatHours(entry.sevenDayAvgHours, compact: true))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(colors.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    } else {
                        Text("Bấm Đi ngủ để ghi (+SOL \(entry.defaultSOLMinutes)p)")
                            .font(.caption2)
                            .foregroundStyle(colors.textSecondary)
                    }
                }

                Spacer(minLength: 2)

                miniWeekBars
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 8) {
                Button(intent: ToggleSleepIntent()) {
                    VStack(spacing: 6) {
                        Image(systemName: entry.isSleeping ? "sun.horizon.fill" : "moon.stars.fill")
                            .font(.title3.weight(.bold))
                        Text(entry.isSleeping ? "Đã dậy" : "Đi ngủ")
                            .font(.subheadline.weight(.bold))
                        if !entry.isSleeping && entry.defaultSOLMinutes > 0 {
                            Text("+\(entry.defaultSOLMinutes)p vào giấc")
                                .font(.system(size: 9, weight: .medium))
                                .opacity(0.85)
                        }
                    }
                    .foregroundStyle(entry.isSleeping ? colors.wakeText : .white)
                    .frame(width: 106)
                    .frame(maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(
                                entry.isSleeping
                                    ? LinearGradient(colors: [colors.wakeStart, colors.wakeEnd], startPoint: .topLeading, endPoint: .bottomTrailing)
                                    : LinearGradient(colors: [colors.sleepStart, colors.sleepEnd], startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                    )
                }
                .buttonStyle(.plain)

                if entry.isSleeping && entry.isFallingAsleepPhase {
                    Button(intent: AddOnsetDelayIntent()) {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle")
                                .font(.caption2.weight(.semibold))
                            Text("+10p vào giấc")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(colors.textSecondary)
                        .frame(width: 106)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var miniWeekBars: some View {
        let bars = entry.dailyBarHours.isEmpty ? Array(repeating: 0.0, count: 7) : entry.dailyBarHours
        let maxVal = max(entry.targetHours, bars.max() ?? 8.0, 8.0)

        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, hours in
                let ratio = hours <= 0 ? 0.12 : min(1.0, max(0.18, hours / maxVal))
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(
                        hours <= 0
                            ? Color.white.opacity(0.12)
                            : (hours >= entry.targetHours - 0.5 ? colors.healthy : colors.sleepStart)
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: 28 * ratio)
            }
        }
        .frame(height: 30, alignment: .bottom)
    }

    // MARK: - Lock Screen Circular (1-Tap Interactive)

    private var circularLockView: some View {
        Button(intent: ToggleSleepIntent()) {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 2) {
                    Image(systemName: entry.isSleeping ? "sun.horizon.fill" : "moon.stars.fill")
                        .font(.system(size: 18, weight: .semibold))
                    Text(entry.isSleeping ? "Dậy" : "Ngủ")
                        .font(.system(size: 11, weight: .bold))
                }
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Lock Screen Rectangular (1-Tap Interactive + SOL Aware)

    private var rectangularLockView: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let onset = entry.activeEstimatedOnset {
                HStack(spacing: 4) {
                    Image(systemName: entry.isFallingAsleepPhase ? "hourglass" : "moon.stars.fill")
                        .font(.caption2)
                    Text(entry.isFallingAsleepPhase
                         ? "Vào giấc ~\(SleepFormatting.formatTime(onset))"
                         : "Ngủ từ ~\(SleepFormatting.formatTime(onset))")
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                }
                Text(onset, style: .timer)
                    .font(.caption.weight(.bold).monospacedDigit())
                    .multilineTextAlignment(.leading)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "bed.double.fill")
                        .font(.caption2)
                    Text("Nhịp Ngủ")
                        .font(.caption2.weight(.semibold))
                }
                Text(entry.lastActualSleepSeconds.map { "Gần nhất: \(SleepFormatting.formatDuration($0, compact: true))" } ?? "Tự cộng +\(entry.defaultSOLMinutes)p vào giấc")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Button(intent: ToggleSleepIntent()) {
                HStack(spacing: 4) {
                    Image(systemName: entry.isSleeping ? "sun.max.fill" : "moon.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text(entry.isSleeping ? "Bấm: Đã dậy" : "Bấm: Đi ngủ")
                        .font(.system(size: 11, weight: .bold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
                .background(
                    Capsule().fill(Color.white.opacity(0.2))
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Lock Screen Inline (Above Clock)

    private var inlineLockView: some View {
        Group {
            if let onset = entry.activeEstimatedOnset {
                Label(
                    entry.isFallingAsleepPhase
                        ? "Vào giấc ~\(SleepFormatting.formatTime(onset))"
                        : "Đang ngủ từ ~\(SleepFormatting.formatTime(onset))",
                    systemImage: "moon.stars.fill"
                )
            } else if let dur = entry.lastActualSleepSeconds {
                Label("Ngủ thực: \(SleepFormatting.formatDuration(dur, compact: true))", systemImage: "sun.horizon.fill")
            } else {
                Label("Nhịp Ngủ • Sẵn sàng", systemImage: "moon.stars.fill")
            }
        }
    }
}
