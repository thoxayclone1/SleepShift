import Foundation

enum SleepKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case main
    case nap

    var id: String { rawValue }

    var title: String {
        switch self {
        case .main: return "Giấc chính"
        case .nap: return "Ngủ phụ / Trưa"
        }
    }

    var shortTitle: String {
        switch self {
        case .main: return "Chính"
        case .nap: return "Phụ"
        }
    }

    var iconName: String {
        switch self {
        case .main: return "moon.stars.fill"
        case .nap: return "cloud.moon.fill"
        }
    }
}

enum WakeFeeling: Int, Codable, CaseIterable, Identifiable, Sendable {
    case great = 4
    case good = 3
    case tired = 2
    case exhausted = 1

    var id: Int { rawValue }

    var emoji: String {
        switch self {
        case .great: return "😌"
        case .good: return "🙂"
        case .tired: return "😪"
        case .exhausted: return "😫"
        }
    }

    var label: String {
        switch self {
        case .great: return "Rất tỉnh táo"
        case .good: return "Ổn định"
        case .tired: return "Hơi mệt"
        case .exhausted: return "Mệt mỏi"
        }
    }

    var shortLabel: String {
        switch self {
        case .great: return "Tỉnh táo"
        case .good: return "Ổn"
        case .tired: return "Hơi mệt"
        case .exhausted: return "Rất mệt"
        }
    }
}

enum NightPaletteStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case midnightIndigo
    case warmEmber

    var id: String { rawValue }

    var title: String {
        switch self {
        case .midnightIndigo: return "Đêm Chàm (OLED)"
        case .warmEmber: return "Ánh Đỏ Ấm (Bảo vệ Melatonin)"
        }
    }

    var subtitle: String {
        switch self {
        case .midnightIndigo: return "Xanh chàm sâu dịu mắt, hiện đại"
        case .warmEmber: return "Loại bỏ ánh sáng xanh cho phòng tối hoàn toàn"
        }
    }
}

