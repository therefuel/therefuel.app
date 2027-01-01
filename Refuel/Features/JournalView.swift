import SwiftUI

private enum JournalSheet: Identifiable {
    case observation(Observation?), event(JournalEvent?)
    var id: String {
        switch self {
        case let .observation(record): "observation:" + (record?.id ?? "new")
        case let .event(record): "event:" + (record?.id ?? "new")
        }
    }
}

struct JournalView: View {
    @EnvironmentObject var model: AppModel
    @State private var sheet: JournalSheet?
    @State private var deleteObservation: Observation?
    @State private var deleteEvent: JournalEvent?

    var body: some View {
        ScreenLayout {
            Panel {
                SectionHeading(title: "Add context", icon: "square.and.pencil")
                Button { sheet = .observation(nil) } label: { Label("Log a measurement", systemImage: "plus.circle") }
                    .buttonStyle(.borderedProminent)
                Button { sheet = .event(nil) } label: { Label("Log a journal entry", systemImage: "book.closed") }
                    .buttonStyle(.bordered)
            }
            Panel {
                SectionHeading(title: "Journal entries", icon: "calendar")
                if model.events.isEmpty {
                    EmptyNote(title: "No entries in the viewed period", message: "Record meals, completed fasting intervals, workouts, symptoms, or notes.")
                }
                ForEach(model.events.reversed()) { entry in
                    HStack {
                        JournalRow(event: entry)
                        Menu {
                            Button("Edit", systemImage: "pencil") { sheet = .event(entry) }
                            Button("Delete", systemImage: "trash", role: .destructive) { deleteEvent = entry }
                        } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                        .accessibilityLabel("Actions for \(entry.title)")
                    }
                    Divider()
                }
            }
            Panel {
                SectionHeading(title: "Manual readings", icon: "list.bullet.rectangle")
                let manual = model.observations.filter { $0.origin == "manual" }
                if manual.isEmpty {
                    EmptyNote(title: "No manual readings in the viewed period", message: "Manual entries stay separate from imported device data.")
                }
                ForEach(manual.reversed()) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.metric.title).font(.subheadline.weight(.semibold))
                            Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                            if let note = item.note, !note.isEmpty { Text(note).font(.footnote) }
                        }
                        Spacer()
                        Text("\(item.metric.display(item.value, units: model.displayUnits)) \(item.metric.presentationUnit(model.displayUnits))").monospacedDigit()
                        Menu {
                            Button("Edit", systemImage: "pencil") { sheet = .observation(item) }
                            Button("Delete", systemImage: "trash", role: .destructive) { deleteObservation = item }
                        } label: { Image(systemName: "ellipsis.circle") }
                        .accessibilityLabel("Actions for \(item.metric.title)")
                    }
                    Divider()
                }
            }
            Text("Showing records in the 90-day window ending on the date selected in Today.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .disabled(model.busy)
        .navigationTitle("Journal")
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case let .observation(record): ObservationEditor(existing: record)
            case let .event(record): EventEditor(existing: record)
            }
        }
        .confirmationDialog("Remove this manual reading?", isPresented: Binding(get: { deleteObservation != nil }, set: { if !$0 { deleteObservation = nil } })) {
            Button("Delete reading", role: .destructive) {
                if let id = deleteObservation?.id { Task { await model.deleteObservation(id) } }
                deleteObservation = nil
            }
        }
        .confirmationDialog("Remove this journal entry?", isPresented: Binding(get: { deleteEvent != nil }, set: { if !$0 { deleteEvent = nil } })) {
            Button("Delete entry", role: .destructive) {
                if let id = deleteEvent?.id { Task { await model.deleteEvent(id) } }
                deleteEvent = nil
            }
        }
    }
}

