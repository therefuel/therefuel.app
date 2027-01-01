import XCTest
@testable import Refuel

final class RefuelTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_767_268_800)

    private func imported(_ id: String, metric: Metric = .glucose, value: Double = 100, source: String = "hk:synthetic",
                          end: Date? = nil) -> Observation {
        Observation(id: id, metric: metric, value: value, unit: metric.unit,
                    start: date.timeIntervalSince1970, end: end?.timeIntervalSince1970,
                    importedAt: date.timeIntervalSince1970, sourceID: source, sourceName: source,
                    origin: "healthkit", timeZone: "UTC", note: nil)
    }

    func testMetricValidation() {
        XCTAssertTrue(Metric.protein.accepts(0))
        XCTAssertFalse(Metric.glucose.accepts(0))
        XCTAssertFalse(Metric.weight.accepts(.nan))
        XCTAssertFalse(Metric.bodyFat.accepts(101))
        XCTAssertFalse(Metric.lumenScore.accepts(2.5))
        XCTAssertTrue(Metric.lumenScore.accepts(3))
    }

    func testMissingAndSourceSeparation() {
        XCTAssertTrue(Analytics.summaries([], metric: .protein).isEmpty)
        let a = imported("a", metric: .protein, value: 20, source: "a")
        let b = imported("b", metric: .protein, value: 15, source: "a")
        let c = imported("c", metric: .protein, value: 40, source: "b")
        let summaries = Analytics.summaries([a, b, c], metric: .protein)
        XCTAssertEqual(summaries.count, 2)
        XCTAssertEqual(summaries.first?.value, 35)
        XCTAssertEqual(summaries.last?.value, 40)
    }

    func testSleepOverlap() {
        let a = imported("a", metric: .sleep, value: 2, end: date.addingTimeInterval(7200))
        var b = imported("b", metric: .sleep, value: 2, end: date.addingTimeInterval(10800))
        b.start += 3600
        XCTAssertEqual(Analytics.sleepDuration([a,b]), 3)
    }

    func testDailyPointsDoNotFillGaps() {
        var later = imported("later")
        later.start += 86400 * 3
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let points = Analytics.dailyPoints([imported("earlier"), later], metric: .glucose, sourceID: "hk:synthetic", calendar: calendar)
        XCTAssertEqual(points.count, 2)
        XCTAssertEqual(calendar.dateComponents([.day], from: points[0].date, to: points[1].date).day, 3)
    }

    func testCSVQuotingValidationAndStableIDs() throws {
        let csv = """
        metric,value,unit,timestamp,source,external_id
        protein,20,g,2026-01-01T12:30:00Z,"Example, device",row-1
        bodyFat,101,%,2026-01-01T12:30:00Z,Example,row-2
        glucose,90,mg/dL,2026-01-01T12:30:00-08:00,Example,row-3
        """
        let preview = try CSVImporter.parse(Data(csv.utf8))
        XCTAssertEqual(preview.rowCount, 3)
        XCTAssertEqual(preview.invalid, 1)
        XCTAssertEqual(preview.records.count, 2)
        XCTAssertEqual(preview.records.first?.sourceName, "Example, device")
        let again = try CSVImporter.parse(Data(csv.utf8))
        XCTAssertEqual(preview.records.map(\.id), again.records.map(\.id))
        XCTAssertThrowsError(try CSVImporter.rows("a,\"unclosed"))
    }

    func testIncrementalImportAndDeletion() async throws {
        let db = try Repository(path: ":memory:")
        let a = imported("hk:a")
        let b = imported("hk:b")
        let first = try await db.applyImport([a,b], source: "Apple Health", checkpoint: (.glucose, Data([1])))
        XCTAssertEqual(first.inserted, 2)
        let duplicate = try await db.applyImport([a], source: "Apple Health")
        XCTAssertEqual(duplicate.duplicates, 1)
        let anchor = try await db.anchor(for: .glucose)
        XCTAssertEqual(anchor, Data([1]))
        let result = try await db.applyImport([], source: "Apple Health", deletedIDs: [a.id], checkpoint: (.glucose, Data([2])))
        XCTAssertEqual(result.deleted, 1)
        let bundle = try await db.export()
        XCTAssertEqual(bundle.observations.map(\.id), [b.id])
        XCTAssertEqual(bundle.observations.first?.metric, .glucose)
        try await db.deleteImported(kind: "healthkit")
        let after = try await db.export()
        let cleared = try await db.anchor(for: .glucose)
        XCTAssertTrue(after.observations.isEmpty)
        XCTAssertNil(cleared)
    }

    func testManualUpdateExportAndErase() async throws {
        let db = try Repository(path: ":memory:")
        var record = Observation.manual(metric: .weight, value: 80, date: date)
        try await db.save(record)
        record.value = 81
        try await db.save(record)
        let event = JournalEvent(kind: .meal, title: "Synthetic meal", start: date.timeIntervalSince1970, end: nil, note: "")
        try await db.save(event)
        let all = try await db.export()
        XCTAssertEqual(all.observations.count, 1)
        XCTAssertEqual(all.observations.first?.value, 81)
        XCTAssertEqual(all.events.count, 1)
        let encoded = try JSONEncoder().encode(all)
        let decoded = try JSONDecoder().decode(ExportBundle.self, from: encoded)
        XCTAssertEqual(decoded.observations, all.observations)
        try await db.eraseAll()
        let empty = try await db.export()
        XCTAssertTrue(empty.observations.isEmpty && empty.events.isEmpty)
    }

    func testDayBoundary() async throws {
        let db = try Repository(path: ":memory:")
        let end = date.addingTimeInterval(86400)
        let earlier = Observation.manual(metric: .weight, value: 80, date: date)
        let boundary = Observation.manual(metric: .weight, value: 81, date: end)
        try await db.save(earlier)
        try await db.save(boundary)
        let observations = try await db.observations(from: date, to: end)
        XCTAssertEqual(observations.map(\.id), [earlier.id])
    }

    func testArchiveRestorePreservesEditsAndIsIdempotent() async throws {
        let source = try Repository(path: ":memory:")
        let reading = Observation.manual(metric: .weight, value: 80, date: date)
        let journal = JournalEvent(kind: .meal, title: "Synthetic meal", start: date.timeIntervalSince1970, end: nil, note: "")
        try await source.save(reading)
        try await source.save(journal)
        let archive = try await source.export()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let preview = try BackupPreview.parse(encoder.encode(archive))
        let destination = try Repository(path: ":memory:")
        var localEdit = reading
        localEdit.value = 81
        try await destination.save(localEdit)
        let result = try await destination.restore(preview.bundle)
        XCTAssertEqual(result.observationsAdded, 0)
        XCTAssertEqual(result.eventsAdded, 1)
        XCTAssertEqual(result.existingIDsSkipped, 1)
        let repeatResult = try await destination.restore(preview.bundle)
        XCTAssertEqual(repeatResult.existingIDsSkipped, 2)
        let restored = try await destination.export()
        XCTAssertEqual(restored.observations.first?.value, 81)
        XCTAssertEqual(restored.events, [journal])
        let anchor = try await destination.anchor(for: .weight)
        XCTAssertNil(anchor)
    }

    func testArchiveRejectsInvalidRecordBeforeWriting() async throws {
        let repo = try Repository(path: ":memory:")
        let valid = Observation.manual(metric: .protein, value: 20, date: date)
        var invalid = valid
        invalid.id = "invalid"
        invalid.value = -1
        let archive = ExportBundle(observations: [valid, invalid], events: [])
        do {
            _ = try await repo.restore(archive)
            XCTFail("Invalid archive should not be restored")
        } catch BackupError.invalidRecord {}
        let after = try await repo.export()
        XCTAssertTrue(after.observations.isEmpty)
        XCTAssertThrowsError(try BackupPreview.parse(Data("{\"formatVersion\":2}".utf8))) { error in
            guard let backupError = error as? BackupError, case .unsupportedVersion = backupError else { return XCTFail("Unexpected error: \(error)") }
        }
    }
}
