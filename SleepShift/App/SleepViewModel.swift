import Combine
import Foundation
import SwiftUI

struct ToastNotice: Equatable {
    let id = UUID()
    let message: String
    let canUndo: Bool
}

@MainActor
final class SleepViewModel: ObservableObject {
    @Published private(set) var database: SleepDatabase
    @Published var selectedOnsetDelayMinutes: Int
    @Published var dismissedCheckInSessionID: UUID?
    @Published var toast: ToastNotice?
    @Published var isNightShieldActive: Bool = false
    @Published private(set) var autoDetectedCandidates: [DetectedSleepCandidate] = []
    @Published private(set) var autoDetectDiagnostics: [SourceDiagnostic] = []
    @Published private(set) var isScanningAutoSleep: Bool = false
    @Published var dismissedAutoCandidateIDs: Set<String> = []

    private enum UndoAction {
        case restoreSession(SleepSession)
    }

    private let store = SleepStorageEngine.shared
    private var cancellables = Set<AnyCancellable>()
    private var toastTask: Task<Void, Never>?
    private var lastAutoScanDate: Date?
    private var pendingUndo: UndoAction?

    init() {
        let initialDB = SleepStorageEngine.shared.loadDatabase()
        self.database = initialDB
        self.selectedOnsetDelayMinutes = initialDB.settings.defaultOnsetDelayMinutes
        DarwinNotificationRelay.shared.startListening()

        NotificationCenter.default.publisher(for: .sleepDataDidChangeExternally)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.reload()
            }
            .store(in: &cancellables)

