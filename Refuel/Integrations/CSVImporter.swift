import Foundation
import CryptoKit

enum CSVError: LocalizedError {
    case tooLarge, encoding, malformed, header
    var errorDescription: String? {
        switch self {
        case .tooLarge: "Choose a CSV file smaller than 10 MB."
        case .encoding: "The file needs UTF-8 text."
        case .malformed: "The CSV contains malformed quoting."
        case .header: "Expected columns: metric,value,unit,timestamp,source,external_id."
        }
    }
}

struct CSVPreview: Identifiable, Sendable {
    var id = UUID()
    var records: [Observation]
    var invalid: Int
    var rowCount: Int
    var dailyNutrition: Bool = false
    var firstDate: Date? { records.map(\.date).min() }
    var lastDate: Date? { records.map(\.date).max() }
}

enum CSVImporter {
    static let header = ["metric", "value", "unit", "timestamp", "source", "external_id"]

    // A deliberately explicit exchange format. No inference about vendor exports.
    // RFC 4180 quoting, escaped quotes, embedded commas and line breaks.
    static func rows(_ text: String) throws -> [[String]] {
        var result: [[String]] = []
        var row: [String] = []
        var field = ""
        var state = 0 // unquoted, quoted, closed quote
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if state == 1 {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" { field.append("\""); i += 1 }
                    else { state = 2 }
                } else { field.append(c) }
            } else if c == "," {
                row.append(field); field = ""; state = 0
            } else if c == "\n" || c == "\r" || c == "\r\n" {
                row.append(field)
                if row.contains(where: { !$0.isEmpty }) { result.append(row) }
                row = []; field = ""; state = 0
                if c == "\r" && i + 1 < chars.count && chars[i + 1] == "\n" { i += 1 }
            } else if c == "\"" && state == 0 && field.isEmpty {
                state = 1
            } else if state == 2 || c == "\"" {
                throw CSVError.malformed
            } else {
                field.append(c)
            }
            i += 1
        }
        guard state != 1 else { throw CSVError.malformed }
        row.append(field)
        if row.contains(where: { !$0.isEmpty }) { result.append(row) }
        return result
    }

    static func parse(_ data: Data) throws -> CSVPreview {
        guard data.count <= 10_000_000 else { throw CSVError.tooLarge }
        guard var text = String(data: data, encoding: .utf8) else { throw CSVError.encoding }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let table = try rows(text)
        guard table.first?.map({ $0.trimmingCharacters(in: .whitespaces).lowercased() }) == header else { throw CSVError.header }
        let parser = ISO8601DateFormatter()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var records: [Observation] = []
        var invalid = 0
        for row in table.dropFirst() {
            guard row.count == 6, let metric = Metric(rawValue: row[0]),
                  let value = Double(row[1]), row[2] == metric.unit,
                  let date = parser.date(from: row[3]) ?? fractional.date(from: row[3]),
                  !row[4].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                invalid += 1; continue
            }
            let source = "file:" + digest(row[4])
            // External IDs identify the same observation across repeated exports.
            let identity = row[5].isEmpty ? [metric.rawValue, String(value), row[2], String(date.timeIntervalSince1970)].joined(separator: "|") : row[5]
            let record = Observation(id: "file:" + digest(source + "|" + metric.rawValue + "|" + identity),
                metric: metric, value: value, unit: metric.unit, start: date.timeIntervalSince1970,
                end: nil, importedAt: Date().timeIntervalSince1970, sourceID: source, sourceName: row[4],
                origin: "file", timeZone: nil, note: nil)
            if record.isValid { records.append(record) } else { invalid += 1 }
        }
        return CSVPreview(records: records, invalid: invalid, rowCount: table.count - 1)
    }

    private static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

enum CronometerImportError: LocalizedError {
    case columns, duplicateDate
    var errorDescription: String? {
        switch self {
        case .columns: "No supported date and nutrient columns were found. Export Daily Nutrition with explicit units."
        case .duplicateDate: "The file contains multiple rows for one date. Export Daily Nutrition with diary group rows disabled to avoid double-counting."
        }
    }
}

enum CronometerDailyImporter {
    static let sourceID = "file:cronometer:daily"
    // Only unambiguous, unit-labelled columns are accepted. Net carbs, diary
    // groups, water from foods and unrecognized micronutrients are not inferred.
    private static let aliases: [String: (Metric, Double)] = [
        "energy (kcal)": (.energy, 1), "calories (kcal)": (.energy, 1),
        "energy (kj)": (.energy, 1 / 4.184), "protein (g)": (.protein, 1),
        "fiber (g)": (.fiber, 1), "fibre (g)": (.fiber, 1),
        "dietary fiber (g)": (.fiber, 1), "dietary fibre (g)": (.fiber, 1),
        "carbs (g)": (.carbohydrate, 1), "carbohydrates (g)": (.carbohydrate, 1),
        "total carbs (g)": (.carbohydrate, 1), "total carbohydrates (g)": (.carbohydrate, 1),
        "fat (g)": (.fat, 1), "total fat (g)": (.fat, 1)
    ]

    static func parse(_ data: Data, timeZone: TimeZone = .current) throws -> CSVPreview {
        guard data.count <= 10_000_000 else { throw CSVError.tooLarge }
        guard var text = String(data: data, encoding: .utf8) else { throw CSVError.encoding }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let rows = try CSVImporter.rows(text)
        guard let header = rows.first else { throw CronometerImportError.columns }
        let columns = header.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let dateColumns = columns.indices.filter { ["date", "day"].contains(columns[$0]) }
        guard dateColumns.count == 1, let dateIndex = dateColumns.first else { throw CronometerImportError.columns }
        var mappings: [(Int, Metric, Double)] = []
        var metrics = Set<Metric>()
        for (index, name) in columns.enumerated() {
            guard let (metric, factor) = aliases[name] else { continue }
            // Ambiguous duplicate nutrient columns are rejected, not summed.
            guard metrics.insert(metric).inserted else { throw CronometerImportError.columns }
            mappings.append((index, metric, factor))
        }
        guard !mappings.isEmpty else { throw CronometerImportError.columns }
        var seen = Set<String>()
        var result: [Observation] = []
        var invalid = 0
        for row in rows.dropFirst() {
            guard row.count == columns.count else { invalid += 1; continue }
            let day = row[dateIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            guard let date = LocalDay.date(for: day, timeZone: timeZone) else { invalid += 1; continue }
            guard seen.insert(day).inserted else { throw CronometerImportError.duplicateDate }
            for (index, metric, factor) in mappings {
                let cell = row[index].trimmingCharacters(in: .whitespacesAndNewlines)
                if cell.isEmpty { continue } // absent is not zero
                guard let number = Double(cell), metric.accepts(number * factor) else { invalid += 1; continue }
                let item = Observation(id: "file:cronometer:daily:" + day + ":" + metric.rawValue,
                    metric: metric, value: number * factor, unit: metric.unit, start: date.timeIntervalSince1970,
                    end: nil, importedAt: Date().timeIntervalSince1970, sourceID: sourceID,
                    sourceName: "Cronometer Daily Nutrition", origin: "file", timeZone: timeZone.identifier,
                    note: nil, recordedDay: day)
                if item.isValid { result.append(item) } else { invalid += 1 }
            }
        }
        return CSVPreview(records: result, invalid: invalid, rowCount: rows.count - 1, dailyNutrition: true)
    }
}
