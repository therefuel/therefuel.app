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

struct TimelineReadingGroup: Identifiable {
    let metric: Metric
    let summary: SourceSummary
    let firstRecordedAt: Date
    let lastRecordedAt: Date
    var id: String { metric.rawValue + "|" + summary.sourceID }
}

struct TimelineHour: Identifiable {
    let start: Date
    let events: [JournalEvent]
    let readings: [TimelineReadingGroup]
    var id: Date { start }
}

struct DayTimeline {
    let earlierEvents: [JournalEvent]
    let hours: [TimelineHour]
    let dailyTotals: [TimelineReadingGroup]
}

extension Analytics {
    static func timeline(_ observations: [Observation], events: [JournalEvent], day: Date,
                         calendar: Calendar = .current) -> DayTimeline {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else {
            return DayTimeline(earlierEvents: [], hours: [], dailyTotals: [])
        }
        let records = observations.filter {
            let date = $0.groupingDate(in: calendar)
            return $0.isValid && date >= start && date < end
        }
        let context = journalContext(events, from: start, to: end)
        let earlier = context.filter { $0.date < start }
        func hour(_ date: Date) -> Date { calendar.dateInterval(of: .hour, for: date)?.start ?? date }
        let timed = Dictionary(grouping: records.filter { $0.recordedDay == nil },
                               by: { hour($0.groupingDate(in: calendar)) })
        let logged = Dictionary(grouping: context.filter { $0.date >= start }, by: { hour($0.date) })
        let hours = Set(timed.keys).union(logged.keys).sorted().map { key in
            TimelineHour(start: key, events: logged[key] ?? [],
                         readings: timelineGroups(timed[key] ?? [], calendar: calendar))
        }
        return DayTimeline(earlierEvents: earlier, hours: hours,
                           dailyTotals: timelineGroups(records.filter { $0.recordedDay != nil }, calendar: calendar))
    }

    private static func timelineGroups(_ records: [Observation], calendar: Calendar) -> [TimelineReadingGroup] {
        Metric.allCases.flatMap { metric in
            let matching = records.filter { $0.metric == metric }
            let sources = Dictionary(grouping: matching, by: \.sourceID)
            return sources.keys.sorted().compactMap { key -> TimelineReadingGroup? in
                guard let samples = sources[key], let summary = summaries(samples, metric: metric).first else { return nil }
                let dates = samples.map { $0.groupingDate(in: calendar) }
                guard let first = dates.min(), let last = dates.max() else { return nil }
                return TimelineReadingGroup(metric: metric, summary: summary, firstRecordedAt: first, lastRecordedAt: last)
            }
        }
    }
}

struct NutritionSource: Identifiable, Hashable {
    let sourceID: String
    let sourceName: String
    let daily: Bool
    var id: String { sourceID + (daily ? "|daily" : "|timed") }
    var label: String { sourceName + (daily ? " · daily totals" : " · timed entries") }
}

struct NutritionMetricReview: Identifiable {
    let metric: Metric
    let today: Double?
    let days: [DailyPoint]
    let average: Double?
    var id: Metric { metric }
}

extension Analytics {
    static let nutritionMetrics: [Metric] = [.protein, .fiber, .energy, .carbohydrate, .fat, .water]

    // Sources are kept separate even when one app exports both timed entries
    // and daily totals, since those can describe the same consumption.
    static func nutritionSources(_ observations: [Observation], endingOn day: Date,
                                 calendar: Calendar = .current) -> [NutritionSource] {
        let records = nutritionWindow(observations, endingOn: day, calendar: calendar)
        let groups = Dictionary(grouping: records, by: { $0.sourceID + ($0.recordedDay == nil ? "|timed" : "|daily") })
        return groups.values.compactMap { records -> NutritionSource? in
            guard let latest = records.max(by: { ($0.groupingDate(in: calendar), $0.id) < ($1.groupingDate(in: calendar), $1.id) }) else { return nil }
            return NutritionSource(sourceID: latest.sourceID, sourceName: latest.sourceName, daily: latest.recordedDay != nil)
        }.sorted { ($0.label, $0.id) < ($1.label, $1.id) }
    }

