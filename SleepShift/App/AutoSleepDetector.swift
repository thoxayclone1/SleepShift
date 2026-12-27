import CoreMotion
import Foundation

enum AutoSleepSource: String, Sendable {
    case powerlogBattery
    case screenTime
    case biomeScreenAndApp
    case coreDuetKnowledgeC
    case coreMotionStationary

    var title: String {
        switch self {
        case .powerlogBattery: return "Pin iPhone 24h (Powerlog)"
        case .screenTime: return "Thời gian sử dụng (Screen Time)"
        case .biomeScreenAndApp: return "Màn hình tắt & App iOS (Biome)"
        case .coreDuetKnowledgeC: return "Lịch sử màn hình (CoreDuet)"
        case .coreMotionStationary: return "Cảm biến bất động (CoreMotion)"
        }
    }

    var shortBadge: String {
        switch self {
        case .powerlogBattery: return "Rất chính xác • Pin / Màn hình iOS"
        case .screenTime: return "Chính xác cao • Thời gian sử dụng"
        case .biomeScreenAndApp: return "Chính xác cao • Khóa màn hình iOS"
        case .coreDuetKnowledgeC: return "Chính xác cao • Hệ thống CoreDuet"
        case .coreMotionStationary: return "Ước tính • Cảm biến đặt máy"
        }
    }

    var iconName: String {
        switch self {
        case .powerlogBattery: return "battery.100percent.bolt"
        case .screenTime: return "hourglass.circle.fill"
        case .biomeScreenAndApp: return "iphone.gen3.slash"
        case .coreDuetKnowledgeC: return "lock.display"
        case .coreMotionStationary: return "gyroscope"
        }
    }

    var priority: Int {
        switch self {
        case .powerlogBattery: return 5
        case .screenTime: return 4
        case .biomeScreenAndApp: return 3
        case .coreDuetKnowledgeC: return 2
        case .coreMotionStationary: return 1
        }
    }
}

struct DetectedSleepCandidate: Identifiable, Equatable, Sendable {
    let id: String
    let inBedTime: Date
    let wakeTime: Date
    let suggestedOnsetDelayMinutes: Int
    let estimatedBriefWakeMinutes: Int
    let briefGlanceCount: Int
    let source: AutoSleepSource
    let detailSummary: String

    var durationSeconds: TimeInterval {
        max(0, wakeTime.timeIntervalSince(inBedTime))
    }

    var durationHours: Double {
        durationSeconds / 3600.0
    }

    var suggestedKind: SleepKind {
        let startHour = Calendar.current.component(.hour, from: inBedTime)
        if durationHours < 3.0 && startHour >= 9 && startHour <= 17 {
            return .nap
        }
        return .main
    }

    func overlapsSignificantly(with session: SleepSession) -> Bool {
        let sStart = session.inBedTime
        let sEnd = session.wakeTime ?? Date()
        let overlapStart = max(inBedTime, sStart)
        let overlapEnd = min(wakeTime, sEnd)
        return overlapEnd.timeIntervalSince(overlapStart) >= 25 * 60
    }
}

struct SourceDiagnostic: Identifiable, Sendable {
    let id: String
    let name: String
    let available: Bool
    let eventCount: Int
    let summary: String
}

struct AutoSleepScanResult: Sendable {
    let candidates: [DetectedSleepCandidate]
    let diagnostics: [SourceDiagnostic]
    let scannedAt: Date
}

enum AutoSleepDetector {
    private static let motionManager = CMMotionActivityManager()