/// Models a sleep episode following the clinical Consensus Sleep Diary (Carney et al., 2012):
/// - `inBedTime` (Lights-Out / Going to bed time)
/// - `onsetDelayMinutes` (SOL: Sleep Onset Latency — time taken to fall asleep)
/// - `awakeDuringNightMinutes` (WASO: Wake After Sleep Onset — optional middle-of-night wakefulness)
/// - `wakeTime` (Final awakening time)
/// Derived: TIB = wakeTime - inBedTime, TST = TIB - SOL - WASO, SE% = TST / TIB * 100.
struct SleepSession: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    var inBedTime: Date
    var wakeTime: Date?
    var onsetDelayMinutes: Int
    var awakeDuringNightMinutes: Int
    var kind: SleepKind
    var feeling: WakeFeeling?
    var note: String

    // Legacy aliases for clarity & compatibility
    var startTime: Date {
        get { inBedTime }
        set { inBedTime = newValue }
    }

    var endTime: Date? {
        get { wakeTime }
        set { wakeTime = newValue }
    }

    init(
        id: UUID = UUID(),
        inBedTime: Date,
        wakeTime: Date? = nil,
        onsetDelayMinutes: Int = 20,
        awakeDuringNightMinutes: Int = 0,
        kind: SleepKind = .main,
        feeling: WakeFeeling? = nil,
        note: String = ""
    ) {
        self.id = id
        self.inBedTime = inBedTime
        self.wakeTime = wakeTime
        self.onsetDelayMinutes = max(0, onsetDelayMinutes)
        self.awakeDuringNightMinutes = max(0, awakeDuringNightMinutes)
        self.kind = kind
        self.feeling = feeling
        self.note = note
    }

    enum CodingKeys: String, CodingKey {
        case id
        case inBedTime
        case startTime // Legacy v1.0 fallback
        case wakeTime
        case endTime   // Legacy v1.0 fallback
        case onsetDelayMinutes
        case awakeDuringNightMinutes
        case kind
        case feeling
        case note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        if let bed = try c.decodeIfPresent(Date.self, forKey: .inBedTime) {
            self.inBedTime = bed
        } else {
            self.inBedTime = try c.decode(Date.self, forKey: .startTime)
        }
        if let wake = try c.decodeIfPresent(Date.self, forKey: .wakeTime) {
            self.wakeTime = wake
        } else {
            self.wakeTime = try c.decodeIfPresent(Date.self, forKey: .endTime)
        }
        self.onsetDelayMinutes = max(0, try c.decodeIfPresent(Int.self, forKey: .onsetDelayMinutes) ?? 0)
        self.awakeDuringNightMinutes = max(0, try c.decodeIfPresent(Int.self, forKey: .awakeDuringNightMinutes) ?? 0)
        self.kind = try c.decodeIfPresent(SleepKind.self, forKey: .kind) ?? .main
        self.feeling = try c.decodeIfPresent(WakeFeeling.self, forKey: .feeling)
        self.note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(inBedTime, forKey: .inBedTime)
        try c.encodeIfPresent(wakeTime, forKey: .wakeTime)
        try c.encode(onsetDelayMinutes, forKey: .onsetDelayMinutes)
        try c.encode(awakeDuringNightMinutes, forKey: .awakeDuringNightMinutes)
        try c.encode(kind, forKey: .kind)
        try c.encodeIfPresent(feeling, forKey: .feeling)
        try c.encode(note, forKey: .note)
    }

    var isActive: Bool {
        wakeTime == nil
    }

    /// Estimated moment sleep actually began = inBedTime + Sleep Onset Latency (SOL).
    var estimatedSleepOnset: Date {
        inBedTime.addingTimeInterval(TimeInterval(onsetDelayMinutes * 60))
    }

    /// True if currently in bed and still within the estimated Sleep Onset Latency window.
    func isFallingAsleep(at referenceDate: Date = Date()) -> Bool {
        isActive && referenceDate < estimatedSleepOnset
    }

    /// Total Time in Bed (TIB) in seconds.
    func timeInBedSeconds(referenceDate: Date = Date()) -> TimeInterval {
        let end = wakeTime ?? referenceDate
        return max(0, end.timeIntervalSince(inBedTime))
    }

    /// Actual Total Sleep Time (TST) in seconds = max(0, TIB - SOL - WASO).
    func actualSleepSeconds(referenceDate: Date = Date()) -> TimeInterval {
        let tib = timeInBedSeconds(referenceDate: referenceDate)
        let awakeSeconds = TimeInterval((onsetDelayMinutes + awakeDuringNightMinutes) * 60)
        return max(0, tib - awakeSeconds)
    }

    var durationSeconds: TimeInterval {
        actualSleepSeconds()
    }

    var durationHours: Double {
        durationSeconds / 3600.0
    }

    var timeInBedHours: Double {
        timeInBedSeconds() / 3600.0
    }

    /// Clinical Sleep Efficiency (SE%) = (TST / TIB) * 100. Returns nil for very short sessions (< 15 min TIB).
    func sleepEfficiencyPercent(referenceDate: Date = Date()) -> Double? {
        let tib = timeInBedSeconds(referenceDate: referenceDate)
        guard tib >= 900 else { return nil }
        let tst = actualSleepSeconds(referenceDate: referenceDate)
        return min(100.0, max(0.0, (tst / tib) * 100.0))
    }

    /// Circadian Sleep Midpoint (halfway between estimatedSleepOnset and wakeTime).
    var sleepMidpoint: Date? {
        guard let wake = wakeTime else { return nil }
        let onset = min(estimatedSleepOnset, wake)
        return onset.addingTimeInterval(wake.timeIntervalSince(onset) / 2.0)
    }

    /// Anchor date used to group sessions by wake-up day (falls back to inBedTime if still sleeping).
    var anchorDate: Date {
        wakeTime ?? inBedTime
    }

    var anchorDayStart: Date {
        Calendar.current.startOfDay(for: anchorDate)
    }

    /// Checks whether this session's in-bed span overlaps another session.
    func overlaps(with other: SleepSession) -> Bool {
        guard id != other.id else { return false }
        let myEnd = wakeTime ?? Date()
        let otherEnd = other.wakeTime ?? Date()
        return inBedTime < otherEnd && other.inBedTime < myEnd
    }
}

