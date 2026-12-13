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
    /// Estimated actual sleep onset offset in hours relative to anchor day 00:00.
    let startOffsetHours: Double
    /// Wake-up time offset in hours relative to anchor day 00:00.
    let endOffsetHours: Double
    let kind: SleepKind
    let inBedTime: Date
    let sleepOnsetTime: Date
    let wakeTime: Date
}

struct SleepCycleOption: Identifiable, Sendable {
    let id: Int
    let cycles: Int
    let sleepHours: Double
    let wakeTime: Date
    let label: String
    let isRecommended: Bool
}

struct DailyBiologicalAnchors: Sendable {
    let wakeMinutes: Int
    let morningLightEndMinutes: Int
    let caffeineCutoffMinutes: Int
    let dimLightMinutes: Int
    let lightsOutMinutes: Int
    let estimatedOnsetMinutes: Int
    let estimatedCBTMinMinutes: Int
}

struct SleepSummaryMetrics: Sendable {
    let rangeDays: Int
    let loggedDaysCount: Int
    let totalSessionsCount: Int
    let mainSessionsCount: Int
    let napSessionsCount: Int
    let averageDailyHours: Double
    let averageMainHours: Double
    let averageTimeInBedHours: Double
    let averageSleepEfficiency: Double?
    let averageOnsetLatencyMinutes: Int?
    let averageWASOMinutes: Int?
    let totalSleepDebtHours: Double
    let averageInBedMinutes: Int?
    let averageSleepOnsetMinutes: Int?
    let averageWakeMinutes: Int?
    let averageSleepMidpointMinutes: Int?
    let estimatedCBTMinMinutes: Int?
    let socialJetlagMinutes: Int?
    let bedtimeDeviationMinutes: Int?
    let wakeDeviationMinutes: Int?
    let tiredCount: Int
}

