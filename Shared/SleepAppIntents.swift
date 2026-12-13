import AppIntents
import Foundation
import WidgetKit

/// Primary interactive widget button intent: toggles between Sleeping and Awake.
struct ToggleSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Chuyển trạng thái Ngủ / Thức dậy"
    static var description = IntentDescription("Bắt đầu ghi giờ đi ngủ nếu đang thức, hoặc đánh dấu đã thức dậy nếu đang ngủ.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        _ = SleepStorageEngine.shared.toggleSleep(at: Date())
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// One-way intent ideal for Apple Shortcuts Automations (e.g., Sleep Focus turned ON).
struct StartSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Bắt đầu đi ngủ"
    static var description = IntentDescription("Ghi nhận mốc thời gian bắt đầu đi ngủ ngay bây giờ.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        if let active = SleepStorageEngine.shared.activeSession() {
            let startText = SleepFormatting.formatTime(active.startTime)
            return .result(dialog: IntentDialog("Bạn đã đánh dấu đi ngủ từ \(startText)."))
        }
        _ = SleepStorageEngine.shared.startSleep(at: now)
        WidgetCenter.shared.reloadAllTimelines()
        let timeText = SleepFormatting.formatTime(now)
        return .result(dialog: IntentDialog("Đã ghi nhận đi ngủ lúc \(timeText). Chúc bạn ngủ ngon!"))
    }
}

/// One-way intent ideal for Apple Shortcuts Automations (e.g., Morning Alarm stopped).
struct WakeUpIntent: AppIntent {
    static var title: LocalizedStringResource = "Đã thức dậy"
    static var description = IntentDescription("Kết thúc giấc ngủ đang ghi nhận và lưu thời lượng ngủ.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let now = Date()
        let result = SleepStorageEngine.shared.wakeUp(at: now)
        WidgetCenter.shared.reloadAllTimelines()
        if let completed = result.completed {
            let dur = SleepFormatting.formatDuration(completed.durationSeconds, compact: true)
            let wakeText = SleepFormatting.formatTime(now)
            return .result(dialog: IntentDialog("Chào buổi sáng! Đã ghi dậy lúc \(wakeText) (\(dur))."))
        } else {
            return .result(dialog: IntentDialog("Hiện không có giấc ngủ nào đang chạy."))
        }
    }
}

/// Quick intent for the medium widget to backdate bedtime by 15 minutes when currently sleeping.
struct BackdateActiveSleepIntent: AppIntent {
    static var title: LocalizedStringResource = "Lùi giờ bắt đầu ngủ 15 phút"
    static var description = IntentDescription("Lùi mốc giờ bắt đầu của giấc ngủ hiện tại sớm hơn 15 phút.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        _ = SleepStorageEngine.shared.adjustActiveStartTime(byMinutes: -15)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
