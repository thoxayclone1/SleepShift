import SwiftUI

struct SleepCycleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sleepPalette) private var palette
    @EnvironmentObject private var viewModel: SleepViewModel

    enum CalculatorMode: String, CaseIterable, Identifiable {
        case sleepNow = "Ngủ bây giờ"
        case targetWake = "Tôi cần dậy lúc..."
        var id: String { rawValue }
    }

    @State private var mode: CalculatorMode = .sleepNow
    @State private var desiredWakeDate: Date = SleepFormatting.dateFromMinutesOfDay(6 * 60 + 30)
    @State private var didInit = false

    private var solMinutes: Int {
        viewModel.selectedOnsetDelayMinutes
    }

    private var weekMetrics: SleepSummaryMetrics {
        SleepAnalytics.summaryMetrics(
            from: viewModel.sessions,
            lastDays: 7,
            targetSleepHours: viewModel.settings.targetSleepHours
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        modeCard
                        resultsCard
                        anchorsCard
                        scienceFootnote
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Chu kỳ ngủ & Nhịp sinh học")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .onAppear {
                if !didInit {
                    didInit = true
                    desiredWakeDate = SleepFormatting.dateFromMinutesOfDay(viewModel.settings.targetWakeMinutes)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var modeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Chế độ tính", selection: $mode) {
                ForEach(CalculatorMode.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Text("Thời gian vào giấc đang áp dụng (SOL):")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                Text("+\(solMinutes) phút")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .foregroundStyle(palette.sleepPrimary)
            }

            if mode == .targetWake {
                DatePicker("Giờ cần thức dậy", selection: $desiredWakeDate, displayedComponents: .hourAndMinute)
                    .environment(\.locale, SleepFormatting.vietnameseLocale)
            } else {
                let onset = Date().addingTimeInterval(TimeInterval(solMinutes * 60))
                Text("Nếu tắt máy lên giường lúc \(SleepFormatting.formatTime(Date())), bạn dự kiến vào giấc khoảng \(SleepFormatting.formatTime(onset)).")
                    .font(.caption)
                    .foregroundStyle(palette.textMuted)
            }
        }
        .nightCard()
    }

    private var resultsCard: some View {
        let options: [SleepCycleOption] = {
            switch mode {
            case .sleepNow:
                return SleepAnalytics.suggestedWakeOptions(from: Date(), onsetDelayMinutes: solMinutes)
            case .targetWake:
                return SleepAnalytics.suggestedBedtimeOptions(forWakeTime: desiredWakeDate, onsetDelayMinutes: solMinutes)
            }
        }()

        return VStack(alignment: .leading, spacing: 12) {
            Label(
                mode == .sleepNow ? "Gợi ý đặt báo thức (cuối chu kỳ 90p)" : "Gợi ý giờ tắt máy lên giường (đã trừ \(solMinutes)p vào giấc)",
                systemImage: mode == .sleepNow ? "alarm.fill" : "bed.double.fill"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(palette.textPrimary)

            ForEach(options) { option in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(option.label)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.textPrimary)
                            if option.isRecommended {
                                Text("Khuyên dùng")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(palette.healthy)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(palette.healthy.opacity(0.18)))
                            }
                        }
                        Text(mode == .sleepNow ? "Đỡ nặng đầu hơn so với dậy giữa giấc ngủ sâu" : "Vào giấc lúc \(SleepFormatting.formatTime(option.wakeTime.addingTimeInterval(TimeInterval(solMinutes * 60))))")
                            .font(.caption2)
                            .foregroundStyle(palette.textMuted)
                    }
                    Spacer()
                    Text(SleepFormatting.formatTime(option.wakeTime))
                        .font(.title2.bold().monospacedDigit())
                        .foregroundStyle(option.isRecommended ? palette.wakePrimary : palette.textPrimary)
                }
                .padding(13)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(palette.bgElevated)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(option.isRecommended ? palette.wakePrimary.opacity(0.35) : palette.cardStroke, lineWidth: 1)
                        )
                )
            }
        }
        .nightCard()
    }

    private var anchorsCard: some View {
        let anchors = SleepAnalytics.biologicalAnchors(from: weekMetrics, settings: viewModel.settings)
        return VStack(alignment: .leading, spacing: 12) {
            Label("Mốc nhịp sinh học ước tính hôm nay", systemImage: "sun.max.and.arrow.up.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textPrimary)

            anchorRow(
                icon: "sun.horizon.fill",
                color: palette.wakePrimary,
                title: "Đón ánh sáng tự nhiên",
                time: "\(SleepFormatting.formatMinutesOfDay(anchors.wakeMinutes)) – \(SleepFormatting.formatMinutesOfDay(anchors.morningLightEndMinutes))",
                detail: "Neo đồng hồ sinh học tỉnh táo ban ngày"
            )
            anchorRow(
                icon: "cup.and.saucer.fill",
                color: palette.warning,
                title: "Mốc nên ngừng Caffeine",
                time: SleepFormatting.formatMinutesOfDay(anchors.caffeineCutoffMinutes),
                detail: "Cách giờ vào giấc ~9 tiếng (tránh giảm ngủ sâu)"
            )
            anchorRow(
                icon: "lightbulb.min.fill",
                color: palette.napAccent,
                title: "Giảm ánh sáng mạnh / màn hình",
                time: SleepFormatting.formatMinutesOfDay(anchors.dimLightMinutes),
                detail: "1 tiếng trước giờ lên giường để melatonin tăng tự nhiên"
            )
            anchorRow(
                icon: "moon.stars.fill",
                color: palette.sleepPrimary,
                title: "Lên giường tắt máy",
                time: SleepFormatting.formatMinutesOfDay(anchors.lightsOutMinutes),
                detail: "Vào giấc dự kiến ~\(SleepFormatting.formatMinutesOfDay(anchors.estimatedOnsetMinutes)) (+\(viewModel.settings.defaultOnsetDelayMinutes)p)"
            )
        }
        .nightCard()
    }

    private func anchorRow(icon: String, color: Color, title: String, time: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.16)))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.textPrimary)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(palette.textMuted)
            }
            Spacer()
            Text(time)
                .font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(palette.textPrimary)
        }
    }

    private var scienceFootnote: some View {
        Text("Lưu ý khoa học: Chu kỳ ngủ trung bình ở người trưởng thành dao động ~80–110 phút (phổ biến 90 phút). Các mốc trên là gợi ý sinh học tham khảo, không cần cứng nhắc gây áp lực.")
            .font(.caption2)
            .foregroundStyle(palette.textMuted)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
    }
}
