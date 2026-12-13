import Foundation
import WidgetKit

struct SleepWidgetEntry: TimelineEntry {
    let date: Date
    let activeInBedTime: Date?
    let activeEstimatedOnset: Date?
    let activeOnsetDelayMinutes: Int
    let isFallingAsleepPhase: Bool
    let lastActualSleepSeconds: TimeInterval?
    let lastSleepEfficiency: Double?
    let lastInBedTime: Date?
    let lastWakeTime: Date?
    let sevenDayAvgHours: Double
    let dailyBarHours: [Double]
    let targetHours: Double
    let defaultSOLMinutes: Int
    let paletteStyle: NightPaletteStyle

    var isSleeping: Bool {
        activeInBedTime != nil
    }

    static let sample = SleepWidgetEntry(
        date: Date(),
        activeInBedTime: nil,
        activeEstimatedOnset: nil,
        activeOnsetDelayMinutes: 20,
        isFallingAsleepPhase: false,
        lastActualSleepSeconds: 7.4 * 3600,
        lastSleepEfficiency: 92.0,
        lastInBedTime: Calendar.current.date(byAdding: .hour, value: -8, to: Date()),
        lastWakeTime: Calendar.current.date(byAdding: .minute, value: -35, to: Date()),
        sevenDayAvgHours: 7.3,
        dailyBarHours: [6.9, 7.5, 6.4, 7.8, 7.1, 8.0, 7.4],
        targetHours: 7.5,
        defaultSOLMinutes: 20,
        paletteStyle: .midnightIndigo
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
        let db = SleepStorageEngine.shared.loadDatabase()
        var entries: [SleepWidgetEntry] = [makeEntry(for: now, using: db)]

        // If user just went to bed and is in the SOL falling-asleep phase, schedule an automatic
        // timeline transition right at `estimatedSleepOnset` so the Widget flips seamlessly to "ĐANG NGỦ".
        if let active = db.sessions.first(where: { $0.isActive }),
           active.estimatedSleepOnset > now {
            let transitionDate = active.estimatedSleepOnset.addingTimeInterval(1)
            entries.append(makeEntry(for: transitionDate, using: db))
        }

        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: now)
            ?? now.addingTimeInterval(1800)
        let timeline = Timeline(entries: entries, policy: .after(nextRefresh))
        completion(timeline)
    }

    private func makeEntry(for date: Date, using preloadedDB: SleepDatabase? = nil) -> SleepWidgetEntry {
        let db = preloadedDB ?? SleepStorageEngine.shared.loadDatabase()
        let active = db.sessions.first(where: { $0.isActive })
        let latest = db.sessions.first(where: { !$0.isActive })
        let metrics = SleepAnalytics.summaryMetrics(
            from: db.sessions,
            lastDays: 7,
            targetSleepHours: db.settings.targetSleepHours,
            referenceDate: date
        )
        let daily = SleepAnalytics.dailyPoints(from: db.sessions, lastDays: 7, referenceDate: date)

        let fallingPhase: Bool = {
            guard let active else { return false }
            return date < active.estimatedSleepOnset
        }()

        return SleepWidgetEntry(
            date: date,
            activeInBedTime: active?.inBedTime,
            activeEstimatedOnset: active?.estimatedSleepOnset,
            activeOnsetDelayMinutes: active?.onsetDelayMinutes ?? db.settings.defaultOnsetDelayMinutes,
            isFallingAsleepPhase: fallingPhase,
            lastActualSleepSeconds: latest?.actualSleepSeconds(),
            lastSleepEfficiency: latest?.sleepEfficiencyPercent(),
            lastInBedTime: latest?.inBedTime,
            lastWakeTime: latest?.wakeTime,
            sevenDayAvgHours: metrics.averageDailyHours,
            dailyBarHours: daily.map(\.totalHours),
            targetHours: db.settings.targetSleepHours,
            defaultSOLMinutes: db.settings.defaultOnsetDelayMinutes,
            paletteStyle: db.settings.paletteStyle
        )
    }
}
