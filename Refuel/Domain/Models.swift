import Foundation

enum Domain: String, CaseIterable, Identifiable, Sendable {
    case nutrition = "Nutrition", metabolic = "Metabolic", body = "Body composition"
    case recovery = "Recovery", activity = "Activity"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .nutrition: "fork.knife"
        case .metabolic: "waveform.path.ecg"
        case .body: "scalemass"
        case .recovery: "moon.stars"
        case .activity: "figure.walk"
        }
    }
}

enum Aggregation: String, Sendable {
    case sum = "Recorded total", mean = "Sample mean", latest = "Latest reading"
    case duration = "Recorded duration"
}

// Display-only preference; persisted observations, file imports and exports
// always retain their canonical metric units.
enum DisplayUnits: String, CaseIterable, Identifiable, Sendable {
    case metric = "Metric"
    case us = "US customary"
    var id: String { rawValue }
    static var preferred: Self { Locale.current.measurementSystem == .us ? .us : .metric }
}

enum Metric: String, CaseIterable, Identifiable, Codable, Sendable {
    case energy, protein, fiber, carbohydrate, fat, water
    case glucose, lumenScore, weight, bodyFat, leanMass
    case restingHeartRate, hrvSDNN, sleep, steps, activeEnergy

    var id: String { rawValue }
    var title: String {
        switch self {
        case .energy: "Energy intake"
        case .protein: "Protein"
        case .fiber: "Fiber"
        case .carbohydrate: "Carbohydrates"
        case .fat: "Fat"
        case .water: "Water"
        case .glucose: "Glucose"
        case .lumenScore: "Lumen reading"
        case .weight: "Weight"
        case .bodyFat: "Body fat estimate"
        case .leanMass: "Lean mass estimate"
        case .restingHeartRate: "Resting heart rate"
        case .hrvSDNN: "HRV (SDNN)"
        case .sleep: "Sleep"
        case .steps: "Steps"
        case .activeEnergy: "Active energy"
        }
    }
    var domain: Domain {
        switch self {
        case .energy, .protein, .fiber, .carbohydrate, .fat, .water: .nutrition
        case .glucose, .lumenScore: .metabolic
        case .weight, .bodyFat, .leanMass: .body
        case .restingHeartRate, .hrvSDNN, .sleep: .recovery
        case .steps, .activeEnergy: .activity
        }
    }
    var unit: String {
        switch self {
        case .energy, .activeEnergy: "kcal"
        case .protein, .fiber, .carbohydrate, .fat: "g"
        case .water: "mL"
        case .glucose: "mg/dL"
        case .lumenScore: "score (1–5)"
        case .weight, .leanMass: "kg"
        case .bodyFat: "%"
        case .restingHeartRate: "bpm"
        case .hrvSDNN: "ms"
        case .sleep: "h"
        case .steps: "steps"
        }
    }
    var aggregation: Aggregation {
        switch self {
        case .energy, .protein, .fiber, .carbohydrate, .fat, .water, .steps, .activeEnergy: .sum
        case .glucose, .restingHeartRate, .hrvSDNN: .mean
        case .sleep: .duration
        default: .latest
        }
    }
    var allowsZero: Bool { [.energy, .protein, .fiber, .carbohydrate, .fat, .water, .steps, .activeEnergy].contains(self) }
    func accepts(_ value: Double) -> Bool {
        guard value.isFinite, value >= 0, value > 0 || allowsZero else { return false }
        switch self {
        case .bodyFat: return value <= 100
        case .lumenScore: return (1...5).contains(value) && value.rounded() == value
        case .sleep: return value <= 24
        case .steps: return value.rounded() == value
        default: return true
        }
    }
    func display(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...(self == .weight || self == .leanMass || self == .bodyFat || self == .sleep ? 1 : 0))))
    }
    func presentationUnit(_ units: DisplayUnits) -> String {
        if units == .us {
            if self == .weight || self == .leanMass { return "lb" }
            if self == .water { return "fl oz (US)" }
        }
        return unit
    }

    func presentationValue(_ canonical: Double, units: DisplayUnits) -> Double {
        if units == .us {
            if self == .weight || self == .leanMass { return canonical * 2.2046226218487757 }
            if self == .water { return canonical / 29.5735295625 }
        }
        return canonical
    }

    func canonicalValue(_ presented: Double, units: DisplayUnits) -> Double {
        if units == .us {
            if self == .weight || self == .leanMass { return presented / 2.2046226218487757 }
            if self == .water { return presented * 29.5735295625 }
        }
        return presented
    }

    func display(_ canonical: Double, units: DisplayUnits) -> String {
        presentationValue(canonical, units: units).formatted(.number.precision(.fractionLength(
            0...((self == .weight || self == .leanMass || self == .bodyFat || self == .sleep || (self == .water && units == .us)) ? 1 : 0))))
    }

    var limitation: String {
        switch self {
        case .glucose: "Sample averages depend on sensor coverage; glucose does not measure fat loss or fasting effectiveness."
        case .lumenScore: "Vendor-specific reading; not a direct measure of body-fat loss."
        case .bodyFat, .leanMass: "Consumer-device estimates vary with measurement conditions."
        case .hrvSDNN: "SDNN is a specific HRV method; not interchangeable with RMSSD."
        case .sleep: "Sleep is grouped by recorded end date; overlapping intervals from the same source are counted once."
        case .steps, .activeEnergy: "Source-specific recorded totals; overlapping samples or incomplete coverage can affect totals."
        default: domain == .nutrition ? "Recorded intake may be incomplete; a total is not a measure of nutritional adequacy." : "Recorded observations may not cover the full period."
        }
    }
}

