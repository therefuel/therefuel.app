import SwiftUI
import Charts

struct TrendsView: View {
    @EnvironmentObject var model: AppModel
    @State private var metric: Metric = .glucose
    @State private var sourceID = ""
    @State private var days = 7

    private var sources: [SourceSummary] { Analytics.summaries(model.observations, metric: metric) }
    private var selected: SourceSummary? { sources.first { $0.sourceID == sourceID } ?? sources.first }
    private var points: [DailyPoint] {
        guard let selected else { return [] }
        return Analytics.dailyPoints(model.observations, metric: metric, sourceID: selected.sourceID)
    }
    private var start: Date { Calendar.current.date(byAdding: .day, value: -(days - 1), to: model.day)! }
    private var end: Date { Calendar.current.date(byAdding: .day, value: 1, to: model.day)! }
    private var visible: [DailyPoint] { points.filter { $0.date >= start && $0.date < end } }
    private var raw: [Observation] {
        model.observations.filter { $0.metric == metric && $0.sourceID == selected?.sourceID && $0.groupingDate >= start && $0.groupingDate < end }
    }

    var body: some View {
        ScreenLayout {
            Panel {
                SectionHeading(title: "Explore a metric", icon: "chart.xyaxis.line")
                Picker("Metric", selection: $metric) {
                    ForEach(Domain.allCases) { domain in
                        Section(domain.rawValue) {
                            ForEach(Metric.allCases.filter { $0.domain == domain }) { Text($0.title).tag($0) }
                        }
                    }
                }
                .pickerStyle(.menu)
                .onChange(of: metric) { _, _ in sourceID = "" }
                Picker("Period", selection: $days) {
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                }
                .pickerStyle(.segmented)
                if !sources.isEmpty {
                    Picker("Source", selection: Binding(get: { selected?.sourceID ?? "" }, set: { sourceID = $0 })) {
                        ForEach(sources) { Text($0.sourceName).tag($0.sourceID) }
                    }.pickerStyle(.menu)
                }
            }
            Panel {
                HStack(alignment: .firstTextBaseline) {
                    Text(metric.title).font(.title2.weight(.semibold))
                    Spacer()
                    Text(metric.presentationUnit(model.displayUnits)).foregroundStyle(.secondary).font(.caption)
                }
                Text("\(start.formatted(date: .abbreviated, time: .omitted)) – \(model.day.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(.secondary)
                if visible.isEmpty {
                    EmptyNote(title: "No recorded data", message: "Choose another metric, date range or source, or add data.")
                } else {
                    if metric == .glucose {
                        Chart(raw) { item in
                            PointMark(x: .value("Time", item.date), y: .value(metric.presentationUnit(model.displayUnits), metric.presentationValue(item.value, units: model.displayUnits)))
                                .foregroundStyle(Brand.teal)
                                .symbolSize(12)
                        }
                        .chartXScale(domain: start...end)
                        .frame(height: 230)
                        .accessibilityLabel("Recorded glucose samples")
                        Text("Individual readings · no interpolated values").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Chart(visible) { point in
                            if metric.aggregation == .sum || metric.aggregation == .duration {
                                BarMark(x: .value("Day", point.date, unit: .day), y: .value(metric.presentationUnit(model.displayUnits), metric.presentationValue(point.value, units: model.displayUnits)))
                                    .foregroundStyle(Brand.green.gradient)
                            } else {
                                PointMark(x: .value("Day", point.date, unit: .day), y: .value(metric.presentationUnit(model.displayUnits), metric.presentationValue(point.value, units: model.displayUnits)))
                                    .foregroundStyle(Brand.teal)
                                    .symbolSize(45)
                            }
                        }
                        .chartXScale(domain: start...end)
                        .frame(height: 230)
                        .accessibilityLabel("\(metric.title), daily \(metric.aggregation.rawValue)")
                        Text(metric.aggregation.rawValue + " per recorded day · no interpolation")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Divider()
                    HStack {
                        VStack(alignment: .leading) {
                            Text("\(visible.count) / \(days)").font(.title2.weight(.semibold)).monospacedDigit()
                            Text("Days with records").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .leading) {
                            Text("\(raw.count)").font(.title2.weight(.semibold)).monospacedDigit()
                            Text("Samples").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text(metric.limitation).font(.footnote).foregroundStyle(.secondary)
                    if days != 90 { comparison }
                }
            }
            if !raw.isEmpty {
                Panel {
                    SectionHeading(title: "Recent readings", icon: "list.bullet")
                    ForEach(Array(raw.suffix(20).reversed())) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.recordedDay.map { $0 + " · daily total" } ?? item.date.formatted(date: .abbreviated, time: .shortened)).font(.subheadline)
                                Text("\(item.sourceName) · \(item.origin)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(metric.display(item.value, units: model.displayUnits)) \(metric.presentationUnit(model.displayUnits))").monospacedDigit().font(.subheadline.weight(.semibold))
                        }
                    }
                    if raw.count > 20 { Text("Showing the 20 most recent samples. Export for the complete history.").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .navigationTitle("Trends")
    }

    @ViewBuilder private var comparison: some View {
        let previousStart = Calendar.current.date(byAdding: .day, value: -days, to: start)!
        let previous = points.filter { $0.date >= previousStart && $0.date < start }
        Divider()
        Text("Period comparison").font(.headline)
        HStack {
            comparisonColumn(title: "Current", points: visible)
            Spacer()
            comparisonColumn(title: "Previous", points: previous)
        }
        Text("Mean of recorded daily values. Missing days excluded; unequal coverage may affect comparison. An association is not evidence of causation.")
            .font(.caption).foregroundStyle(.secondary)
    }
    private func comparisonColumn(title: String, points: [DailyPoint]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            if points.isEmpty { Text("No data").font(.headline) }
            else { Text(metric.display(points.reduce(0) { $0 + $1.value } / Double(points.count), units: model.displayUnits) + " " + metric.presentationUnit(model.displayUnits)).font(.headline).monospacedDigit() }
            Text("\(points.count) recorded days").font(.caption).foregroundStyle(.secondary)
        }
    }
}
