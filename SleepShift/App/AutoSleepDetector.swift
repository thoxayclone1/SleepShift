import CoreMotion
import Foundation
import SQLite3

enum AutoSleepSource: String, Sendable {
    case biomeScreenAndApp
    case coreDuetKnowledgeC
    case coreMotionStationary

    var title: String {
        switch self {
        case .biomeScreenAndApp: return "Màn hình tắt & App iOS (Biome)"
        case .coreDuetKnowledgeC: return "Lịch sử màn hình (CoreDuet)"
        case .coreMotionStationary: return "Cảm biến bất động (CoreMotion)"
        }
    }

    var shortBadge: String {
        switch self {
        case .biomeScreenAndApp: return "Chính xác cao • Màn hình iOS"
        case .coreDuetKnowledgeC: return "Chính xác cao • Hệ thống iOS"
        case .coreMotionStationary: return "Ước tính • Cảm biến đặt máy"
        }
    }

    var iconName: String {
        switch self {
        case .biomeScreenAndApp: return "iphone.gen3.slash"
        case .coreDuetKnowledgeC: return "lock.display"
        case .coreMotionStationary: return "gyroscope"
        }
    }

    var priority: Int {
        switch self {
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

    /// Scans all available system & sensor signals asynchronously off the main thread.
    static func scan(
        lookbackHours: Double = 28.0,
        minGapMinutes: Double = 90.0,
        requestMotionPermissionIfNeeded: Bool = false
    ) async -> AutoSleepScanResult {
        let now = Date()
        let cutoff = now.addingTimeInterval(-lookbackHours * 3600.0)

        // Run filesystem/SQLite probes off the main thread
        let systemOutcome: ([DetectedSleepCandidate], [SourceDiagnostic]) = await Task.detached(priority: .userInitiated) {
            var candidates: [DetectedSleepCandidate] = []
            var diagnostics: [SourceDiagnostic] = []

            let biome = scanBiomeStreams(cutoff: cutoff, now: now, minGapMinutes: minGapMinutes)
            candidates.append(contentsOf: biome.candidates)
            diagnostics.append(biome.diagnostic)

            let kc = scanKnowledgeC(cutoff: cutoff, now: now, minGapMinutes: minGapMinutes)
            candidates.append(contentsOf: kc.candidates)
            diagnostics.append(kc.diagnostic)

            return (candidates, diagnostics)
        }.value

        // Query official CoreMotion 7-day hardware activity log
        let motion = await scanCoreMotion(
            cutoff: cutoff,
            now: now,
            minGapMinutes: max(minGapMinutes, 110.0),
            requestPermissionIfNeeded: requestMotionPermissionIfNeeded
        )

        var allCandidates = systemOutcome.0 + motion.candidates
        let allDiagnostics = systemOutcome.1 + [motion.diagnostic]

        // Deduplicate candidates that represent the same sleep episode (within 45 min) keeping highest-priority source
        allCandidates = deduplicateAndRank(allCandidates, now: now)

        return AutoSleepScanResult(
            candidates: allCandidates,
            diagnostics: allDiagnostics,
            scannedAt: now
        )
    }

    // MARK: - Tier 1: iOS 17 Biome SEGB v2 / v1 Screen & App Streams

    private static func scanBiomeStreams(
        cutoff: Date,
        now: Date,
        minGapMinutes: Double
    ) -> (candidates: [DetectedSleepCandidate], diagnostic: SourceDiagnostic) {
        let baseRoots = [
            "/private/var/mobile/Library/Biome/streams",
            "/private/var/db/biome/streams"
        ]
        let subScopes = ["restricted", "public", ""]
        let targetKeywords = [
            "Device.Display",
            "Backlight",
            "ScreenLocked",
            "Keybag",
            "App.InFocus"
        ]

        let fm = FileManager.default
        var matchedStreamDirs: [URL] = []
        var matchedStreamNames: [String] = []
        var anyRootReadable = false

        for root in baseRoots {
            for scope in subScopes {
                let path = scope.isEmpty ? root : "\(root)/\(scope)"
                let scopeURL = URL(fileURLWithPath: path, isDirectory: true)
                guard let children = try? fm.contentsOfDirectory(
                    at: scopeURL,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }
                anyRootReadable = true

                for dir in children {
                    let name = dir.lastPathComponent
                    if targetKeywords.contains(where: { name.localizedCaseInsensitiveContains($0) }) {
                        let localDir = dir.appendingPathComponent("local", isDirectory: true)
                        if fm.fileExists(atPath: localDir.path) && !matchedStreamDirs.contains(localDir) {
                            matchedStreamDirs.append(localDir)
                            matchedStreamNames.append(name)
                        }
                    }
                }
            }
        }

        guard !matchedStreamDirs.isEmpty else {
            return (
                [],
                SourceDiagnostic(
                    id: "biome",
                    name: "iOS Biome (Tắt màn hình / App)",
                    available: false,
                    eventCount: 0,
                    summary: anyRootReadable
                        ? "Đọc được thư mục Biome nhưng chưa thấy luồng màn hình/App"
                        : "Chưa đọc được thư mục Biome hệ thống (cần cài qua TrollStore)"
                )
            )
        }

        var timestamps: [Date] = []
        var readableFilesCount = 0

        for localDir in matchedStreamDirs {
            guard let files = try? fm.contentsOfDirectory(
                at: localDir,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            // Sort newest segments first; read up to 3 most recent segment files per stream
            let recentFiles = files
                .filter { file in
                    let isReg = (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
                    let name = file.lastPathComponent.lowercased()
                    return isReg && !name.contains("lock") && !name.hasSuffix(".tmp")
                }
                .sorted { lhs, rhs in
                    let d1 = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let d2 = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    return d1 > d2
                }
                .prefix(3)

            for fileURL in recentFiles {
                guard let data = try? Data(contentsOf: fileURL, options: [.mappedIfSafe]) else { continue }
                let parsed = parseSEGBTimestamps(data: data, cutoff: cutoff, now: now)
                if !parsed.isEmpty {
                    readableFilesCount += 1
                    timestamps.append(contentsOf: parsed)
                }
            }
        }

        let uniqueNames = Array(Set(matchedStreamNames)).sorted().prefix(3).joined(separator: ", ")
        guard !timestamps.isEmpty else {
            return (
                [],
                SourceDiagnostic(
                    id: "biome",
                    name: "iOS Biome (Tắt màn hình / App)",
                    available: readableFilesCount > 0,
                    eventCount: 0,
                    summary: "Tìm thấy luồng (\(uniqueNames)) nhưng chưa có sự kiện trong 28h qua"
                )
            )
        }

        let candidates = extractSleepGaps(
            from: timestamps,
            cutoff: cutoff,
            now: now,
            minGapMinutes: minGapMinutes,
            source: .biomeScreenAndApp
        )

        let diag = SourceDiagnostic(
            id: "biome",
            name: "iOS Biome (Tắt màn hình / App)",
            available: true,
            eventCount: timestamps.count,
            summary: "Đọc được \(timestamps.count) mốc từ \(uniqueNames)"
        )
        return (candidates, diag)
    }

    /// Parses SEGB v2 (iOS 17+) and SEGB v1 (legacy) record timestamps cleanly without unsafe alignment traps.
    private static func parseSEGBTimestamps(data: Data, cutoff: Date, now: Date) -> [Date] {
        let magic = Data([0x53, 0x45, 0x47, 0x42]) // "SEGB"
        let minCocoa = cutoff.timeIntervalSinceReferenceDate
        let maxCocoa = now.addingTimeInterval(300).timeIntervalSinceReferenceDate

        // 1. SEGB v2: 32-byte header, magic at offset 0..3, entriesCount Int32 at 4..7, 16-byte trailer slots at EOF
        if data.count >= 48 && data.starts(with: magic) {
            let entriesCount = Int(readInt32LE(data, at: 4))
            if entriesCount > 0 && entriesCount <= 500_000 {
                let trailerBytes = entriesCount * 16
                if 32 + trailerBytes <= data.count {
                    let trailerStart = data.count - trailerBytes
                    var results: [Date] = []
                    results.reserveCapacity(min(entriesCount, 512))

                    for i in 0..<entriesCount {
                        let slot = trailerStart + i * 16
                        let state = readInt32LE(data, at: slot + 4)
                        // EntryState.written == 1 (skip 0 unused, 3 deleted, 4 empty)
                        guard state == 1 else { continue }
                        let cocoaTs = readDoubleLE(data, at: slot + 8)
                        if cocoaTs.isFinite && cocoaTs >= minCocoa && cocoaTs <= maxCocoa {
                            results.append(Date(timeIntervalSinceReferenceDate: cocoaTs))
                        }
                    }
                    return results
                }
            }
        }

        // 2. SEGB v1 fallback: 56-byte header, magic at offset 52..55
        if data.count >= 88 && data.subdata(in: 52..<56) == magic {
            var results: [Date] = []
            var offset = 56
            while offset + 32 <= data.count {
                let recordLen = Int(readUInt32LE(data, at: offset))
                let state = readUInt32LE(data, at: offset + 4)
                let ts1 = readDoubleLE(data, at: offset + 8)
                guard recordLen > 0 && recordLen < 16_000_000 else { break }
                if state == 1 && ts1.isFinite && ts1 >= minCocoa && ts1 <= maxCocoa {
                    results.append(Date(timeIntervalSinceReferenceDate: ts1))
                }
                let paddedLen = ((recordLen + 7) / 8) * 8
                let next = offset + 32 + paddedLen
                if next <= offset { break }
                offset = next
            }
            return results
        }

        return []
    }

    // MARK: - Tier 2: CoreDuet knowledgeC.db SQLite3 Reader

    private static func scanKnowledgeC(
        cutoff: Date,
        now: Date,
        minGapMinutes: Double
    ) -> (candidates: [DetectedSleepCandidate], diagnostic: SourceDiagnostic) {
        let sourcePath = "/private/var/mobile/Library/CoreDuet/Knowledge/knowledgeC.db"
        let fm = FileManager.default

        guard fm.fileExists(atPath: sourcePath), fm.isReadableFile(atPath: sourcePath) else {
            return (
                [],
                SourceDiagnostic(
                    id: "knowledgec",
                    name: "CoreDuet (knowledgeC.db)",
                    available: false,
                    eventCount: 0,
                    summary: "Không có quyền đọc hoặc không tồn tại trên thiết bị"
                )
            )
        }

        // Always copy DB (+ WAL/SHM) to temp folder before querying so live OS writers are never locked
        let tempDir = fm.temporaryDirectory.appendingPathComponent("kc_probe_\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }

        do {
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let dstDB = tempDir.appendingPathComponent("knowledgeC.db")
            try fm.copyItem(atPath: sourcePath, toPath: dstDB.path)
            for suffix in ["-wal", "-shm"] {
                let sidecar = sourcePath + suffix
                if fm.fileExists(atPath: sidecar) {
                    try? fm.copyItem(atPath: sidecar, toPath: dstDB.path + suffix)
                }
            }

            var db: OpaquePointer?
            guard sqlite3_open_v2(dstDB.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
                return (
                    [],
                    SourceDiagnostic(
                        id: "knowledgec",
                        name: "CoreDuet (knowledgeC.db)",
                        available: false,
                        eventCount: 0,
                        summary: "Không mở được bản sao SQLite"
                    )
                )
            }
            defer { sqlite3_close(db) }

            let sql = """
            SELECT ZSTARTDATE, ZENDDATE
            FROM ZOBJECT
            WHERE ZSTARTDATE >= ?
              AND ZSTREAMNAME IN ('/display/isBacklit', '/device/isLocked', '/app/usage')
            ORDER BY ZSTARTDATE ASC;
            """

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                return (
                    [],
                    SourceDiagnostic(
                        id: "knowledgec",
                        name: "CoreDuet (knowledgeC.db)",
                        available: true,
                        eventCount: 0,
                        summary: "Không truy vấn được bảng ZOBJECT"
                    )
                )
            }
            defer { sqlite3_finalize(stmt) }

            let cutoffCocoa = cutoff.timeIntervalSinceReferenceDate
            let maxCocoa = now.addingTimeInterval(300).timeIntervalSinceReferenceDate
            sqlite3_bind_double(stmt, 1, cutoffCocoa)

            var timestamps: [Date] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let startVal = sqlite3_column_double(stmt, 0)
                let endVal = sqlite3_column_double(stmt, 1)
                if startVal >= cutoffCocoa && startVal <= maxCocoa {
                    timestamps.append(Date(timeIntervalSinceReferenceDate: startVal))
                }
                if endVal >= cutoffCocoa && endVal <= maxCocoa && endVal > startVal {
                    timestamps.append(Date(timeIntervalSinceReferenceDate: endVal))
                }
            }

            let candidates = extractSleepGaps(
                from: timestamps,
                cutoff: cutoff,
                now: now,
                minGapMinutes: minGapMinutes,
                source: .coreDuetKnowledgeC
            )

            return (
                candidates,
                SourceDiagnostic(
                    id: "knowledgec",
                    name: "CoreDuet (knowledgeC.db)",
                    available: true,
                    eventCount: timestamps.count,
                    summary: timestamps.isEmpty
                        ? "Mở được nhưng iOS 17 không còn ghi nhiều vào đây (đã chuyển sang Biome)"
                        : "Đọc được \(timestamps.count) mốc màn hình/ứng dụng"
                )
            )
        } catch {
            return (
                [],
                SourceDiagnostic(
                    id: "knowledgec",
                    name: "CoreDuet (knowledgeC.db)",
                    available: false,
                    eventCount: 0,
                    summary: "Lỗi sao chép đọc thử: \(error.localizedDescription)"
                )
            )
        }
    }

    // MARK: - Tier 3: Official Apple CoreMotion (7-Day Hardware M12 Log)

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
                    summary: "Chưa cấp quyền — bấm nút \"Ngủ quên?\" hoặc cấp quyền ở mục Cài đặt"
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

        // Build stationary intervals, bridging brief micro-movements <= 4 minutes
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
                summary: "Đã cấp quyền • đọc được \(filtered.count) mẫu hoạt động trong 28h"
            )
        )
    }

