import Darwin
import Foundation
import SQLite3

struct RootProbeCandidateDTO: Codable, Sendable {
    let id: String
    let inBedTimestamp: Double
    let wakeTimestamp: Double
    let briefWakeMinutes: Int
    let briefGlanceCount: Int
    let sourceKey: String
    let detailSummary: String
}

struct RootProbeDiagnosticDTO: Codable, Sendable {
    let id: String
    let name: String
    let available: Bool
    let eventCount: Int
    let summary: String
}

struct RootProbePayload: Codable, Sendable {
    let effectiveUID: UInt32
    let candidates: [RootProbeCandidateDTO]
    let diagnostics: [RootProbeDiagnosticDTO]
}

enum RootSleepProbe {
    static let startMarker = "<<<SLEEPSHIFT_PROBE_JSON_START>>>"
    static let endMarker = "<<<SLEEPSHIFT_PROBE_JSON_END>>>"

    static func runCLIAndExit(lookbackHours: Double = 30.0, minGapMinutes: Double = 90.0) -> Never {
        let payload = collectAll(lookbackHours: lookbackHours, minGapMinutes: minGapMinutes)
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(payload),
           let jsonString = String(data: data, encoding: .utf8) {
            let output = "\(startMarker)\n\(jsonString)\n\(endMarker)\n"
            FileHandle.standardOutput.write(Data(output.utf8))
        }
        fflush(stdout)
        exit(0)
    }

    static func collectAll(lookbackHours: Double = 30.0, minGapMinutes: Double = 90.0) -> RootProbePayload {
        let now = Date()
        let cutoff = now.addingTimeInterval(-lookbackHours * 3600.0)
        let uid = RootSpawnBridge.currentEffectiveUID()

        var candidates: [RootProbeCandidateDTO] = []
        var diagnostics: [RootProbeDiagnosticDTO] = []

        // 1. iPhone Battery / Powerlog (CurrentPowerlog.PLSQL — backs Settings -> Battery 24h & 10d)
        let powerlog = scanPowerlogBattery(cutoff: cutoff, now: now, minGapMinutes: minGapMinutes)
        candidates.append(contentsOf: powerlog.candidates)
        diagnostics.append(powerlog.diagnostic)

        // 2. iPhone Screen Time (RMAdminStore-Local.sqlite — backs Settings -> Screen Time pickups/apps/notifications)
        let screenTime = scanScreenTimeStore(cutoff: cutoff, now: now, minGapMinutes: minGapMinutes)
        candidates.append(contentsOf: screenTime.candidates)
        diagnostics.append(screenTime.diagnostic)

        // 3. iOS 17 Biome SEGB v2/v1 streams (ScreenLocked, Display.Backlight, App.InFocus)
        let biome = scanBiomeStreams(cutoff: cutoff, now: now, minGapMinutes: minGapMinutes)
        candidates.append(contentsOf: biome.candidates)
        diagnostics.append(biome.diagnostic)

        // 4. CoreDuet knowledgeC.db
        let kc = scanKnowledgeC(cutoff: cutoff, now: now, minGapMinutes: minGapMinutes)
        candidates.append(contentsOf: kc.candidates)
        diagnostics.append(kc.diagnostic)

        return RootProbePayload(
            effectiveUID: uid,
            candidates: candidates,
            diagnostics: diagnostics
        )
    }

    // MARK: - 1. Battery / Powerlog (CurrentPowerlog.PLSQL)

