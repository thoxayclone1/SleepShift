import Charts
import SwiftUI

struct StatsHistoryView: View {
    @EnvironmentObject private var viewModel: SleepViewModel
    @State private var selectedRange: Int = 7
    @State private var showAddSheet = false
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
                let sorted = items.sorted { $0.startTime > $1.startTime }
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
                SleepTheme.backgroundGradient.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        rangePicker
                        metricsGrid
                        durationChartCard
                        sleepWindowChartCard
                        historySection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("Thống kê & Lịch sử")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(SleepTheme.sleepIndigo)
                    }
                }
            }
            .sheet(isPresented: $showAddSheet) {
                SessionEditorSheet(
                    session: nil,
                    onSave: { viewModel.saveSession($0) }
                )
            }
            .sheet(item: $editingSession) { session in
                SessionEditorSheet(
                    session: session,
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

    private var metricsGrid: some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return LazyVGrid(columns: columns, spacing: 10) {
            metricBox(
                title: "Ngủ TB / ngày",
                value: metrics.loggedDaysCount > 0 ? SleepFormatting.formatHours(metrics.averageDailyHours, compact: true) : "--",
                detail: "Mục tiêu \(SleepFormatting.formatHours(viewModel.settings.targetSleepHours, compact: true))",
                icon: "clock.fill",
                color: metrics.averageDailyHours >= viewModel.settings.targetSleepHours - 0.3
                    ? SleepTheme.healthyGreen
                    : SleepTheme.warningYellow
            )

            metricBox(
                title: "Giờ ngủ → dậy TB",
                value: {
                    if let bed = metrics.averageBedtimeMinutes, let wake = metrics.averageWakeMinutes {
                        return "\(SleepFormatting.formatMinutesOfDay(bed)) → \(SleepFormatting.formatMinutesOfDay(wake))"
                    }
                    return "--"
                }(),
                detail: "\(metrics.loggedDaysCount)/\(selectedRange) ngày có ghi",
                icon: "moon.stars.fill",
                color: SleepTheme.sleepIndigo
            )

            metricBox(
                title: "Độ ổn định giờ ngủ",
                value: metrics.bedtimeDeviationMinutes.map { "±\($0)p" } ?? "--",
                detail: consistencyNote(metrics.bedtimeDeviationMinutes),
                icon: "waveform.path.ecg",
                color: consistencyColor(metrics.bedtimeDeviationMinutes)
            )

            let debt = metrics.totalSleepDebtHours
            metricBox(
                title: "Nợ ngủ tích lũy",
                value: {
                    guard metrics.loggedDaysCount > 0 else { return "--" }
                    if debt > 0.25 { return "Thiếu \(SleepFormatting.formatHours(debt, compact: true))" }
                    if debt < -0.25 { return "Dư \(SleepFormatting.formatHours(abs(debt), compact: true))" }
                    return "Cân bằng"
                }(),
                detail: metrics.tiredCount > 0 ? "\(metrics.tiredCount) lần đánh dấu mệt" : "Theo mục tiêu ngày",
                icon: "battery.75percent",
                color: debt > 2.5 ? SleepTheme.alertRose : (debt > 0.5 ? SleepTheme.warningYellow : SleepTheme.healthyGreen)
            )
        }
    }

    private func metricBox(title: String, value: String, detail: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(SleepTheme.textSecondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.headline.bold().monospacedDigit())
                .foregroundStyle(SleepTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(detail)
                .font(.caption2)
                .foregroundStyle(SleepTheme.textMuted)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .nightCard(cornerRadius: 16, padding: 13)
    }

    private var durationChartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Thời lượng ngủ mỗi ngày")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SleepTheme.textPrimary)
                    Text("Đường nét đứt là mục tiêu \(SleepFormatting.formatHours(viewModel.settings.targetSleepHours, compact: true))")
                        .font(.caption2)
                        .foregroundStyle(SleepTheme.textMuted)
                }
                Spacer()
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
                        .foregroundStyle(SleepTheme.textSecondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 4]))
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: xAxisStride)) { value in
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(selectedRange == 7 ? SleepFormatting.formatWeekdayShort(date) : SleepFormatting.formatShortDay(date))
                                    .font(.caption2)
                                    .foregroundStyle(SleepTheme.textSecondary)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .stride(by: 2.0)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                            .foregroundStyle(SleepTheme.cardStroke)
                        AxisValueLabel {
                            if let h = value.as(Double.self) {
                                Text("\(Int(h))g")
                                    .font(.caption2)
                                    .foregroundStyle(SleepTheme.textMuted)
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
                    Text("Khung giờ đi ngủ → thức dậy")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SleepTheme.textPrimary)
                    Text("Dễ nhìn độ lệch nhịp sinh học qua từng ngày")
                        .font(.caption2)
                        .foregroundStyle(SleepTheme.textMuted)
                }
                Spacer()
                HStack(spacing: 8) {
                    legendDot(color: SleepTheme.sleepIndigo, text: "Chính")
                    legendDot(color: SleepTheme.napCyan, text: "Phụ")
                }
            }

            if windowSegments.isEmpty {
                emptyChartPlaceholder("Ghi ít nhất 1 giấc ngủ để xem biểu đồ khung giờ")
            } else {
                Chart(windowSegments) { seg in
                    BarMark(
                        x: .value("Ngày", seg.day, unit: .day),
                        yStart: .value("Đi ngủ", seg.startOffsetHours),
                        yEnd: .value("Thức dậy", seg.endOffsetHours),
                        width: .ratio(0.56)
                    )
                    .foregroundStyle(seg.kind == .main ? SleepTheme.sleepGradient : LinearGradient(colors: [SleepTheme.napCyan, SleepTheme.napCyan.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                    .cornerRadius(6)
                }
                .chartYScale(domain: sleepWindowYDomain)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: xAxisStride)) { value in
                        AxisValueLabel {
                            if let date = value.as(Date.self) {
                                Text(selectedRange == 7 ? SleepFormatting.formatWeekdayShort(date) : SleepFormatting.formatShortDay(date))
                                    .font(.caption2)
                                    .foregroundStyle(SleepTheme.textSecondary)
                            }
                        }
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading, values: .stride(by: 3.0)) { value in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                            .foregroundStyle(SleepTheme.cardStroke)
                        AxisValueLabel {
                            if let h = value.as(Double.self) {
                                Text(formatHourOffset(h))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(SleepTheme.textMuted)
                            }
                        }
                    }
                }
                .frame(height: 195)
            }
        }
        .nightCard()
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Toàn bộ nhật ký (\(viewModel.completedSessions.count))")
                    .font(.headline)
                    .foregroundStyle(SleepTheme.textPrimary)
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
                                .foregroundStyle(SleepTheme.textSecondary)
                            Spacer()
                            Text("Tổng: \(SleepFormatting.formatHours(group.totalHours, compact: true))")
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .foregroundStyle(SleepTheme.sleepIndigo)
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
            .foregroundStyle(SleepTheme.textMuted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text)
                .font(.caption2)
                .foregroundStyle(SleepTheme.textMuted)
        }
    }

    private func barColor(for hours: Double) -> Color {
        if hours == 0 { return SleepTheme.bgElevated }
        if hours >= viewModel.settings.targetSleepHours - 0.5 { return SleepTheme.healthyGreen }
        if hours >= 5.5 { return SleepTheme.warningYellow }
        return SleepTheme.alertRose
    }

    private func consistencyNote(_ dev: Int?) -> String {
        guard let dev else { return "Cần ≥ 2 ngày" }
        if dev <= 30 { return "Rất đều đặn" }
        if dev <= 60 { return "Khá ổn định" }
        return "Lệch nhịp nhiều"
    }

    private func consistencyColor(_ dev: Int?) -> Color {
        guard let dev else { return SleepTheme.textMuted }
        if dev <= 30 { return SleepTheme.healthyGreen }
        if dev <= 60 { return SleepTheme.warningYellow }
        return SleepTheme.alertRose
    }

    private func formatHourOffset(_ hours: Double) -> String {
        let mod = ((Int(hours.rounded()) % 24) + 24) % 24
        return String(format: "%02d:00", mod)
    }
}