    // MARK: - Smart Gap-Coalescing Engine (Handles 3 AM Brief Notification Glances)

    private static func extractSleepGaps(
        from rawTimestamps: [Date],
        cutoff: Date,
        now: Date,
        minGapMinutes: Double,
        source: AutoSleepSource
    ) -> [DetectedSleepCandidate] {
        var sorted = rawTimestamps
            .filter { $0 >= cutoff && $0 <= now.addingTimeInterval(60) }
            .sorted()
        guard !sorted.isEmpty else { return [] }

        // Ensure current phone wake interaction anchors the right edge
        if let last = sorted.last, now.timeIntervalSince(last) > 60 {
            sorted.append(now)
        }

        // 1. Cluster nearby events (<= 5 min apart) into active phone-use bursts
        struct ActiveBurst {
            var start: Date
            var end: Date
            var duration: TimeInterval { max(0, end.timeIntervalSince(start)) }
        }

        var bursts: [ActiveBurst] = []
        for ts in sorted {
            if var last = bursts.last, ts.timeIntervalSince(last.end) <= 5 * 60 {
                last.end = max(last.end, ts)
                bursts[bursts.count - 1] = last
            } else {
                bursts.append(ActiveBurst(start: ts, end: ts))
            }
        }

        guard bursts.count >= 2 else { return [] }

        // 2. Build raw quiet gaps between active bursts (>= 45 min)
        struct QuietGap {
            var start: Date
            var end: Date
            var briefWakeSec: TimeInterval
            var briefGlances: Int
        }

        var quietGaps: [QuietGap] = []
        for i in 0..<(bursts.count - 1) {
            let gStart = bursts[i].end
            let gEnd = bursts[i + 1].start
            let dur = gEnd.timeIntervalSince(gStart)
            if dur >= 45 * 60 {
                quietGaps.append(QuietGap(start: gStart, end: gEnd, briefWakeSec: 0, briefGlances: 0))
            }
        }

        guard !quietGaps.isEmpty else { return [] }

        // 3. Coalesce adjacent quiet gaps separated only by a brief mid-sleep screen check (<= 4 min)
        var merged: [QuietGap] = [quietGaps[0]]
        for gap in quietGaps.dropFirst() {
            var prev = merged[merged.count - 1]
            let wakeSpan = gap.start.timeIntervalSince(prev.end)
            if wakeSpan >= 0 && wakeSpan <= 4 * 60 {
                prev.end = gap.end
                prev.briefWakeSec += max(60, wakeSpan)
                prev.briefGlances += 1
                merged[merged.count - 1] = prev
            } else {
                merged.append(gap)
            }
        }

        // 4. Filter by minGapMinutes and build candidate objects
        return merged.compactMap { gap in
            let dur = gap.end.timeIntervalSince(gap.start)
            guard dur >= minGapMinutes * 60.0 else { return nil }
            let roundedStart = Int(gap.start.timeIntervalSince1970 / 300)
            let waso = Int((gap.briefWakeSec / 60.0).rounded())
            let glanceNote = gap.briefGlances > 0
                ? " (đã tự gộp qua \(gap.briefGlances) lần sáng màn hình ngắn)"
                : ""
            let summary = "Màn hình tắt & không dùng máy liên tục từ \(SleepFormatting.formatTime(gap.start)) → \(SleepFormatting.formatTime(gap.end))\(glanceNote)"

            return DetectedSleepCandidate(
                id: "\(source.rawValue)_\(roundedStart)",
                inBedTime: gap.start,
                wakeTime: gap.end,
                suggestedOnsetDelayMinutes: 0,
                estimatedBriefWakeMinutes: waso,
                briefGlanceCount: gap.briefGlances,
                source: source,
                detailSummary: summary
            )
        }
    }

