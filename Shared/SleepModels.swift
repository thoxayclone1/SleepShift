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
        case .good: return "Ổn"
        case .tired: return "Hơi mệt"
        case .exhausted: return "Rất mệt"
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

struct SleepSession: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    var startTime: Date
    var endTime: Date?
    var kind: SleepKind
    var feeling: WakeFeeling?
    var note: String

    init(
        id: UUID = UUID(),
        startTime: Date,
        endTime: Date? = nil,
        kind: SleepKind = .main,
        feeling: WakeFeeling? = nil,
        note: String = ""
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.kind = kind
        self.feeling = feeling
        self.note = note
    }

    var isActive: Bool {
        endTime == nil
    }

    func duration(referenceDate: Date = Date()) -> TimeInterval {
        let end = endTime ?? referenceDate
        return max(0, end.timeIntervalSince(startTime))
    }

    var durationSeconds: TimeInterval {
        duration()
    }

    var durationHours: Double {
        durationSeconds / 3600.0
    }

    /// Anchor date used to group sessions by wake-up day (falls back to startTime if still sleeping).
    var anchorDate: Date {
        endTime ?? startTime
    }

    var anchorDayStart: Date {
        Calendar.current.startOfDay(for: anchorDate)
    }
}

struct UserSleepSettings: Codable, Equatable, Sendable {
    var targetSleepHours: Double
    var targetBedtimeMinutes: Int
    var targetWakeMinutes: Int
    var autoClassifyNap: Bool
    var forgottenWakeReminderEnabled: Bool
    var forgottenWakeReminderHours: Double
    var userHealthContext: String

    static let `default` = UserSleepSettings(
        targetSleepHours: 7.5,
        targetBedtimeMinutes: 23 * 60,       // 23:00
        targetWakeMinutes: 6 * 60 + 30,      // 06:30
        autoClassifyNap: true,
        forgottenWakeReminderEnabled: false,
        forgottenWakeReminderHours: 10.0,
        userHealthContext: ""
    )
}

struct SleepDatabase: Codable, Equatable, Sendable {
    var version: Int
    var sessions: [SleepSession]
    var settings: UserSleepSettings
    var lastUpdated: Date

    static let empty = SleepDatabase(
        version: 1,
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

    static func formatSignedMinutes(_ minutes: Int) -> String {
        let absVal = abs(minutes)
        let h = absVal / 60
        let m = absVal % 60
        let prefix = minutes >= 0 ? "+" : "-"
        if h == 0 {
            return "\(prefix)\(m)p"
        }
        if m == 0 {
            return "\(prefix)\(h)g"
        }
        return "\(prefix)\(h)g \(m)p"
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
