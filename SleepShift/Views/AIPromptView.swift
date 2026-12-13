import SwiftUI
import UIKit

struct AIPromptView: View {
    @EnvironmentObject private var viewModel: SleepViewModel
    @Environment(\.sleepPalette) private var palette

    @State private var selectedRange: Int = 7
    @State private var mode: PromptMode = .shiftSchedule

    @State private var targetBedDate: Date = SleepFormatting.dateFromMinutesOfDay(23 * 60)
    @State private var targetWakeDate: Date = SleepFormatting.dateFromMinutesOfDay(6 * 60 + 30)
    @State private var targetSleepHours: Double = 7.5
    @State private var switchStartDate: Date = Calendar.current.date(byAdding: .day, value: 4, to: Date()) ?? Date()
    @State private var shiftNote: String = ""

    @State private var didCopy = false
    @State private var didInitDefaults = false
    @State private var showFullPreview = true

    private let ranges = [7, 14, 30]

    private struct ShiftPreset: Identifiable {
        let id = UUID()
        let title: String
        let bedMinutes: Int
        let wakeMinutes: Int
        let hours: Double
    }

    private let presets: [ShiftPreset] = [
        ShiftPreset(title: "Ca sớm 05:00", bedMinutes: 21 * 60 + 30, wakeMinutes: 5 * 60, hours: 7.5),
        ShiftPreset(title: "Hành chính 06:30", bedMinutes: 23 * 60, wakeMinutes: 6 * 60 + 30, hours: 7.5),
        ShiftPreset(title: "Linh hoạt 07:30", bedMinutes: 0, wakeMinutes: 7 * 60 + 30, hours: 7.5),
        ShiftPreset(title: "Ca chiều 09:30", bedMinutes: 2 * 60, wakeMinutes: 9 * 60 + 30, hours: 7.5),
        ShiftPreset(title: "Ca đêm 16:30", bedMinutes: 9 * 60, wakeMinutes: 16 * 60 + 30, hours: 7.5)
    ]

    private var currentShiftGoal: ShiftGoalConfig {
        ShiftGoalConfig(
            targetBedtimeMinutes: SleepFormatting.minutesOfDay(from: targetBedDate),
            targetWakeMinutes: SleepFormatting.minutesOfDay(from: targetWakeDate),
            targetSleepHours: targetSleepHours,
            switchStartDate: switchStartDate,
            shiftNote: shiftNote
        )
    }

    private var metrics: SleepSummaryMetrics {
        SleepAnalytics.summaryMetrics(
            from: viewModel.sessions,
            lastDays: selectedRange,
            targetSleepHours: viewModel.settings.targetSleepHours
        )
    }