    private static func scanPowerlogBattery(
        cutoff: Date,
        now: Date,
        minGapMinutes: Double
    ) -> (candidates: [RootProbeCandidateDTO], diagnostic: RootProbeDiagnosticDTO) {
        guard let dbPath = findPowerlogPath() else {
            return (
                [],
                RootProbeDiagnosticDTO(
                    id: "powerlog",
                    name: "Pin iPhone 24h (Powerlog)",
                    available: false,
                    eventCount: 0,
                    summary: "Không tìm thấy CurrentPowerlog.PLSQL (UID \(RootSpawnBridge.currentEffectiveUID()))"
                )
            )
        }

        return withReadOnlySQLiteCopy(at: dbPath, prefix: "pl_") { db in
            let timeOffset = readPowerlogTimeOffset(db: db)
            let nowUnix = now.timeIntervalSince1970
            let cutoffUnix = cutoff.timeIntervalSince1970
            let allTables = listSQLiteTables(db: db)

            // Priority A: Explicit Display/Lock ON-OFF state tables
            struct StateProbeSpec {
                let tablePatterns: [String]
                let stateColumnCandidates: [String]
                let onValues: Set<Int>
                let offValues: Set<Int>
                let label: String
            }

            let stateSpecs: [StateProbeSpec] = [
                StateProbeSpec(
                    tablePatterns: ["PLDisplayAgent_EventPoint_Display", "PLDisplayAgent_EventForward_Display"],
                    stateColumnCandidates: ["Active", "Display", "ScreenOn", "Backlight"],
                    onValues: [1],
                    offValues: [0],
                    label: "Display"
                ),
                StateProbeSpec(
                    tablePatterns: ["PLSpringBoardAgent_EventForward_SBLock", "PLSpringBoardAgent_EventForward_LockState"],
                    stateColumnCandidates: ["LockState", "Locked", "State"],
                    onValues: [0], // 0 = Unlocked (active)
                    offValues: [1], // 1 = Locked (asleep)
                    label: "SpringBoardLock"
                )
            ]

            var bestCandidates: [RootProbeCandidateDTO] = []
            var inspectedNames: [String] = []
            var totalEvents = 0

            for spec in stateSpecs {
                for table in allTables {
                    let matched = spec.tablePatterns.contains { table.localizedCaseInsensitiveContains($0) }
                    guard matched else { continue }
                    let cols = listTableColumns(db: db, table: table)
                    guard let tsCol = cols.first(where: { $0.lowercased() == "timestamp" }),
                          let stateCol = spec.stateColumnCandidates.first(where: { cand in
                              cols.contains(where: { $0.lowercased() == cand.lowercased() })
                          }) else { continue }

                    let actualStateCol = cols.first(where: { $0.lowercased() == stateCol.lowercased() }) ?? stateCol
                    let blockCol = cols.first(where: { $0.lowercased() == "block" })
                    var sql = "SELECT \"\(tsCol)\", \"\(actualStateCol)\""
                    if let blockCol {
                        sql += ", \"\(blockCol)\""
                    }
                    sql += " FROM \"\(table)\" ORDER BY \"\(tsCol)\" DESC LIMIT 4000;"

                    var stmt: OpaquePointer?
                    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { continue }
                    defer { sqlite3_finalize(stmt) }

                    var transitions: [(date: Date, isOff: Bool)] = []
                    while sqlite3_step(stmt) == SQLITE_ROW {
                        // For PLDisplayAgent_EventPoint_Display, filter to main Display/Backlight block if Block column exists
                        if blockCol != nil, let cStr = sqlite3_column_text(stmt, 2) {
                            let blockVal = String(cString: cStr).lowercased()
                            if !blockVal.isEmpty && !blockVal.contains("backlight") && !blockVal.contains("display") && blockVal != "0" && blockVal != "1" {
                                continue
                            }
                        }
                        let rawTs = sqlite3_column_double(stmt, 0)
                        guard let unixTs = normalizePowerlogTimestamp(raw: rawTs, systemOffset: timeOffset, nowUnix: nowUnix) else {
                            continue
                        }
                        if unixTs < cutoffUnix { break }
                        if unixTs > nowUnix + 300 { continue }

                        let stateVal = Int(sqlite3_column_int64(stmt, 1))
                        if spec.offValues.contains(stateVal) {
                            transitions.append((Date(timeIntervalSince1970: unixTs), true))
                        } else if spec.onValues.contains(stateVal) {
                            transitions.append((Date(timeIntervalSince1970: unixTs), false))
                        }
                    }

                    if !transitions.isEmpty {
                        inspectedNames.append(table)
                        totalEvents += transitions.count
                        let cands = extractFromOnOffTransitions(
                            Array(transitions.reversed()),
                            now: now,
                            minGapMinutes: minGapMinutes,
                            sourceKey: "powerlogBattery",
                            sourceLabel: "Pin iPhone (màn hình bật/tắt)"
                        )
                        if !cands.isEmpty {
                            bestCandidates.append(contentsOf: cands)
                        }
                    }
                }
            }

            // Priority B: ScreenState / App foreground event-gap tables (if explicit on/off transitions weren't found)
            if bestCandidates.isEmpty {
                let activityPatterns = [
                    "PLScreenStateAgent_EventForward_ScreenState",
                    "PLSpringBoardAgent_EventForward_SBLayout",
                    "PLDisplayAgent_EventPoint_Display",
                    "PLDisplayAgent_EventForward_Display",
                    "PLApplicationAgent_EventNone_AllApps"
                ]
                var timestamps: [Date] = []
                for table in allTables {
                    guard activityPatterns.contains(where: { table.localizedCaseInsensitiveContains($0) }) else { continue }
                    let cols = listTableColumns(db: db, table: table)
                    guard let tsCol = cols.first(where: { $0.lowercased() == "timestamp" }) else { continue }
                    let sql = "SELECT \"\(tsCol)\" FROM \"\(table)\" ORDER BY \"\(tsCol)\" DESC LIMIT 4000;"
                    var stmt: OpaquePointer?
                    guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { continue }
                    defer { sqlite3_finalize(stmt) }

                    var count = 0
                    while sqlite3_step(stmt) == SQLITE_ROW {
                        let rawTs = sqlite3_column_double(stmt, 0)
                        guard let unixTs = normalizePowerlogTimestamp(raw: rawTs, systemOffset: timeOffset, nowUnix: nowUnix) else {
                            continue
                        }
                        if unixTs < cutoffUnix { break }
                        if unixTs <= nowUnix + 300 {
                            timestamps.append(Date(timeIntervalSince1970: unixTs))
                            count += 1
                        }
                    }
                    if count > 0 {
                        inspectedNames.append(table)
                        totalEvents += count
                    }
                }
                if !timestamps.isEmpty {
                    bestCandidates = extractSleepGaps(
                        from: timestamps,
                        cutoff: cutoff,
                        now: now,
                        minGapMinutes: minGapMinutes,
                        sourceKey: "powerlogBattery",
                        sourceLabel: "Pin iPhone (hoạt động màn hình)"
                    )
                }
            }

            let tableHint = inspectedNames.isEmpty
                ? "mở được DB (\(allTables.count) bảng)"
                : "bảng: \(Array(Set(inspectedNames)).prefix(2).joined(separator: ", "))"

            return (
                bestCandidates,
                RootProbeDiagnosticDTO(
                    id: "powerlog",
                    name: "Pin iPhone 24h (Powerlog)",
                    available: true,
                    eventCount: totalEvents,
                    summary: totalEvents > 0
                        ? "Đọc được \(totalEvents) mốc bật/tắt màn hình (\(tableHint))"
                        : "Đã mở CurrentPowerlog.PLSQL (\(tableHint)) nhưng chưa thấy mốc màn hình trong 30h"
                )
            )
        } fallback: { err in
            return (
                [],
                RootProbeDiagnosticDTO(
                    id: "powerlog",
                    name: "Pin iPhone 24h (Powerlog)",
                    available: false,
                    eventCount: 0,
                    summary: "Không mở được Powerlog: \(err)"
                )
            )
        }
    }

