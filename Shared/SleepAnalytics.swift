import Foundation

struct DailySleepPoint: Identifiable, Sendable {
    var id: Date { day }
    let day: Date
    let label: String
    let weekdayLabel: String
    let mainHours: Double
    let napHours: Double
    let totalHours: Double
    let sessionCount: Int
}

struct SleepWindowSegment: Identifiable, Sendable {
    let id: UUID
    let day: Date
    let dayLabel: String
    let startOffsetHours: Double
    let endOffsetHours: Double
    let kind: SleepKind
    let startTime: Date
    let endTime: Date
}

struct SleepSummaryMetrics: Sendable {
    let rangeDays: Int
    let loggedDaysCount: Int
    let totalSessionsCount: Int
    let mainSessionsCount: Int
    let napSessionsCount: Int
    let averageDailyHours: Double
    let averageMainHours: Double
    let totalSleepDebtHours: Double
    let averageBedtimeMinutes: Int?
    let averageWakeMinutes: Int?
    let bedtimeDeviationMinutes: Int?
    let wakeDeviationMinutes: Int?
    let tiredCount: Int
}

enum PromptMode: String, CaseIterable, Identifiable, Sendable {
    case shiftSchedule
    case healthReview
    case rawLog

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shiftSchedule: return "Đổi lịch ngủ"
        case .healthReview: return "Đánh giá sức khỏe"
        case .rawLog: return "Bảng nhật ký"
        }
    }

    var subtitle: String {
        switch self {
        case .shiftSchedule:
            return "Lập lộ trình dịch chuyển giờ ngủ từng ngày theo lịch làm việc mới"
        case .healthReview:
            return "Phân tích nợ ngủ, độ lệch nhịp sinh học và sức khỏe gần đây"
        case .rawLog:
            return "Chỉ xuất dữ liệu giờ ngủ gọn gàng để bạn tự hỏi AI theo ý muốn"
        }
    }

    var iconName: String {
        switch self {
        case .shiftSchedule: return "arrow.triangle.2.circlepath"
        case .healthReview: return "heart.text.square.fill"
        case .rawLog: return "tablecells"
        }
    }
}

struct ShiftGoalConfig: Equatable, Sendable {
    var targetBedtimeMinutes: Int
    var targetWakeMinutes: Int
    var targetSleepHours: Double
    var switchStartDate: Date
    var shiftNote: String
}