enum PromptMode: String, CaseIterable, Identifiable, Sendable {
    case shiftSchedule
    case healthReview
    case cbtiAnalysis
    case rawLog

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shiftSchedule: return "Đổi lịch"
        case .healthReview: return "Sức khỏe"
        case .cbtiAnalysis: return "CBT-I"
        case .rawLog: return "Nhật ký"
        }
    }

    var subtitle: String {
        switch self {
        case .shiftSchedule:
            return "Lộ trình dịch chuyển nhịp sinh học từng ngày theo chuẩn ánh sáng & caffeine"
        case .healthReview:
            return "Phân tích nợ ngủ, Social Jetlag, hiệu suất ngủ và sức khỏe tổng quát"
        case .cbtiAnalysis:
            return "Xuất chuẩn Consensus Sleep Diary (TIB, SOL, WASO, TST, SE%) để tư vấn khó ngủ"
        case .rawLog:
            return "Chỉ xuất bảng số liệu đầy đủ để bạn tự đặt câu hỏi theo ý muốn"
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
    /// Returns completed sessions whose wake-up day falls within the last `days` calendar days (including today).
    static func completedSessions(in sessions: [SleepSession], lastDays days: Int, referenceDate: Date = Date()) -> [SleepSession] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: referenceDate)
        guard let windowStart = cal.date(byAdding: .day, value: -(max(1, days) - 1), to: todayStart),
              let windowEnd = cal.date(byAdding: .day, value: 1, to: todayStart) else {
            return []
        }

        return sessions
            .filter { session in
                guard let wake = session.wakeTime else { return false }
                return wake >= windowStart && wake < windowEnd
            }
            .sorted { $0.inBedTime < $1.inBedTime }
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
            guard let wake = session.wakeTime else { return nil }
            let dayStart = cal.startOfDay(for: wake)
            let onset = min(session.estimatedSleepOnset, wake)
            let startOffset = onset.timeIntervalSince(dayStart) / 3600.0
            let endOffset = wake.timeIntervalSince(dayStart) / 3600.0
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
                inBedTime: session.inBedTime,
                sleepOnsetTime: onset,
                wakeTime: wake
            )
        }
    }

    /// Computes optimal 90-minute ultradian sleep cycle wake times when going to bed right now with `onsetDelayMinutes`.
    static func suggestedWakeOptions(from inBedTime: Date = Date(), onsetDelayMinutes: Int) -> [SleepCycleOption] {
        let onset = inBedTime.addingTimeInterval(TimeInterval(max(0, onsetDelayMinutes) * 60))
        let cycleSpecs: [(cycles: Int, hours: Double, label: String, recommended: Bool)] = [
            (4, 6.0, "4 chu kỳ (6g)", false),
            (5, 7.5, "5 chu kỳ (7g30)", true),
            (6, 9.0, "6 chu kỳ (9g)", false)
        ]
        return cycleSpecs.map { spec in
            SleepCycleOption(
                id: spec.cycles,
                cycles: spec.cycles,
                sleepHours: spec.hours,
                wakeTime: onset.addingTimeInterval(spec.hours * 3600.0),
                label: spec.label,
                isRecommended: spec.recommended
            )
        }
    }

    /// Reverse calculator: given desired wake time and SOL, recommends lights-out times for 4, 5, and 6 cycles.
    static func suggestedBedtimeOptions(forWakeTime wakeTime: Date, onsetDelayMinutes: Int) -> [SleepCycleOption] {
        let solSeconds = TimeInterval(max(0, onsetDelayMinutes) * 60)
        let cycleSpecs: [(cycles: Int, hours: Double, label: String, recommended: Bool)] = [
            (6, 9.0, "6 chu kỳ (9g ngủ)", false),
            (5, 7.5, "5 chu kỳ (7g30 ngủ)", true),
            (4, 6.0, "4 chu kỳ (6g ngủ)", false)
        ]
        return cycleSpecs.map { spec in
            let lightsOut = wakeTime.addingTimeInterval(-(spec.hours * 3600.0 + solSeconds))
            return SleepCycleOption(
                id: spec.cycles,
                cycles: spec.cycles,
                sleepHours: spec.hours,
                wakeTime: lightsOut,
                label: spec.label,
                isRecommended: spec.recommended
            )
        }
    }

    /// Daily circadian anchors derived from either recent 7-day average wake/bedtime or target settings.
    static func biologicalAnchors(from metrics: SleepSummaryMetrics, settings: UserSleepSettings) -> DailyBiologicalAnchors {
        let wake = metrics.averageWakeMinutes ?? settings.targetWakeMinutes
        let onset = metrics.averageSleepOnsetMinutes ?? ((settings.targetBedtimeMinutes + settings.defaultOnsetDelayMinutes) % 1440)
        let lightsOut = ((onset - settings.defaultOnsetDelayMinutes) % 1440 + 1440) % 1440
        let lightEnd = (wake + 60) % 1440
        // Clinical caffeine half-life ~5-6h -> cutoff ~9h before target sleep onset
        let caffeineCutoff = ((onset - 9 * 60) % 1440 + 1440) % 1440
        let dimLight = ((lightsOut - 60) % 1440 + 1440) % 1440
        // Core body temperature minimum (CBTmin) typically occurs ~2h before habitual wake time
        let cbtMin = ((wake - 120) % 1440 + 1440) % 1440

        return DailyBiologicalAnchors(
            wakeMinutes: wake,
            morningLightEndMinutes: lightEnd,
            caffeineCutoffMinutes: caffeineCutoff,
            dimLightMinutes: dimLight,
            lightsOutMinutes: lightsOut,
            estimatedOnsetMinutes: onset,
            estimatedCBTMinMinutes: cbtMin
        )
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
        let circadianPool = mainSessions.isEmpty ? completed : mainSessions

        let avgMain = mainSessions.isEmpty
            ? 0.0
            : mainSessions.reduce(0.0) { $0 + $1.durationHours } / Double(mainSessions.count)

        let avgTIB = circadianPool.isEmpty
            ? 0.0
            : circadianPool.reduce(0.0) { $0 + $1.timeInBedHours } / Double(circadianPool.count)

        let efficiencies = circadianPool.compactMap { $0.sleepEfficiencyPercent() }
        let avgSE = efficiencies.isEmpty ? nil : efficiencies.reduce(0.0, +) / Double(efficiencies.count)

        let avgSOL: Int? = circadianPool.isEmpty
            ? nil
            : Int((Double(circadianPool.reduce(0) { $0 + $1.onsetDelayMinutes }) / Double(circadianPool.count)).rounded())

        let avgWASO: Int? = circadianPool.isEmpty
            ? nil
            : Int((Double(circadianPool.reduce(0) { $0 + $1.awakeDuringNightMinutes }) / Double(circadianPool.count)).rounded())

        let debt = loggedDays.reduce(0.0) { acc, day in
            acc + (targetSleepHours - day.totalHours)
        }

        let inBedMinutes = circadianPool.map { SleepFormatting.minutesOfDay(from: $0.inBedTime) }
        let onsetMinutes = circadianPool.map { SleepFormatting.minutesOfDay(from: $0.estimatedSleepOnset) }
        let wakeMinutes = circadianPool.compactMap { $0.wakeTime }.map { SleepFormatting.minutesOfDay(from: $0) }
        let midpointMinutes = circadianPool.compactMap { $0.sleepMidpoint }.map { SleepFormatting.minutesOfDay(from: $0) }

        let avgInBed = circularMeanMinutes(inBedMinutes)
        let avgOnset = circularMeanMinutes(onsetMinutes)
        let avgWake = circularMeanMinutes(wakeMinutes)
        let avgMidpoint = circularMeanMinutes(midpointMinutes)
        let estimatedCBTMin = avgWake.map { (($0 - 120) % 1440 + 1440) % 1440 }

        let bedDev = avgOnset.flatMap { circularMeanAbsoluteDeviation(onsetMinutes, mean: $0) }
        let wakeDev = avgWake.flatMap { circularMeanAbsoluteDeviation(wakeMinutes, mean: $0) }

        // Social Jetlag: |MS_weekend - MS_weekday| (Roenneberg et al.)
        let cal = Calendar.current
        let weekdayMidpoints = circadianPool.compactMap { session -> Int? in
            guard let mid = session.sleepMidpoint, let wake = session.wakeTime else { return nil }
            let wd = cal.component(.weekday, from: wake) // 1 = Sun, 7 = Sat
            return (wd == 1 || wd == 7) ? nil : SleepFormatting.minutesOfDay(from: mid)
        }
        let weekendMidpoints = circadianPool.compactMap { session -> Int? in
            guard let mid = session.sleepMidpoint, let wake = session.wakeTime else { return nil }
            let wd = cal.component(.weekday, from: wake)
            return (wd == 1 || wd == 7) ? SleepFormatting.minutesOfDay(from: mid) : nil
        }
        let socialJetlag: Int? = {
            guard let wkMean = circularMeanMinutes(weekdayMidpoints),
                  let weMean = circularMeanMinutes(weekendMidpoints) else {
                return nil
            }
            return abs(shortestCircularShiftMinutes(from: wkMean, to: weMean))
        }()

        let tiredCount = completed.filter { $0.feeling == .tired || $0.feeling == .exhausted }.count

        return SleepSummaryMetrics(
            rangeDays: days,
            loggedDaysCount: loggedDays.count,
            totalSessionsCount: completed.count,
            mainSessionsCount: mainSessions.count,
            napSessionsCount: napSessions.count,
            averageDailyHours: avgDaily,
            averageMainHours: avgMain,
            averageTimeInBedHours: avgTIB,
            averageSleepEfficiency: avgSE,
            averageOnsetLatencyMinutes: avgSOL,
            averageWASOMinutes: avgWASO,
            totalSleepDebtHours: debt,
            averageInBedMinutes: avgInBed,
            averageSleepOnsetMinutes: avgOnset,
            averageWakeMinutes: avgWake,
            averageSleepMidpointMinutes: avgMidpoint,
            estimatedCBTMinMinutes: estimatedCBTMin,
            socialJetlagMinutes: socialJetlag,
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
        return Int(((meanAngle / twoPi) * 1440.0).rounded()) % 1440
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
    /// Negative = Phase Advance (earlier); Positive = Phase Delay (later).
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
            lines.append("Hãy đóng vai chuyên gia y học giấc ngủ & nhịp sinh học (Chronobiology) giúp tôi lập kế hoạch dịch chuyển giờ ngủ sang lịch làm việc mới một cách khoa học, an toàn theo đường cong đáp ứng pha (Phase Response Curve) và bảo vệ sức khỏe.")
            lines.append("")
        case .healthReview:
            lines.append("Hãy đóng vai chuyên gia sức khỏe giấc ngủ & tâm lý hành vi (CBT-I), phân tích nhật ký giấc ngủ chuẩn Consensus Sleep Diary gần đây của tôi và đưa ra khuyến nghị thực tế, tránh gây lo âu không cần thiết.")
            lines.append("")
        case .cbtiAnalysis:
            lines.append("Hãy đóng vai chuyên gia trị liệu hành vi nhận thức cho mất ngủ (CBT-I). Dưới đây là nhật ký giấc ngủ theo chuẩn Consensus Sleep Diary (TIB, SOL, WASO, TST, SE%) của tôi. Hãy đánh giá hiệu suất giấc ngủ, thời gian vào giấc, tình trạng thức giấc giữa đêm và đề xuất điều chỉnh cửa sổ ngủ (Sleep Window) an toàn.")
            lines.append("")
        case .rawLog:
            lines.append("# Nhật ký giấc ngủ chuẩn Consensus Sleep Diary (\(days) ngày gần nhất)")
            lines.append("")
        }

        // Section 1: Detailed Consensus Sleep Diary Table
        lines.append("## 1. Nhật ký giấc ngủ (\(days) ngày gần nhất)")
        if completed.isEmpty {
            lines.append("- (Chưa có giấc ngủ hoàn tất trong \(days) ngày qua)")
        } else {
            lines.append("| Ngày dậy | Lên giường | Vào giấc (~SOL) | Thức dậy | Ngủ thực (TST) | Hiệu suất (SE) | Tỉnh đêm (WASO) | Loại | Cảm giác | Ghi chú |")
            lines.append("|---|---|---|---|---|---|---|---|---|---|")
            for session in completed {
                guard let wake = session.wakeTime else { continue }
                let dayStr = SleepFormatting.formatFullDate(wake)
                let crossesDay = !Calendar.current.isDate(session.inBedTime, inSameDayAs: wake)
                let bedStr = SleepFormatting.formatTime(session.inBedTime) + (crossesDay ? " (-1d)" : "")
                let onsetStr = "\(SleepFormatting.formatTime(session.estimatedSleepOnset)) (+\(session.onsetDelayMinutes)p)"
                let wakeStr = SleepFormatting.formatTime(wake)
                let tstStr = SleepFormatting.formatDuration(session.actualSleepSeconds(), compact: true)
                let seStr = session.sleepEfficiencyPercent().map { "\(Int($0.rounded()))%" } ?? "-"
                let wasoStr = session.awakeDuringNightMinutes > 0 ? "\(session.awakeDuringNightMinutes)p" : "0p"
                let kindStr = session.kind.shortTitle
                let feelingStr = session.feeling.map { "\($0.emoji) \($0.shortLabel)" } ?? "-"
                let cleanNote = session.note
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "|", with: "/")
                    .replacingOccurrences(of: "\n", with: " ")
                let noteStr = cleanNote.isEmpty ? "-" : cleanNote
                lines.append("| \(dayStr) | \(bedStr) | \(onsetStr) | \(wakeStr) | \(tstStr) | \(seStr) | \(wasoStr) | \(kindStr) | \(feelingStr) | \(noteStr) |")
            }
        }

        // Section 2: Clinical & Circadian Biomarkers
        lines.append("")
        lines.append("## 2. Chỉ số sinh học & thống kê (\(metrics.loggedDaysCount)/\(days) ngày có ghi)")
        lines.append("- Tổng số giấc: \(metrics.totalSessionsCount) (\(metrics.mainSessionsCount) giấc chính, \(metrics.napSessionsCount) giấc phụ)")
        lines.append("- Thời lượng ngủ thực TB/ngày (TST): \(SleepFormatting.formatHours(metrics.averageDailyHours, compact: true)) | Trên giường TB (TIB): \(SleepFormatting.formatHours(metrics.averageTimeInBedHours, compact: true)) | Mục tiêu: \(SleepFormatting.formatHours(settings.targetSleepHours, compact: true))")
        if let se = metrics.averageSleepEfficiency {
            let solTxt = metrics.averageOnsetLatencyMinutes.map { "\($0)p" } ?? "-"
            let wasoTxt = metrics.averageWASOMinutes.map { "\($0)p" } ?? "0p"
            lines.append("- Hiệu suất giấc ngủ TB (SE): \(Int(se.rounded()))% (chuẩn khỏe ≥85%) | Vào giấc TB (SOL): \(solTxt) | Tỉnh giữa đêm TB (WASO): \(wasoTxt)")
        }
        if let avgInBed = metrics.averageInBedMinutes, let avgOnset = metrics.averageSleepOnsetMinutes {
            let devTxt = metrics.bedtimeDeviationMinutes.map { " (dao động ±\($0)p)" } ?? ""
            lines.append("- Giờ lên giường TB: \(SleepFormatting.formatMinutesOfDay(avgInBed)) → Vào giấc TB: \(SleepFormatting.formatMinutesOfDay(avgOnset))\(devTxt)")
        }
        if let avgWake = metrics.averageWakeMinutes {
            let devTxt = metrics.wakeDeviationMinutes.map { " (dao động ±\($0)p)" } ?? ""
            lines.append("- Giờ thức dậy TB: \(SleepFormatting.formatMinutesOfDay(avgWake))\(devTxt)")
        }
        if let mid = metrics.averageSleepMidpointMinutes, let cbtMin = metrics.estimatedCBTMinMinutes {
            lines.append("- Điểm giữa giấc ngủ (Sleep Midpoint): \(SleepFormatting.formatMinutesOfDay(mid)) | Ước tính đáy thân nhiệt sinh học (CBTmin): ~\(SleepFormatting.formatMinutesOfDay(cbtMin))")
        }
        if let sjl = metrics.socialJetlagMinutes {
            lines.append("- Lệch nhịp cuối tuần (Social Jetlag): \(SleepFormatting.formatDuration(TimeInterval(sjl * 60), compact: true))")
        }
        if metrics.loggedDaysCount > 0 {
            if metrics.totalSleepDebtHours > 0.25 {
                lines.append("- Ước tính nợ ngủ tích lũy: thiếu \(SleepFormatting.formatHours(metrics.totalSleepDebtHours, compact: true)) trong \(metrics.loggedDaysCount) ngày")
            } else if metrics.totalSleepDebtHours < -0.25 {
                lines.append("- Quỹ ngủ: dư \(SleepFormatting.formatHours(abs(metrics.totalSleepDebtHours), compact: true)) so với mục tiêu")
            } else {
                lines.append("- Quỹ ngủ: cân bằng so với mục tiêu")
            }
        }
        if metrics.tiredCount > 0 {
            lines.append("- Số lần đánh dấu hơi mệt/rất mệt khi dậy: \(metrics.tiredCount)")
        }

        let profileContext = settings.userHealthContext.trimmingCharacters(in: .whitespacesAndNewlines)
        if !profileContext.isEmpty {
            lines.append("- Hồ sơ cá nhân: \(profileContext)")
        }

        switch mode {
        case .shiftSchedule:
            let cal = Calendar.current
            let todayStart = cal.startOfDay(for: referenceDate)
            let targetStart = cal.startOfDay(for: shiftGoal.switchStartDate)
            let daysRemaining = max(1, cal.dateComponents([.day], from: todayStart, to: targetStart).day ?? 1)
            let plannedLightsOut = ((shiftGoal.targetBedtimeMinutes - settings.defaultOnsetDelayMinutes) % 1440 + 1440) % 1440

            lines.append("")
            lines.append("## 3. Mục tiêu chuyển đổi lịch ngủ")
            lines.append("- Giờ cần vào giấc mới: \(SleepFormatting.formatMinutesOfDay(shiftGoal.targetBedtimeMinutes)) (tức lên giường tắt máy lúc ~\(SleepFormatting.formatMinutesOfDay(plannedLightsOut)) với thời gian vào giấc ~\(settings.defaultOnsetDelayMinutes)p)")
            lines.append("- Giờ cần thức dậy mới: \(SleepFormatting.formatMinutesOfDay(shiftGoal.targetWakeMinutes))")
            lines.append("- Thời lượng ngủ thực mong muốn: \(SleepFormatting.formatHours(shiftGoal.targetSleepHours, compact: true))/ngày")
            lines.append("- Ngày bắt đầu lịch mới: \(SleepFormatting.formatFullDate(shiftGoal.switchStartDate)) (còn \(daysRemaining) ngày kể từ hôm nay \(SleepFormatting.formatFullDate(referenceDate)))")

            if let avgWake = metrics.averageWakeMinutes {
                let shiftMin = shortestCircularShiftMinutes(from: avgWake, to: shiftGoal.targetWakeMinutes)
                if shiftMin != 0 {
                    let phaseType = shiftMin < 0 ? "Đẩy sớm (Phase Advance — cần dịch từ từ ~30-60p/ngày)" : "Lùi muộn (Phase Delay — dễ hơn, ~60-120p/ngày)"
                    lines.append("- Hướng & biên độ dịch chuyển: \(phaseType), lệch \(SleepFormatting.formatDuration(TimeInterval(abs(shiftMin) * 60), compact: true))")
                } else {
                    lines.append("- Độ lệch giờ dậy: gần như trùng lịch hiện tại")
                }
            }

            let extraNote = shiftGoal.shiftNote.trimmingCharacters(in: .whitespacesAndNewlines)
            if !extraNote.isEmpty {
                lines.append("- Bối cảnh chuyển lịch: \(extraNote)")
            }

            lines.append("")
            lines.append("## 4. Yêu cầu cho AI")
            lines.append("1. **Đánh giá ngắn gọn (3–5 dòng)** tình trạng hiện tại (TST, hiệu suất SE%, SOL, nợ ngủ, độ lệch nhịp sinh học & Social Jetlag nếu có).")
            lines.append("2. **Bảng lộ trình dịch chuyển từng ngày** từ hôm nay đến ngày \(SleepFormatting.formatFullDate(shiftGoal.switchStartDate)) (+2 ngày ổn định), gồm các cột: Ngày | Giờ tắt máy lên giường (đã trừ SOL) | Giờ vào giấc dự kiến | Giờ dậy | Khung giờ đón ánh sáng mạnh (sau CBTmin) & tránh ánh sáng xanh | Giờ cắt caffeine | Ngủ trưa chiến lược (nếu cần, ≤25p).")
            lines.append("3. **Phương án dự phòng & sức khỏe**: xử lý sao nếu 1 đêm bị trằn trọc không ngủ sớm được (theo nguyên tắc CBT-I không nằm ép ngủ), và dấu hiệu sức khỏe cần để ý.")
            lines.append("Trình bày tiếng Việt súc tích, khoa học, thực tế dễ làm theo.")

        case .healthReview:
            lines.append("")
            lines.append("## 3. Yêu cầu phân tích")
            lines.append("1. Đánh giá tổng thể giấc ngủ và sức khỏe qua TST, SE%, SOL, WASO, Sleep Midpoint và Social Jetlag.")
            lines.append("2. So sánh giữa chỉ số số học và cảm nhận chủ quan khi thức dậy của tôi.")
            lines.append("3. Đề xuất 3–5 thay đổi nhỏ, có tác động cao nhất và dễ duy trì nhất từ tối nay.")
            lines.append("Trình bày bằng tiếng Việt điềm tĩnh, khoa học, dễ hiểu.")

        case .cbtiAnalysis:
            lines.append("")
            lines.append("## 3. Yêu cầu phân tích CBT-I")
            lines.append("1. Đánh giá 3 chỉ số cốt lõi: Thời gian vào giấc (SOL), Tỉnh giấc giữa đêm (WASO) và Hiệu suất giấc ngủ (SE% = TST/TIB).")
            lines.append("2. Nhận diện dấu hiệu nghiêng về khó vào giấc, khó duy trì giấc, hay giờ ngủ không đều.")
            lines.append("3. Đề xuất giờ dậy cố định (Anchor Wake Time), cửa sổ thời gian nằm trên giường hợp lý (không dưới 5.5 giờ), nguyên tắc kiểm soát kích thích (Stimulus Control) và mẹo giảm lo âu trước khi ngủ.")
            lines.append("Lưu ý: trả lời mang tính tham khảo giáo dục sức khỏe, ngắn gọn bằng tiếng Việt.")

        case .rawLog:
            break
        }

        return lines.joined(separator: "\n")
    }
}
