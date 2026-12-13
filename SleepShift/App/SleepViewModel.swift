import Combine
import Foundation
import SwiftUI

@MainActor
final class SleepViewModel: ObservableObject {
    @Published private(set) var database: SleepDatabase
    @Published var dismissedCheckInSessionID: UUID?
    @Published var toastMessage: String?

    private let store = SleepStorageEngine.shared
    private var cancellables = Set<AnyCancellable>()
    private var toastTask: Task<Void, Never>?

    init() {
        self.database = SleepStorageEngine.shared.loadDatabase()
        DarwinNotificationRelay.shared.startListening()

        NotificationCenter.default.publisher(for: .sleepDataDidChangeExternally)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.reload()
            }
            .store(in: &cancellables)
    }

    var sessions: [SleepSession] {
        database.sessions
    }

    var settings: UserSleepSettings {
        database.settings
    }

    var activeSession: SleepSession? {
        database.sessions.first(where: { $0.isActive })
    }

    var completedSessions: [SleepSession] {
        database.sessions.filter { !$0.isActive }
    }

    var latestCompletedSession: SleepSession? {
        completedSessions.first
    }

    var isUsingAppGroup: Bool {
        store.isUsingAppGroup
    }

    /// Shows a lightweight post-wake check-in card for up to 3 hours after waking up if no feeling is logged yet.
    var recentCheckInCandidate: SleepSession? {
        guard activeSession == nil,
              let latest = latestCompletedSession,
              let end = latest.endTime,
              latest.feeling == nil,
              latest.id != dismissedCheckInSessionID,
              Date().timeIntervalSince(end) <= 3 * 3600 else {
            return nil
        }
        return latest
    }

    func reload() {
        let fresh = store.loadDatabase()
        if fresh != database {
            database = fresh
        }
        syncNotifications()
    }

    func startSleep(minutesAgo: Int = 0, kind: SleepKind? = nil) {
        let startDate = Date().addingTimeInterval(TimeInterval(-max(0, minutesAgo) * 60))
        let result = store.startSleep(at: startDate, kind: kind)
        database = result.database
        Haptics.impact(.medium)
        syncNotifications()
        if minutesAgo > 0 {
            showToast("Đã ghi đi ngủ từ \(SleepFormatting.formatTime(startDate))")
        } else {
            showToast("Chúc ngủ ngon • Bắt đầu lúc \(SleepFormatting.formatTime(startDate))")
        }
    }

    func wakeUp(at date: Date = Date()) {
        let result = store.wakeUp(at: date)
        database = result.database
        dismissedCheckInSessionID = nil
        Haptics.success()
        syncNotifications()
        if let completed = result.completed {
            let dur = SleepFormatting.formatDuration(completed.durationSeconds, compact: true)
            showToast("Chào buổi sáng • Bạn ngủ \(dur)")
        }
    }

    func toggleSleep() {
        if activeSession != nil {
            wakeUp()
        } else {
            startSleep()
        }
    }

    func adjustActiveStart(byMinutes delta: Int) {
        database = store.adjustActiveStartTime(byMinutes: delta)
        Haptics.impact(.light)
        syncNotifications()
        if let active = activeSession {
            showToast("Đã chỉnh giờ ngủ thành \(SleepFormatting.formatTime(active.startTime))")
        }
    }

    func cancelActiveSleep() {
        database = store.cancelActiveSleep()
        Haptics.warning()
        syncNotifications()
        showToast("Đã hủy giấc ngủ đang chạy")
    }

    func saveSession(_ session: SleepSession) {
        database = store.upsertSession(session)
        Haptics.success()
        syncNotifications()
        showToast("Đã lưu giấc ngủ")
    }

    func deleteSession(_ session: SleepSession) {
        database = store.deleteSession(id: session.id)
        Haptics.impact(.light)
        syncNotifications()
    }

    func updateQuickCheckIn(for session: SleepSession, feeling: WakeFeeling?, kind: SleepKind? = nil, note: String? = nil) {
        var copy = session
        if let feeling { copy.feeling = feeling }
        if let kind { copy.kind = kind }
        if let note { copy.note = note }
        database = store.upsertSession(copy)
        Haptics.impact(.light)
    }

    func updateSettings(_ mutateSettings: (inout UserSleepSettings) -> Void) {
        var copy = database.settings
        mutateSettings(&copy)
        database = store.updateSettings(copy)
        syncNotifications()
    }

    func exportJSONData() -> Data? {
        store.exportJSONData()
    }

    func exportCSVString() -> String {
        store.exportCSVString()
    }

    func importJSONData(_ data: Data) throws {
        database = try store.importJSONData(data)
        Haptics.success()
        syncNotifications()
        showToast("Đã khôi phục \(database.sessions.count) giấc ngủ")
    }

    func seedSampleSevenDays() {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let patterns: [(dayOffset: Int, bedOffsetMin: Int, wakeOffsetMin: Int, kind: SleepKind, feeling: WakeFeeling, note: String)] = [
            (-6, -35, 6 * 60 + 50, .main, .good, ""),
            (-5, 15, 7 * 60 + 40, .main, .good, "Làm việc hơi muộn"),
            (-4, 75, 8 * 60 + 30, .main, .tired, "Uống trà sữa tối"),
            (-3, 105, 8 * 60 + 15, .main, .tired, "Khó ngủ nhẹ"),
            (-3, 13 * 60 + 20, 14 * 60 + 0, .nap, .good, "Ngủ trưa bù"),
            (-2, 130, 9 * 60 + 10, .main, .good, "Cuối tuần ngủ nướng"),
            (-1, 95, 8 * 60 + 20, .main, .great, "Ngủ sâu"),
            (0, 60, 7 * 60 + 45, .main, .good, "")
        ]

        var generated: [SleepSession] = []
        for p in patterns {
            guard let anchorDay = cal.date(byAdding: .day, value: p.dayOffset, to: todayStart),
                  let start = cal.date(byAdding: .minute, value: p.bedOffsetMin, to: anchorDay),
                  let end = cal.date(byAdding: .minute, value: p.wakeOffsetMin, to: anchorDay),
                  end <= Date() else {
                continue
            }
            generated.append(
                SleepSession(
                    startTime: start,
                    endTime: end,
                    kind: p.kind,
                    feeling: p.feeling,
                    note: p.note
                )
            )
        }

        database = store.mutate { db in
            db.sessions.append(contentsOf: generated)
        }
        Haptics.success()
        showToast("Đã thêm \(generated.count) giấc ngủ mẫu 7 ngày")
    }

    func clearAllSessions() {
        database = store.mutate { db in
            db.sessions.removeAll()
        }
        Haptics.warning()
        syncNotifications()
        showToast("Đã xóa toàn bộ lịch sử ngủ")
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeInOut(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.25)) {
                    self?.toastMessage = nil
                }
            }
        }
    }

    private func syncNotifications() {
        NotificationHelper.scheduleForgottenWakeReminderIfNeeded(
            activeSession: activeSession,
            settings: settings
        )
    }
}
