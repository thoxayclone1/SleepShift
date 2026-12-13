import Foundation
import CoreFoundation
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
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupID) != nil
    }

    private func storageFileURL() -> URL {
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroupID) {
            return groupURL.appendingPathComponent(AppConfig.dataFileName)
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent(AppConfig.dataFileName)
    }

    func loadDatabase() -> SleepDatabase {
        lock.lock()
        defer { lock.unlock() }
        return readDatabaseUnlocked()
    }

    private func readDatabaseUnlocked() -> SleepDatabase {
        let url = storageFileURL()
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .empty
        }

        var coordinatorError: NSError?
        var loadedData: Data?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { readURL in
            loadedData = try? Data(contentsOf: readURL)
        }

        guard let data = loadedData ?? (try? Data(contentsOf: url)),
              let db = try? decoder.decode(SleepDatabase.self, from: data) else {
            return .empty
        }
        return db
    }

    @discardableResult
    func saveDatabase(_ database: SleepDatabase, notifyWidgets: Bool = true) -> SleepDatabase {
        lock.lock()
        var updated = database
        updated.sessions.sort { $0.startTime > $1.startTime }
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
        let url = storageFileURL()
        guard let data = try? encoder.encode(database) else { return }

        var coordinatorError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinatorError) { writeURL in
            try? data.write(to: writeURL, options: .atomic)
        }
        if coordinatorError != nil {
            try? data.write(to: url, options: .atomic)
        }
    }

    @discardableResult
    func mutate(_ transform: (inout SleepDatabase) -> Void, notifyWidgets: Bool = true) -> SleepDatabase {
        lock.lock()
        var db = readDatabaseUnlocked()
        transform(&db)
        db.sessions.sort { $0.startTime > $1.startTime }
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
    func startSleep(at date: Date = Date(), kind: SleepKind? = nil) -> (database: SleepDatabase, started: SleepSession) {
        var createdSession = SleepSession(startTime: date, endTime: nil, kind: kind ?? .main)
        let db = mutate { database in
            // Close any lingering active session cleanly if somehow one exists
            for idx in database.sessions.indices where database.sessions[idx].isActive {
                let end = max(date, database.sessions[idx].startTime.addingTimeInterval(60))
                database.sessions[idx].endTime = end
            }
            let inferredKind = kind ?? inferInitialKind(for: date, autoClassify: database.settings.autoClassifyNap)
            createdSession = SleepSession(startTime: date, endTime: nil, kind: inferredKind)
            database.sessions.insert(createdSession, at: 0)
        }
        return (db, createdSession)
    }

    @discardableResult
    func wakeUp(at date: Date = Date()) -> (database: SleepDatabase, completed: SleepSession?) {
        var finished: SleepSession?
        let db = mutate { database in
            guard let idx = database.sessions.firstIndex(where: { $0.isActive }) else {
                return
            }
            let start = database.sessions[idx].startTime
            let safeEnd = max(date, start.addingTimeInterval(60))
            database.sessions[idx].endTime = safeEnd

            if database.settings.autoClassifyNap {
                let durationHours = safeEnd.timeIntervalSince(start) / 3600.0
                let startHour = Calendar.current.component(.hour, from: start)
                if durationHours < 3.0 && startHour >= 9 && startHour <= 17 {
                    database.sessions[idx].kind = .nap
                } else if durationHours >= 3.5 {
                    database.sessions[idx].kind = .main
                }
            }
            finished = database.sessions[idx]
        }
        return (db, finished)
    }

    enum ToggleOutcome: Sendable {
        case startedSleep(SleepSession)
        case wokeUp(SleepSession)
    }

    @discardableResult
    func toggleSleep(at date: Date = Date()) -> (database: SleepDatabase, outcome: ToggleOutcome) {
        let current = loadDatabase()
        if current.sessions.contains(where: { $0.isActive }) {
            let result = wakeUp(at: date)
            if let completed = result.completed {
                return (result.database, .wokeUp(completed))
            }
        }
        let started = startSleep(at: date)
        return (started.database, .startedSleep(started.started))
    }

    @discardableResult
    func adjustActiveStartTime(byMinutes deltaMinutes: Int) -> SleepDatabase {
        mutate { database in
            guard let idx = database.sessions.firstIndex(where: { $0.isActive }) else { return }
            let newStart = database.sessions[idx].startTime.addingTimeInterval(TimeInterval(deltaMinutes * 60))
            if newStart <= Date() {
                database.sessions[idx].startTime = newStart
            }
        }
    }

    @discardableResult
    func cancelActiveSleep() -> SleepDatabase {
        mutate { database in
            database.sessions.removeAll { $0.isActive }
        }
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
    func deleteSession(id: UUID) -> SleepDatabase {
        mutate { database in
            database.sessions.removeAll { $0.id == id }
        }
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
        var lines = ["NgayThucDay,BatDau,KetThuc,ThoiLuongPhut,Loai,CamGiac,GhiChu"]
        for s in db.sessions.sorted(by: { $0.startTime < $1.startTime }) {
            let dayStr = SleepFormatting.formatShortDay(s.anchorDate)
            let startStr = iso.string(from: s.startTime)
            let endStr = s.endTime.map { iso.string(from: $0) } ?? ""
            let mins = Int((s.durationSeconds / 60.0).rounded())
            let feelingStr = s.feeling?.label ?? ""
            let escapedNote = s.note
                .replacingOccurrences(of: "\"", with: "\"\"")
                .replacingOccurrences(of: "\n", with: " ")
            lines.append("\"\(dayStr)\",\"\(startStr)\",\"\(endStr)\",\(mins),\"\(s.kind.title)\",\"\(feelingStr)\",\"\(escapedNote)\"")
        }
        return lines.joined(separator: "\n")
    }

    private func inferInitialKind(for startTime: Date, autoClassify: Bool) -> SleepKind {
        guard autoClassify else { return .main }
        let hour = Calendar.current.component(.hour, from: startTime)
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