struct Observation: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var metric: Metric
    var value: Double
    var unit: String
    var start: Double
    var end: Double?
    var importedAt: Double
    var sourceID: String
    var sourceName: String
    var origin: String
    var timeZone: String?
    var note: String?
    var sourceVersion: String? = nil
    // A date-only source observation has no known time of day.
    var recordedDay: String? = nil
    var date: Date { Date(timeIntervalSince1970: start) }
    var endDate: Date? { end.map { Date(timeIntervalSince1970: $0) } }
    var groupingDate: Date { groupingDate(in: .current) }
    func groupingDate(in calendar: Calendar) -> Date {
        if let recordedDay, let localDate = LocalDay.date(for: recordedDay, timeZone: calendar.timeZone) {
            return localDate
        }
        return metric == .sleep ? endDate ?? date : date
    }

    static func manual(metric: Metric, value: Double, date: Date, note: String? = nil, id: String = UUID().uuidString) -> Self {
        .init(id: id, metric: metric, value: value, unit: metric.unit, start: date.timeIntervalSince1970,
              end: nil, importedAt: Date().timeIntervalSince1970, sourceID: "manual", sourceName: "Manual",
              origin: "manual", timeZone: TimeZone.current.identifier, note: note)
    }
    var isValid: Bool {
        metric.accepts(value) && unit == metric.unit && start.isFinite && importedAt.isFinite &&
        (end.map { $0.isFinite && $0 >= start } ?? true) &&
        !id.isEmpty && !sourceID.isEmpty && !sourceName.isEmpty &&
        (recordedDay.map { LocalDay.date(for: $0, timeZone: TimeZone(secondsFromGMT: 0)!) != nil &&
            metric.domain == .nutrition && origin == "file" && end == nil } ?? true)
    }
}

enum EventKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case meal = "Meal", fasting = "Fasting interval", workout = "Workout", medication = "Medication note", symptom = "Symptom", note = "Note"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .meal: "fork.knife"
        case .fasting: "clock"
        case .workout: "figure.run"
        case .medication: "cross.case"
        case .symptom: "heart.text.square"
        case .note: "note.text"
        }
    }
}

struct JournalEvent: Codable, Identifiable, Hashable, Sendable {
    var id = UUID().uuidString
    var kind: EventKind
    var title: String
    var start: Double
    var end: Double?
    var note: String
    var timeZone = TimeZone.current.identifier
    var date: Date { Date(timeIntervalSince1970: start) }
    var endDate: Date? { end.map { Date(timeIntervalSince1970: $0) } }
    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && start.isFinite &&
        (end.map { $0.isFinite && $0 > start } ?? (kind != .fasting))
    }
}

struct ImportReport: Codable, Identifiable, Sendable {
    var id = UUID().uuidString
    var source: String
    var completedAt = Date().timeIntervalSince1970
    var inserted = 0
    var updated = 0
    var duplicates = 0
    var invalid = 0
    var deleted = 0
    var status = "Completed"
    var summary: String { "\(inserted) added · \(updated) updated · \(duplicates) duplicates · \(invalid) invalid · \(deleted) removed" }
}

