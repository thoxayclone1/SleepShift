import Foundation
import UserNotifications

enum NotificationHelper {
    static func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    static func scheduleForgottenWakeReminderIfNeeded(
        activeSession: SleepSession?,
        settings: UserSleepSettings
    ) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [AppConfig.forgottenWakeNotificationID])

        guard settings.forgottenWakeReminderEnabled,
              let active = activeSession else {
            return
        }

        let targetFireDate = active.estimatedSleepOnset.addingTimeInterval(settings.forgottenWakeReminderHours * 3600.0)
        let interval = targetFireDate.timeIntervalSinceNow
        guard interval > 60 else { return }

        let content = UNMutableNotificationContent()
        content.title = "Bạn đã thức dậy chưa?"
        content.body = "Nhịp Ngủ vẫn đang ghi giấc từ \(SleepFormatting.formatTime(active.inBedTime)). Chạm Widget hoặc mở app để ghi giờ dậy nhé."
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(
            identifier: AppConfig.forgottenWakeNotificationID,
            content: content,
            trigger: trigger
        )
        center.add(request)
    }

    static func cancelForgottenWakeReminder() {
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: [AppConfig.forgottenWakeNotificationID])
    }
}