    /// Scans all 5 sources asynchronously:
    /// 1-4 via TrollStore read-only UID 0 probe (Battery Powerlog, Screen Time, Biome, CoreDuet)
    /// 5 via official CoreMotion 7-day hardware log.
    static func scan(
        lookbackHours: Double = 30.0,
        minGapMinutes: Double = 90.0,
        requestMotionPermissionIfNeeded: Bool = false
    ) async -> AutoSleepScanResult {
        let now = Date()
        let cutoff = now.addingTimeInterval(-lookbackHours * 3600.0)

        let rootOutcome: ([DetectedSleepCandidate], [SourceDiagnostic]) = await Task.detached(priority: .userInitiated) {
            runRootSystemProbe(lookbackHours: lookbackHours, minGapMinutes: minGapMinutes)
        }.value

        let motion = await scanCoreMotion(
            cutoff: cutoff,
            now: now,
            minGapMinutes: max(minGapMinutes, 110.0),
            requestPermissionIfNeeded: requestMotionPermissionIfNeeded
        )

        var allCandidates = rootOutcome.0 + motion.candidates
        let allDiagnostics = rootOutcome.1 + [motion.diagnostic]
        allCandidates = deduplicateAndRank(allCandidates, now: now)

        return AutoSleepScanResult(
            candidates: allCandidates,
            diagnostics: allDiagnostics,
            scannedAt: now
        )
    }

    // MARK: - TrollStore Read-Only Root Probe Launcher

    private static func runRootSystemProbe(
        lookbackHours: Double,
        minGapMinutes: Double
    ) -> ([DetectedSleepCandidate], [SourceDiagnostic]) {
        guard let execPath = Bundle.main.executablePath else {
            let fallback = RootSleepProbe.collectAll(lookbackHours: lookbackHours, minGapMinutes: minGapMinutes)
            return convertPayload(fallback, helperNote: nil)
        }

        var rawData: NSData?
        var errText: NSString?
        let status = RootSpawnBridge.spawnRootExecutable(
            execPath,
            arguments: ["--probe-sleep-logs"],
            outData: &rawData,
            errorText: &errText
        )

        if status == 0,
           let data = rawData as Data?,
           let text = String(data: data, encoding: .utf8),
           let payload = decodePayload(from: text) {
            let helperDiag = SourceDiagnostic(
                id: "root_helper",
                name: "Quyền đọc hệ thống TrollStore",
                available: payload.effectiveUID == 0,
                eventCount: payload.effectiveUID == 0 ? 1 : 0,
                summary: payload.effectiveUID == 0
                    ? "Đã kích hoạt chế độ đọc chỉ-đọc (UID 0)"
                    : "Đang chạy ở UID \(payload.effectiveUID) (chưa lên quyền đọc hệ thống)"
            )
            return convertPayload(payload, helperNote: helperDiag)
        }

        // Graceful fallback to in-process scan if spawnRoot isn't available (e.g. non-TrollStore install)
        let fallback = RootSleepProbe.collectAll(lookbackHours: lookbackHours, minGapMinutes: minGapMinutes)
        let reason = (errText as String?)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "status \(status)"
        let helperDiag = SourceDiagnostic(
            id: "root_helper",
            name: "Quyền đọc hệ thống TrollStore",
            available: false,
            eventCount: 0,
            summary: "Chưa gọi được tiến trình đọc UID 0 (\(reason)) — đang dùng chế độ thường"
        )
        return convertPayload(fallback, helperNote: helperDiag)
    }

    private static func decodePayload(from output: String) -> RootProbePayload? {
        guard let startRange = output.range(of: RootSleepProbe.startMarker),
              let endRange = output.range(of: RootSleepProbe.endMarker),
              startRange.upperBound < endRange.lowerBound else {
            return nil
        }
        let jsonStr = output[startRange.upperBound..<endRange.lowerBound]
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let jsonData = jsonStr.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(RootProbePayload.self, from: jsonData)
    }

