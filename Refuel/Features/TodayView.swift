import SwiftUI
import Charts

struct TodayView: View {
    @EnvironmentObject var model: AppModel
    @State private var add = false
    @State private var event = false
    private let columns = [GridItem(.adaptive(minimum: 300), spacing: 14)]

    var body: some View {
        ScreenLayout {
            header
            if model.busy { ProgressView().accessibilityLabel("Refreshing local data") }
            Panel {
                SectionHeading(title: "Recorded today", icon: "waveform.path.ecg")
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Set(model.today.map(\.metric)).count)").font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text("Metrics").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Set(model.today.map(\.sourceID)).count)").font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text("Sources").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(model.todayEvents.count)").font(.system(size: 38, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text("Journal entries").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("Coverage reflects recorded data, not a health score.")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Button { add = true } label: { Label("Log reading", systemImage: "plus") }
                        .buttonStyle(.borderedProminent)
                    Button { event = true } label: { Label("Journal entry", systemImage: "square.and.pencil") }
                        .buttonStyle(.bordered)
                }
                .disabled(model.busy)
            }
            bodyReview
            NutritionReviewPanel(day: model.day, observations: model.observations)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ForEach(Domain.allCases.filter { $0 != .nutrition }) { domain in domainPanel(domain) }
            }
            DailyTimelinePanel(observations: model.today, events: model.todayEvents, day: model.day)
        }
        .navigationTitle("refuel")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $add) { ObservationEditor() }
        .sheet(isPresented: $event) { EventEditor() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Private · on device", systemImage: "lock.shield").font(.caption.weight(.medium))
                Spacer()
            }
            Text("Your health, in context.")
                .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            DatePicker("Viewing", selection: Binding(get: { model.day }, set: { date in Task { await model.selectDay(date) } }),
                       in: ...Date(), displayedComponents: .date)
                .tint(.white)
                .disabled(model.busy)
        }
        .foregroundStyle(.white)
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Brand.evergreen, Color(red: 0.02, green: 0.35, blue: 0.30)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 26))
    }

    private var bodyReview: some View {
        Panel {
            SectionHeading(title: "Body composition · 7-day review", icon: "scalemass")
            let reviews = bodyComparisons
            if reviews.isEmpty {
                EmptyNote(title: "No recent body measurements",
                          message: "Import a scale's readings through Apple Health or log a measurement.")
            } else {
                ForEach(reviews) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(item.metric.title).font(.subheadline.weight(.semibold))
                        Text(item.sourceName).font(.caption).foregroundStyle(.secondary)
                        HStack(alignment: .top, spacing: 18) {
                            reviewColumn("Viewed 7 days", item.comparison.current, metric: item.metric)
                            Spacer(minLength: 8)
                            reviewColumn("Previous 7 days", item.comparison.previous, metric: item.metric)
                        }
                    }
                    if item.id != reviews.last?.id { Divider() }
                }
                Text("Average of the latest recorded reading per day, separately for each source. Missing days are excluded. Changes in consumer body-composition estimates may reflect measurement conditions, not changes in tissue.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private struct BodyReviewItem: Identifiable {
        let metric: Metric
        let sourceID: String
        let sourceName: String
        let comparison: PeriodComparison
        var id: String { metric.rawValue + "|" + sourceID }
    }

    private var bodyComparisons: [BodyReviewItem] {
        [Metric.weight, .bodyFat, .leanMass].flatMap { metric in
            Analytics.summaries(model.observations, metric: metric).compactMap { source -> BodyReviewItem? in
                guard let comparison = Analytics.comparePeriods(model.observations, metric: metric,
                            sourceID: source.sourceID, endingOn: model.day, days: 7),
                      comparison.current.recordedDays > 0 || comparison.previous.recordedDays > 0 else { return nil }
                return BodyReviewItem(metric: metric, sourceID: source.sourceID, sourceName: source.sourceName, comparison: comparison)
            }
        }
    }

    private func reviewColumn(_ title: String, _ period: PeriodObservationSummary, metric: Metric) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            if let mean = period.mean {
                Text(metric.display(mean, units: model.displayUnits) + " " + metric.presentationUnit(model.displayUnits))
                    .font(.title3.weight(.semibold)).monospacedDigit()
            } else {
                Text("No readings").font(.subheadline.weight(.medium))
            }
            Text("\(period.recordedDays) / \(period.expectedDays) days recorded")
                .font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func domainPanel(_ domain: Domain) -> some View {
        let metrics = Metric.allCases.filter { $0.domain == domain }
        let records = model.today.filter { $0.metric.domain == domain }
        Panel {
            SectionHeading(title: domain.rawValue, icon: domain.icon)
            if records.isEmpty {
                EmptyNote(title: "Nothing recorded", message: "Log a reading or import a supported source.")
            } else {
                ForEach(metrics) { metric in
                    ForEach(Analytics.summaries(records, metric: metric)) { summary in
                        ValueRow(metric: metric, summary: summary)
                    }
                }
                if domain == .nutrition { Text("Recorded totals may be incomplete.").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

// Display source-separated hourly summaries rather than making the user
// scroll through every glucose, step or activity sample.
struct DailyTimelinePanel: View {
    @EnvironmentObject var model: AppModel
    let observations: [Observation]
    let events: [JournalEvent]
    let day: Date
    @State private var scope: TimelineScope = .all

    private enum TimelineScope: String, CaseIterable, Identifiable {
        case all = "All", context = "Journal", metabolic = "Metabolic", nutrition = "Nutrition", body = "Body", recovery = "Recovery", activity = "Activity"
        var id: String { rawValue }
        func includes(_ metric: Metric) -> Bool {
            switch self {
            case .all: true
            case .context: false
            case .metabolic: metric.domain == .metabolic
            case .nutrition: metric.domain == .nutrition
            case .body: metric.domain == .body
            case .recovery: metric.domain == .recovery
            case .activity: metric.domain == .activity
            }
        }
    }

    var body: some View {
        let timeline = Analytics.timeline(observations.filter { scope.includes($0.metric) }, events: events, day: day)
        Panel {
            HStack {
                SectionHeading(title: "Daily timeline", icon: "clock")
                Spacer()
                Picker("Filter", selection: $scope) {
                    ForEach(TimelineScope.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.menu)
                .accessibilityLabel("Timeline measurement filter")
            }
            if timeline.hours.isEmpty && timeline.earlierEvents.isEmpty && timeline.dailyTotals.isEmpty {
                EmptyNote(title: "Nothing recorded in this view", message: "Log context or import supported measurements.")
            }
            if !timeline.dailyTotals.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Daily totals · time unknown").font(.subheadline.weight(.semibold))
                    ForEach(timeline.dailyTotals) { group in readingRow(group, showTime: false) }
                }
                Divider()
            }
            if !timeline.earlierEvents.isEmpty {
                Text("Started before this day").font(.subheadline.weight(.semibold))
                ForEach(timeline.earlierEvents) { entry in JournalRow(event: entry) }
                Divider()
            }
            ForEach(timeline.hours) { item in
                VStack(alignment: .leading, spacing: 10) {
                    Text(item.start.formatted(date: .omitted, time: .shortened) + " · hour")
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                    ForEach(item.events) { entry in JournalRow(event: entry) }
                    if !item.readings.isEmpty {
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(item.readings) { group in readingRow(group, showTime: true) }
                            }.padding(.top, 8)
                        } label: {
                            Text("\(item.readings.reduce(0) { $0 + $1.summary.count }) measurement records")
                                .font(.subheadline)
                        }
                    }
                }
                if item.id != timeline.hours.last?.id { Divider() }
            }
            Text("Times are local; sleep readings are grouped by their ending time. Hourly summaries are source-specific; event labels use the logged start and end times. They do not identify metabolic states or causal effects.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func readingRow(_ group: TimelineReadingGroup, showTime: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ValueRow(metric: group.metric, summary: group.summary)
            if showTime {
                let first = group.firstRecordedAt.formatted(date: .omitted, time: .shortened)
                let last = group.lastRecordedAt.formatted(date: .omitted, time: .shortened)
                Text((first == last ? first : first + " – " + last) + " · " + group.metric.aggregation.rawValue)
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

struct NutritionReviewPanel: View {
    @EnvironmentObject var model: AppModel
    let day: Date
    let observations: [Observation]
    @State private var selectedSourceID: String?
    @State private var chartMetric: Metric = .protein

    var body: some View {
        let sources = Analytics.nutritionSources(observations, endingOn: day)
        let source = sources.first { $0.id == selectedSourceID } ?? sources.first
        Panel {
            SectionHeading(title: "Nutrition", icon: "fork.knife")
            if let source {
                Picker("Source", selection: Binding(get: { source.id }, set: { selectedSourceID = $0 })) {
                    ForEach(sources) { Text($0.label).tag($0.id) }
                }.pickerStyle(.menu)
                Text(source.daily ? "Daily totals; meal times are not included." : "Totals of recorded entries from this source only.")
                    .font(.caption).foregroundStyle(.secondary)
                let review = Analytics.nutritionReview(observations, source: source, endingOn: day)
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        Text("Nutrient").font(.caption).foregroundStyle(.secondary)
                        Text("Viewed day").font(.caption).foregroundStyle(.secondary)
                        Text("7-day avg").font(.caption).foregroundStyle(.secondary)
                    }
                    Divider().gridCellUnsizedAxes(.horizontal)
                    ForEach(review) { item in
                        GridRow {
                            Text(item.metric.title).font(.subheadline.weight(.medium))
                            VStack(alignment: .leading, spacing: 4) {
                                valueLabel(item.today, metric: item.metric)
                                if item.today == nil { Text("Not recorded").font(.caption2).foregroundStyle(.secondary) }
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                valueLabel(item.average, metric: item.metric)
                                Text("\(item.days.count) of 7 days").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Divider()
                Picker("Show trend", selection: $chartMetric) {
                    ForEach(Analytics.nutritionMetrics) { Text($0.title).tag($0) }
                }.pickerStyle(.menu)
                if let trend = review.first(where: { $0.metric == chartMetric }), !trend.days.isEmpty {
                    let calendar = Calendar.current
                    let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: day))!
                    let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day))!
                    Chart(trend.days) { point in
                        BarMark(x: .value("Day", point.date, unit: .day),
                                y: .value(chartMetric.title, chartMetric.presentationValue(point.value, units: model.displayUnits)))
                            .foregroundStyle(Brand.teal.gradient)
                        PointMark(x: .value("Day", point.date, unit: .day),
                                  y: .value(chartMetric.title, chartMetric.presentationValue(point.value, units: model.displayUnits)))
                            .foregroundStyle(Brand.teal)
                            .symbolSize(22)
                    }
                    .chartXScale(domain: start...end)
                    .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.weekday(.narrow)) } }
                    .chartYAxisLabel(chartMetric.presentationUnit(model.displayUnits))
                    .frame(height: 170)
                    .accessibilityLabel(chartMetric.title + " recorded totals over seven days")
                } else {
                    EmptyNote(title: "No recorded days for this metric", message: "Missing data stays missing.")
                }
                Text("Averages use recorded days only. Sources and daily totals are never added together; zero is shown only when recorded. These entries do not establish nutritional adequacy or prescribe intake.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                EmptyNote(title: "No nutrition records in the viewed week",
                          message: "Import a Cronometer daily export or supported Apple Health records, or log nutrition manually.")
            }
        }
    }

    @ViewBuilder private func valueLabel(_ value: Double?, metric: Metric) -> some View {
        if let value {
            Text(metric.display(value, units: model.displayUnits) + " " + metric.presentationUnit(model.displayUnits))
                .font(.subheadline.weight(.semibold)).monospacedDigit()
        } else {
            Text("—").font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