    private var generatedPrompt: String {
        SleepAnalytics.buildAIPrompt(
            mode: mode,
            sessions: viewModel.sessions,
            days: selectedRange,
            settings: viewModel.settings,
            shiftGoal: currentShiftGoal
        )
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        introCard
                        rangeAndModeCard

                        if mode == .shiftSchedule {
                            shiftGoalCard
                        }

                        actionButtonsCard
                        promptPreviewCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
            }
            .navigationTitle("Tạo Prompt gửi AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(palette.bgPrimary, for: .navigationBar)
            .onAppear {
                if !didInitDefaults {
                    didInitDefaults = true
                    targetBedDate = SleepFormatting.dateFromMinutesOfDay(viewModel.settings.targetBedtimeMinutes)
                    targetWakeDate = SleepFormatting.dateFromMinutesOfDay(viewModel.settings.targetWakeMinutes)
                    targetSleepHours = viewModel.settings.targetSleepHours
                }
            }
        }
    }

    private var introCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "wand.and.stars")
                .font(.title2)
                .foregroundStyle(palette.sleepSecondary)
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.sleepSecondary.opacity(0.16))
                )

            VStack(alignment: .leading, spacing: 3) {
                Text("Xuất dữ liệu chuẩn khoa học cho mọi AI")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Text("Tự tổng hợp TIB, SOL, WASO, TST, SE%, Điểm giữa giấc ngủ, CBTmin & Social Jetlag.")
                    .font(.caption)
                    .foregroundStyle(palette.textSecondary)
            }
        }
        .nightCard(cornerRadius: 18, padding: 14)
    }

    private var rangeAndModeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Khoảng dữ liệu")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.textSecondary)
                    Spacer()
                    Text("\(metrics.totalSessionsCount) giấc • \(metrics.loggedDaysCount)/\(selectedRange) ngày")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.sleepPrimary)
                }

                Picker("Khoảng ngày", selection: $selectedRange) {
                    ForEach(ranges, id: \.self) { days in
                        Text("\(days) ngày gần nhất").tag(days)
                    }
                }
                .pickerStyle(.segmented)
            }

            Divider().overlay(palette.cardStroke)

            VStack(alignment: .leading, spacing: 8) {
                Text("Chế độ phân tích AI")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.textSecondary)

                Picker("Chế độ", selection: $mode) {
                    ForEach(PromptMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                Text(mode.subtitle)
                    .font(.caption)
                    .foregroundStyle(palette.textMuted)
            }
        }
        .nightCard()
    }

    private var shiftGoalCard: some View {
        let plannedLightsOut = ((SleepFormatting.minutesOfDay(from: targetBedDate) - viewModel.settings.defaultOnsetDelayMinutes) % 1440 + 1440) % 1440

        return VStack(alignment: .leading, spacing: 14) {
            Label("Lịch làm việc / Giấc ngủ mới", systemImage: "calendar.badge.clock")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.textPrimary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(presets) { preset in
                        Button {
                            applyPreset(preset)
                        } label: {
                            Text(preset.title)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.textSecondary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .fill(palette.bgElevated)
                                        .overlay(Capsule().strokeBorder(palette.cardStroke, lineWidth: 1))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(spacing: 10) {
                DatePicker("Giờ cần vào giấc mới", selection: $targetBedDate, displayedComponents: .hourAndMinute)
                    .environment(\.locale, SleepFormatting.vietnameseLocale)

                HStack {
                    Text("→ Nên lên giường tắt máy lúc:")
                        .font(.caption)
                        .foregroundStyle(palette.textMuted)
                    Spacer()
                    Text("\(SleepFormatting.formatMinutesOfDay(plannedLightsOut)) (trừ \(viewModel.settings.defaultOnsetDelayMinutes)p SOL)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(palette.sleepPrimary)
                }

                DatePicker("Giờ cần thức dậy mới", selection: $targetWakeDate, displayedComponents: .hourAndMinute)
                    .environment(\.locale, SleepFormatting.vietnameseLocale)

                DatePicker(
                    "Ngày bắt đầu lịch mới",
                    selection: $switchStartDate,
                    in: Date()...,
                    displayedComponents: .date
                )
                .environment(\.locale, SleepFormatting.vietnameseLocale)

                Stepper(value: $targetSleepHours, in: 5.0...10.0, step: 0.5) {
                    HStack {
                        Text("Thời lượng ngủ thực")
                        Spacer()
                        Text(SleepFormatting.formatHours(targetSleepHours, compact: true))
                            .fontWeight(.semibold)
                            .foregroundStyle(palette.sleepPrimary)
                    }
                }
            }

            if let avgWake = metrics.averageWakeMinutes {
                shiftInsightBadge(currentAvgWake: avgWake)
            }

            TextField("Bối cảnh đổi lịch (VD: từ ca đêm sang hành chính, có uống cà phê...)", text: $shiftNote, axis: .vertical)
                .lineLimit(2...3)
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(palette.bgElevated)
                )
        }
        .nightCard()
    }

    private func shiftInsightBadge(currentAvgWake: Int) -> some View {
        let newWake = SleepFormatting.minutesOfDay(from: targetWakeDate)
        let delta = SleepAnalytics.shortestCircularShiftMinutes(from: currentAvgWake, to: newWake)
        let cal = Calendar.current
        let daysLeft = max(1, cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: switchStartDate)).day ?? 1)

        let text: String
        let tint: Color
        if abs(delta) < 15 {
            text = "Giờ dậy mới gần trùng TB hiện tại (\(SleepFormatting.formatMinutesOfDay(currentAvgWake)))"
            tint = palette.healthy
        } else {
            let phase = delta < 0 ? "Đẩy sớm (Phase Advance)" : "Lùi muộn (Phase Delay)"
            let amount = SleepFormatting.formatDuration(TimeInterval(abs(delta) * 60), compact: true)
            let pacePerDay = max(15, Int((Double(abs(delta)) / Double(daysLeft)).rounded()))
            text = "\(phase) \(amount) trong \(daysLeft) ngày (~\(pacePerDay)p/ngày • từ \(SleepFormatting.formatMinutesOfDay(currentAvgWake)) → \(SleepFormatting.formatMinutesOfDay(newWake)))"
            tint = (delta < 0 && pacePerDay > 60) ? palette.warning : palette.sleepPrimary
        }

        return HStack(spacing: 8) {
            Image(systemName: "arrow.left.arrow.right.circle.fill")
                .foregroundStyle(tint)
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(tint.opacity(0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(tint.opacity(0.32), lineWidth: 1)
                )
        )
    }

    private var actionButtonsCard: some View {
        HStack(spacing: 10) {
            Button {
                copyPrompt()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: didCopy ? "checkmark.circle.fill" : "doc.on.doc.fill")
                    Text(didCopy ? "Đã copy Prompt!" : "Copy Prompt cho AI")
                        .fontWeight(.bold)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            didCopy
                                ? LinearGradient(colors: [palette.healthy, palette.healthy], startPoint: .leading, endPoint: .trailing)
                                : palette.sleepGradient
                        )
                        .shadow(color: palette.sleepPrimary.opacity(0.35), radius: 12, y: 5)
                )
            }
            .buttonStyle(.plain)

            ShareLink(item: generatedPrompt) {
                Image(systemName: "square.and.arrow.up")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: 52, height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(palette.bgElevated)
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(palette.cardStroke, lineWidth: 1)
                            )
                    )
            }
        }
    }

    private var promptPreviewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showFullPreview.toggle()
                }
            } label: {
                HStack {
                    Label("Xem trước nội dung Prompt", systemImage: "doc.plaintext")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Spacer()
                    Text("\(generatedPrompt.count) ký tự")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(palette.textMuted)
                    Image(systemName: showFullPreview ? "chevron.up" : "chevron.down")
                        .font(.caption.bold())
                        .foregroundStyle(palette.textMuted)
                }
            }
            .buttonStyle(.plain)

            if showFullPreview {
                Text(generatedPrompt)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(palette.textSecondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(palette.bgPrimary)
                    )
            }
        }
        .nightCard()
    }

    private func applyPreset(_ preset: ShiftPreset) {
        targetBedDate = SleepFormatting.dateFromMinutesOfDay(preset.bedMinutes)
        targetWakeDate = SleepFormatting.dateFromMinutesOfDay(preset.wakeMinutes)
        targetSleepHours = preset.hours
        Haptics.impact(.light)
    }

    private func copyPrompt() {
        UIPasteboard.general.string = generatedPrompt
        Haptics.success()
        viewModel.showToast("Đã copy Prompt • Dán vào ChatGPT / Gemini / Claude!")
        withAnimation {
            didCopy = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation {
                didCopy = false
            }
        }
    }
}