    private static func convertPayload(
        _ payload: RootProbePayload,
        helperNote: SourceDiagnostic?
    ) -> ([DetectedSleepCandidate], [SourceDiagnostic]) {
        let candidates: [DetectedSleepCandidate] = payload.candidates.compactMap { dto in
            guard let source = AutoSleepSource(rawValue: dto.sourceKey) else { return nil }
            let inBed = Date(timeIntervalSince1970: dto.inBedTimestamp)
            let wake = Date(timeIntervalSince1970: dto.wakeTimestamp)
            guard wake > inBed else { return nil }
            return DetectedSleepCandidate(
                id: dto.id,
                inBedTime: inBed,
                wakeTime: wake,
                suggestedOnsetDelayMinutes: 0,
                estimatedBriefWakeMinutes: dto.briefWakeMinutes,
                briefGlanceCount: dto.briefGlanceCount,
                source: source,
                detailSummary: dto.detailSummary
            )
        }

        var diagnostics: [SourceDiagnostic] = []
        if let helperNote {
            diagnostics.append(helperNote)
        }
        diagnostics.append(contentsOf: payload.diagnostics.map { dto in
            SourceDiagnostic(
                id: dto.id,
                name: dto.name,
                available: dto.available,
                eventCount: dto.eventCount,
                summary: dto.summary
            )
        })
        return (candidates, diagnostics)
    }

    // MARK: - Tier 5: Official Apple CoreMotion (7-Day Hardware M12 Log)

    private static func scanCoreMotion(
        cutoff: Date,
        now: Date,
        minGapMinutes: Double,
        requestPermissionIfNeeded: Bool
    ) async -> (candidates: [DetectedSleepCandidate], diagnostic: SourceDiagnostic) {
        guard CMMotionActivityManager.isActivityAvailable() else {
            return (
                [],
                SourceDiagnostic(
                    id: "coremotion",
                    name: "Cảm biến chuyển động (CoreMotion)",
                    available: false,
                    eventCount: 0,
                    summary: "Thiết bị không hỗ trợ cảm biến lịch sử chuyển động"
                )
            )
        }

        let auth = CMMotionActivityManager.authorizationStatus()
        if auth == .denied || auth == .restricted {
            return (
                [],
                SourceDiagnostic(
                    id: "coremotion",
                    name: "Cảm biến chuyển động (CoreMotion)",
                    available: false,
                    eventCount: 0,
                    summary: "Đã bị từ chối quyền (bật lại trong Cài đặt iPhone → Quyền riêng tư → Di chuyển & Thể chất)"
                )
            )
        }

        if auth == .notDetermined && !requestPermissionIfNeeded {
            return (
                [],
                SourceDiagnostic(
                    id: "coremotion",
                    name: "Cảm biến chuyển động (CoreMotion)",
                    available: false,
                    eventCount: 0,
                    summary: "Chưa cấp quyền — bấm nút \"Ngủ quên?\" hoặc \"Quét thử\" để cấp quyền"
                )
            )
        }

        let activities: [CMMotionActivity] = await withCheckedContinuation { continuation in
            let queue = OperationQueue()
            queue.name = "com.sleepshift.coremotion"
            queue.maxConcurrentOperationCount = 1
            motionManager.queryActivityStarting(from: cutoff, to: now, to: queue) { list, _ in
                _ = queue
                continuation.resume(returning: list ?? [])
            }
        }

        let filtered = activities
            .filter { $0.confidence != .low }
            .sorted { $0.startDate < $1.startDate }

        guard !filtered.isEmpty else {
            return (
                [],
                SourceDiagnostic(
                    id: "coremotion",
                    name: "Cảm biến chuyển động (CoreMotion)",
                    available: true,
                    eventCount: 0,
                    summary: "Đã cấp quyền nhưng chưa đủ dữ liệu chuyển động gần đây"
                )
            )
        }

        struct Span {
            var start: Date
            var end: Date
            var isStationary: Bool
        }

        var rawSpans: [Span] = []
        for idx in filtered.indices {
            let current = filtered[idx]
            let nextStart = (idx + 1 < filtered.count) ? filtered[idx + 1].startDate : now
            let isStill = current.stationary && !current.walking && !current.running && !current.automotive && !current.cycling
            if nextStart > current.startDate {
                rawSpans.append(Span(start: current.startDate, end: nextStart, isStationary: isStill))
            }
        }

        var mergedStill: [(start: Date, end: Date, briefWakeSec: TimeInterval, bumps: Int)] = []
        for span in rawSpans where span.isStationary {
            if var last = mergedStill.last {
                let gap = span.start.timeIntervalSince(last.end)
                if gap <= 4 * 60 {
                    last.end = span.end
                    if gap > 30 {
                        last.briefWakeSec += gap
                        last.bumps += 1
                    }
                    mergedStill[mergedStill.count - 1] = last
                    continue
                }
            }
            mergedStill.append((start: span.start, end: span.end, briefWakeSec: 0, bumps: 0))
        }

        let candidates: [DetectedSleepCandidate] = mergedStill.compactMap { block in
            let dur = block.end.timeIntervalSince(block.start)
            guard dur >= minGapMinutes * 60.0 else { return nil }
            let roundedStart = Int(block.start.timeIntervalSince1970 / 300)
            let waso = Int((block.briefWakeSec / 60.0).rounded())
            let detail = "iPhone nằm yên liên tục từ \(SleepFormatting.formatTime(block.start)) đến \(SleepFormatting.formatTime(block.end))"
            return DetectedSleepCandidate(
                id: "motion_\(roundedStart)",
                inBedTime: block.start,
                wakeTime: block.end,
                suggestedOnsetDelayMinutes: 0,
                estimatedBriefWakeMinutes: waso,
                briefGlanceCount: block.bumps,
                source: .coreMotionStationary,
                detailSummary: detail
            )
        }

        return (
            candidates,
            SourceDiagnostic(
                id: "coremotion",
                name: "Cảm biến chuyển động (CoreMotion)",
                available: true,
                eventCount: filtered.count,
                summary: "Đã cấp quyền • đọc được \(filtered.count) mẫu hoạt động trong 30h"
            )
        )
    }