    private static func findPowerlogPath() -> String? {
        let fm = FileManager.default
        let directCandidates = [
            "/private/var/db/powerlog/Library/BatteryLife/CurrentPowerlog.PLSQL",
            "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.powerlog/Library/BatteryLife/CurrentPowerlog.PLSQL"
        ]
        for p in directCandidates where fm.fileExists(atPath: p) {
            return p
        }

        let sysGroupRoot = "/private/var/containers/Shared/SystemGroup"
        if let dirs = try? fm.contentsOfDirectory(atPath: sysGroupRoot) {
            for dir in dirs {
                let candidate = "\(sysGroupRoot)/\(dir)/Library/BatteryLife/CurrentPowerlog.PLSQL"
                if fm.fileExists(atPath: candidate) {
                    return candidate
                }
            }
        }
        return nil
    }

    private static func readPowerlogTimeOffset(db: OpaquePointer) -> Double {
        let tables = listSQLiteTables(db: db)
        guard let offsetTable = tables.first(where: { $0.localizedCaseInsensitiveContains("TimeOffset") }) else {
            return 0.0
        }
        let cols = listTableColumns(db: db, table: offsetTable)
        guard let sysCol = cols.first(where: { $0.lowercased() == "system" }) else {
            return 0.0
        }
        let sql = "SELECT \"\(sysCol)\" FROM \"\(offsetTable)\" ORDER BY rowid DESC LIMIT 1;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0.0 }
        defer { sqlite3_finalize(stmt) }
        if sqlite3_step(stmt) == SQLITE_ROW {
            return sqlite3_column_double(stmt, 0)
        }
        return 0.0
    }

    private static func normalizePowerlogTimestamp(raw: Double, systemOffset: Double, nowUnix: Double) -> Double? {
        guard raw.isFinite && raw > 0 else { return nil }
        let minValid = nowUnix - 45 * 86400
        let maxValid = nowUnix + 86400

        let adjusted = raw + systemOffset
        if systemOffset != 0 && adjusted >= minValid && adjusted <= maxValid {
            return adjusted
        }
        if raw >= minValid && raw <= maxValid {
            return raw
        }
        let fromCocoa = raw + 978307200.0
        if fromCocoa >= minValid && fromCocoa <= maxValid {
            return fromCocoa
        }
        return nil
    }

    // MARK: - 2. Screen Time (RMAdminStore-Local.sqlite — Apps, Pickups, Notifications)