struct ObservationEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    private var existing: Observation?
    @State private var metric: Metric
    @State private var text: String
    @State private var date: Date
    @State private var note: String
    @State private var initialized = false
    @State private var initialText = ""

    init(existing: Observation? = nil) {
        self.existing = existing
        _metric = State(initialValue: existing?.metric ?? .protein)
        _text = State(initialValue: existing.map { String($0.value) } ?? "")
        _date = State(initialValue: existing?.date ?? .now)
        _note = State(initialValue: existing?.note ?? "")
    }

    private var numeric: Double? {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return Double(text) ?? formatter.number(from: text)?.doubleValue
    }
    private var canonical: Double? {
        if let existing, existing.metric == metric, initialized, text == initialText { return existing.value }
        guard let numeric else { return nil }
        return metric.canonicalValue(numeric, units: model.displayUnits)
    }
    private var valid: Bool { canonical.map(metric.accepts) ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Section("Measurement") {
                    Picker("Metric", selection: $metric) {
                        ForEach(Metric.allCases) { Text($0.title).tag($0) }
                    }
                    HStack {
                        TextField("Value", text: $text).keyboardType(.decimalPad)
                        Text(metric.presentationUnit(model.displayUnits)).foregroundStyle(.secondary)
                    }
                    DatePicker("Recorded at", selection: $date, in: ...Date())
                    if !text.isEmpty && !valid { Text("Enter a valid value for this metric.").foregroundStyle(.secondary) }
                }
                Section("Optional context") { TextField("Note", text: $note, axis: .vertical).lineLimit(3...6) }
                Section { Text(metric.limitation).font(.footnote).foregroundStyle(.secondary) }
            }
            .onAppear {
                guard !initialized else { return }
                if let existing {
                    text = existing.metric.presentationValue(existing.value, units: model.displayUnits)
                        .formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
                }
                initialText = text
                initialized = true
            }
            .navigationTitle(existing == nil ? "Log reading" : "Edit reading")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let canonical else { return }
                        let record = Observation.manual(metric: metric, value: canonical, date: date, note: note,
                                                        id: existing?.id ?? UUID().uuidString)
                        Task { if await model.save(record) { dismiss() } }
                    }.disabled(!valid || model.busy)
                }
            }
        }
        .interactiveDismissDisabled(model.busy)
    }
}

struct EventEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    private var existing: JournalEvent?
    @State private var kind: EventKind
    @State private var title: String
    @State private var start: Date
    @State private var end: Date
    @State private var duration: Bool
    @State private var note: String

    init(existing: JournalEvent? = nil) {
        self.existing = existing
        let initialStart = existing?.date ?? .now
        _kind = State(initialValue: existing?.kind ?? .meal)
        _title = State(initialValue: existing?.title ?? "")
        _start = State(initialValue: initialStart)
        _end = State(initialValue: existing?.endDate ?? initialStart.addingTimeInterval(1800))
        _duration = State(initialValue: existing?.end != nil)
        _note = State(initialValue: existing?.note ?? "")
    }
    private var record: JournalEvent {
        JournalEvent(id: existing?.id ?? UUID().uuidString, kind: kind, title: title,
                     start: start.timeIntervalSince1970, end: (duration || kind == .fasting) ? end.timeIntervalSince1970 : nil,
                     note: note)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Event") {
                    Picker("Type", selection: $kind) { ForEach(EventKind.allCases) { Text($0.rawValue).tag($0) } }
                    TextField("Title", text: $title)
                    DatePicker("Start", selection: $start, in: ...Date())
                    if kind != .fasting { Toggle("Record end time", isOn: $duration) }
                    if duration || kind == .fasting {
                        DatePicker("End", selection: $end, in: ...Date())
                    }
                }
                Section("Notes") { TextField("Context", text: $note, axis: .vertical).lineLimit(3...8) }
                if kind == .fasting {
                    Text("Record completed intervals as context. Refuel does not recommend fasting durations or reward longer fasts.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if kind == .medication {
                    Text("For your own records only. Refuel does not recommend medication or dosing changes.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle(existing == nil ? "Journal entry" : "Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { let event = record; Task { if await model.save(event) { dismiss() } } }
                        .disabled(!record.isValid || ((duration || kind == .fasting) && end > Date()) || model.busy)
                }
            }
        }
        .interactiveDismissDisabled(model.busy)
    }
}
