import Charts
import SwiftUI

struct StatsHistoryView: View {
    @EnvironmentObject private var viewModel: SleepViewModel
    @Environment(\.sleepPalette) private var palette
    @State private var selectedRange: Int = 7
    @State private var showAddSheet = false
    @State private var showCycleSheet = false
    @State private var editingSession: SleepSession?

    private let ranges = [7, 14, 30]

    private var metrics: SleepSummaryMetrics {
        SleepAnalytics.summaryMetrics(
            from: viewModel.sessions,
            lastDays: selectedRange,
            targetSleepHours: viewModel.settings.targetSleepHours
        )
    }

    private var dailyPoints: [DailySleepPoint] {
        SleepAnalytics.dailyPoints(from: viewModel.sessions, lastDays: selectedRange)
    }

    private var windowSegments: [SleepWindowSegment] {
        SleepAnalytics.sleepWindowSegments(from: viewModel.sessions, lastDays: selectedRange)
    }

    private var groupedHistory: [(day: Date, sessions: [SleepSession], totalHours: Double)] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: viewModel.completedSessions) { session in
            cal.startOfDay(for: session.anchorDate)
        }
        return grouped
            .map { day, items in
                let sorted = items.sorted { $0.inBedTime > $1.inBedTime }
                let total = sorted.reduce(0.0) { $0 + $1.durationHours }
                return (day: day, sessions: sorted, totalHours: total)
            }
            .sorted { $0.day > $1.day }
    }

    private var xAxisStride: Int {
        switch selectedRange {
        case 7: return 1
        case 14: return 3
        default: return 6
        }
    }

    private var sleepWindowYDomain: ClosedRange<Double> {
        guard !windowSegments.isEmpty else { return -2.0...10.0 }
        let minVal = windowSegments.map(\.startOffsetHours).min() ?? -2.0
        let maxVal = windowSegments.map(\.endOffsetHours).max() ?? 10.0
        let lower = floor((minVal - 1.0) / 2.0) * 2.0
        let upper = ceil((maxVal + 1.0) / 2.0) * 2.0
        return max(-12.0, lower)...min(24.0, max(lower + 6.0, upper))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                palette.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        rangePicker
                        antiOrthosomniaNote
                        metricsGrid
                        durationChartCard
                        sleepWindowChartCard
                        circadianCard
                        historySection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("Thống kê & Lịch sử")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(palette.bgPrimary, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(palette.sleepPrimary)
                    }
                }
            }
            .sheet(isPresented: $showAddSheet) {
                SessionEditorSheet(
                    session: nil,
                    defaultSOL: viewModel.settings.defaultOnsetDelayMinutes,
                    onSave: { viewModel.saveSession($0) }
                )
            }
            .sheet(isPresented: $showCycleSheet) {
                SleepCycleSheet()
            }
            .sheet(item: $editingSession) { session in
                SessionEditorSheet(
                    session: session,
                    defaultSOL: viewModel.settings.defaultOnsetDelayMinutes,
                    onSave: { viewModel.saveSession($0) },
                    onDelete: { viewModel.deleteSession($0) }
                )
            }
        }
    }

    private var rangePicker: some View {
        Picker("Khoảng thời gian", selection: $selectedRange) {
            ForEach(ranges, id: \.self) { days in
                Text("\(days) ngày").tag(days)
            }
        }
        .pickerStyle(.segmented)
    }

    private var antiOrthosomniaNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "leaf.fill")
                .font(.caption)
                .foregroundStyle(palette.healthy)
            Text("Xem xu hướng \(selectedRange) ngày thay vì lo lắng về 1 đêm riêng lẻ — giấc ngủ tự nhiên luôn dao động nhẹ.")
                .font(.caption2)
                .foregroundStyle(palette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(palette.bgSecondary)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(palette.cardStroke, lineWidth: 1))
        )
    }

    private var metricsGrid: some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return LazyVGrid(columns: columns, spacing: 10) {
            metricBox(
                title: "Ngủ thực TB (TST)",
                value: metrics.loggedDaysCount > 0 ? SleepFormatting.formatHours(metrics.averageDailyHours, compact: true) : "--",
                detail: "Trên giường \(metrics.loggedDaysCount > 0 ? SleepFormatting.formatHours(metrics.averageTimeInBedHours, compact: true) : "--")",
                icon: "clock.fill",
                color: metrics.averageDailyHours >= viewModel.settings.targetSleepHours - 0.35
                    ? palette.healthy
                    : palette.warning
            )

            metricBox(
                title: "Hiệu suất ngủ (SE)",
                value: metrics.averageSleepEfficiency.map { "\(Int($0.rounded()))%" } ?? "--",
                detail: {
                    let sol = metrics.averageOnsetLatencyMinutes.map { "SOL \($0)p" } ?? "Chuẩn ≥ 85%"
                    let waso = (metrics.averageWASOMinutes ?? 0) > 0 ? " • WASO \(metrics.averageWASOMinutes ?? 0)p" : ""
                    return sol + waso
                }(),
                icon: "gauge.with.dots.needle.67percent",
                color: (metrics.averageSleepEfficiency ?? 90) >= 85 ? palette.healthy : palette.warning
            )

            metricBox(
                title: "Vào giấc → Dậy TB",
                value: {
                    if let onset = metrics.averageSleepOnsetMinutes, let wake = metrics.averageWakeMinutes {
                        return "\(SleepFormatting.formatMinutesOfDay(onset)) → \(SleepFormatting.formatMinutesOfDay(wake))"
                    }
                    return "--"
                }(),
                detail: metrics.averageInBedMinutes.map { "Lên giường TB \(SleepFormatting.formatMinutesOfDay($0))" } ?? "\(metrics.loggedDaysCount)/\(selectedRange) ngày ghi",
                icon: "moon.stars.fill",
                color: palette.sleepPrimary
            )

            metricBox(
                title: "Độ ổn định nhịp",
                value: metrics.bedtimeDeviationMinutes.map { "±\($0)p" } ?? "--",
                detail: metrics.wakeDeviationMinutes.map { "Giờ dậy ±\($0)p • \(consistencyNote(metrics.bedtimeDeviationMinutes))" } ?? "Cần ≥ 2 ngày",
                icon: "waveform.path.ecg",
                color: consistencyColor(metrics.bedtimeDeviationMinutes)
            )

            metricBox(
                title: "Điểm giữa (MS)",
                value: metrics.averageSleepMidpointMinutes.map { SleepFormatting.formatMinutesOfDay($0) } ?? "--",
                detail: metrics.estimatedCBTMinMinutes.map { "CBTmin ước tính ~\(SleepFormatting.formatMinutesOfDay($0))" } ?? "Mốc đồng hồ sinh học",
                icon: "dial.medium.fill",
                color: palette.napAccent
            )

            metricBox(
                title: "Social Jetlag",
                value: metrics.socialJetlagMinutes.map { SleepFormatting.formatDuration(TimeInterval($0 * 60), compact: true) } ?? "--",
                detail: socialJetlagNote(metrics.socialJetlagMinutes),
                icon: "calendar.badge.clock",
                color: socialJetlagColor(metrics.socialJetlagMinutes)
            )
        }
    }

    private func metricBox(title: String, value: String, detail: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.textSecondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.headline.bold().monospacedDigit())
                .foregroundStyle(palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(palette.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .nightCard(cornerRadius: 16, padding: 12)
    }

    private var durationChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Thời lượng ngủ thực (TST) mỗi ngày")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.textPrimary)
                Text("Đã trừ thời gian vào giấc (SOL) & tỉnh đêm • Nét đứt là mục tiêu \(SleepFormatting.formatHours(viewModel.settings.targetSleepHours, compact: true))")
                    .font(.caption2)
                    .foregroundStyle(palette.textMuted)
            }

            if dailyPoints.allSatisfy({ $0.totalHours == 0 }) {
                emptyChartPlaceholder("Chưa có dữ liệu giấc ngủ trong \(selectedRange) ngày qua")
            } else {
                Chart {
                    ForEach(dailyPoints) { point in
                        BarMark(
                            x: .value("Ngày", point.day, unit: .day),
                            y: .value("Giờ", point.totalHours)
                        )
                        .foregroundStyle(barColor(for: point.totalHours))
                        .cornerRadius(5)
                    }

                    RuleMark(y: .value("Mục tiêu", viewModel.settings.targetSleepHours))
                        .foregroundStyle(palette.textSecondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: xAxisStride)) { value in
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(selectedRange == 7 ? SleepFormatting.formatWeekdayShort(date) : SleepFormatting.formatShortDay(date))
                                    .font(.caption2)
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .stride(by: 2.0)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                            .foregroundStyle(palette.cardStroke)
                        AxisValueLabel {
                            if let h = value.as(Double.self) {
                                Text("\(Int(h))g")
                                    .font(.caption2)
                                    .foregroundStyle(palette.textMuted)
                            }
                        }
                    }
                }
                .frame(height: 185)
            }
        }
        .nightCard()
    }

    private var sleepWindowChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Khung giờ vào giấc → thức dậy")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text("Quan sát độ dịch pha nhịp sinh học qua từng ngày")
                        .font(.caption2)
                        .foregroundStyle(palette.textMuted)
                }
                Spacer()
                HStack(spacing: 8) {
                    legendDot(color: palette.sleepPrimary, text: "Chính")
                    legendDot(color: palette.napAccent, text: "Phụ")
                }
            }

            if windowSegments.isEmpty {
                emptyChartPlaceholder("Ghi ít nhất 1 giấc ngủ để xem biểu đồ khung giờ")
            } else {
                Chart(windowSegments) { seg in
                    BarMark(
                        x: .value("Ngày", seg.day, unit: .day),
                        yStart: .value("Vào giấc", seg.startOffsetHours),
                        yEnd: .value("Thức dậy", seg.endOffsetHours),
                        width: .ratio(0.56)
                    )
                    .foregroundStyle(
                        seg.kind == .main
                            ? palette.sleepGradient
                            : LinearGradient(colors: [palette.napAccent, palette.napAccent.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                    )
                    .cornerRadius(6)
                }
                .chartYScale(domain: sleepWindowYDomain)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: xAxisStride)) { value in
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(selectedRange == 7 ? SleepFormatting.formatWeekdayShort(date) : SleepFormatting.formatShortDay(date))
                                    .font(.caption2)
                                    .foregroundStyle(palette.textSecondary)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .stride(by: 3.0)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                            .foregroundStyle(palette.cardStroke)
                        AxisValueLabel {
                            if let h = value.as(Double.self) {
                                Text(formatHourOffset(h))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(palette.textMuted)
                            }
                        }
                    }
                }
                .frame(height: 195)
            }
        }
        .nightCard()
    }

    private var circadianCard: some View {
        let anchors = SleepAnalytics.biologicalAnchors(from: metrics, settings: viewModel.settings)
        return Button {
            showCycleSheet = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sun.max.fill")
                    .font(.title3)
                    .foregroundStyle(palette.wakePrimary)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(palette.wakePrimary.opacity(0.15)))

                VStack(alignment: .leading, spacing: 3) {
                    Text("Mốc ánh sáng & Caffeine theo nhịp hiện tại")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.textPrimary)
                    Text("Ngừng caffeine: \(SleepFormatting.formatMinutesOfDay(anchors.caffeineCutoffMinutes)) • Tắt đèn: \(SleepFormatting.formatMinutesOfDay(anchors.lightsOutMinutes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(palette.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(palette.textMuted)
            }
            .nightCard(cornerRadius: 18, padding: 13)
        }
        .buttonStyle(.plain)
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Toàn bộ nhật ký (\(viewModel.completedSessions.count))")
                    .font(.headline)
                    .foregroundStyle(palette.textPrimary)
                Spacer()
            }

            if groupedHistory.isEmpty {
                emptyChartPlaceholder("Chưa có nhật ký ngủ. Nhấn dấu + ở góc trên để ghi bù nếu cần.")
                    .nightCard()
            } else {
                ForEach(groupedHistory, id: \.day) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(SleepFormatting.formatDayHeader(group.day))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.textSecondary)
                            Spacer()
                            Text("Ngủ thực: \(SleepFormatting.formatHours(group.totalHours, compact: true))")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(palette.sleepPrimary)
                        }
                        .padding(.horizontal, 4)

                        ForEach(group.sessions) { session in
                            SleepSessionRow(session: session) {
                                editingSession = session
                            }
                        }
                    }
                }
            }
        }
    }

    private func emptyChartPlaceholder(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(palette.textMuted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
                .font(.caption2)
                .foregroundStyle(palette.textMuted)
        }
    }

    private func barColor(for hours: Double) -> Color {
        if hours == 0 { return palette.bgElevated }
        if hours >= viewModel.settings.targetSleepHours - 0.5 { return palette.healthy }
        if hours >= 5.5 { return palette.warning }
        return palette.gentleAlert
    }

    private func consistencyNote(_ dev: Int?) -> String {
        guard let dev else { return "Cần ≥ 2 ngày" }
        if dev <= 30 { return "Rất đều" }
        if dev <= 60 { return "Khá ổn" }
        return "Lệch nhiều"
    }

    private func consistencyColor(_ dev: Int?) -> Color {
        guard let dev else { return palette.textMuted }
        if dev <= 30 { return palette.healthy }
        if dev <= 60 { return palette.warning }
        return palette.gentleAlert
    }

    private func socialJetlagNote(_ sjl: Int?) -> String {
        guard let sjl else { return "Cần cả ngày thường & T7/CN" }
        if sjl < 60 { return "Lý tưởng (< 1g)" }
        if sjl < 120 { return "Lệch nhẹ (1–2g)" }
        return "Lệch cao (> 2g)"
    }

    private func socialJetlagColor(_ sjl: Int?) -> Color {
        guard let sjl else { return palette.textMuted }
        if sjl < 60 { return palette.healthy }
        if sjl < 120 { return palette.warning }
        return palette.gentleAlert
    }

    private func formatHourOffset(_ hours: Double) -> String {
        let mod = ((Int(hours.rounded()) % 24) + 24) % 24
        return String(format: "%02d:00", mod)
    }
}
