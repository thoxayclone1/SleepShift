import AppIntents
import Foundation
import WidgetKit

/// Primary interactive widget button intent: toggles between Sleeping and Awake.
/// Uses the user's configured default Sleep Onset Latency (SOL) automatically when starting sleep.
struct ToggleSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Chuyển trạng thái Ngủ / Thức dậy"
    static var description = IntentDescription("Ghi nhận lên giường đi ngủ (tự cộng thời gian vào giấc mặc định), hoặc đánh dấu đã thức dậy.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        _ = SleepStorageEngine.shared.toggleSleep(at: Date())
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// One-way intent ideal for Apple Shortcuts Automations (e.g., Sleep Focus ON).
struct StartSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Bắt đầu đi ngủ"
    static var description = IntentDescription("Ghi nhận mốc lên giường tắt máy và tự cộng thời gian vào giấc dự kiến.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        if let active = SleepStorageEngine.shared.activeSession() {
            let onsetText = SleepFormatting.formatTime(active.estimatedSleepOnset)
            return .result(dialog: IntentDialog("Bạn đang trong giấc ngủ (dự kiến vào giấc lúc \(onsetText))."))
        }
        let res = SleepStorageEngine.shared.startSleep(at: now)
        WidgetCenter.shared.reloadAllTimelines()
        let bedText = SleepFormatting.formatTime(res.started.inBedTime)
        let onsetText = SleepFormatting.formatTime(res.started.estimatedSleepOnset)
        return .result(dialog: IntentDialog("Đã ghi lên giường lúc \(bedText), dự kiến vào giấc ~\(onsetText) (+\(res.started.onsetDelayMinutes)p). Chúc ngủ ngon!"))
    }
}

/// One-way intent ideal for Apple Shortcuts Automations (e.g., Morning Alarm stopped).
struct WakeUpIntent: AppIntent {
    static var title: LocalizedStringResource = "Đã thức dậy"
    static var description = IntentDescription("Kết thúc giấc ngủ đang chạy và tính thời lượng ngủ thực tế (đã trừ thời gian vào giấc).")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        let res = SleepStorageEngine.shared.wakeUp(at: now)
        WidgetCenter.shared.reloadAllTimelines()
        switch res.result {
        case .completed(let session):
            let tst = SleepFormatting.formatDuration(session.actualSleepSeconds(), compact: true)
            let wakeText = SleepFormatting.formatTime(now)
            return .result(dialog: IntentDialog("Chào buổi sáng! Dậy lúc \(wakeText), ngủ thực ~\(tst)."))
        case .discardedTooShort:
            return .result(dialog: IntentDialog("Phiên dưới 3 phút đã được hủy tự động."))
        case .noActiveSession:
            return .result(dialog: IntentDialog("Hiện không có giấc ngủ nào đang chạy."))
        }
    }
}

/// Interactive widget secondary action while sleeping: adds +10 minutes to Sleep Onset Latency if still tossing and turning.
struct AddOnsetDelayIntent: AppIntent {
    static var title: LocalizedStringResource = "Thêm 10 phút vào giấc"
    static var description = IntentDescription("Cộng thêm 10 phút vào thời gian vào giấc (SOL) nếu bạn chưa ngủ được.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        _ = SleepStorageEngine.shared.adjustActiveOnsetDelay(byMinutes: 10)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