struct ExportBundle: Codable, Sendable {
    var formatVersion = 1
    var exportedAt = Date()
    var observations: [Observation]
    var events: [JournalEvent]
}


// Refuel JSON v1 is a portable record archive, not a copy of the SQLite store.
// Importing never transfers permissions, checkpoints, preferences or credentials.
enum BackupError: LocalizedError {
    case tooLarge, malformed, unsupportedVersion, invalidRecord

    var errorDescription: String? {
        switch self {
        case .tooLarge: "Choose a Refuel JSON archive no larger than 100 MB."
        case .malformed: "This file is not a readable Refuel JSON archive."
        case .unsupportedVersion: "This archive version is not supported by this version of Refuel."
        case .invalidRecord: "This archive contains invalid records. Nothing was imported."
        }
    }
}

struct BackupPreview: Identifiable, Sendable {
    static let maximumBytes = 100_000_000
    let id = UUID()
    let bundle: ExportBundle
    var sourceNames: [String] { Set(bundle.observations.map(\.sourceName)).sorted() }

    static func parse(_ data: Data) throws -> BackupPreview {
        guard data.count <= maximumBytes else { throw BackupError.tooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // Check the envelope first so a future schema is reported accurately.
        struct Envelope: Decodable { let formatVersion: Int }
        guard let header = try? decoder.decode(Envelope.self, from: data) else { throw BackupError.malformed }
        guard header.formatVersion == 1 else { throw BackupError.unsupportedVersion }
        guard let bundle = try? decoder.decode(ExportBundle.self, from: data) else { throw BackupError.malformed }
        try validate(bundle)
        return BackupPreview(bundle: bundle)
    }

    static func validate(_ bundle: ExportBundle) throws {
        guard bundle.formatVersion == 1 else { throw BackupError.unsupportedVersion }
        guard bundle.exportedAt.timeIntervalSince1970.isFinite else { throw BackupError.invalidRecord }
        for record in bundle.observations {
            guard record.isValid else { throw BackupError.invalidRecord }
            switch record.origin {
            case "manual":
                guard record.sourceID == "manual" else { throw BackupError.invalidRecord }
            case "file":
                guard record.id.hasPrefix("file:"), record.sourceID.hasPrefix("file:") else { throw BackupError.invalidRecord }
            case "healthkit":
                guard record.id.hasPrefix("hk:"), record.sourceID.hasPrefix("hk:") else { throw BackupError.invalidRecord }
            default: throw BackupError.invalidRecord
            }
        }
        guard bundle.events.allSatisfy({ $0.isValid && !$0.id.isEmpty }) else { throw BackupError.invalidRecord }
    }
}

struct RestoreResult: Sendable {
    var observationsAdded = 0
    var eventsAdded = 0
    var existingIDsSkipped = 0

    var description: String {
        "\(observationsAdded) measurements restored · \(eventsAdded) journal entries restored · \(existingIDsSkipped) existing IDs skipped"
    }
}

// Daily summaries retain the source's Gregorian calendar date rather than
// inventing a meal time or allowing travel across timezones to shift the day.
enum LocalDay {
    static func date(for key: String, timeZone: TimeZone) -> Date? {
        let pieces = key.split(separator: "-", omittingEmptySubsequences: false)
        guard pieces.count == 3, pieces[0].count == 4, pieces[1].count == 2, pieces[2].count == 2,
              let year = Int(pieces[0]), let month = Int(pieces[1]), let day = Int(pieces[2]),
              (1...9999).contains(year) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)),
              self.key(for: date, timeZone: timeZone) == key else { return nil }
        return date
    }

    static func key(for date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }
}

// Summary of stored observations, independent of the selected dashboard date.
// This is evidence of locally available data, not a device or permission status.
struct SourceInventoryItem: Identifiable, Sendable {
    let sourceID: String
    let sourceName: String
    let origin: String
    let metric: Metric
    let count: Int
    let latestTimestamp: Double?
    let latestDay: String?
    let latestImportedAt: Double

    var id: String { "\(origin)|\(sourceID)|\(metric.rawValue)|\(latestDay == nil ? "timed" : "daily")" }
    var originTitle: String {
        switch origin {
        case "healthkit": "Apple Health"
        case "file": "File import"
        default: "Manual"
        }
    }
    var latestLabel: String {
        if let latestDay { return latestDay + " · daily total" }
        return latestTimestamp.map { Date(timeIntervalSince1970: $0).formatted(date: .abbreviated, time: .shortened) } ?? "Unknown"
    }
}
