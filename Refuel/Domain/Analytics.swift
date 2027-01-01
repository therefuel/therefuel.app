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

struct PeriodObservationSummary: Hashable {
    var start: Date
    var end: Date // exclusive
    var expectedDays: Int
    var recordedDays: Int
    var sampleCount: Int
    var mean: Double?
}

struct PeriodComparison: Hashable {
    var current: PeriodObservationSummary
    var previous: PeriodObservationSummary
}

extension Analytics {
    // Compare only a single metric and source. Calendar-based ranges handle
    // daylight saving changes and date-only nutrition totals. Missing days
    // are never imputed, and each recorded day receives equal weight.
    static func comparePeriods(_ samples: [Observation], metric: Metric, sourceID: String,
                               endingOn day: Date, days: Int, calendar: Calendar = .current) -> PeriodComparison? {
        guard days > 0, days <= 366,
              let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)),
              let start = calendar.date(byAdding: .day, value: -days, to: end),
              let previousStart = calendar.date(byAdding: .day, value: -days, to: start) else { return nil }
        let points = dailyPoints(samples, metric: metric, sourceID: sourceID, calendar: calendar)
        func summarize(_ from: Date, _ to: Date) -> PeriodObservationSummary {
            let selected = points.filter { $0.date >= from && $0.date < to }
            let mean: Double? = selected.isEmpty ? nil : selected.reduce(0.0) { $0 + $1.value / Double(selected.count) }
            return PeriodObservationSummary(start: from, end: to, expectedDays: days, recordedDays: selected.count,
                sampleCount: selected.reduce(0) { $0 + $1.sampleCount }, mean: mean?.isFinite == true ? mean : nil)
        }
        return PeriodComparison(current: summarize(start, end), previous: summarize(previousStart, start))
    }

    // Point markers correspond to actual user-recorded event starts only.
    // They are context, not a determination of a metabolic response.
    static func journalContext(_ events: [JournalEvent], from: Date, to: Date) -> [JournalEvent] {
        events.filter { event in
            event.isValid && event.date < to && (event.date >= from || (event.endDate ?? .distantPast) > from)
        }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
}
