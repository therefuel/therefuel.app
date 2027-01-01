import Foundation

struct SourceSummary: Identifiable, Hashable {
    var sourceID: String
    var sourceName: String
    var value: Double
    var count: Int
    var latest: Date
    var id: String { sourceID }
}

struct DailyPoint: Identifiable, Hashable {
    var date: Date
    var value: Double
    var sampleCount: Int
    var id: Date { date }
}

enum Analytics {
    static func summaries(_ samples: [Observation], metric: Metric) -> [SourceSummary] {
        Dictionary(grouping: samples.filter { $0.metric == metric && $0.isValid }, by: \.sourceID)
            .compactMap { source, records -> SourceSummary? in
                let sorted = records.sorted { $0.groupingDate < $1.groupingDate }
                guard let last = sorted.last else { return nil }
                let value: Double
                switch metric.aggregation {
                case .sum: value = sorted.reduce(0) { $0 + $1.value }
                case .mean: value = sorted.reduce(0) { $0 + $1.value } / Double(sorted.count)
                case .latest: value = last.value
                case .duration: value = sleepDuration(sorted)
                }
                guard value.isFinite else { return nil }
                return SourceSummary(sourceID: source, sourceName: last.sourceName, value: value, count: sorted.count, latest: last.groupingDate)
            }
            .sorted { $0.sourceID < $1.sourceID }
    }

    // All sleep intervals are grouped by their end day by the caller.
    // For a single source, merge overlapping intervals rather than double-counting stages.
    // Manual duration-only readings are shown as the latest entry for that same source/day.
    static func sleepDuration(_ records: [Observation]) -> Double {
        let intervals = records.compactMap { record -> (Double, Double)? in
            guard let end = record.end, end > record.start else { return nil }
            return (record.start, end)
        }.sorted { $0.0 < $1.0 }
        guard var current = intervals.first else { return records.max(by: { $0.start < $1.start })?.value ?? 0 }
        var total = 0.0
        for interval in intervals.dropFirst() {
            if interval.0 <= current.1 { current.1 = max(current.1, interval.1) }
            else { total += current.1 - current.0; current = interval }
        }
        return (total + current.1 - current.0) / 3600
    }

    static func dailyPoints(_ samples: [Observation], metric: Metric, sourceID: String, calendar: Calendar = .current) -> [DailyPoint] {
        let matching = samples.filter { $0.metric == metric && $0.sourceID == sourceID }
        return Dictionary(grouping: matching, by: { calendar.startOfDay(for: $0.groupingDate(in: calendar)) })
            .compactMap { day, values in
                summaries(values, metric: metric).first.map { DailyPoint(date: day, value: $0.value, sampleCount: $0.count) }
            }.sorted { $0.date < $1.date }
    }
}
