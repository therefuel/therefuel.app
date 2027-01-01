import SwiftUI
import UIKit

enum Brand {
    static let green = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.30, green: 0.81, blue: 0.60, alpha: 1)
            : UIColor(red: 0.03, green: 0.43, blue: 0.29, alpha: 1)
    })
    static let teal = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.32, green: 0.79, blue: 0.75, alpha: 1)
            : UIColor(red: 0.01, green: 0.42, blue: 0.39, alpha: 1)
    })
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
    @Environment(\.dynamicTypeSize) private var dynamicType
    let metric: Metric
    let summary: SourceSummary
    var body: some View {
        let layout = dynamicType.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 3) {
                Text(metric.title).font(.subheadline.weight(.medium))
                Text("\(summary.sourceName) · \(summary.count) sample\(summary.count == 1 ? "" : "s")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !dynamicType.isAccessibilitySize { Spacer(minLength: 4) }
            Text(metric.display(summary.value, units: model.displayUnits) + " " + metric.presentationUnit(model.displayUnits))
                .font(.title3.weight(.semibold)).monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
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