    private static func scanScreenTimeStore(
        cutoff: Date,
        now: Date,
        minGapMinutes: Double
    ) -> (candidates: [RootProbeCandidateDTO], diagnostic: RootProbeDiagnosticDTO) {
        guard let dbPath = findScreenTimeDBPath() else {
            return (
                [],
                RootProbeDiagnosticDTO(
                    id: "screentime",
                    name: "Thời gian sử dụng (Screen Time)",
                    available: false,
                    eventCount: 0,
                    summary: "Không tìm thấy RMAdminStore-Local.sqlite (kiểm tra đã bật Thời gian sử dụng chưa)"
                )
            )
        }

        return withReadOnlySQLiteCopy(at: dbPath, prefix: "st_") { db in
            let cols = listTableColumns(db: db, table: "ZUSAGEBLOCK")
            guard cols.contains(where: { $0.uppercased() == "ZSTARTDATE" }) else {
                return (
                    [],
                    RootProbeDiagnosticDTO(
                        id: "screentime",
                        name: "Thời gian sử dụng (Screen Time)",
                        available: true,
                        eventCount: 0,
                        summary: "Mở được DB nhưng không có bảng ZUSAGEBLOCK"
                    )
                )
            }

            let hasLastEvent = cols.contains(where: { $0.uppercased() == "ZLASTEVENTDATE" })
            let hasFirstPickup = cols.contains(where: { $0.uppercased() == "ZFIRSTPICKUPDATE" })
            let hasScreenSec = cols.contains(where: { $0.uppercased() == "ZSCREENTIMEINSECONDS" })
            let hasPickupsNoApp = cols.contains(where: { $0.uppercased() == "ZNUMBEROFPICKUPSWITHOUTAPPLICATIONUSAGE" })
            let hasDurationMin = cols.contains(where: { $0.uppercased() == "ZDURATIONINMINUTES" })

            let selectLast = hasLastEvent ? "COALESCE(ZLASTEVENTDATE, ZSTARTDATE)" : "ZSTARTDATE"
            let selectPickup = hasFirstPickup ? "COALESCE(ZFIRSTPICKUPDATE, 0)" : "0"
            let selectScreen = hasScreenSec ? "COALESCE(ZSCREENTIMEINSECONDS, 0)" : "0"
            let selectNoAppPickups = hasPickupsNoApp ? "COALESCE(ZNUMBEROFPICKUPSWITHOUTAPPLICATIONUSAGE, 0)" : "0"
            let durationFilter = hasDurationMin ? " AND (ZDURATIONINMINUTES IS NULL OR ZDURATIONINMINUTES <= 60)" : ""

            let cutoffCocoa = cutoff.timeIntervalSinceReferenceDate - 3600.0
            let maxCocoa = now.addingTimeInterval(3600).timeIntervalSinceReferenceDate

            let sql = """
            SELECT Z_PK, ZSTARTDATE, \(selectLast), \(selectPickup), \(selectScreen), \(selectNoAppPickups)
            FROM ZUSAGEBLOCK
            WHERE ZSTARTDATE >= ? AND ZSTARTDATE <= ?\(durationFilter)
            ORDER BY ZSTARTDATE ASC;
            """

            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                return (
                    [],
                    RootProbeDiagnosticDTO(
                        id: "screentime",
                        name: "Thời gian sử dụng (Screen Time)",
                        available: true,
                        eventCount: 0,
                        summary: "Không truy vấn được ZUSAGEBLOCK"
                    )
                )
            }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_double(stmt, 1, cutoffCocoa)
            sqlite3_bind_double(stmt, 2, maxCocoa)

            // Also load pickup counts per block from ZUSAGECOUNTEDITEM if table exists
            var countedPickupsByBlock: [Int64: Int] = [:]
            if listSQLiteTables(db: db).contains(where: { $0.uppercased() == "ZUSAGECOUNTEDITEM" }) {
                let cSQL = "SELECT ZBLOCK, SUM(COALESCE(ZNUMBEROFNOTIFICATIONS, 0)), SUM(COALESCE(ZNUMBEROFPICKUPS, 0)) FROM ZUSAGECOUNTEDITEM GROUP BY ZBLOCK;"
                var cStmt: OpaquePointer?
                if sqlite3_prepare_v2(db, cSQL, -1, &cStmt, nil) == SQLITE_OK, let cStmt {
                    defer { sqlite3_finalize(cStmt) }
                    while sqlite3_step(cStmt) == SQLITE_ROW {
                        let blockID = sqlite3_column_int64(cStmt, 0)
                        let pickups = Int(sqlite3_column_int64(cStmt, 2))
                        countedPickupsByBlock[blockID] = pickups
                    }
                }
            }

            struct UsageBlock {
                let start: Date
                let lastEvent: Date
                let firstPickup: Date?
                let screenSeconds: Double
                let totalPickups: Int
            }

            var activeBlocks: [UsageBlock] = []
            var totalRows = 0

            while sqlite3_step(stmt) == SQLITE_ROW {
                totalRows += 1
                let pk = sqlite3_column_int64(stmt, 0)
                let startCocoa = sqlite3_column_double(stmt, 1)
                let lastCocoa = sqlite3_column_double(stmt, 2)
                let pickupCocoa = sqlite3_column_double(stmt, 3)
                let screenSec = sqlite3_column_double(stmt, 4)
                let noAppPickups = Int(sqlite3_column_int64(stmt, 5))
                let totalPickups = noAppPickups + (countedPickupsByBlock[pk] ?? 0)

                // Keep blocks where user actually used the screen or picked up the phone
                guard screenSec >= 5.0 || totalPickups > 0 else { continue }

                let startDate = Date(timeIntervalSinceReferenceDate: startCocoa)
                let lastDate = lastCocoa > startCocoa
                    ? Date(timeIntervalSinceReferenceDate: lastCocoa)
                    : startDate.addingTimeInterval(min(3600, max(60, screenSec)))
                let pickupDate: Date? = (pickupCocoa >= startCocoa - 60 && pickupCocoa <= startCocoa + 3660)
                    ? Date(timeIntervalSinceReferenceDate: pickupCocoa)
                    : nil

                // Ignore whole-day aggregate blocks (> 2h span) — we only want hourly blocks!
                let span = lastDate.timeIntervalSince(startDate)
                if span > 4000 { continue }

                activeBlocks.append(
                    UsageBlock(
                        start: startDate,
                        lastEvent: lastDate,
                        firstPickup: pickupDate,
                        screenSeconds: screenSec,
                        totalPickups: totalPickups
                    )
                )
            }

            guard !activeBlocks.isEmpty else {
                return (
                    [],
                    RootProbeDiagnosticDTO(
                        id: "screentime",
                        name: "Thời gian sử dụng (Screen Time)",
                        available: true,
                        eventCount: totalRows,
                        summary: "Đã mở RMAdminStore (\(totalRows) block) nhưng chưa có hoạt động 30h qua"
                    )
                )
            }

            // Build sleep windows between genuinely active hours; bridge tiny mid-sleep check hours (<= 180s screen time)
            var candidates: [RootProbeCandidateDTO] = []
            var idx = 0
            while idx < activeBlocks.count - 1 {
                let curr = activeBlocks[idx]
                var nextIdx = idx + 1
                var briefWakeSec = 0.0
                var briefGlances = 0

                // Look ahead past any tiny mid-sleep glance hour (<= 3 min total screen time in that hour)
                while nextIdx < activeBlocks.count - 1 {
                    let probe = activeBlocks[nextIdx]
                    let prevEnd = activeBlocks[nextIdx - 1].lastEvent
                    let probeStart = probe.firstPickup ?? probe.start
                    let gapBefore = probeStart.timeIntervalSince(prevEnd)
                    let nextStart = activeBlocks[nextIdx + 1].firstPickup ?? activeBlocks[nextIdx + 1].start
                    let gapAfter = nextStart.timeIntervalSince(probe.lastEvent)

                    if probe.screenSeconds <= 180.0 && gapBefore >= 45 * 60 && gapAfter >= 45 * 60 {
                        briefWakeSec += max(60.0, probe.screenSeconds)
                        briefGlances += 1
                        nextIdx += 1
                    } else {
                        break
                    }
                }

                let wakeBlock = activeBlocks[nextIdx]
                let sleepStart = curr.lastEvent
                let sleepEnd = wakeBlock.firstPickup ?? wakeBlock.start
                let dur = sleepEnd.timeIntervalSince(sleepStart)

                if dur >= minGapMinutes * 60.0 {
                    let rounded = Int(sleepStart.timeIntervalSince1970 / 300)
                    let waso = Int((briefWakeSec / 60.0).rounded())
                    let glanceText = briefGlances > 0 ? " (bỏ qua \(briefGlances) lần cầm máy ngắn)" : ""
                    let detail = "Thời gian sử dụng dừng lúc \(SleepFormatting.formatTime(sleepStart)), cầm máy lại lúc \(SleepFormatting.formatTime(sleepEnd))\(glanceText)"
                    candidates.append(
                        RootProbeCandidateDTO(
                            id: "screentime_\(rounded)",
                            inBedTimestamp: sleepStart.timeIntervalSince1970,
                            wakeTimestamp: sleepEnd.timeIntervalSince1970,
                            briefWakeMinutes: waso,
                            briefGlanceCount: briefGlances,
                            sourceKey: "screenTime",
                            detailSummary: detail
                        )
                    )
                }

                idx = nextIdx
            }

            return (
                candidates,
                RootProbeDiagnosticDTO(
                    id: "screentime",
                    name: "Thời gian sử dụng (Screen Time)",
                    available: true,
                    eventCount: activeBlocks.count,
                    summary: "Đọc được \(activeBlocks.count) khung giờ sử dụng & cầm máy"
                )
            )
        } fallback: { err in
            return (
                [],
                RootProbeDiagnosticDTO(
                    id: "screentime",
                    name: "Thời gian sử dụng (Screen Time)",
                    available: false,
                    eventCount: 0,
                    summary: "Không mở được RMAdminStore: \(err)"
                )
            )
        }
    }

    private static func findScreenTimeDBPath() -> String? {
        let fm = FileManager.default
        let direct = [
            "/private/var/mobile/Library/Application Support/com.apple.remotemanagementd/RMAdminStore-Local.sqlite",
            "/private/var/mobile/Library/Application Support/com.apple.ScreenTimeAgent/Store/RMAdminStore-Local.sqlite"
        ]
        for p in direct where fm.fileExists(atPath: p) {
            return p
        }

        // Bounded scan of /private/var/folders/*/*/0/com.apple.ScreenTimeAgent/Store/RMAdminStore-Local.sqlite
        let varFolders = "/private/var/folders"
        if let lvl1 = try? fm.contentsOfDirectory(atPath: varFolders) {
            for d1 in lvl1 {
                let p1 = "\(varFolders)/\(d1)"
                guard let lvl2 = try? fm.contentsOfDirectory(atPath: p1) else { continue }
                for d2 in lvl2 {
                    let cand = "\(p1)/\(d2)/0/com.apple.ScreenTimeAgent/Store/RMAdminStore-Local.sqlite"
                    if fm.fileExists(atPath: cand) {
                        return cand
                    }
                }
            }
        }
        return nil
    }

    // MARK: - 3. iOS 17 Biome SEGB v2/v1 (now readable under UID 0!)

    private static func scanBiomeStreams(
        cutoff: Date,
        now: Date,
        minGapMinutes: Double
    ) -> (candidates: [RootProbeCandidateDTO], diagnostic: RootProbeDiagnosticDTO) {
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
                RootProbeDiagnosticDTO(
                    id: "biome",
                    name: "iOS Biome (Khóa màn hình / App)",
                    available: false,
                    eventCount: 0,
                    summary: anyRootReadable
                        ? "Đọc được thư mục Biome nhưng chưa thấy luồng màn hình/App"
                        : "Không truy cập được thư mục Biome (UID \(RootSpawnBridge.currentEffectiveUID()))"
                )
            )
        }

        var timestamps: [Date] = []
        for localDir in matchedStreamDirs {
            guard let files = try? fm.contentsOfDirectory(
                at: localDir,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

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
                timestamps.append(contentsOf: parseSEGBTimestamps(data: data, cutoff: cutoff, now: now))
            }
        }

        let uniqueNames = Array(Set(matchedStreamNames)).sorted().prefix(3).joined(separator: ", ")
        let candidates = extractSleepGaps(
            from: timestamps,
            cutoff: cutoff,
            now: now,
            minGapMinutes: minGapMinutes,
            sourceKey: "biomeScreenAndApp",
            sourceLabel: "iOS Biome (khóa màn hình & app)"
        )

        return (
            candidates,
            RootProbeDiagnosticDTO(
                id: "biome",
                name: "iOS Biome (Khóa màn hình / App)",
                available: true,
                eventCount: timestamps.count,
                summary: timestamps.isEmpty
                    ? "Tìm thấy \(uniqueNames) nhưng chưa có mốc trong 30h"
                    : "Đọc được \(timestamps.count) mốc từ \(uniqueNames)"
            )
        )
    }

    private static func parseSEGBTimestamps(data: Data, cutoff: Date, now: Date) -> [Date] {
        let magic = Data([0x53, 0x45, 0x47, 0x42])
        let minCocoa = cutoff.timeIntervalSinceReferenceDate
        let maxCocoa = now.addingTimeInterval(300).timeIntervalSinceReferenceDate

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

    // MARK: - 4. CoreDuet knowledgeC.db

    private static func scanKnowledgeC(
        cutoff: Date,
        now: Date,
        minGapMinutes: Double
    ) -> (candidates: [RootProbeCandidateDTO], diagnostic: RootProbeDiagnosticDTO) {
        let sourcePath = "/private/var/mobile/Library/CoreDuet/Knowledge/knowledgeC.db"
        guard FileManager.default.fileExists(atPath: sourcePath) else {
            return (
                [],
                RootProbeDiagnosticDTO(
                    id: "knowledgec",
                    name: "CoreDuet (knowledgeC.db)",
                    available: false,
                    eventCount: 0,
                    summary: "Không tồn tại trên thiết bị"
                )
            )
        }

        return withReadOnlySQLiteCopy(at: sourcePath, prefix: "kc_") { db in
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
                    RootProbeDiagnosticDTO(
                        id: "knowledgec",
                        name: "CoreDuet (knowledgeC.db)",
                        available: true,
                        eventCount: 0,
                        summary: "Mở được nhưng không truy vấn được ZOBJECT"
                    )
                )
            }
            defer { sqlite3_finalize(stmt) }

            let cutoffCocoa = cutoff.timeIntervalSinceReferenceDate
            let maxCocoa = now.addingTimeInterval(300).timeIntervalSinceReferenceDate
            sqlite3_bind_double(stmt, 1, cutoffCocoa)

            var timestamps: [Date] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let s = sqlite3_column_double(stmt, 0)
                let e = sqlite3_column_double(stmt, 1)
                if s >= cutoffCocoa && s <= maxCocoa {
                    timestamps.append(Date(timeIntervalSinceReferenceDate: s))
                }
                if e >= cutoffCocoa && e <= maxCocoa && e > s {
                    timestamps.append(Date(timeIntervalSinceReferenceDate: e))
                }
            }

            let cands = extractSleepGaps(
                from: timestamps,
                cutoff: cutoff,
                now: now,
                minGapMinutes: minGapMinutes,
                sourceKey: "coreDuetKnowledgeC",
                sourceLabel: "CoreDuet (màn hình & app)"
            )
            return (
                cands,
                RootProbeDiagnosticDTO(
                    id: "knowledgec",
                    name: "CoreDuet (knowledgeC.db)",
                    available: true,
                    eventCount: timestamps.count,
                    summary: timestamps.isEmpty
                        ? "Đã mở nhưng iOS 17 không còn ghi nhiều vào bảng này"
                        : "Đọc được \(timestamps.count) mốc sự kiện"
                )
            )
        } fallback: { err in
            return (
                [],
                RootProbeDiagnosticDTO(
                    id: "knowledgec",
                    name: "CoreDuet (knowledgeC.db)",
                    available: false,
                    eventCount: 0,
                    summary: "Không đọc được: \(err)"
                )
            )
        }
    }

    // MARK: - Shared Gap & Transition Extractors

    private static func extractFromOnOffTransitions(
        _ transitions: [(date: Date, isOff: Bool)],
        now: Date,
        minGapMinutes: Double,
        sourceKey: String,
        sourceLabel: String
    ) -> [RootProbeCandidateDTO] {
        guard !transitions.isEmpty else { return [] }

        struct OffInterval {
            var start: Date
            var end: Date
            var briefWakeSec: TimeInterval
            var briefGlances: Int
        }

        var rawOffs: [OffInterval] = []
        var currentOffStart: Date?
        for item in transitions {
            if item.isOff {
                if currentOffStart == nil {
                    currentOffStart = item.date
                }
            } else {
                if let start = currentOffStart {
                    let dur = item.date.timeIntervalSince(start)
                    if dur >= 40 * 60 {
                        rawOffs.append(OffInterval(start: start, end: item.date, briefWakeSec: 0, briefGlances: 0))
                    }
                    currentOffStart = nil
                }
            }
        }
        if let openStart = currentOffStart, now.timeIntervalSince(openStart) >= 40 * 60 {
            rawOffs.append(OffInterval(start: openStart, end: now, briefWakeSec: 0, briefGlances: 0))
        }

        guard !rawOffs.isEmpty else { return [] }

        // Merge consecutive long screen-off intervals separated only by a brief screen check (<= 4 min)
        var merged: [OffInterval] = [rawOffs[0]]
        for interval in rawOffs.dropFirst() {
            var prev = merged[merged.count - 1]
            let onGap = interval.start.timeIntervalSince(prev.end)
            if onGap >= 0 && onGap <= 4 * 60 {
                prev.end = interval.end
                prev.briefWakeSec += max(60, onGap)
                prev.briefGlances += 1
                merged[merged.count - 1] = prev
            } else {
                merged.append(interval)
            }
        }

        return merged.compactMap { block in
            let dur = block.end.timeIntervalSince(block.start)
            guard dur >= minGapMinutes * 60.0 else { return nil }
            let rounded = Int(block.start.timeIntervalSince1970 / 300)
            let waso = Int((block.briefWakeSec / 60.0).rounded())
            let glanceNote = block.briefGlances > 0
                ? " (bỏ qua \(block.briefGlances) lần sáng màn hình ngắn)"
                : ""
            let summary = "\(sourceLabel): màn hình tắt liên tục \(SleepFormatting.formatTime(block.start)) → \(SleepFormatting.formatTime(block.end))\(glanceNote)"
            return RootProbeCandidateDTO(
                id: "\(sourceKey)_\(rounded)",
                inBedTimestamp: block.start.timeIntervalSince1970,
                wakeTimestamp: block.end.timeIntervalSince1970,
                briefWakeMinutes: waso,
                briefGlanceCount: block.briefGlances,
                sourceKey: sourceKey,
                detailSummary: summary
            )
        }
    }

    private static func extractSleepGaps(
        from rawTimestamps: [Date],
        cutoff: Date,
        now: Date,
        minGapMinutes: Double,
        sourceKey: String,
        sourceLabel: String
    ) -> [RootProbeCandidateDTO] {
        var sorted = rawTimestamps
            .filter { $0 >= cutoff && $0 <= now.addingTimeInterval(60) }
            .sorted()
        guard !sorted.isEmpty else { return [] }

        if let last = sorted.last, now.timeIntervalSince(last) > 60 {
            sorted.append(now)
        }

        struct Burst { var start: Date; var end: Date }
        var bursts: [Burst] = []
        for ts in sorted {
            if var last = bursts.last, ts.timeIntervalSince(last.end) <= 5 * 60 {
                last.end = max(last.end, ts)
                bursts[bursts.count - 1] = last
            } else {
                bursts.append(Burst(start: ts, end: ts))
            }
        }
        guard bursts.count >= 2 else { return [] }

        struct Gap { var start: Date; var end: Date; var briefWakeSec: TimeInterval; var briefGlances: Int }
        var gaps: [Gap] = []
        for i in 0..<(bursts.count - 1) {
            let s = bursts[i].end
            let e = bursts[i + 1].start
            if e.timeIntervalSince(s) >= 45 * 60 {
                gaps.append(Gap(start: s, end: e, briefWakeSec: 0, briefGlances: 0))
            }
        }
        guard !gaps.isEmpty else { return [] }

        var merged: [Gap] = [gaps[0]]
        for g in gaps.dropFirst() {
            var prev = merged[merged.count - 1]
            let wakeSpan = g.start.timeIntervalSince(prev.end)
            if wakeSpan >= 0 && wakeSpan <= 4 * 60 {
                prev.end = g.end
                prev.briefWakeSec += max(60, wakeSpan)
                prev.briefGlances += 1
                merged[merged.count - 1] = prev
            } else {
                merged.append(g)
            }
        }

        return merged.compactMap { g in
            let dur = g.end.timeIntervalSince(g.start)
            guard dur >= minGapMinutes * 60.0 else { return nil }
            let rounded = Int(g.start.timeIntervalSince1970 / 300)
            let waso = Int((g.briefWakeSec / 60.0).rounded())
            let glanceNote = g.briefGlances > 0
                ? " (bỏ qua \(g.briefGlances) lần mở máy ngắn)"
                : ""
            let summary = "\(sourceLabel): không hoạt động từ \(SleepFormatting.formatTime(g.start)) → \(SleepFormatting.formatTime(g.end))\(glanceNote)"
            return RootProbeCandidateDTO(
                id: "\(sourceKey)_\(rounded)",
                inBedTimestamp: g.start.timeIntervalSince1970,
                wakeTimestamp: g.end.timeIntervalSince1970,
                briefWakeMinutes: waso,
                briefGlanceCount: g.briefGlances,
                sourceKey: sourceKey,
                detailSummary: summary
            )
        }
    }

    // MARK: - Safe SQLite Copy & Introspection Helpers

    private static func withReadOnlySQLiteCopy<T>(
        at sourcePath: String,
        prefix: String,
        work: (OpaquePointer) -> T,
        fallback: (String) -> T
    ) -> T {
        let fm = FileManager.default
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("\(prefix)\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }

        do {
            try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
            let baseName = URL(fileURLWithPath: sourcePath).lastPathComponent
            let dstDB = tempDir.appendingPathComponent(baseName)
            try fm.copyItem(atPath: sourcePath, toPath: dstDB.path)
            for suffix in ["-wal", "-shm"] {
                let sidecar = sourcePath + suffix
                if fm.fileExists(atPath: sidecar) {
                    try? fm.copyItem(atPath: sidecar, toPath: dstDB.path + suffix)
                }
            }

            var db: OpaquePointer?
            let rc = sqlite3_open_v2(dstDB.path, &db, SQLITE_OPEN_READONLY, nil)
            guard rc == SQLITE_OK, let db else {
                if let db { sqlite3_close(db) }
                return fallback("sqlite3_open error \(rc)")
            }
            defer { sqlite3_close(db) }
            return work(db)
        } catch {
            return fallback(error.localizedDescription)
        }
    }

    private static func listSQLiteTables(db: OpaquePointer) -> [String] {
        var tables: [String] = []
        let sql = "SELECT name FROM sqlite_master WHERE type='table';"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cStr = sqlite3_column_text(stmt, 0) {
                tables.append(String(cString: cStr))
            }
        }
        return tables
    }

    private static func listTableColumns(db: OpaquePointer, table: String) -> [String] {
        var cols: [String] = []
        let safeName = table.replacingOccurrences(of: "\"", with: "\"\"")
        let sql = "PRAGMA table_info(\"\(safeName)\");"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cStr = sqlite3_column_text(stmt, 1) {
                cols.append(String(cString: cStr))
            }
        }
        return cols
    }

    private static func readInt32LE(_ data: Data, at offset: Int) -> Int32 {
        data.withUnsafeBytes { Int32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: Int32.self)) }
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
    }

    private static func readDoubleLE(_ data: Data, at offset: Int) -> Double {
        data.withUnsafeBytes { Double(bitPattern: UInt64(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt64.self))) }
    }
}
