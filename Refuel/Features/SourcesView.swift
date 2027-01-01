import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct JSONFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

enum DeletionScope: String {
    case healthkit, file, all
    var message: String {
        switch self {
        case .healthkit: "Remove all Apple Health copies and import checkpoints from Refuel? This does not delete Apple Health records."
        case .file: "Remove every imported CSV measurement from Refuel? Manual and Apple Health records are kept."
        case .all: "Permanently remove all local observations, journal entries and import history from Refuel? Export first if you need a copy."
        }
    }
}

private enum LocalImportPreview: Identifiable, Sendable {
    case csv(CSVPreview), backup(BackupPreview)
    var id: UUID {
        switch self {
        case .csv(let preview): preview.id
        case .backup(let preview): preview.id
        }
    }
}

struct SourcesView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openURL) private var openURL
    @State private var chooseHealth = false
    @State private var pendingHealthSelection: Set<Metric>?
    @State private var importFile = false
    @State private var preview: LocalImportPreview?
    @State private var importingBackup = false
    @State private var importingCronometer = false
    @State private var exportFile = false
    @State private var document: JSONFile?
    @State private var deleteScope: DeletionScope = .all
    @State private var confirmDelete = false
    @State private var confirmExport = false
    @State private var parsing = false

    var body: some View {
        ScreenLayout {
            Panel {
                SectionHeading(title: "Apple Health", icon: "heart.text.square")
                Label(model.healthEnabled ? "Read access requested" : "Not connected", systemImage: model.healthEnabled ? "link" : "link.badge.plus")
                    .font(.subheadline.weight(.medium))
                if let progress = model.healthProgress {
                    ProgressView(progress)
                        .font(.footnote)
                }
                if let last = model.lastHealthSync {
                    LabeledContent("Last sync attempt", value: Date(timeIntervalSince1970: last.completedAt).formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                    Text(last.status)
                        .font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                }
                if let last = model.lastHealthBatch {
                    LabeledContent("Last completed read batch", value: last.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                }
                Text("Refuel reads only the measurement types you select. Data from other apps appears here only if they share supported samples with Apple Health.")
                    .font(.footnote).foregroundStyle(.secondary)
                if !HealthKitImporter.available {
                    EmptyNote(title: "Unavailable on this device", message: "You can still enter and import data manually.")
                } else {
                    Button { chooseHealth = true } label: { Label(model.healthEnabled ? "Manage read types" : "Choose read types", systemImage: "heart") }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.busy || parsing)
                    if model.healthEnabled {
                        Toggle("Sync when Refuel opens", isOn: $model.autoSyncHealth)
                            .disabled(model.busy || parsing)
                        Button { Task { await model.syncHealth() } } label: { Label("Sync recent data", systemImage: "arrow.clockwise") }
                            .buttonStyle(.bordered)
                            .disabled(model.busy || parsing)
                        Button { Task { await model.syncHealth(history: true) } } label: {
                            Label("Continue full history", systemImage: "clock.arrow.circlepath")
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.busy || parsing)
                        Button("Disconnect Refuel reads") {
                            model.healthEnabled = false
                            model.status = "Disconnected in Refuel. Manage system read permission in Apple Health."
                        }.font(.subheadline)
                        .disabled(model.busy || parsing)
                    }
                    Divider()
                    Text("Access and history").font(.subheadline.weight(.semibold))
                    Text("Apple asks which read types to allow and, on supported iOS versions, whether to share limited or full history. To change an existing choice, open Apple Health → your profile → Apps and Services → Refuel. You can also review Refuel’s system settings.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        Label("Open Refuel Settings", systemImage: "gear")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.busy || parsing)
                    Text("Recent sync starts with the preceding 90 days and keeps reading new records. Full history is a separate, resumable import. Recent data is also refreshed when Refuel becomes active if automatic sync is enabled. Read permissions can be managed in Apple Health; an empty query is not proof that permission was denied.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            inventoryPanel
            Panel {
                SectionHeading(title: "File imports", icon: "doc.badge.plus")
                Text("Import Refuel-format measurement CSVs with a preview and duplicate detection.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button { importingBackup = false; importingCronometer = false; importFile = true } label: { Label("Choose CSV file", systemImage: "folder") }.buttonStyle(.borderedProminent)
                Button { importingBackup = false; importingCronometer = true; importFile = true } label: {
                    Label("Import Cronometer daily nutrition", systemImage: "fork.knife")
                }.buttonStyle(.bordered)
                Text("In Cronometer on the web: Account → Account Data → Export Data → Daily Nutrition. Disable diary group rows. Refuel reads supported daily totals, not meal times.")
                    .font(.footnote).foregroundStyle(.secondary)
                DisclosureGroup("CSV format") {
                    Text("metric,value,unit,timestamp,source,external_id").font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    Text("Use a metric key and its canonical unit, an ISO 8601 timestamp with offset, and a consistent source label. An external ID is optional.")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Example: protein,42,g,2026-01-01T12:30:00Z,Example,meal-1")
                        .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    ForEach(Metric.allCases) { metric in
                        Text("\(metric.rawValue) · \(metric.unit)").font(.caption).textSelection(.enabled)
                    }
                    Text("Cronometer daily exports use their dedicated import option. Only recognized unit-labelled columns are imported.")
                        .font(.caption).foregroundStyle(.secondary)
                }.font(.subheadline)
            }
            .disabled(model.busy || parsing)
            Panel {
                SectionHeading(title: "Other data sources", icon: "square.stack.3d.up")
                vendor("Stelo", "Glucose via Apple Health if shared")
                vendor("Hume", "Body measurements via Apple Health if shared")
                vendor("Oura", "Supported Apple Health samples only")
                vendor("Cronometer", "Daily Nutrition CSV or Apple Health if shared")
                vendor("Lumen", "Manual Lumen reading in Today")
                Text("Direct vendor APIs are not connected in this build. Availability is not guaranteed by Refuel.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if model.healthProgress == nil && (model.busy || parsing) {
                ProgressView(model.busy ? "Working on local records…" : "Reading file…")
            }
            if let status = model.status {
                Panel {
                    SectionHeading(title: "Last operation", icon: "info.circle")
                    Text(status).font(.footnote).textSelection(.enabled)
                }
            }
            Panel {
                SectionHeading(title: "Import history", icon: "clock.arrow.circlepath")
                if model.reports.isEmpty {
                    EmptyNote(title: "No completed imports", message: "Completed batches and record counts will appear here.")
                }
                ForEach(model.reports.prefix(15)) { report in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(report.source).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(Date(timeIntervalSince1970: report.completedAt).formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                        Text(report.source == "Apple Health sync" ? report.status : report.summary).font(.caption).foregroundStyle(.secondary)
                    }
                    Divider()
                }
            }
            Panel {
                SectionHeading(title: "Display preferences", icon: "slider.horizontal.3")
                Picker("Units", selection: $model.displayUnits) {
                    ForEach(DisplayUnits.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                Text("US customary displays weight and lean mass in pounds, and water in US fluid ounces. Nutrition stays in grams/kcal and glucose in mg/dL. Stored data and exports always use canonical units.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Panel {
                SectionHeading(title: "Privacy & data", icon: "lock.shield")
                Text("No Refuel account, backend, analytics SDK or cloud sync. The database uses iOS file protection and is excluded from device backups. Export to keep a copy; exported files may not have the same protection.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button { confirmExport = true } label: { Label("Export local records (JSON)", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.bordered)
                Button { importingBackup = true; importingCronometer = false; importFile = true } label: { Label("Restore Refuel JSON archive", systemImage: "archivebox") }
                    .buttonStyle(.bordered)
                Text("Restore inserts missing records without replacing existing edits. Apple Health access and sync checkpoints are not restored.")
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
                Button("Delete Apple Health copies", role: .destructive) { requestDelete(.healthkit) }
                Button("Delete CSV imports", role: .destructive) { requestDelete(.file) }
                Button("Erase all local data", role: .destructive) { requestDelete(.all) }
            }
            .disabled(model.busy || parsing)
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
            Text("Refuel \(version) (\(build))")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .textSelection(.enabled)
        }
        .navigationTitle("Sources")
        .sheet(isPresented: $chooseHealth, onDismiss: {
            // Present the system's permission form only after this SwiftUI
            // selection sheet is fully dismissed.
            guard let selected = pendingHealthSelection else { return }
            pendingHealthSelection = nil
            model.healthMetrics = selected
            Task { await model.connectHealth() }
        }) {
            HealthPermissionView { selected in pendingHealthSelection = selected }
        }
        .sheet(item: $preview) { item in
            NavigationStack {
                Form {
                    switch item {
                    case let .csv(csv):
                        Section("Import preview") {
                            LabeledContent("Rows", value: String(csv.rowCount))
                            LabeledContent("Valid candidates", value: String(csv.records.count))
                            LabeledContent("Invalid entries (skipped)", value: String(csv.invalid))
                            if let first = csv.firstDate, let last = csv.lastDate {
                                Text("\(first.formatted(date: .abbreviated, time: .omitted)) – \(last.formatted(date: .abbreviated, time: .omitted))")
                            }
                            if csv.dailyNutrition {
                                Text("Matching Cronometer day/metric totals will be updated if changed. Blank cells stay missing. Totals remain separate from Apple Health and do not indicate meal times or complete intake.").font(.footnote)
                            } else {
                                Text("Existing matching IDs will be skipped. No records are saved until you confirm.").font(.footnote)
                            }
                        }
                        Section("Sources") {
                            ForEach(Array(Set(csv.records.map(\.sourceName))).sorted(), id: \.self) { Text($0) }
                        }
                    case let .backup(backup):
                        Section("Archive preview") {
                            LabeledContent("Measurements", value: String(backup.bundle.observations.count))
                            LabeledContent("Journal entries", value: String(backup.bundle.events.count))
                            LabeledContent("Exported", value: backup.bundle.exportedAt.formatted(date: .abbreviated, time: .shortened))
                            Text("Existing records with the same ID are skipped, including newer local edits. Restore does not delete records or change Apple Health permissions.").font(.footnote)
                        }
                        Section("Sources") {
                            ForEach(backup.sourceNames, id: \.self) { Text($0) }
                        }
                    }
                }
                .navigationTitle("Review import")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { preview = nil } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Import") {
                            preview = nil
                            Task {
                                switch item {
                                case .csv(let csv): await model.importCSV(csv)
                                case .backup(let backup): await model.restoreBackup(backup)
                                }
                            }
                        }
                    }
                }
            }
        }
        .fileImporter(isPresented: $importFile, allowedContentTypes: importingBackup ? [.json] : [.commaSeparatedText]) { result in
            switch result {
            case let .success(url):
                parsing = true
                let backup = importingBackup
                let cronometer = importingCronometer
                Task {
                    defer { parsing = false }
                    do {
                        let candidate = try await Task.detached(priority: .userInitiated) { () throws -> LocalImportPreview in
                            let accessing = url.startAccessingSecurityScopedResource()
                            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                            if backup {
                                guard size <= BackupPreview.maximumBytes else { throw BackupError.tooLarge }
                                return .backup(try BackupPreview.parse(Data(contentsOf: url)))
                            }
                            guard size <= 10_000_000 else { throw CSVError.tooLarge }
                            let data = try Data(contentsOf: url)
                            if cronometer { return .csv(try CronometerDailyImporter.parse(data)) }
                            return .csv(try CSVImporter.parse(data))
                        }.value
                        preview = candidate
                    } catch let error as CSVError { model.error = error.localizedDescription }
                    catch let error as CronometerImportError { model.error = error.localizedDescription }
                    catch let error as BackupError { model.error = error.localizedDescription }
                    catch { model.error = "Could not read the selected file." }
                }
            case .failure: model.error = "No file was imported."
            }
        }
        .confirmationDialog("Export your records?", isPresented: $confirmExport, titleVisibility: .visible) {
            Button("Prepare JSON export") {
                Task {
                    if let data = await model.exportData() {
                        document = JSONFile(data: data)
                        exportFile = true
                    }
                }
            }
        } message: { Text("The file contains sensitive health observations and journal notes. Choose a trusted destination.") }
        .fileExporter(isPresented: $exportFile, document: document, contentType: .json, defaultFilename: "refuel-export") { result in
            document = nil
            switch result {
            case .success: model.status = "Export written to your chosen location."
            case .failure: model.error = "Export did not complete."
            }
        }
        .confirmationDialog("Delete local data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let scope = deleteScope
                Task {
                    if scope == .all { await model.erase() }
                    else { await model.deleteImported(scope.rawValue) }
                }
            }
        } message: { Text(deleteScope.message) }
    }

    private var inventoryPanel: some View {
        Panel {
            SectionHeading(title: "Available data", icon: "tray.full")
            Text("All stored history, independent of the date selected in Today. Review what each source actually supplied; this is not a live connection or coverage guarantee.")
                .font(.footnote).foregroundStyle(.secondary)
            let availableHealthMetrics = Set(model.sourceInventory.filter { $0.origin == "healthkit" }.map(\.metric))
            let missing = HealthKitImporter.supported.filter { model.healthMetrics.contains($0) && !availableHealthMetrics.contains($0) }
            if model.healthEnabled && !missing.isEmpty {
                Text("No stored Apple Health samples: " + missing.map(\.title).joined(separator: ", "))
                    .font(.footnote).foregroundStyle(.secondary)
                Text("Missing samples may mean no data was shared, access was restricted, or sync has not reached those records yet.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if model.sourceInventory.isEmpty {
                EmptyNote(title: "No stored measurements", message: "Sync or import a source to see which metrics are available.")
            }
            ForEach(model.sourceInventory) { item in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.metric.title).font(.subheadline.weight(.semibold))
                        Spacer(minLength: 8)
                        Text("\(item.count.formatted()) records").font(.caption).foregroundStyle(.secondary)
                    }
                    Text(item.sourceName + " · " + item.originTitle).font(.caption).foregroundStyle(.secondary)
                    LabeledContent("Latest observation", value: item.latestLabel).font(.footnote)
                    LabeledContent("Latest original import/entry", value:
                        Date(timeIntervalSince1970: item.latestImportedAt).formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if item.id != model.sourceInventory.last?.id { Divider() }
            }
        }
    }

    private func requestDelete(_ scope: DeletionScope) { deleteScope = scope; confirmDelete = true }
    private func vendor(_ title: String, _ subtitle: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

struct HealthPermissionView: View {
    var isOnboarding = false
    let onContinue: (Set<Metric>) -> Void
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<Metric> = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label("Connect your health data", systemImage: "heart.text.square")
                        .font(.title2.weight(.semibold))
                    Text("Refuel can bring together your body measurements, glucose, nutrition, sleep and activity from Apple Health. All records stay on this device; Refuel requests read access only.")
                        .font(.subheadline)
                    Text("Continue opens Apple’s own permission flow when access has not already been configured. First, turn on the read types you want. Then, on the history screen, choose Allow All Data if offered and you want historical insights. You can decline or change access at any time.")
                        .font(.footnote)
                }
                Section {
                    HStack {
                        Text("\(selected.count) of \(HealthKitImporter.supported.count) types selected")
                            .font(.subheadline)
                        Spacer()
                        Button("Select all") { selected = Set(HealthKitImporter.supported) }
                            .buttonStyle(.borderless)
                        Button("Clear") { selected = [] }
                            .buttonStyle(.borderless)
                    }
                }
                ForEach(Domain.allCases) { domain in
                    Section(domain.rawValue) {
                        ForEach(HealthKitImporter.supported.filter { $0.domain == domain }) { metric in
                            Toggle(metric.title, isOn: Binding(get: { selected.contains(metric) }, set: {
                                if $0 { selected.insert(metric) } else { selected.remove(metric) }
                            }))
                        }
                    }
                }
                Section { Text("Refuel imports recent records first. Use Continue full history in Sources to import older data you chose to share. Deselecting a type stops future reads; existing imported records remain until deleted.").font(.footnote) }
            }
            .navigationTitle(isOnboarding ? "Set up Refuel" : "Apple Health reads")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                selected = model.healthMetrics.isEmpty ? Set(HealthKitImporter.supported) : model.healthMetrics
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(isOnboarding ? "Not now" : "Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue") {
                        onContinue(selected)
                        dismiss()
                    }.disabled(selected.isEmpty)
                }
            }
        }
    }
}