        Task { [weak self] in
            await self?.runAutoSleepScanIfNeeded()
        }
    }

    var sessions: [SleepSession] {
        database.sessions
    }

    var settings: UserSleepSettings {
        database.settings
    }

    var palette: AppPalette {
        AppPalette.forStyle(database.settings.paletteStyle)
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

    /// Gentle post-wake subjective check-in card (shown up to 4 hours after waking if feeling isn't logged yet).
    var recentCheckInCandidate: SleepSession? {
        guard activeSession == nil,
              let latest = latestCompletedSession,
              let wake = latest.wakeTime,
              latest.feeling == nil,
              latest.id != dismissedCheckInSessionID,
              Date().timeIntervalSince(wake) <= 4 * 3600 else {
            return nil
        }
        return latest
    }

    /// Top unlogged forgotten-sleep suggestion shown automatically on TodayView when the user wakes up after passing out.
    var suggestedForgottenSleep: DetectedSleepCandidate? {
        guard settings.autoDetectForgottenSleepEnabled,
              activeSession == nil else {
            return nil
        }
        let now = Date()
        return autoDetectedCandidates.first { cand in
            guard !dismissedAutoCandidateIDs.contains(cand.id) else { return false }
            guard cand.durationSeconds >= 2.5 * 3600 else { return false }
            guard now.timeIntervalSince(cand.wakeTime) <= 6 * 3600 else { return false }
            return !sessions.contains(where: { cand.overlapsSignificantly(with: $0) })
        }
    }

    /// Unlogged detected windows (including shorter naps >= 90 min) shown inside the manual "Ngủ quên?" recovery sheet.
    var unloggedDetectedCandidates: [DetectedSleepCandidate] {
        autoDetectedCandidates.filter { cand in
            !sessions.contains(where: { cand.overlapsSignificantly(with: $0) })
        }
    }

    func reload() {
        let fresh = store.loadDatabase()
        if fresh != database {
            database = fresh
        }
        if activeSession == nil {
            isNightShieldActive = false
            Task { [weak self] in
                await self?.runAutoSleepScanIfNeeded()
            }
        }
        syncNotifications()
    }

    func runAutoSleepScanIfNeeded() async {
        guard settings.autoDetectForgottenSleepEnabled, activeSession == nil else { return }
        if let last = lastAutoScanDate, Date().timeIntervalSince(last) < 120 {
            return
        }
        await runAutoSleepScan(requestMotionPermission: false)
    }

    func runAutoSleepScan(requestMotionPermission: Bool = false) async {
        guard !isScanningAutoSleep else { return }
        isScanningAutoSleep = true
        defer { isScanningAutoSleep = false }

        let result = await AutoSleepDetector.scan(
            lookbackHours: 28.0,
            minGapMinutes: 90.0,
            requestMotionPermissionIfNeeded: requestMotionPermission
        )
        self.autoDetectedCandidates = result.candidates
        self.autoDetectDiagnostics = result.diagnostics
        self.lastAutoScanDate = result.scannedAt
    }

    func acceptDetectedCandidate(
        _ candidate: DetectedSleepCandidate,
        inBedTime: Date? = nil,
        wakeTime: Date? = nil,
        onsetDelayMinutes: Int? = nil,
        wasoMinutes: Int? = nil,
        kind: SleepKind? = nil,
        feeling: WakeFeeling? = nil,
        note: String? = nil
    ) {
        let start = inBedTime ?? candidate.inBedTime
        let end = wakeTime ?? candidate.wakeTime
        let sol = onsetDelayMinutes ?? candidate.suggestedOnsetDelayMinutes
        let waso = wasoMinutes ?? candidate.estimatedBriefWakeMinutes
        let finalNote: String = {
            let trimmed = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
            return "Ngủ quên (tự dò: \(candidate.source.title))"
        }()

        let session = SleepSession(
            inBedTime: start,
            wakeTime: end,
            onsetDelayMinutes: sol,
            awakeDuringNightMinutes: waso,
            kind: kind ?? candidate.suggestedKind,
            feeling: feeling,
            note: finalNote
        )
        saveSession(session)
        dismissedAutoCandidateIDs.insert(candidate.id)
    }

    func dismissDetectedCandidate(_ candidate: DetectedSleepCandidate) {
        dismissedAutoCandidateIDs.insert(candidate.id)
    }

    func startSleep(onsetDelayMinutes: Int? = nil, kind: SleepKind? = nil, note: String? = nil) {
        let chosenSOL = onsetDelayMinutes ?? (
            kind == .nap ? settings.napOnsetDelayMinutes : selectedOnsetDelayMinutes
        )
        let result = store.startSleep(
            at: Date(),
            onsetDelayMinutes: chosenSOL,
            kind: kind,
            initialNote: note
        )
        database = result.database
        if settings.clockFreeNightShieldDefault {
            isNightShieldActive = true
        }
        Haptics.impact(.medium)
        syncNotifications()

        let bedTxt = SleepFormatting.formatTime(result.started.inBedTime)
        let onsetTxt = SleepFormatting.formatTime(result.started.estimatedSleepOnset)
        if result.started.onsetDelayMinutes > 0 {
            showToast("Lên giường \(bedTxt) • Vào giấc ~\(onsetTxt) (+\(result.started.onsetDelayMinutes)p)")
        } else {
            showToast("Chúc ngủ ngon • Ghi nhận lúc \(bedTxt)")
        }
    }

    func wakeUp(at date: Date = Date()) {
        let res = store.wakeUp(at: date)
        database = res.database
        isNightShieldActive = false
        dismissedCheckInSessionID = nil
        syncNotifications()

        switch res.result {
        case .completed(let session):
            Haptics.success()
            let tst = SleepFormatting.formatDuration(session.actualSleepSeconds(), compact: true)
            showToast("Chào buổi sáng • Ngủ thực ~\(tst)")
        case .discardedTooShort:
            Haptics.warning()
            showToast("Phiên dưới 3 phút đã được hủy tự động")
        case .noActiveSession:
            break
        }
    }

    func adjustActiveOnsetDelay(byMinutes delta: Int) {
        database = store.adjustActiveOnsetDelay(byMinutes: delta)
        Haptics.impact(.light)
        syncNotifications()
        if let active = activeSession {
            showToast("Vào giấc dự kiến: \(SleepFormatting.formatTime(active.estimatedSleepOnset)) (+\(active.onsetDelayMinutes)p)")
        }
    }

    func setActiveOnsetDelay(minutes: Int) {
        database = store.setActiveOnsetDelay(minutes: minutes)
        Haptics.impact(.light)
        syncNotifications()
        if let active = activeSession {
            showToast("Đã đặt thời gian vào giấc +\(active.onsetDelayMinutes)p")
        }
    }

    func addActiveWASO(minutes: Int) {
        database = store.addActiveWASO(minutes: minutes)
        Haptics.impact(.light)
        if let active = activeSession {
            showToast("Đã ghi tỉnh giữa đêm tổng \(active.awakeDuringNightMinutes)p")
        }
    }

    func cancelActiveSleep() {
        let res = store.cancelActiveSleep()
        database = res.database
        isNightShieldActive = false
        Haptics.warning()
        syncNotifications()
        if let removed = res.cancelled {
            pendingUndo = .restoreSession(removed)
            showToast("Đã hủy phiên ngủ hiện tại", canUndo: true)
        }
    }

    func saveSession(_ session: SleepSession) {
        database = store.upsertSession(session)
        Haptics.success()
        syncNotifications()
        showToast("Đã lưu giấc ngủ")
    }

    func deleteSession(_ session: SleepSession) {
        let res = store.deleteSession(id: session.id)
        database = res.database
        Haptics.impact(.light)
        syncNotifications()
        if let removed = res.deleted {
            pendingUndo = .restoreSession(removed)
            showToast("Đã xóa giấc ngủ", canUndo: true)
        }
    }

    func undoLastAction() {
        guard let action = pendingUndo else { return }
        pendingUndo = nil
        switch action {
        case .restoreSession(let session):
            database = store.upsertSession(session)
            Haptics.success()
            syncNotifications()
            showToast("Đã khôi phục giấc ngủ")
        }
    }

    func findOverlappingSession(for candidate: SleepSession) -> SleepSession? {
        sessions.first { $0.overlaps(with: candidate) }
    }

    func updateQuickCheckIn(
        for session: SleepSession,
        feeling: WakeFeeling? = nil,
        onsetDelayMinutes: Int? = nil,
        wasoMinutes: Int? = nil,
        kind: SleepKind? = nil,
        note: String? = nil
    ) {
        var copy = session
        if let feeling { copy.feeling = feeling }
        if let onsetDelayMinutes { copy.onsetDelayMinutes = max(0, onsetDelayMinutes) }
        if let wasoMinutes { copy.awakeDuringNightMinutes = max(0, wasoMinutes) }
        if let kind { copy.kind = kind }
        if let note { copy.note = note }
        database = store.upsertSession(copy)
        Haptics.impact(.light)
    }

    func updateSettings(_ mutateSettings: (inout UserSleepSettings) -> Void) {
        let oldDefaultSOL = database.settings.defaultOnsetDelayMinutes
        var copy = database.settings
        mutateSettings(&copy)
        database = store.updateSettings(copy)
        if copy.defaultOnsetDelayMinutes != oldDefaultSOL {
            selectedOnsetDelayMinutes = copy.defaultOnsetDelayMinutes
        }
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
        selectedOnsetDelayMinutes = database.settings.defaultOnsetDelayMinutes
        Haptics.success()
        syncNotifications()
        showToast("Đã khôi phục \(database.sessions.count) giấc ngủ")
    }

    func seedSampleSevenDays() {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let patterns: [(dayOffset: Int, bedMin: Int, wakeMin: Int, sol: Int, waso: Int, kind: SleepKind, feeling: WakeFeeling, note: String)] = [
            (-6, -45, 6 * 60 + 55, 20, 0, .main, .great, "Ngủ sâu, sáng rất khỏe"),
            (-5, 0, 7 * 60 + 35, 20, 0, .main, .good, "Làm việc hơi muộn"),
            (-4, 55, 8 * 60 + 25, 30, 15, .main, .tired, "Uống cà phê lúc 16h"),
            (-3, 80, 8 * 60 + 10, 25, 10, .main, .tired, "Hơi khó vào giấc"),
            (-3, 13 * 60 + 15, 13 * 60 + 55, 10, 0, .nap, .good, "Ngủ trưa ngắn"),
            (-2, 125, 9 * 60 + 35, 20, 0, .main, .good, "Cuối tuần thức khuya"),
            (-1, 100, 9 * 60 + 15, 15, 0, .main, .great, "Cuối tuần ngủ bù"),
            (0, 45, 7 * 60 + 50, 20, 0, .main, .good, "")
        ]

        var generated: [SleepSession] = []
        for p in patterns {
            guard let anchorDay = cal.date(byAdding: .day, value: p.dayOffset, to: todayStart),
                  let inBed = cal.date(byAdding: .minute, value: p.bedMin, to: anchorDay),
                  let wake = cal.date(byAdding: .minute, value: p.wakeMin, to: anchorDay),
                  wake <= Date() else {
                continue
            }
            generated.append(
                SleepSession(
                    inBedTime: inBed,
                    wakeTime: wake,
                    onsetDelayMinutes: p.sol,
                    awakeDuringNightMinutes: p.waso,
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
        showToast("Đã thêm \(generated.count) giấc mẫu chuẩn CSD 7 ngày")
    }

    func clearAllSessions() {
        database = store.mutate { db in
            db.sessions.removeAll()
        }
        isNightShieldActive = false
        Haptics.warning()
        syncNotifications()
        showToast("Đã xóa toàn bộ lịch sử ngủ")
    }

    func showToast(_ message: String, canUndo: Bool = false) {
        toastTask?.cancel()
        if !canUndo {
            pendingUndo = nil
        }
        withAnimation(.easeInOut(duration: 0.2)) {
            toast = ToastNotice(message: message, canUndo: canUndo)
        }
        let durationNs: UInt64 = canUndo ? 5_000_000_000 : 2_800_000_000
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: durationNs)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.25)) {
                    self?.toast = nil
                    self?.pendingUndo = nil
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
