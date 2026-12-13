import AppIntents
import SwiftUI
import WidgetKit

private enum WidgetPalette {
    static let bgTop = Color(red: 0.055, green: 0.071, blue: 0.133)
    static let bgBottom = Color(red: 0.031, green: 0.039, blue: 0.078)
    static let indigo = Color(red: 0.494, green: 0.549, blue: 0.976)
    static let violet = Color(red: 0.655, green: 0.545, blue: 0.980)
    static let amber = Color(red: 0.961, green: 0.694, blue: 0.243)
    static let coral = Color(red: 0.976, green: 0.533, blue: 0.349)
    static let green = Color(red: 0.204, green: 0.827, blue: 0.600)
    static let textPrimary = Color(red: 0.95, green: 0.96, blue: 0.99)
    static let textSecondary = Color(red: 0.65, green: 0.70, blue: 0.82)
}

struct SleepWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SleepWidgetEntry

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
                    colors: [WidgetPalette.bgTop, WidgetPalette.bgBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            default:
                Color.clear
            }
        }
    }

    // MARK: - Home Screen Small (1-Tap Interactive)

    private var smallHomeView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Circle()
                    .fill(entry.isSleeping ? WidgetPalette.violet : WidgetPalette.green)
                    .frame(width: 7, height: 7)
                Text(entry.isSleeping ? "ĐANG NGỦ" : "NHỊP NGỦ")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(WidgetPalette.textSecondary)
                Spacer()
            }

            if let start = entry.activeStartTime {
                VStack(alignment: .leading, spacing: 2) {
                    Text(start, style: .timer)
                        .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(WidgetPalette.textPrimary)
                        .multilineTextAlignment(.leading)
                        .minimumScaleFactor(0.7)
                    Text("Từ \(SleepFormatting.formatTime(start))")
                        .font(.caption2)
                        .foregroundStyle(WidgetPalette.textSecondary)
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.lastDurationSeconds.map { SleepFormatting.formatDuration($0, compact: true) } ?? "Sẵn sàng")
                        .font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(WidgetPalette.textPrimary)
                        .minimumScaleFactor(0.75)
                    Text(entry.sevenDayAvgHours > 0
                         ? "TB 7n: \(SleepFormatting.formatHours(entry.sevenDayAvgHours, compact: true))"
                         : "Chạm để ghi giờ ngủ")
                        .font(.caption2)
                        .foregroundStyle(WidgetPalette.textSecondary)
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
                .foregroundStyle(entry.isSleeping ? Color(red: 0.14, green: 0.08, blue: 0.02) : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            entry.isSleeping
                                ? LinearGradient(colors: [WidgetPalette.amber, WidgetPalette.coral], startPoint: .leading, endPoint: .trailing)
                                : LinearGradient(colors: [WidgetPalette.indigo, WidgetPalette.violet], startPoint: .leading, endPoint: .trailing)
                        )
                )
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Home Screen Medium (Stats + 7-Day Sparkline + Interactive Controls)

    private var mediumHomeView: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(entry.isSleeping ? WidgetPalette.violet : WidgetPalette.green)
                        .frame(width: 7, height: 7)
                    Text(entry.isSleeping ? "ĐANG NGỦ" : "7 NGÀY GẦN NHẤT")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(WidgetPalette.textSecondary)
                }

                if let start = entry.activeStartTime {
                    Text(start, style: .timer)
                        .font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(WidgetPalette.textPrimary)
                        .multilineTextAlignment(.leading)
                        .minimumScaleFactor(0.75)

                    Text("Bắt đầu lúc \(SleepFormatting.formatTime(start))")
                        .font(.caption2)
                        .foregroundStyle(WidgetPalette.textSecondary)
                } else {
                    Text(entry.lastDurationSeconds.map { SleepFormatting.formatDuration($0, compact: true) } ?? "Chưa có dữ liệu")
                        .font(.system(size: 23, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(WidgetPalette.textPrimary)
                        .minimumScaleFactor(0.75)

                    if let bed = entry.lastBedtime, let wake = entry.lastWakeTime {
                        Text("\(SleepFormatting.formatTime(bed)) → \(SleepFormatting.formatTime(wake)) • TB \(SleepFormatting.formatHours(entry.sevenDayAvgHours, compact: true))")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(WidgetPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    } else {
                        Text("Bấm nút bên phải khi đi ngủ")
                            .font(.caption2)
                            .foregroundStyle(WidgetPalette.textSecondary)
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
                    }
                    .foregroundStyle(entry.isSleeping ? Color(red: 0.14, green: 0.08, blue: 0.02) : .white)
                    .frame(width: 104)
                    .frame(maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(
                                entry.isSleeping
                                    ? LinearGradient(colors: [WidgetPalette.amber, WidgetPalette.coral], startPoint: .topLeading, endPoint: .bottomTrailing)
                                    : LinearGradient(colors: [WidgetPalette.indigo, WidgetPalette.violet], startPoint: .topLeading, endPoint: .bottomTrailing)
                            )
                    )
                }
                .buttonStyle(.plain)

                if entry.isSleeping {
                    Button(intent: BackdateActiveSleepIntent()) {
                        HStack(spacing: 4) {
                            Image(systemName: "gobackward.15")
                                .font(.caption2.weight(.semibold))
                            Text("Lùi 15p")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(WidgetPalette.textSecondary)
                        .frame(width: 104)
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
                            : (hours >= entry.targetHours - 0.5 ? WidgetPalette.green : WidgetPalette.indigo)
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

    // MARK: - Lock Screen Rectangular (1-Tap Interactive)

    private var rectangularLockView: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let start = entry.activeStartTime {
                HStack(spacing: 4) {
                    Image(systemName: "moon.stars.fill")
                        .font(.caption2)
                    Text("Ngủ từ \(SleepFormatting.formatTime(start))")
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                }
                Text(start, style: .timer)
                    .font(.caption.weight(.bold).monospacedDigit())
                    .multilineTextAlignment(.leading)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "bed.double.fill")
                        .font(.caption2)
                    Text("Nhịp Ngủ")
                        .font(.caption2.weight(.semibold))
                }
                Text(entry.lastDurationSeconds.map { "Gần nhất: \(SleepFormatting.formatDuration($0, compact: true))" } ?? "Chạm bên dưới khi ngủ")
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
            if let start = entry.activeStartTime {
                Label("Đang ngủ từ \(SleepFormatting.formatTime(start))", systemImage: "moon.stars.fill")
            } else if let dur = entry.lastDurationSeconds {
                Label("Ngủ qua: \(SleepFormatting.formatDuration(dur, compact: true))", systemImage: "sun.horizon.fill")
            } else {
                Label("Nhịp Ngủ • Sẵn sàng", systemImage: "moon.stars.fill")
            }
        }
    }
}