enum SleepAnalytics {
    /// Returns completed sessions whose anchorDate falls within the last `days` calendar days (including today).
    static func completedSessions(in sessions: [SleepSession], lastDays days: Int, referenceDate: Date = Date()) -> [SleepSession] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: referenceDate)
        guard let windowStart = cal.date(byAdding: .day, value: -(max(1, days) - 1), to: todayStart),
              let windowEnd = cal.date(byAdding: .day, value: 1, to: todayStart) else {
            return []
        }

        return sessions
            .filter { session in
                guard let end = session.endTime else { return false }
                return end >= windowStart && end < windowEnd
            }
            .sorted { $0.startTime < $1.startTime }
    }

    static func dailyPoints(from sessions: [SleepSession], lastDays days: Int, referenceDate: Date = Date()) -> [DailySleepPoint] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: referenceDate)
        let completed = completedSessions(in: sessions, lastDays: days, referenceDate: referenceDate)

        var grouped: [Date: [SleepSession]] = [:]
        for session in completed {
            let day = cal.startOfDay(for: session.anchorDate)
            grouped[day, default: []].append(session)
        }

        var result: [DailySleepPoint] = []
        for offset in stride(from: -(max(1, days) - 1), through: 0, by: 1) {
            guard let day = cal.date(byAdding: .day, value: offset, to: todayStart) else { continue }
            let daySessions = grouped[day] ?? []
            let mainH = daySessions.filter { $0.kind == .main }.reduce(0.0) { $0 + $1.durationHours }
            let napH = daySessions.filter { $0.kind == .nap }.reduce(0.0) { $0 + $1.durationHours }
            let totalH = mainH + napH

            let label = days <= 7 ? SleepFormatting.formatWeekdayShort(day) : SleepFormatting.formatShortDay(day)
            result.append(
                DailySleepPoint(
                    day: day,
                    label: label,
                    weekdayLabel: SleepFormatting.formatWeekdayShort(day),
                    mainHours: mainH,
                    napHours: napH,
                    totalHours: totalH,
                    sessionCount: daySessions.count
                )
            )
        }
        return result
    }

    static func sleepWindowSegments(from sessions: [SleepSession], lastDays days: Int, referenceDate: Date = Date()) -> [SleepWindowSegment] {
        let cal = Calendar.current
        let completed = completedSessions(in: sessions, lastDays: days, referenceDate: referenceDate)

        return completed.compactMap { session in
            guard let end = session.endTime else { return nil }
            let dayStart = cal.startOfDay(for: end)
            let startOffset = session.startTime.timeIntervalSince(dayStart) / 3600.0
            let endOffset = end.timeIntervalSince(dayStart) / 3600.0
            let clampedStart = max(-12.0, min(24.0, startOffset))
            let clampedEnd = max(clampedStart + 0.15, min(24.0, endOffset))
            let label = days <= 7 ? SleepFormatting.formatWeekdayShort(dayStart) : SleepFormatting.formatShortDay(dayStart)
            return SleepWindowSegment(
                id: session.id,
                day: dayStart,
                dayLabel: label,
                startOffsetHours: clampedStart,
                endOffsetHours: clampedEnd,
                kind: session.kind,
                startTime: session.startTime,
                endTime: end
            )
        }
    }

    static func summaryMetrics(
        from sessions: [SleepSession],
        lastDays days: Int,
        targetSleepHours: Double,
        referenceDate: Date = Date()
    ) -> SleepSummaryMetrics {
        let completed = completedSessions(in: sessions, lastDays: days, referenceDate: referenceDate)
        let daily = dailyPoints(from: sessions, lastDays: days, referenceDate: referenceDate)
        let loggedDays = daily.filter { $0.sessionCount > 0 }

        let totalHoursAllDays = loggedDays.reduce(0.0) { $0 + $1.totalHours }
        let avgDaily = loggedDays.isEmpty ? 0.0 : totalHoursAllDays / Double(loggedDays.count)

        let mainSessions = completed.filter { $0.kind == .main }
        let napSessions = completed.filter { $0.kind == .nap }
        let avgMain = mainSessions.isEmpty
            ? 0.0
            : mainSessions.reduce(0.0) { $0 + $1.durationHours } / Double(mainSessions.count)

        // Sleep debt across logged days (positive = owed sleep, negative = surplus)
        let debt = loggedDays.reduce(0.0) { acc, day in
            acc + (targetSleepHours - day.totalHours)
        }

        // Use main sessions for circadian bedtime/wake averages; fall back to all completed if no main
        let circadianPool = mainSessions.isEmpty ? completed : mainSessions
        let bedMinutes = circadianPool.map { SleepFormatting.minutesOfDay(from: $0.startTime) }
        let wakeMinutes = circadianPool.compactMap { $0.endTime }.map { SleepFormatting.minutesOfDay(from: $0) }

        let avgBed = circularMeanMinutes(bedMinutes)
        let avgWake = circularMeanMinutes(wakeMinutes)
        let bedDev = avgBed.flatMap { circularMeanAbsoluteDeviation(bedMinutes, mean: $0) }
        let wakeDev = avgWake.flatMap { circularMeanAbsoluteDeviation(wakeMinutes, mean: $0) }

        let tiredCount = completed.filter { $0.feeling == .tired || $0.feeling == .exhausted }.count

        return SleepSummaryMetrics(
            rangeDays: days,
            loggedDaysCount: loggedDays.count,
            totalSessionsCount: completed.count,
            mainSessionsCount: mainSessions.count,
            napSessionsCount: napSessions.count,
            averageDailyHours: avgDaily,
            averageMainHours: avgMain,
            totalSleepDebtHours: debt,
            averageBedtimeMinutes: avgBed,
            averageWakeMinutes: avgWake,
            bedtimeDeviationMinutes: bedDev,
            wakeDeviationMinutes: wakeDev,
            tiredCount: tiredCount
        )
    }

    /// Circular mean in minutes of day [0, 1440), so 23:30 and 00:30 average to 00:00.
    static func circularMeanMinutes(_ minutesList: [Int]) -> Int? {
        guard !minutesList.isEmpty else { return nil }
        var sinSum = 0.0
        var cosSum = 0.0
        let twoPi = 2.0 * Double.pi
        for m in minutesList {
            let angle = (Double(((m % 1440) + 1440) % 1440) / 1440.0) * twoPi
            sinSum += sin(angle)
            cosSum += cos(angle)
        }
        var meanAngle = atan2(sinSum, cosSum)
        if meanAngle < 0 {
            meanAngle += twoPi
        }
        let result = Int(((meanAngle / twoPi) * 1440.0).rounded()) % 1440
        return result
    }

    /// Circular mean absolute deviation in minutes [0, 720].
    static func circularMeanAbsoluteDeviation(_ minutesList: [Int], mean: Int) -> Int? {
        guard minutesList.count >= 2 else { return nil }
        let total = minutesList.reduce(0.0) { acc, value in
            let diff = abs(value - mean)
            let shortest = min(diff, 1440 - diff)
            return acc + Double(shortest)
        }
        return Int((total / Double(minutesList.count)).rounded())
    }

    /// Shortest signed circular difference from `current` to `target` in minutes (-720...+720).
    /// Negative means moving earlier; positive means moving later.
    static func shortestCircularShiftMinutes(from current: Int, to target: Int) -> Int {
        var diff = ((target - current) % 1440 + 1440) % 1440
        if diff > 720 {
            diff -= 1440
        }
        return diff
    }

    static func buildAIPrompt(
        mode: PromptMode,
        sessions: [SleepSession],
        days: Int,
        settings: UserSleepSettings,
        shiftGoal: ShiftGoalConfig,
        referenceDate: Date = Date()
    ) -> String {
        let completed = completedSessions(in: sessions, lastDays: days, referenceDate: referenceDate)
        let metrics = summaryMetrics(
            from: sessions,
            lastDays: days,
            targetSleepHours: settings.targetSleepHours,
            referenceDate: referenceDate
        )

        var lines: [String] = []

        switch mode {
        case .shiftSchedule:
            lines.append("Tôi cần bạn đóng vai chuyên gia về giấc ngủ & nhịp sinh học (circadian rhythm) để giúp tôi điều chỉnh giờ ngủ sang lịch làm việc mới một cách an toàn, ít mệt mỏi và tốt cho sức khỏe.")
            lines.append("")
        case .healthReview:
            lines.append("Hãy đóng vai chuyên gia sức khỏe giấc ngủ, phân tích chi tiết nhật ký giấc ngủ gần đây của tôi và đưa ra nhận xét thực tế, dễ áp dụng.")
            lines.append("")
        case .rawLog:
            lines.append("# Nhật ký giấc ngủ \(days) ngày gần nhất")
            lines.append("")
        }

        // Section 1: Sleep log table
        lines.append("## 1. Nhật ký giấc ngủ (\(days) ngày gần nhất)")
        if completed.isEmpty {
            lines.append("- (Chưa có giấc ngủ nào được ghi nhận trong \(days) ngày qua)")
        } else {
            lines.append("| Ngày thức dậy | Đi ngủ | Thức dậy | Thời lượng | Loại | Cảm giác | Ghi chú |")
            lines.append("|---|---|---|---|---|---|---|")
            for session in completed {
                guard let end = session.endTime else { continue }
                let dayStr = SleepFormatting.formatFullDate(end)
                let startStr = SleepFormatting.formatTime(session.startTime)
                let endStr = SleepFormatting.formatTime(end)
                let crossesDay = !Calendar.current.isDate(session.startTime, inSameDayAs: end)
                let startDisplay = crossesDay ? "\(startStr) (hôm trước)" : startStr
                let durStr = SleepFormatting.formatDuration(session.durationSeconds, compact: true)
                let kindStr = session.kind.shortTitle
                let feelingStr = session.feeling.map { "\($0.emoji) \($0.shortLabel)" } ?? "-"
                let cleanNote = session.note.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "|", with: "/")
                    .replacingOccurrences(of: "\n", with: " ")
                let noteStr = cleanNote.isEmpty ? "-" : cleanNote
                lines.append("| \(dayStr) | \(startDisplay) | \(endStr) | \(durStr) | \(kindStr) | \(feelingStr) | \(noteStr) |")
            }
        }

        // Section 2: Computed stats
        lines.append("")
        lines.append("## 2. Thống kê tổng hợp (\(metrics.loggedDaysCount)/\(days) ngày có dữ liệu)")
        lines.append("- Tổng số giấc đã ghi: \(metrics.totalSessionsCount) (\(metrics.mainSessionsCount) giấc chính, \(metrics.napSessionsCount) giấc phụ/ngủ trưa)")
        lines.append("- Thời lượng ngủ trung bình/ngày: \(SleepFormatting.formatHours(metrics.averageDailyHours, compact: true)) (mục tiêu cá nhân: \(SleepFormatting.formatHours(settings.targetSleepHours, compact: true)))")
        if let avgBed = metrics.averageBedtimeMinutes {
            let devText = metrics.bedtimeDeviationMinutes.map { " (dao động TB ±\($0) phút)" } ?? ""
            lines.append("- Giờ đi ngủ trung bình: \(SleepFormatting.formatMinutesOfDay(avgBed))\(devText)")
        }
        if let avgWake = metrics.averageWakeMinutes {
            let devText = metrics.wakeDeviationMinutes.map { " (dao động TB ±\($0) phút)" } ?? ""
            lines.append("- Giờ thức dậy trung bình: \(SleepFormatting.formatMinutesOfDay(avgWake))\(devText)")
        }
        if metrics.loggedDaysCount > 0 {
            if metrics.totalSleepDebtHours > 0.25 {
                lines.append("- Ước tính nợ ngủ tích lũy: thiếu \(SleepFormatting.formatHours(metrics.totalSleepDebtHours, compact: true)) trong \(metrics.loggedDaysCount) ngày")
            } else if metrics.totalSleepDebtHours < -0.25 {
                lines.append("- Ước tính quỹ ngủ: dư \(SleepFormatting.formatHours(abs(metrics.totalSleepDebtHours), compact: true)) so với mục tiêu")
            } else {
                lines.append("- Ước tính quỹ ngủ: cân bằng so với mục tiêu")
            }
        }
        if metrics.tiredCount > 0 {
            lines.append("- Số lần đánh dấu mệt/rất mệt khi thức dậy: \(metrics.tiredCount)")
        }

        let profileContext = settings.userHealthContext.trimmingCharacters(in: .whitespacesAndNewlines)
        if !profileContext.isEmpty {
            lines.append("- Thông tin cá nhân: \(profileContext)")
        }

        // Mode-specific section
        switch mode {
        case .shiftSchedule:
            let cal = Calendar.current
            let todayStart = cal.startOfDay(for: referenceDate)
            let targetStart = cal.startOfDay(for: shiftGoal.switchStartDate)
            let daysRemaining = max(1, cal.dateComponents([.day], from: todayStart, to: targetStart).day ?? 1)

            lines.append("")
            lines.append("## 3. Mục tiêu lịch ngủ mới")
            lines.append("- Giờ muốn đi ngủ mới: \(SleepFormatting.formatMinutesOfDay(shiftGoal.targetBedtimeMinutes))")
            lines.append("- Giờ cần thức dậy mới: \(SleepFormatting.formatMinutesOfDay(shiftGoal.targetWakeMinutes))")
            lines.append("- Thời lượng ngủ mong muốn: \(SleepFormatting.formatHours(shiftGoal.targetSleepHours, compact: true))/ngày")
            lines.append("- Ngày bắt đầu áp dụng lịch mới: \(SleepFormatting.formatFullDate(shiftGoal.switchStartDate)) (còn \(daysRemaining) ngày kể từ hôm nay \(SleepFormatting.formatFullDate(referenceDate)))")

            if let avgWake = metrics.averageWakeMinutes {
                let shiftMin = shortestCircularShiftMinutes(from: avgWake, to: shiftGoal.targetWakeMinutes)
                if shiftMin != 0 {
                    let direction = shiftMin < 0 ? "sớm hơn" : "muộn hơn"
                    lines.append("- Độ lệch giờ thức dậy cần dịch chuyển: \(direction) \(SleepFormatting.formatDuration(TimeInterval(abs(shiftMin) * 60), compact: true)) so với trung bình hiện tại")
                } else {
                    lines.append("- Độ lệch giờ thức dậy: gần như trùng với giờ hiện tại")
                }
            }

            let extraNote = shiftGoal.shiftNote.trimmingCharacters(in: .whitespacesAndNewlines)
            if !extraNote.isEmpty {
                lines.append("- Bối cảnh đổi lịch: \(extraNote)")
            }

            lines.append("")
            lines.append("## 4. Yêu cầu cho AI")
            lines.append("1. **Đánh giá nhanh 3-5 dòng** về tình trạng giấc ngủ & sức khỏe của tôi trong \(days) ngày qua (nợ ngủ, độ đều đặn, dấu hiệu mệt mỏi).")
            lines.append("2. **Lập bảng lộ trình dịch chuyển giờ ngủ từng ngày** từ hôm nay đến ngày \(SleepFormatting.formatFullDate(shiftGoal.switchStartDate)) (và 2 ngày duy trì sau đó), gồm: Ngày, Giờ lên giường, Giờ dậy, Khung giờ đón ánh sáng mạnh / tránh ánh sáng xanh, Giờ cắt caffeine, và Gợi ý ngủ trưa ngắn (nếu cần).")
            lines.append("3. **Mẹo chống lệch nhịp & bảo vệ sức khỏe**: nên xử lý thế nào nếu có 1 đêm khó ngủ vào giờ sớm hơn, và dấu hiệu cảnh báo cần chú ý.")
            lines.append("Trình bày bằng tiếng Việt, ngắn gọn, rõ ràng, dễ làm theo.")

        case .healthReview:
            lines.append("")
            lines.append("## 3. Yêu cầu phân tích")
            lines.append("1. Đánh giá chất lượng, thời lượng, nợ ngủ và độ ổn định nhịp sinh học trong \(days) ngày qua.")
            lines.append("2. Chỉ ra các thói quen hoặc khung giờ bất thường có thể ảnh hưởng đến sức khỏe (tim mạch, tập trung, mệt mỏi ban ngày).")
            lines.append("3. Đề xuất 3–5 điều chỉnh nhỏ, thực tế nhất mà tôi có thể áp dụng ngay từ tối nay.")
            lines.append("Trình bày ngắn gọn, trực diện bằng tiếng Việt.")

        case .rawLog:
            break
        }

        return lines.joined(separator: "\n")
    }
}
