import Foundation
import GRDB

enum RepositoryError: Error { case invalidRecord }

actor Repository {
    private let db: DatabaseQueue

    init(path: String? = nil) throws {
        var configuration = Configuration()
        configuration.prepareDatabase { db in try db.execute(sql: "PRAGMA secure_delete = ON") }
        if let path {
            db = try DatabaseQueue(path: path, configuration: configuration)
        } else {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("Refuel", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var excludedDirectory = directory
            var resource = URLResourceValues()
            resource.isExcludedFromBackup = true
            try excludedDirectory.setResourceValues(resource)
            db = try DatabaseQueue(path: directory.appendingPathComponent("refuel.sqlite").path, configuration: configuration)
        }
        var migrations = DatabaseMigrator()
        migrations.registerMigration("v1") { db in
            try db.execute(sql: """
                CREATE TABLE observations (
                    id TEXT PRIMARY KEY NOT NULL, metric TEXT NOT NULL, value REAL NOT NULL,
                    unit TEXT NOT NULL, start REAL NOT NULL, end REAL, importedAt REAL NOT NULL,
                    sourceID TEXT NOT NULL, sourceName TEXT NOT NULL, origin TEXT NOT NULL,
                    timeZone TEXT, note TEXT, sourceVersion TEXT
                );
                CREATE INDEX observation_metric_date ON observations(metric, start);
                CREATE INDEX observation_source ON observations(sourceID);
                CREATE TABLE journalEvents (
                    id TEXT PRIMARY KEY NOT NULL, kind TEXT NOT NULL, title TEXT NOT NULL,
                    start REAL NOT NULL, end REAL, note TEXT NOT NULL, timeZone TEXT NOT NULL
                );
                CREATE INDEX event_date ON journalEvents(start);
                CREATE TABLE importReports (
                    id TEXT PRIMARY KEY NOT NULL, source TEXT NOT NULL, completedAt REAL NOT NULL,
                    inserted INTEGER NOT NULL, duplicates INTEGER NOT NULL, invalid INTEGER NOT NULL,
                    deleted INTEGER NOT NULL, status TEXT NOT NULL
                );
                CREATE TABLE anchors (metric TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL);
                """)
        }
        migrations.registerMigration("v2-daily-nutrition") { db in
            try db.execute(sql: """
                ALTER TABLE observations ADD COLUMN recordedDay TEXT;
                ALTER TABLE importReports ADD COLUMN updated INTEGER NOT NULL DEFAULT 0;
                CREATE INDEX observation_recorded_day ON observations(recordedDay);
                """)
        }
        try migrations.migrate(db)
    }

    func observations(from: Date, to: Date) throws -> [Observation] {
        let a = from.timeIntervalSince1970, b = to.timeIntervalSince1970
        let startDay = LocalDay.key(for: from, timeZone: .current)
        let endDay = LocalDay.key(for: to, timeZone: .current)
        return try db.read { db in
            try Observation.fetchAll(db, sql: """
                SELECT * FROM observations WHERE
                (recordedDay IS NOT NULL AND recordedDay >= ? AND recordedDay < ?)
                OR (recordedDay IS NULL AND metric = 'sleep' AND coalesce(end, start) >= ? AND coalesce(end, start) < ?)
                OR (recordedDay IS NULL AND metric != 'sleep' AND start >= ? AND start < ?)
                ORDER BY start ASC
                """, arguments: [startDay, endDay, a, b, a, b])
        }
    }

    func events(from: Date, to: Date) throws -> [JournalEvent] {
        let a = from.timeIntervalSince1970, b = to.timeIntervalSince1970
        return try db.read { db in
            try JournalEvent.fetchAll(db, sql: """
                SELECT * FROM journalEvents WHERE start < ? AND (start >= ? OR end > ?) ORDER BY start ASC
                """, arguments: [b, a, a])
        }
    }

    func save(_ observation: Observation) throws {
        guard observation.isValid, observation.origin == "manual", observation.sourceID == "manual" else { throw RepositoryError.invalidRecord }
        try db.write { try observation.save($0) }
    }

    func deleteManual(id: String) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM observations WHERE id = ? AND origin = 'manual'", arguments: [id])
        }
    }

    func save(_ event: JournalEvent) throws {
        guard event.isValid else { throw RepositoryError.invalidRecord }
        try db.write { try event.save($0) }
    }

    func deleteEvent(id: String) throws {
        try db.write { db in try db.execute(sql: "DELETE FROM journalEvents WHERE id = ?", arguments: [id]) }
    }

    func anchor(for metric: Metric) throws -> Data? {
        try anchor(forKey: metric.rawValue)
    }

    func anchor(forKey key: String) throws -> Data? {
        try db.read { db in try Data.fetchOne(db, sql: "SELECT payload FROM anchors WHERE metric = ?", arguments: [key]) }
    }

    // One transaction includes all changes AND the checkpoint. Duplicate IDs are stable.
    // Source deletion clears anchors, so explicit reconnection can reimport.
    func applyImport(_ observations: [Observation], source: String, deletedIDs: [String] = [],
                     checkpoint: (Metric, Data)? = nil, checkpointKey: String? = nil, invalid: Int = 0, replaceDailyNutrition: Bool = false) throws -> ImportReport {
        try db.write { db in
            var report = ImportReport(source: source, invalid: invalid)
            for sample in observations {
                guard sample.isValid, sample.origin != "manual", sample.sourceID != "manual" else {
                    report.invalid += 1
                    continue
                }
                if let existing = try Observation.fetchOne(db, key: sample.id) {
                    if replaceDailyNutrition && source == "Cronometer Daily Nutrition" &&
                        sample.sourceID == CronometerDailyImporter.sourceID && existing.sourceID == sample.sourceID &&
                        existing.origin == "file" && existing.metric == sample.metric &&
                        sample.recordedDay != nil && existing.recordedDay == sample.recordedDay &&
                        existing.value != sample.value {
                        try sample.update(db)
                        report.updated += 1
                    } else {
                        report.duplicates += 1
                    }
                } else {
                    try sample.insert(db)
                    report.inserted += 1
                }
            }
            for id in deletedIDs {
                try db.execute(sql: "DELETE FROM observations WHERE id = ? AND origin = 'healthkit'", arguments: [id])
                report.deleted += db.changesCount
            }
            if let (metric, data) = checkpoint {
                try db.execute(sql: "INSERT INTO anchors(metric,payload) VALUES (?,?) ON CONFLICT(metric) DO UPDATE SET payload=excluded.payload",
                               arguments: [checkpointKey ?? metric.rawValue, data])
            }
            try report.insert(db)
            return report
        }
    }

    // Window functions keep the display label from the latest observation and
    // calculate counts/import timestamps without loading every CGM sample.
    // Date-only rows are partitioned separately: their noon placeholder is
    // never presented as an actual measurement time.
    func sourceInventory() throws -> [SourceInventoryItem] {
        try db.read { db in
            let rows = try Row.fetchAll(db, sql: """
                WITH ranked AS (
                    SELECT sourceID, sourceName, origin, metric, recordedDay,
                        CASE WHEN recordedDay IS NULL THEN coalesce(end, start) END AS latestTimestamp,
                        count(*) OVER (PARTITION BY sourceID, origin, metric, recordedDay IS NULL) AS recordCount,
                        max(importedAt) OVER (PARTITION BY sourceID, origin, metric, recordedDay IS NULL) AS latestImportedAt,
                        row_number() OVER (
                            PARTITION BY sourceID, origin, metric, recordedDay IS NULL
                            ORDER BY recordedDay DESC, coalesce(end, start) DESC, id DESC
                        ) AS ranking
                    FROM observations
                )
                SELECT * FROM ranked WHERE ranking = 1
                ORDER BY sourceName COLLATE NOCASE, sourceID, metric, recordedDay
                """)
            return rows.compactMap { row -> SourceInventoryItem? in
                guard let metric = Metric(rawValue: row["metric"]) else { return nil }
                return SourceInventoryItem(sourceID: row["sourceID"], sourceName: row["sourceName"],
                    origin: row["origin"], metric: metric, count: row["recordCount"],
                    latestTimestamp: row["latestTimestamp"], latestDay: row["recordedDay"],
                    latestImportedAt: row["latestImportedAt"])
            }
        }
    }

    func lastHealthBatch() throws -> Date? {
        try db.read { db in
            try Double.fetchOne(db, sql: "SELECT completedAt FROM importReports WHERE source = 'Apple Health' ORDER BY completedAt DESC LIMIT 1")
                .map { Date(timeIntervalSince1970: $0) }
        }
    }

    // Keep a diagnostic summary of each sync attempt in the protected local
    // database, separate from the per-batch reports. Never store raw measurements
    // or underlying error userInfo in this log.
    func recordHealthSync(status: String) throws {
        try db.write { db in
            try ImportReport(source: "Apple Health sync", status: status).insert(db)
            try db.execute(sql: """
                DELETE FROM importReports WHERE source = 'Apple Health sync'
                AND id NOT IN (
                    SELECT id FROM importReports WHERE source = 'Apple Health sync'
                    ORDER BY completedAt DESC, id DESC LIMIT 50
                )
                """)
        }
    }

    func lastHealthSync() throws -> ImportReport? {
        try db.read { db in
            try ImportReport.fetchOne(db, sql: "SELECT * FROM importReports WHERE source = 'Apple Health sync' ORDER BY completedAt DESC, id DESC LIMIT 1")
        }
    }

    func reports() throws -> [ImportReport] {
        try db.read { db in try ImportReport.fetchAll(db, sql: "SELECT * FROM importReports ORDER BY completedAt DESC LIMIT 50") }
    }

    func export() throws -> ExportBundle {
        try db.read { db in
            try ExportBundle(observations: Observation.fetchAll(db, sql: "SELECT * FROM observations ORDER BY start"),
                             events: JournalEvent.fetchAll(db, sql: "SELECT * FROM journalEvents ORDER BY start"))
        }
    }

    // Insert-only restore: current local edits always win. HealthKit anchors are
    // device-specific and are deliberately neither exported nor restored.
    func restore(_ bundle: ExportBundle) throws -> RestoreResult {
        try BackupPreview.validate(bundle)
        return try db.write { db in
            var result = RestoreResult()
            for record in bundle.observations {
                if try Observation.fetchOne(db, key: record.id) != nil {
                    result.existingIDsSkipped += 1
                } else {
                    try record.insert(db)
                    result.observationsAdded += 1
                }
            }
            for event in bundle.events {
                if try JournalEvent.fetchOne(db, key: event.id) != nil {
                    result.existingIDsSkipped += 1
                } else {
                    try event.insert(db)
                    result.eventsAdded += 1
                }
            }
            try ImportReport(source: "Refuel JSON", inserted: result.observationsAdded + result.eventsAdded,
                             duplicates: result.existingIDsSkipped).insert(db)
            return result
        }
    }

    func deleteImported(kind: String) throws {
        guard ["healthkit", "file"].contains(kind) else { throw RepositoryError.invalidRecord }
        try db.write { db in
            try db.execute(sql: "DELETE FROM observations WHERE origin = ?", arguments: [kind])
            if kind == "healthkit" {
                try db.execute(sql: "DELETE FROM importReports WHERE source IN ('Apple Health', 'Apple Health sync')")
            } else {
                try db.execute(sql: "DELETE FROM importReports WHERE source IN ('CSV', 'Cronometer Daily Nutrition')")
            }
            if kind == "healthkit" { try db.execute(sql: "DELETE FROM anchors") }
        }
    }

    func eraseAll() throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM observations; DELETE FROM journalEvents; DELETE FROM importReports; DELETE FROM anchors;")
        }
    }
}

extension Observation: FetchableRecord, PersistableRecord {
    static let databaseTableName = "observations"
}
extension JournalEvent: FetchableRecord, PersistableRecord {
    static let databaseTableName = "journalEvents"
}
extension ImportReport: FetchableRecord, PersistableRecord {
    static let databaseTableName = "importReports"
}
