import SwiftUI

enum Brand {
    static let green = Color(red: 0.075, green: 0.65, blue: 0.42)
    static let teal = Color(red: 0.02, green: 0.50, blue: 0.48)
    static let evergreen = Color(red: 0.00, green: 0.18, blue: 0.16)
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}

struct SectionHeading: View {
    let title: String
    let icon: String
    var body: some View {
        Label(title, systemImage: icon)
            .font(.headline)
            .foregroundStyle(.primary)
            .symbolRenderingMode(.hierarchical)
            .accessibilityAddTraits(.isHeader)
    }
}

struct EmptyNote: View {
    let title: String
    let message: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(message).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ScreenLayout<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .frame(maxWidth: 1000)
                .padding(16)
                .frame(maxWidth: .infinity)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .scrollDismissesKeyboard(.interactively)
    }
}

struct ValueRow: View {
    @EnvironmentObject var model: AppModel
    let metric: Metric
    let summary: SourceSummary
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(metric.title).font(.subheadline.weight(.medium))
                Text("\(summary.sourceName) · \(summary.count) sample\(summary.count == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(metric.display(summary.value, units: model.displayUnits)).font(.title3.weight(.semibold)).monospacedDigit()
            Text(metric.presentationUnit(model.displayUnits)).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct JournalRow: View {
    let event: JournalEvent
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: event.kind.icon)
                .foregroundStyle(Brand.teal)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 4) {
                Text(event.title).font(.subheadline.weight(.semibold))
                Text(event.kind.rawValue).font(.caption).foregroundStyle(.secondary)
                if !event.note.isEmpty { Text(event.note).font(.footnote) }
                Text(event.date.formatted(date: .abbreviated, time: .shortened) +
                     (event.endDate.map { " – " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }
}