struct UserSleepSettings: Codable, Equatable, Sendable {
    var targetSleepHours: Double
    var targetBedtimeMinutes: Int
    var targetWakeMinutes: Int
    var defaultOnsetDelayMinutes: Int
    var napOnsetDelayMinutes: Int
    var autoClassifyNap: Bool
    var forgottenWakeReminderEnabled: Bool
    var forgottenWakeReminderHours: Double
    var clockFreeNightShieldDefault: Bool
    var autoDetectForgottenSleepEnabled: Bool
    var paletteStyle: NightPaletteStyle
    var userHealthContext: String
    var pendingBrainDump: String

    static let `default` = UserSleepSettings(
        targetSleepHours: 7.5,
        targetBedtimeMinutes: 23 * 60,        // 23:00
        targetWakeMinutes: 6 * 60 + 30,       // 06:30
        defaultOnsetDelayMinutes: 20,         // Clinical average SOL ~20 min
        napOnsetDelayMinutes: 10,             // Short latency for daytime naps
        autoClassifyNap: true,
        forgottenWakeReminderEnabled: false,
        forgottenWakeReminderHours: 10.0,
        clockFreeNightShieldDefault: false,
        autoDetectForgottenSleepEnabled: true,
        paletteStyle: .midnightIndigo,
        userHealthContext: "",
        pendingBrainDump: ""
    )

    enum CodingKeys: String, CodingKey {
        case targetSleepHours
        case targetBedtimeMinutes
        case targetWakeMinutes
        case defaultOnsetDelayMinutes
        case napOnsetDelayMinutes
        case autoClassifyNap
        case forgottenWakeReminderEnabled
        case forgottenWakeReminderHours
        case clockFreeNightShieldDefault
        case autoDetectForgottenSleepEnabled
        case paletteStyle
        case userHealthContext
        case pendingBrainDump
    }

    init(
        targetSleepHours: Double,
        targetBedtimeMinutes: Int,
        targetWakeMinutes: Int,
        defaultOnsetDelayMinutes: Int,
        napOnsetDelayMinutes: Int,
        autoClassifyNap: Bool,
        forgottenWakeReminderEnabled: Bool,
        forgottenWakeReminderHours: Double,
        clockFreeNightShieldDefault: Bool,
        autoDetectForgottenSleepEnabled: Bool = true,
        paletteStyle: NightPaletteStyle,
        userHealthContext: String,
        pendingBrainDump: String
    ) {
        self.targetSleepHours = targetSleepHours
        self.targetBedtimeMinutes = targetBedtimeMinutes
        self.targetWakeMinutes = targetWakeMinutes
        self.defaultOnsetDelayMinutes = defaultOnsetDelayMinutes
        self.napOnsetDelayMinutes = napOnsetDelayMinutes
        self.autoClassifyNap = autoClassifyNap
        self.forgottenWakeReminderEnabled = forgottenWakeReminderEnabled
        self.forgottenWakeReminderHours = forgottenWakeReminderHours
        self.clockFreeNightShieldDefault = clockFreeNightShieldDefault
        self.autoDetectForgottenSleepEnabled = autoDetectForgottenSleepEnabled
        self.paletteStyle = paletteStyle
        self.userHealthContext = userHealthContext
        self.pendingBrainDump = pendingBrainDump
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = UserSleepSettings.default
        self.targetSleepHours = try c.decodeIfPresent(Double.self, forKey: .targetSleepHours) ?? d.targetSleepHours
        self.targetBedtimeMinutes = try c.decodeIfPresent(Int.self, forKey: .targetBedtimeMinutes) ?? d.targetBedtimeMinutes
        self.targetWakeMinutes = try c.decodeIfPresent(Int.self, forKey: .targetWakeMinutes) ?? d.targetWakeMinutes
        self.defaultOnsetDelayMinutes = try c.decodeIfPresent(Int.self, forKey: .defaultOnsetDelayMinutes) ?? d.defaultOnsetDelayMinutes
        self.napOnsetDelayMinutes = try c.decodeIfPresent(Int.self, forKey: .napOnsetDelayMinutes) ?? d.napOnsetDelayMinutes
        self.autoClassifyNap = try c.decodeIfPresent(Bool.self, forKey: .autoClassifyNap) ?? d.autoClassifyNap
        self.forgottenWakeReminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .forgottenWakeReminderEnabled) ?? d.forgottenWakeReminderEnabled
        self.forgottenWakeReminderHours = try c.decodeIfPresent(Double.self, forKey: .forgottenWakeReminderHours) ?? d.forgottenWakeReminderHours
        self.clockFreeNightShieldDefault = try c.decodeIfPresent(Bool.self, forKey: .clockFreeNightShieldDefault) ?? d.clockFreeNightShieldDefault
        self.autoDetectForgottenSleepEnabled = try c.decodeIfPresent(Bool.self, forKey: .autoDetectForgottenSleepEnabled) ?? d.autoDetectForgottenSleepEnabled
        self.paletteStyle = try c.decodeIfPresent(NightPaletteStyle.self, forKey: .paletteStyle) ?? d.paletteStyle
        self.userHealthContext = try c.decodeIfPresent(String.self, forKey: .userHealthContext) ?? d.userHealthContext
        self.pendingBrainDump = try c.decodeIfPresent(String.self, forKey: .pendingBrainDump) ?? d.pendingBrainDump
    }
}