    // MARK: - Candidate Deduplication & Ranking

    private static func deduplicateAndRank(_ candidates: [DetectedSleepCandidate], now: Date) -> [DetectedSleepCandidate] {
        // Prefer Battery Powerlog > Screen Time > Biome > CoreDuet > CoreMotion when multiple sources find the same sleep!
        let ordered = candidates.sorted { a, b in
            if a.source.priority != b.source.priority {
                return a.source.priority > b.source.priority
            }
            let aRecent = now.timeIntervalSince(a.wakeTime) <= 6 * 3600
            let bRecent = now.timeIntervalSince(b.wakeTime) <= 6 * 3600
            if aRecent != bRecent {
                return aRecent
            }
            return a.durationSeconds > b.durationSeconds
        }

        var unique: [DetectedSleepCandidate] = []
        for cand in ordered {
            let isDuplicate = unique.contains { existing in
                let overlapStart = max(existing.inBedTime, cand.inBedTime)
                let overlapEnd = min(existing.wakeTime, cand.wakeTime)
                let overlap = overlapEnd.timeIntervalSince(overlapStart)
                let shorter = min(existing.durationSeconds, cand.durationSeconds)
                return shorter > 0 && (overlap / shorter) >= 0.55
            }
            if !isDuplicate {
                unique.append(cand)
            }
        }

        return unique.sorted { a, b in
            let aRecent = now.timeIntervalSince(a.wakeTime) <= 6 * 3600
            let bRecent = now.timeIntervalSince(b.wakeTime) <= 6 * 3600
            if aRecent != bRecent {
                return aRecent
            }
            if a.source.priority != b.source.priority && abs(a.durationSeconds - b.durationSeconds) <= 90 * 60 {
                return a.source.priority > b.source.priority
            }
            return a.durationSeconds > b.durationSeconds
        }
    }
}