    static func nutritionReview(_ observations: [Observation], source: NutritionSource, endingOn day: Date,
                                calendar: Calendar = .current) -> [NutritionMetricReview] {
        let startOfDay = calendar.startOfDay(for: day)
        let samples = nutritionWindow(observations, endingOn: day, calendar: calendar).filter {
            $0.sourceID == source.sourceID && ($0.recordedDay != nil) == source.daily
        }
        return nutritionMetrics.map { metric in
            let points = dailyPoints(samples, metric: metric, sourceID: source.sourceID, calendar: calendar)
            let average = points.isEmpty ? nil : points.reduce(0.0) { $0 + $1.value / Double(points.count) }
            return NutritionMetricReview(metric: metric, today: points.first { $0.date == startOfDay }?.value,
                                         days: points, average: average?.isFinite == true ? average : nil)
        }
    }

    private static func nutritionWindow(_ observations: [Observation], endingOn day: Date, calendar: Calendar) -> [Observation] {
        let current = calendar.startOfDay(for: day)
        guard let start = calendar.date(byAdding: .day, value: -6, to: current),
              let end = calendar.date(byAdding: .day, value: 1, to: current) else { return [] }
        return observations.filter {
            guard $0.metric.domain == .nutrition, $0.isValid else { return false }
            let date = $0.groupingDate(in: calendar)
            return date >= start && date < end
        }
    }
}

struct ResearchSeries: Identifiable, Hashable {
    let sourceID: String
    let sourceName: String
    let dateOnly: Bool
    var id: String { sourceID + (dateOnly ? "|daily" : "|timed") }
    var label: String { sourceName + (dateOnly ? " · daily totals" : " · timed records") }
}

struct ResearchWindow {
    let summary: PeriodObservationSummary
    let points: [DailyPoint]
    let events: [JournalEvent]
}

struct ResearchComparison {
    let baseline: ResearchWindow
    let comparison: ResearchWindow
}

extension Analytics {
    static func researchSeries(_ observations: [Observation], metric: Metric) -> [ResearchSeries] {
        let records = observations.filter { $0.metric == metric && $0.isValid }
        let grouped = Dictionary(grouping: records, by: { $0.sourceID + ($0.recordedDay == nil ? "|timed" : "|daily") })
        return grouped.values.compactMap { values -> ResearchSeries? in
            guard let last = values.max(by: { ($0.groupingDate, $0.id) < ($1.groupingDate, $1.id) }) else { return nil }
            return ResearchSeries(sourceID: last.sourceID, sourceName: last.sourceName, dateOnly: last.recordedDay != nil)
        }.sorted { ($0.label, $0.id) < ($1.label, $1.id) }
    }

    // Both windows must be within the loaded history and must not overlap.
    // Each recorded day carries equal weight; missing days are not zero-filled.
    static func researchComparison(_ observations: [Observation], events: [JournalEvent], metric: Metric,
                                   series: ResearchSeries, baselineEnd: Date, comparisonEnd: Date,
                                   days: Int, loadedThrough: Date, calendar: Calendar = .current) -> ResearchComparison? {
        guard (1...45).contains(days),
              let loadedEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: loadedThrough)),
              let loadedStart = calendar.date(byAdding: .day, value: -90, to: loadedEnd),
              let bEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: baselineEnd)),
              let cEnd = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: comparisonEnd)),
              let bStart = calendar.date(byAdding: .day, value: -days, to: bEnd),
              let cStart = calendar.date(byAdding: .day, value: -days, to: cEnd),
              bStart >= loadedStart, bEnd <= cStart, cEnd <= loadedEnd else { return nil }
        let records = observations.filter {
            $0.metric == metric && $0.sourceID == series.sourceID && ($0.recordedDay != nil) == series.dateOnly
        }
        let points = dailyPoints(records, metric: metric, sourceID: series.sourceID, calendar: calendar)
        func window(_ start: Date, _ end: Date) -> ResearchWindow {
            let selected = points.filter { $0.date >= start && $0.date < end }
            let average = selected.isEmpty ? nil : selected.reduce(0.0) { $0 + $1.value / Double(selected.count) }
            let summary = PeriodObservationSummary(start: start, end: end, expectedDays: days, recordedDays: selected.count,
                sampleCount: selected.reduce(0) { $0 + $1.sampleCount }, mean: average?.isFinite == true ? average : nil)
            return ResearchWindow(summary: summary, points: selected, events: journalContext(events, from: start, to: end))
        }
        return ResearchComparison(baseline: window(bStart, bEnd), comparison: window(cStart, cEnd))
    }
}