struct SleepDatabase: Codable, Equatable, Sendable {
    var version: Int
    var sessions: [SleepSession]
    var settings: UserSleepSettings
    var lastUpdated: Date

    static let empty = SleepDatabase(
        version: 2,
        sessions: [],
        settings: .default,
        lastUpdated: Date()
    )
}

enum SleepFormatting {
    static let vietnameseLocale = Locale(identifier: "vi_VN")

    static func formatDuration(_ seconds: TimeInterval, compact: Bool = false) -> String {
        let totalMinutes = max(0, Int((seconds / 60.0).rounded()))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if compact {
            if hours == 0 {
                return "\(minutes)p"
            }
            if minutes == 0 {
                return "\(hours)g"
            }
            return "\(hours)g \(minutes)p"
        } else {
            if hours == 0 {
                return "\(minutes) phút"
            }
            if minutes == 0 {
                return "\(hours) giờ"
            }
            return "\(hours)g \(String(format: "%02d", minutes))p"
        }
    }

    static func formatHours(_ hours: Double, compact: Bool = false) -> String {
        formatDuration(hours * 3600.0, compact: compact)
    }

    static func formatTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = vietnameseLocale
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func formatMinutesOfDay(_ totalMinutes: Int) -> String {
        let normalized = ((totalMinutes % 1440) + 1440) % 1440
        let h = normalized / 60
        let m = normalized % 60
        return String(format: "%02d:%02d", h, m)
    }

    static func formatShortDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = vietnameseLocale
        formatter.dateFormat = "dd/MM"
        return formatter.string(from: date)
    }

    static func formatWeekdayShort(_ date: Date) -> String {
        let weekday = Calendar.current.component(.weekday, from: date)
        switch weekday {
        case 1: return "CN"
        case 2: return "T2"
        case 3: return "T3"
        case 4: return "T4"
        case 5: return "T5"
        case 6: return "T6"
        case 7: return "T7"
        default: return ""
        }
    }

    static func formatFullDate(_ date: Date) -> String {
        let weekday = formatWeekdayShort(date)
        return "\(weekday), \(formatShortDay(date))"
    }

    static func formatDayHeader(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) {
            return "Hôm nay • \(formatShortDay(date))"
        }
        if cal.isDateInYesterday(date) {
            return "Hôm qua • \(formatShortDay(date))"
        }
        let formatter = DateFormatter()
        formatter.locale = vietnameseLocale
        formatter.dateFormat = "dd/MM/yyyy"
        return "\(formatWeekdayShort(date)) • \(formatter.string(from: date))"
    }

    static func dateFromMinutesOfDay(_ minutes: Int, on referenceDay: Date = Date()) -> Date {
        let cal = Calendar.current
        let start = cal.startOfDay(for: referenceDay)
        let normalized = ((minutes % 1440) + 1440) % 1440
        return cal.date(byAdding: .minute, value: normalized, to: start) ?? start
    }

    static func minutesOfDay(from date: Date) -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }
}
