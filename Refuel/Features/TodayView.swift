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
            LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                ForEach(Domain.allCases) { domain in domainPanel(domain) }
            }
            Panel {
                SectionHeading(title: "Timeline", icon: "clock")
                if model.todayEvents.isEmpty {
                    EmptyNote(title: "No journal entries", message: "Add meal times, exercise, symptoms, or other context to your observations.")
                } else {
                    ForEach(model.todayEvents) { item in
                        JournalRow(event: item)
                        if item.id != model.todayEvents.last?.id { Divider() }
                    }
                }
            }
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
