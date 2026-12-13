import Foundation
import WidgetKit

struct SleepWidgetEntry: TimelineEntry {
    let date: Date
    let activeStartTime: Date?
    let lastDurationSeconds: TimeInterval?
    let lastBedtime: Date?
    let lastWakeTime: Date?
    let sevenDayAvgHours: Double
    let dailyBarHours: [Double]
    let targetHours: Double

    var isSleeping: Bool {
        activeStartTime != nil
    }

    static let sample = SleepWidgetEntry(
        date: Date(),
        activeStartTime: nil,
        lastDurationSeconds: 7.4 * 3600,
        lastBedtime: Calendar.current.date(byAdding: .hour, value: -8, to: Date()),
        lastWakeTime: Calendar.current.date(byAdding: .minute, value: -35, to: Date()),
        sevenDayAvgHours: 7.2,
        dailyBarHours: [6.8, 7.5, 6.2, 7.8, 7.0, 8.1, 7.4],
        targetHours: 7.5
    )
}

struct SleepWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> SleepWidgetEntry {
        .sample
    }

    func getSnapshot(in context: Context, completion: @escaping (SleepWidgetEntry) -> Void) {
        if context.isPreview {
            completion(.sample)
        } else {
            completion(makeEntry(for: Date()))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SleepWidgetEntry>) -> Void) {
        let now = Date()
        let entry = makeEntry(for: now)
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now)
            ?? now.addingTimeInterval(1800)
        let timeline = Timeline(entries: [entry], policy: .after(nextRefresh))
        completion(timeline)
    }

    private func makeEntry(for date: Date) -> SleepWidgetEntry {
        let db = SleepStorageEngine.shared.loadDatabase()
        let active = db.sessions.first(where: { $0.isActive })
        let latest = db.sessions.first(where: { !$0.isActive })
        let metrics = SleepAnalytics.summaryMetrics(
            from: db.sessions,
            lastDays: 7,
            targetSleepHours: db.settings.targetSleepHours,
            referenceDate: date
        )
        let daily = SleepAnalytics.dailyPoints(from: db.sessions, lastDays: 7, referenceDate: date)

        return SleepWidgetEntry(
            date: date,
            activeStartTime: active?.startTime,
            lastDurationSeconds: latest?.durationSeconds,
            lastBedtime: latest?.startTime,
            lastWakeTime: latest?.endTime,
            sevenDayAvgHours: metrics.averageDailyHours,
            dailyBarHours: daily.map(\.totalHours),
            targetHours: db.settings.targetSleepHours
        )
    }
}
