import XCTest
import HealthKit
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

    func testHealthAuthorizationErrorClassification() {
        XCTAssertTrue(HealthKitImporter.isAuthorizationNotDetermined(NSError(domain: HKErrorDomain, code: 5)))
        XCTAssertFalse(HealthKitImporter.isAuthorizationNotDetermined(NSError(domain: HKErrorDomain, code: 6)))
        XCTAssertFalse(HealthKitImporter.isAuthorizationNotDetermined(NSError(domain: "Other", code: 5)))
    }

    func testForegroundSyncThrottle() {
        XCTAssertTrue(AppModel.foregroundSyncDue(lastAttempt: nil, now: date))
        XCTAssertFalse(AppModel.foregroundSyncDue(lastAttempt: date, now: date.addingTimeInterval(30)))
        XCTAssertTrue(AppModel.foregroundSyncDue(lastAttempt: date, now: date.addingTimeInterval(60)))
        XCTAssertTrue(AppModel.foregroundSyncDue(lastAttempt: date, now: date.addingTimeInterval(-1)))
    }

    func testHealthSyncDiagnosticIsPersistedAndClearedWithHealthData() async throws {
        let db = try Repository(path: ":memory:")
        try await db.recordHealthSync(status: "Automatic sync: permission needs attention")
        let sync = try await db.lastHealthSync()
        XCTAssertEqual(sync?.status, "Automatic sync: permission needs attention")
        let batch = try await db.lastHealthBatch()
        XCTAssertNil(batch)
        try await db.deleteImported(kind: "healthkit")
        let cleared = try await db.lastHealthSync()
        XCTAssertNil(cleared)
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

    func testRecentAndFullHistoryCheckpointsAreIndependent() async throws {
        let db = try Repository(path: ":memory:")
        let recent = HealthKitImporter.checkpointKey(metric: .glucose, since: date)
        let full = HealthKitImporter.checkpointKey(metric: .glucose, since: nil)
        XCTAssertNotEqual(recent, full)
        XCTAssertNotEqual(recent, HealthKitImporter.checkpointKey(metric: .glucose, since: date.addingTimeInterval(86400)))
        _ = try await db.applyImport([imported("hk:a")], source: "Apple Health", checkpoint: (.glucose, Data([1])))
        let duplicate = try await db.applyImport([imported("hk:a")], source: "Apple Health", checkpoint: (.glucose, Data([2])), checkpointKey: recent)
        XCTAssertEqual(duplicate.duplicates, 1)
        let historyAnchor = try await db.anchor(forKey: full)
        let recentAnchor = try await db.anchor(forKey: recent)
        XCTAssertEqual(historyAnchor, Data([1]))
        XCTAssertEqual(recentAnchor, Data([2]))
        try await db.deleteImported(kind: "healthkit")
        let after = try await db.anchor(forKey: recent)
        XCTAssertNil(after)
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

    func testCronometerDailyImportKeepsDateAndMissingness() throws {
        let csv = """
        Date,Energy (kJ),Protein (g),Fiber (g),Net Carbs (g),Fat (g)
        2026-01-01,418.4,12,,24,0
        2026-01-02,,18,5,20,7
        """
        let parsed = try CronometerDailyImporter.parse(Data(csv.utf8), timeZone: TimeZone(secondsFromGMT: -3600 * 8)!)
        XCTAssertTrue(parsed.dailyNutrition)
        XCTAssertEqual(parsed.rowCount, 2)
        XCTAssertEqual(parsed.records.count, 6)
        XCTAssertFalse(parsed.records.contains { $0.metric == .carbohydrate })
        XCTAssertFalse(parsed.records.contains { $0.metric == .fiber && $0.recordedDay == "2026-01-01" })
        XCTAssertEqual(parsed.records.first { $0.metric == .energy }?.value ?? -1, 100, accuracy: 0.001)
        let record = try XCTUnwrap(parsed.records.first { $0.metric == .protein })
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 3600 * 14)!
        XCTAssertEqual(LocalDay.key(for: record.groupingDate(in: calendar), timeZone: calendar.timeZone), record.recordedDay)
        XCTAssertThrowsError(try CronometerDailyImporter.parse(Data("Date,Protein (g)\n2026-01-01,10\n2026-01-01,20".utf8)))
        XCTAssertNil(LocalDay.date(for: "2026-02-30", timeZone: .current))
    }

    func testCronometerCorrectedDailyTotalsUpdateInPlace() async throws {
        let db = try Repository(path: ":memory:")
        let first = try CronometerDailyImporter.parse(Data("Date,Protein (g)\n2026-01-01,12".utf8))
        let changed = try CronometerDailyImporter.parse(Data("Date,Protein (g)\n2026-01-01,15".utf8))
        let a = try await db.applyImport(first.records, source: "Cronometer Daily Nutrition", replaceDailyNutrition: true)
        let b = try await db.applyImport(changed.records, source: "Cronometer Daily Nutrition", replaceDailyNutrition: true)
        let c = try await db.applyImport(changed.records, source: "Cronometer Daily Nutrition", replaceDailyNutrition: true)
        XCTAssertEqual(a.inserted, 1)
        XCTAssertEqual(b.updated, 1)
        XCTAssertEqual(c.duplicates, 1)
        let bundle = try await db.export()
        XCTAssertEqual(bundle.observations.count, 1)
        XCTAssertEqual(bundle.observations.first?.value, 15)
        XCTAssertEqual(bundle.observations.first?.recordedDay, "2026-01-01")
    }

    func testDisplayUnitsRoundTripWithoutChangingCanonicalData() {
        let kg = 80.0
        let pounds = Metric.weight.presentationValue(kg, units: .us)
        XCTAssertEqual(pounds, 176.369809747902, accuracy: 0.00001)
        XCTAssertEqual(Metric.weight.canonicalValue(pounds, units: .us), kg, accuracy: 0.000001)
        XCTAssertEqual(Metric.water.presentationValue(29.5735295625, units: .us), 1, accuracy: 0.000001)
        XCTAssertEqual(Metric.water.canonicalValue(1, units: .us), 29.5735295625, accuracy: 0.000001)
        XCTAssertEqual(Metric.glucose.presentationValue(100, units: .us), 100)
        XCTAssertEqual(Metric.weight.unit, "kg")
        XCTAssertEqual(Metric.weight.presentationUnit(.us), "lb")
        XCTAssertEqual(Metric.weight.presentationUnit(.metric), "kg")
    }

    func testPeriodComparisonUsesRecordedDaysAndSingleSource() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = calendar.startOfDay(for: date)
        var current = imported("current", metric: .weight, value: 80)
        current.start = day.addingTimeInterval(3600).timeIntervalSince1970
        var sameDayLater = current
        sameDayLater.id = "later"
        sameDayLater.start += 3600
        sameDayLater.value = 81
        var previous = current
        previous.id = "previous"
        previous.start -= 7 * 86400
        previous.value = 82
        var other = current
        other.id = "other"
        other.sourceID = "different-source"
        other.value = 99
        let comparison = try XCTUnwrap(Analytics.comparePeriods([current, sameDayLater, previous, other],
            metric: .weight, sourceID: current.sourceID, endingOn: day, days: 7, calendar: calendar))
        XCTAssertEqual(comparison.current.mean, 81)
        XCTAssertEqual(comparison.current.recordedDays, 1)
        XCTAssertEqual(comparison.current.sampleCount, 2)
        XCTAssertEqual(comparison.previous.mean, 82)
        XCTAssertEqual(comparison.previous.recordedDays, 1)
        XCTAssertEqual(comparison.current.expectedDays, 7)
    }

    func testJournalContextIncludesOverlappingIntervalsAndExcludesEndBoundary() {
        let start = date
        let end = date.addingTimeInterval(3600)
        let current = JournalEvent(kind: .meal, title: "Synthetic meal", start: start.timeIntervalSince1970, end: nil, note: "")
        let overlapping = JournalEvent(kind: .workout, title: "Synthetic interval",
            start: start.addingTimeInterval(-30).timeIntervalSince1970,
            end: start.addingTimeInterval(30).timeIntervalSince1970, note: "")
        let outside = JournalEvent(kind: .note, title: "Outside", start: end.timeIntervalSince1970, end: nil, note: "")
        XCTAssertEqual(Analytics.journalContext([outside, current, overlapping], from: start, to: end).map(\.id),
                       [overlapping.id, current.id])
    }
    func testSourceInventoryRetainsOriginalMeasurementDateAndSeparatesSources() async throws {
        let db = try Repository(path: ":memory:")
        var a = imported("hk:a")
        a.start -= 100 * 86400
        a.importedAt = date.timeIntervalSince1970
        var b = imported("hk:b")
        b.sourceName = "New name"
        b.start -= 99 * 86400
        b.importedAt = a.importedAt - 60
        let c = imported("hk:c", source: "hk:other")
        _ = try await db.applyImport([a, b, c], source: "Apple Health")
        let inventory = try await db.sourceInventory()
        let first = try XCTUnwrap(inventory.first { $0.sourceID == a.sourceID })
        XCTAssertEqual(first.count, 2)
        XCTAssertEqual(first.sourceName, b.sourceName)
        XCTAssertEqual(first.latestTimestamp, b.start)
        XCTAssertEqual(first.latestImportedAt, a.importedAt)
        XCTAssertEqual(inventory.count, 2)
        let csv = "Date,Protein (g)\n2026-01-01,42"
        let preview = try CronometerDailyImporter.parse(Data(csv.utf8))
        _ = try await db.applyImport(preview.records, source: "Cronometer Daily Nutrition", replaceDailyNutrition: true)
        let withDaily = try await db.sourceInventory()
        let daily = try XCTUnwrap(withDaily.first { $0.latestDay != nil })
        XCTAssertEqual(daily.latestDay, "2026-01-01")
        XCTAssertNil(daily.latestTimestamp)
        try await db.deleteImported(kind: "healthkit")
        let afterDelete = try await db.sourceInventory()
        XCTAssertEqual(afterDelete.count, 1)
        let lastBatch = try await db.lastHealthBatch()
        XCTAssertNil(lastBatch)
    }

    func testTimelineKeepsDailyTotalsOutsideHoursAndPreservesContext() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = try XCTUnwrap(LocalDay.date(for: "2026-01-01", timeZone: calendar.timeZone)).addingTimeInterval(-12 * 3600)
        var a = imported("a")
        a.start = day.addingTimeInterval(8 * 3600 + 60).timeIntervalSince1970
        var b = a
        b.id = "b"
        b.start += 300
        b.value = 110
        var other = b
        other.id = "other"
        other.sourceID = "hk:other"
        let daily = try CronometerDailyImporter.parse(Data("Date,Protein (g)\n2026-01-01,42".utf8)).records
        let overlapping = JournalEvent(kind: .workout, title: "Earlier", start: day.addingTimeInterval(-60).timeIntervalSince1970,
            end: day.addingTimeInterval(10).timeIntervalSince1970, note: "")
        let meal = JournalEvent(kind: .meal, title: "Meal", start: a.start + 60, end: nil, note: "")
        let nextDay = JournalEvent(kind: .note, title: "Next day", start: day.addingTimeInterval(86400).timeIntervalSince1970, end: nil, note: "")
        let timeline = Analytics.timeline([a,b,other] + daily, events: [meal, overlapping, nextDay], day: day, calendar: calendar)
        XCTAssertEqual(timeline.earlierEvents.map(\.id), [overlapping.id])
        XCTAssertEqual(timeline.hours.count, 1)
        XCTAssertEqual(timeline.hours.first?.events.map(\.id), [meal.id])
        XCTAssertEqual(timeline.hours.first?.readings.count, 2)
        let group = try XCTUnwrap(timeline.hours.first?.readings.first { $0.summary.sourceID == a.sourceID })
        XCTAssertEqual(group.summary.count, 2)
        XCTAssertEqual(group.summary.value, 105)
        XCTAssertEqual(timeline.dailyTotals.first?.summary.value, 42)
        XCTAssertEqual(timeline.dailyTotals.count, 1)
    }

    func testNutritionReviewSeparatesTimedAndDateOnlyAndDistinguishesMissingFromZero() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = try XCTUnwrap(LocalDay.date(for: "2026-01-07", timeZone: calendar.timeZone))
        let csv = "Date,Protein (g),Fiber (g)\n2026-01-01,0,\n2026-01-07,40,12"
        let totals = try CronometerDailyImporter.parse(Data(csv.utf8)).records
        var timed = imported("timed", metric: .protein, value: 100, source: CronometerDailyImporter.sourceID)
        timed.start = day.timeIntervalSince1970
        let other = Observation.manual(metric: .protein, value: 25, date: day)
        let records = totals + [timed, other]
        let sources = Analytics.nutritionSources(records, endingOn: day, calendar: calendar)
        XCTAssertEqual(sources.count, 3)
        let daily = try XCTUnwrap(sources.first { $0.daily })
        let review = Analytics.nutritionReview(records, source: daily, endingOn: day, calendar: calendar)
        let protein = try XCTUnwrap(review.first { $0.metric == .protein })
        XCTAssertEqual(protein.today, 40)
        XCTAssertEqual(protein.days.count, 2)
        XCTAssertEqual(protein.average, 20)
        let fiber = try XCTUnwrap(review.first { $0.metric == .fiber })
        XCTAssertEqual(fiber.days.count, 1)
        XCTAssertEqual(fiber.average, 12)
        let energy = try XCTUnwrap(review.first { $0.metric == .energy })
        XCTAssertNil(energy.today)
        XCTAssertNil(energy.average)
    }

    func testResearchComparisonRejectsOverlapAndOutOfWindowAndSeparatesSources() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let end = try XCTUnwrap(LocalDay.date(for: "2026-01-14", timeZone: calendar.timeZone))
        let baseline = try XCTUnwrap(calendar.date(byAdding: .day, value: -8, to: end))
        var a = imported("baseline", metric: .weight, value: 80)
        a.start = baseline.timeIntervalSince1970
        var b = imported("comparison", metric: .weight, value: 81)
        b.start = end.timeIntervalSince1970
        var other = b
        other.id = "other"
        other.sourceID = "hk:other"
        other.value = 100
        let data = [a,b,other]
        let source = try XCTUnwrap(Analytics.researchSeries(data, metric: .weight).first { $0.sourceID == a.sourceID })
        let event = JournalEvent(kind: .note, title: "Context", start: b.start, end: nil, note: "")
        let result = try XCTUnwrap(Analytics.researchComparison(data, events: [event], metric: .weight, series: source,
            baselineEnd: baseline, comparisonEnd: end, days: 7, loadedThrough: end, calendar: calendar))
        XCTAssertEqual(result.baseline.summary.mean, 80)
        XCTAssertEqual(result.comparison.summary.mean, 81)
        XCTAssertEqual(result.baseline.summary.recordedDays, 1)
        XCTAssertEqual(result.comparison.events.map(\.id), [event.id])
        XCTAssertNil(Analytics.researchComparison(data, events: [], metric: .weight, series: source,
            baselineEnd: end, comparisonEnd: end, days: 7, loadedThrough: end, calendar: calendar))
        let veryEarly = end.addingTimeInterval(-88 * 86400)
        XCTAssertNil(Analytics.researchComparison(data, events: [], metric: .weight, series: source,
            baselineEnd: veryEarly, comparisonEnd: end, days: 7, loadedThrough: end, calendar: calendar))
    }

}
