import CoreFoundation
import Foundation
import WidgetKit

final class SleepStorageEngine: @unchecked Sendable {
    static let shared = SleepStorageEngine()

    private let lock = NSLock()
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private init() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }

    var isUsingAppGroup: Bool {
        resolvedAppGroupURL() != nil
    }

    private func resolvedAppGroupURL() -> URL? {
        if let standard = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupID) {
            return standard
        }
        // Fail-safe lookup when main app runs unsandboxed under TrollStore:
        // locate the exact AppGroup UUID container shared with the sandboxed Widget extension.
        let sharedRoot = URL(fileURLWithPath: "/private/var/mobile/Containers/Shared/AppGroup", isDirectory: true)
        guard let folders = try? FileManager.default.contentsOfDirectory(
            at: sharedRoot,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        for folder in folders {
            let metaURL = folder.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
            if let data = try? Data(contentsOf: metaURL),
               let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
               let identifier = plist["MCMMetadataIdentifier"] as? String,
               identifier == AppConfig.appGroupID {
                return folder
            }
        }
        return nil
    }

    private func storageDirectoryURL() -> URL {
        if let groupURL = resolvedAppGroupURL() {
            return groupURL
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    private func storageFileURL() -> URL {
        storageDirectoryURL().appendingPathComponent(AppConfig.dataFileName)
    }

    private func backupFileURL() -> URL {
        storageDirectoryURL().appendingPathComponent(AppConfig.backupFileName)
    }

    func loadDatabase() -> SleepDatabase {
        lock.lock()
        defer { lock.unlock() }
        return readDatabaseUnlocked()
    }

    private func readDatabaseUnlocked() -> SleepDatabase {
        let primaryURL = storageFileURL()
        if let db = readSingleFileUnlocked(primaryURL) {
            return db
        }
        // Automatic disaster recovery from rolling backup snapshot
        let backupURL = backupFileURL()
        if let recovered = readSingleFileUnlocked(backupURL) {
            return recovered
        }
        return .empty
    }

    private func readSingleFileUnlocked(_ url: URL) -> SleepDatabase? {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        var coordinatorError: NSError?
        var loadedData: Data?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { readURL in
            loadedData = try? Data(contentsOf: readURL)
        }
        guard let data = loadedData ?? (try? Data(contentsOf: url)),
              let db = try? decoder.decode(SleepDatabase.self, from: data) else {
            return nil
        }
        return db
    }

    @discardableResult
    func saveDatabase(_ database: SleepDatabase, notifyWidgets: Bool = true) -> SleepDatabase {
        lock.lock()
        var updated = database
        updated.version = 2
        updated.sessions.sort { $0.inBedTime > $1.inBedTime }
        updated.lastUpdated = Date()
        writeDatabaseUnlocked(updated)
        lock.unlock()

        if notifyWidgets {
            WidgetCenter.shared.reloadAllTimelines()
            postDarwinNotification()
        }
        return updated
    }

    private func writeDatabaseUnlocked(_ database: SleepDatabase) {
        let primaryURL = storageFileURL()
        let backupURL = backupFileURL()
        guard let data = try? encoder.encode(database) else { return }

        // Keep a rolling copy of the last valid state before replacing primary
        if let existingData = try? Data(contentsOf: primaryURL), !existingData.isEmpty {
            try? existingData.write(to: backupURL, options: .atomic)
        }

        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: primaryURL, options: .forReplacing, error: &coordinatorError) { writeURL in
            try? data.write(to: writeURL, options: .atomic)
        }
        if coordinatorError != nil {
            try? data.write(to: primaryURL, options: .atomic)
        }
    }

    @discardableResult
    func mutate(_ transform: (inout SleepDatabase) -> Void, notifyWidgets: Bool = true) -> SleepDatabase {
        lock.lock()
        var db = readDatabaseUnlocked()
        transform(&db)
        db.version = 2
        db.sessions.sort { $0.inBedTime > $1.inBedTime }
        db.lastUpdated = Date()
        writeDatabaseUnlocked(db)
        lock.unlock()

        if notifyWidgets {
            WidgetCenter.shared.reloadAllTimelines()
            postDarwinNotification()
        }
        return db
    }

    // MARK: - Core Actions (shared between App & Widget AppIntents)

    func activeSession(in db: SleepDatabase? = nil) -> SleepSession? {
        let database = db ?? loadDatabase()
        return database.sessions.first(where: { $0.isActive })
    }

    @discardableResult
    func startSleep(
        at inBedDate: Date = Date(),
        onsetDelayMinutes: Int? = nil,
        kind: SleepKind? = nil,
        initialNote: String? = nil
    ) -> (database: SleepDatabase, started: SleepSession) {
        var createdSession = SleepSession(inBedTime: inBedDate)
        let db = mutate { database in
            // Gracefully close any lingering active session if one existed
            for idx in database.sessions.indices where database.sessions[idx].isActive {
                let end = max(inBedDate, database.sessions[idx].inBedTime.addingTimeInterval(60))
                database.sessions[idx].wakeTime = end
            }

            let resolvedKind = kind ?? inferInitialKind(for: inBedDate, autoClassify: database.settings.autoClassifyNap)
            let resolvedSOL = max(0, onsetDelayMinutes ?? (
                resolvedKind == .nap
                    ? database.settings.napOnsetDelayMinutes
                    : database.settings.defaultOnsetDelayMinutes
            ))

            let brainDump = database.settings.pendingBrainDump.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedInitial = (initialNote ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let noteToStore = !trimmedInitial.isEmpty ? trimmedInitial : brainDump
            if !brainDump.isEmpty && trimmedInitial.isEmpty {
                database.settings.pendingBrainDump = ""
            }

            createdSession = SleepSession(
                inBedTime: inBedDate,
                wakeTime: nil,
                onsetDelayMinutes: resolvedSOL,
                awakeDuringNightMinutes: 0,
                kind: resolvedKind,
                feeling: nil,
                note: noteToStore
            )
            database.sessions.insert(createdSession, at: 0)
        }
        return (db, createdSession)
    }

    enum WakeResult: Sendable {
        case completed(SleepSession)
        case discardedTooShort
        case noActiveSession
    }

    @discardableResult
    func wakeUp(at wakeDate: Date = Date()) -> (database: SleepDatabase, result: WakeResult) {
        var outcome: WakeResult = .noActiveSession
        let db = mutate { database in
            guard let idx = database.sessions.firstIndex(where: { $0.isActive }) else {
                outcome = .noActiveSession
                return
            }

            let inBed = database.sessions[idx].inBedTime
            let totalInBedSeconds = wakeDate.timeIntervalSince(inBed)

            // Guard against accidental tap-on / tap-off (< 3 minutes in bed)
            if totalInBedSeconds < 180 {
                database.sessions.remove(at: idx)
                outcome = .discardedTooShort
                return
            }

            let safeWake = max(wakeDate, inBed.addingTimeInterval(180))
            database.sessions[idx].wakeTime = safeWake

            // Edge-case guard: if user woke up before estimated SOL finished, scale SOL sensibly
            // so actual sleep time is never misleadingly 0 minutes for a short power nap.
            let tibMinutes = Int(safeWake.timeIntervalSince(inBed) / 60.0)
            if database.sessions[idx].onsetDelayMinutes >= tibMinutes {
                database.sessions[idx].onsetDelayMinutes = max(0, min(5, tibMinutes / 4))
            }

            if database.settings.autoClassifyNap {
                let actualHours = database.sessions[idx].actualSleepSeconds() / 3600.0
                let startHour = Calendar.current.component(.hour, from: inBed)
                if actualHours < 3.0 && startHour >= 9 && startHour <= 17 {
                    database.sessions[idx].kind = .nap
                } else if actualHours >= 3.5 {
                    database.sessions[idx].kind = .main
                }
            }
            outcome = .completed(database.sessions[idx])
        }
        return (db, outcome)
    }

    enum ToggleOutcome: Sendable {
        case startedSleep(SleepSession)
        case wokeUp(SleepSession)
        case discardedTooShort
    }

    @discardableResult
    func toggleSleep(at date: Date = Date()) -> (database: SleepDatabase, outcome: ToggleOutcome) {
        let current = loadDatabase()
        if current.sessions.contains(where: { $0.isActive }) {
            let wakeRes = wakeUp(at: date)
            switch wakeRes.result {
            case .completed(let session):
                return (wakeRes.database, .wokeUp(session))
            case .discardedTooShort:
                return (wakeRes.database, .discardedTooShort)
            case .noActiveSession:
                break
            }
        }
        let started = startSleep(at: date)
        return (started.database, .startedSleep(started.started))
    }

    @discardableResult
    func adjustActiveOnsetDelay(byMinutes deltaMinutes: Int) -> SleepDatabase {
        mutate { database in
            guard let idx = database.sessions.firstIndex(where: { $0.isActive }) else { return }
            let next = max(0, min(180, database.sessions[idx].onsetDelayMinutes + deltaMinutes))
            database.sessions[idx].onsetDelayMinutes = next
        }
    }

    @discardableResult
    func setActiveOnsetDelay(minutes: Int) -> SleepDatabase {
        mutate { database in
            guard let idx = database.sessions.firstIndex(where: { $0.isActive }) else { return }
            database.sessions[idx].onsetDelayMinutes = max(0, min(180, minutes))
        }
    }

    @discardableResult
    func addActiveWASO(minutes: Int) -> SleepDatabase {
        mutate { database in
            guard let idx = database.sessions.firstIndex(where: { $0.isActive }) else { return }
            let next = max(0, min(360, database.sessions[idx].awakeDuringNightMinutes + minutes))
            database.sessions[idx].awakeDuringNightMinutes = next
        }
    }

    @discardableResult
    func cancelActiveSleep() -> (database: SleepDatabase, cancelled: SleepSession?) {
        var removed: SleepSession?
        let db = mutate { database in
            if let idx = database.sessions.firstIndex(where: { $0.isActive }) {
                removed = database.sessions.remove(at: idx)
            }
        }
        return (db, removed)
    }

    @discardableResult
    func upsertSession(_ session: SleepSession) -> SleepDatabase {
        mutate { database in
            if let idx = database.sessions.firstIndex(where: { $0.id == session.id }) {
                database.sessions[idx] = session
            } else {
                database.sessions.insert(session, at: 0)
            }
        }
    }

    @discardableResult
    func deleteSession(id: UUID) -> (database: SleepDatabase, deleted: SleepSession?) {
        var removed: SleepSession?
        let db = mutate { database in
            if let idx = database.sessions.firstIndex(where: { $0.id == id }) {
                removed = database.sessions.remove(at: idx)
            }
        }
        return (db, removed)
    }

    @discardableResult
    func updateSettings(_ settings: UserSleepSettings) -> SleepDatabase {
        mutate { database in
            database.settings = settings
        }
    }

    // MARK: - Export / Import

    func exportJSONData() -> Data? {
        let db = loadDatabase()
        return try? encoder.encode(db)
    }

    func importJSONData(_ data: Data) throws -> SleepDatabase {
        let decoded = try decoder.decode(SleepDatabase.self, from: data)
        return saveDatabase(decoded)
    }

    func exportCSVString() -> String {
        let db = loadDatabase()
        let iso = ISO8601DateFormatter()
        var lines = ["NgayThucDay,LenGiuong,VaoGiacDuKien,ThucDay,SOL_Phut,WASO_Phut,TIB_Phut,TST_Phut,HieuSuat_PhanTram,Loai,CamGiac,GhiChu"]
        for s in db.sessions.sorted(by: { $0.inBedTime < $1.inBedTime }) {
            let dayStr = SleepFormatting.formatShortDay(s.anchorDate)
            let bedStr = iso.string(from: s.inBedTime)
            let onsetStr = iso.string(from: s.estimatedSleepOnset)
            let wakeStr = s.wakeTime.map { iso.string(from: $0) } ?? ""
            let tibMins = Int((s.timeInBedSeconds() / 60.0).rounded())
            let tstMins = Int((s.actualSleepSeconds() / 60.0).rounded())
            let seStr = s.sleepEfficiencyPercent().map { String(format: "%.1f", $0) } ?? ""
            let feelingStr = s.feeling?.label ?? ""
            let escapedNote = s.note
                .replacingOccurrences(of: "\"", with: "\"\"")
                .replacingOccurrences(of: "\n", with: " ")
            lines.append("\"\(dayStr)\",\"\(bedStr)\",\"\(onsetStr)\",\"\(wakeStr)\",\(s.onsetDelayMinutes),\(s.awakeDuringNightMinutes),\(tibMins),\(tstMins),\"\(seStr)\",\"\(s.kind.title)\",\"\(feelingStr)\",\"\(escapedNote)\"")
        }
        return lines.joined(separator: "\n")
    }

    private func inferInitialKind(for inBedTime: Date, autoClassify: Bool) -> SleepKind {
        guard autoClassify else { return .main }
        let hour = Calendar.current.component(.hour, from: inBedTime)
        if hour >= 11 && hour <= 15 {
            return .nap
        }
        return .main
    }

    private func postDarwinNotification() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(
            center,
            CFNotificationName(rawValue: AppConfig.darwinChangeNotificationName as CFString),
            nil,
            nil,
            true
        )
    }
}

final class DarwinNotificationRelay {
    static let shared = DarwinNotificationRelay()
    private var isRegistered = false

    private init() {}

    func startListening() {
        guard !isRegistered else { return }
        isRegistered = true
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            center,
            observer,
            { _, _, _, _, _ in
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .sleepDataDidChangeExternally, object: nil)
                }
            },
            AppConfig.darwinChangeNotificationName as CFString,
            nil,
            .deliverImmediately
        )
    }
}