    private static func deduplicateAndRank(_ candidates: [DetectedSleepCandidate], now: Date) -> [DetectedSleepCandidate] {
        // Sort by source priority first, then recency & duration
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
                return shorter > 0 && (overlap / shorter) >= 0.6
            }
            if !isDuplicate {
                unique.append(cand)
            }
        }

        // Final user-facing sort: recent wake-ups (<= 6h) first, then longest sleep
        return unique.sorted { a, b in
            let aRecent = now.timeIntervalSince(a.wakeTime) <= 6 * 3600
            let bRecent = now.timeIntervalSince(b.wakeTime) <= 6 * 3600
            if aRecent != bRecent {
                return aRecent
            }
            if abs(a.durationSeconds - b.durationSeconds) > 30 * 60 {
                return a.durationSeconds > b.durationSeconds
            }
            return a.source.priority > b.source.priority
        }
    }

    // MARK: - Alignment-Safe Little-Endian Readers (ARM64 safe)

    private static func readInt32LE(_ data: Data, at offset: Int) -> Int32 {
        data.withUnsafeBytes { raw in
            Int32(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: Int32.self))
        }
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        data.withUnsafeBytes { raw in
            UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
        }
    }

    private static func readDoubleLE(_ data: Data, at offset: Int) -> Double {
        data.withUnsafeBytes { raw in
            let bits = UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self))
            return Double(bitPattern: bits)
        }
    }
}
