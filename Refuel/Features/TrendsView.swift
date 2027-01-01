import SwiftUI
import Charts

struct TrendsView: View {
    @EnvironmentObject var model: AppModel
    @State private var metric: Metric = .glucose
    @State private var sourceID = ""
    @State private var days = 7
    @State private var showContext = false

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

    private var contextEvents: [JournalEvent] {
        Analytics.journalContext(model.events, from: start, to: end)
    }

    private var chartMarkers: [JournalEvent] {
        Array(contextEvents.filter { $0.date >= start && $0.date < end }.suffix(30))
    }

    var body: some View {
        ScreenLayout {
            NavigationLink {
                ResearchComparisonView(initialMetric: metric, viewedDay: model.day)
            } label: {
                Panel {
                    HStack {
                        SectionHeading(title: "Compare custom periods", icon: "chart.bar.xaxis")
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    Text("Compare two observation windows using the same metric and source.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.buttonStyle(.plain)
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
                if metric == .glucose {
                    Toggle("Show journal context", isOn: $showContext)
                }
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
                        Chart {
                            if showContext {
                                ForEach(chartMarkers) { event in
                                    RuleMark(x: .value("Logged event", event.date))
                                        .foregroundStyle(Color.secondary.opacity(0.65))
                                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                                }
                            }
                            ForEach(raw) { item in
                                PointMark(x: .value("Time", item.date), y: .value(metric.presentationUnit(model.displayUnits), metric.presentationValue(item.value, units: model.displayUnits)))
                                    .foregroundStyle(Brand.teal)
                                    .symbolSize(12)
                            }
                        }
                        .chartXScale(domain: start...end)
                        .frame(height: 230)
                        .accessibilityLabel("Recorded glucose samples")
                        Text("Individual readings · no interpolated values").font(.caption).foregroundStyle(.secondary)
                        if showContext && !chartMarkers.isEmpty {
                            Text("Dashed markers: up to 30 most recent recorded event starts in this range. Timing is context, not evidence that an event caused a change.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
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
            if metric == .glucose && showContext {
                Panel {
                    SectionHeading(title: "Recorded context", icon: "clock")
                    if contextEvents.isEmpty {
                        EmptyNote(title: "No journal events in this period", message: "Log meals, workouts, symptoms or other context in Journal.")
                    } else {
                        ForEach(contextEvents.suffix(30).reversed()) { event in
                            JournalRow(event: event)
                            if event.id != contextEvents.suffix(30).first?.id { Divider() }
                        }
                        if contextEvents.count > 30 { Text("Showing the most recent 30 events.").font(.caption).foregroundStyle(.secondary) }
                    }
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
        if let selected, let comparison = Analytics.comparePeriods(model.observations, metric: metric,
                    sourceID: selected.sourceID, endingOn: model.day, days: days) {
            Divider()
            Text("Period comparison").font(.headline)
            HStack {
                comparisonColumn(title: "Current", period: comparison.current)
                Spacer()
                comparisonColumn(title: "Previous", period: comparison.previous)
            }
            Text("Mean of recorded daily values. Missing days excluded; unequal coverage may affect comparison. An association is not evidence of causation.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func comparisonColumn(title: String, period: PeriodObservationSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            if let mean = period.mean {
                Text(metric.display(mean, units: model.displayUnits) + " " + metric.presentationUnit(model.displayUnits))
                    .font(.headline).monospacedDigit()
            } else { Text("No data").font(.headline) }
            Text("\(period.recordedDays) / \(period.expectedDays) days recorded")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ResearchComparisonView: View {
    @EnvironmentObject var model: AppModel
    @State private var metric: Metric
    @State private var seriesID = ""
    @State private var baselineEnd: Date
    @State private var comparisonEnd: Date
    @State private var days = 7

    init(initialMetric: Metric, viewedDay: Date) {
        _metric = State(initialValue: initialMetric)
        _baselineEnd = State(initialValue: Calendar.current.date(byAdding: .day, value: -7, to: viewedDay) ?? viewedDay)
        _comparisonEnd = State(initialValue: viewedDay)
    }

    private var range: ClosedRange<Date> {
        (Calendar.current.date(byAdding: .day, value: -89, to: model.day) ?? model.day)...model.day
    }

    var body: some View {
        let series = Analytics.researchSeries(model.observations, metric: metric)
        let selected = series.first { $0.id == seriesID } ?? series.first
        ScreenLayout {
            Panel {
                SectionHeading(title: "Observation windows", icon: "calendar")
                Picker("Metric", selection: $metric) {
                    ForEach(Domain.allCases) { domain in
                        Section(domain.rawValue) {
                            ForEach(Metric.allCases.filter { $0.domain == domain }) { Text($0.title).tag($0) }
                        }
                    }
                }.onChange(of: metric) { _, _ in seriesID = "" }
                if let selected {
                    Picker("Source", selection: Binding(get: { selected.id }, set: { seriesID = $0 })) {
                        ForEach(series) { Text($0.label).tag($0.id) }
                    }.pickerStyle(.menu)
                }
                Picker("Days in each window", selection: $days) {
                    ForEach([3, 7, 14, 30], id: \.self) { Text("\($0) days").tag($0) }
                }.pickerStyle(.menu)
                DatePicker("Baseline ends", selection: $baselineEnd, in: range, displayedComponents: .date)
                DatePicker("Comparison ends", selection: $comparisonEnd, in: range, displayedComponents: .date)
                Button("Use adjacent windows") {
                    comparisonEnd = model.day
                    baselineEnd = Calendar.current.date(byAdding: .day, value: -days, to: model.day) ?? model.day
                }.buttonStyle(.bordered)
                Text("End dates are inclusive. Choose separate, non-overlapping windows within the 90 days loaded in Today. This compares recorded observations, not the effect of a treatment or intervention.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let selected {
                if let result = Analytics.researchComparison(model.observations, events: model.events, metric: metric,
                        series: selected, baselineEnd: baselineEnd, comparisonEnd: comparisonEnd, days: days, loadedThrough: model.day) {
                    Panel {
                        SectionHeading(title: metric.title, icon: "chart.bar.xaxis")
                        Text(selected.label + " · Mean of recorded daily " + metric.aggregation.rawValue.lowercased() + " values")
                            .font(.footnote).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 14) {
                            windowSummary("Baseline", window: result.baseline)
                            Divider()
                            windowSummary("Comparison", window: result.comparison)
                        }
                        Text("Missing days are excluded. Unequal sample frequency, measurement conditions, and other changes can affect these averages. No causal or clinical conclusion is provided.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Panel {
                        SectionHeading(title: "Recorded journal context", icon: "book.closed")
                        contextList("Baseline", window: result.baseline)
                        Divider()
                        contextList("Comparison", window: result.comparison)
                    }
                } else {
                    Panel {
                        EmptyNote(title: "Choose two separate windows", message: "The baseline must end before the comparison begins, and both full windows must fit in the loaded 90-day history.")
                    }
                }
            } else {
                Panel {
                    EmptyNote(title: "No source for this metric", message: "Choose a different metric or import observations.")
                }
            }
        }
        .navigationTitle("Research comparison")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func windowSummary(_ title: String, window: ResearchWindow) -> some View {
        let period = window.summary
        let last = Calendar.current.date(byAdding: .day, value: -1, to: period.end) ?? period.start
        return VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(period.start.formatted(date: .abbreviated, time: .omitted) + " – " + last.formatted(date: .abbreviated, time: .omitted))
                .font(.caption).foregroundStyle(.secondary)
            if let mean = period.mean {
                Text(metric.display(mean, units: model.displayUnits) + " " + metric.presentationUnit(model.displayUnits))
                    .font(.title2.weight(.semibold)).monospacedDigit()
            } else { Text("No recorded values").font(.subheadline) }
            Text("\(period.recordedDays) of \(period.expectedDays) days · \(period.sampleCount) records")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func contextList(_ title: String, window: ResearchWindow) -> some View {
        DisclosureGroup {
            if window.events.isEmpty {
                Text("No journal entries").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(window.events.suffix(30)) { event in JournalRow(event: event) }
            if window.events.count > 30 {
                Text("Showing the most recent 30 entries.").font(.caption).foregroundStyle(.secondary)
            }
        } label: { Text("\(title) · \(window.events.count) entries").font(.subheadline.weight(.medium)) }
    }
}
