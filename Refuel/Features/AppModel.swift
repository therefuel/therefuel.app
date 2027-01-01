import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject {
    @Published var observations: [Observation] = []
    @Published var events: [JournalEvent] = []
    @Published var reports: [ImportReport] = []
    @Published var sourceInventory: [SourceInventoryItem] = []
    @Published var lastHealthBatch: Date?
    @Published private(set) var lastHealthSync: ImportReport?
    @Published var autoSyncHealth = true {
        didSet { UserDefaults.standard.set(autoSyncHealth, forKey: "autoSyncHealth") }
    }
    @Published var day = Calendar.current.startOfDay(for: Date())
    @Published var busy = false
    @Published private(set) var healthProgress: String?
    @Published var ready = false
    @Published var error: String?
    @Published var status: String?
    @Published var displayUnits: DisplayUnits = .preferred {
        didSet { UserDefaults.standard.set(displayUnits.rawValue, forKey: "displayUnits") }
    }
    @Published var healthMetrics: Set<Metric> = [] {
        didSet { UserDefaults.standard.set(healthMetrics.map(\.rawValue).sorted(), forKey: "healthMetrics") }
    }
    @Published var healthEnabled = false {
        didSet { UserDefaults.standard.set(healthEnabled, forKey: "healthEnabled") }
    }
    private var repository: Repository?
    private let health = HealthKitImporter()
    private var lastHealthAttempt: Date?

    init() {
        displayUnits = UserDefaults.standard.string(forKey: "displayUnits").flatMap(DisplayUnits.init(rawValue:)) ?? .preferred
        healthMetrics = Set((UserDefaults.standard.stringArray(forKey: "healthMetrics") ?? []).compactMap(Metric.init(rawValue:)))
        healthEnabled = UserDefaults.standard.bool(forKey: "healthEnabled")
        autoSyncHealth = UserDefaults.standard.object(forKey: "autoSyncHealth") as? Bool ?? true
    }

    func start() async {
        guard repository == nil else { return }
        busy = true
        defer { busy = false }
        do {
            // Opening/migrating the store must not block the UI.
            repository = try await Task.detached(priority: .userInitiated) { try Repository() }.value
            try await refresh()
            ready = true
        } catch { repository = nil; self.error = "Could not open the local database. No existing records were removed. Retry from the welcome screen." }
    }

    func refresh() async throws {
        guard let repository else { return }
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -89, to: day)!
        let end = calendar.date(byAdding: .day, value: 1, to: day)!
        observations = try await repository.observations(from: start, to: end)
        events = try await repository.events(from: start, to: end)
        reports = try await repository.reports()
        sourceInventory = try await repository.sourceInventory()
        lastHealthBatch = try await repository.lastHealthBatch()
        lastHealthSync = try await repository.lastHealthSync()
    }

    var today: [Observation] { observations.filter { Calendar.current.isDate($0.groupingDate, inSameDayAs: day) } }
    var todayEvents: [JournalEvent] {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day)!
        return events.filter { $0.date < end && ($0.date >= day || ($0.endDate ?? .distantPast) > day) }
    }

    func selectDay(_ date: Date) async {
        guard !busy else { return }
        day = Calendar.current.startOfDay(for: date)
        await run { _ in }
    }

    private func run(_ work: (Repository) async throws -> Void) async {
        guard let repository, !busy else { return }
        busy = true
        defer { busy = false }
        do { try await work(repository); try await refresh() }
        catch { self.error = "The operation could not be completed. Your existing records are preserved; please retry." }
    }

    func save(_ record: Observation) async -> Bool {
        guard let repository, !busy else { return false }
        busy = true
        defer { busy = false }
        do { try await repository.save(record); try await refresh(); return true }
        catch { self.error = "Could not save the observation. Check the value and try again."; return false }
    }

    func save(_ event: JournalEvent) async -> Bool {
        guard let repository, !busy else { return false }
        busy = true
        defer { busy = false }
        do { try await repository.save(event); try await refresh(); return true }
        catch { self.error = "Could not save the journal entry."; return false }
    }

    func deleteObservation(_ id: String) async { await run { try await $0.deleteManual(id: id) } }
    func deleteEvent(_ id: String) async { await run { try await $0.deleteEvent(id: id) } }

    // Keep the predicate stable across runs: changing it invalidates an anchored
    // query's checkpoint. Existing full-history checkpoints are kept separately.
    private func recentHealthStart() -> Date {
        let key = "healthRecentStart"
        if let date = UserDefaults.standard.object(forKey: key) as? Date { return date }
        let date = Calendar.current.date(byAdding: .day, value: -89, to: Calendar.current.startOfDay(for: Date()))!
        UserDefaults.standard.set(date, forKey: key)
        return date
    }

    func connectHealth() async {
        guard !healthMetrics.isEmpty else { error = "Choose at least one measurement type."; return }
        await readHealth()
    }

    func syncHealth(history: Bool = false) async {
        guard healthEnabled, !healthMetrics.isEmpty else { return }
        await readHealth(history: history)
    }

    // Avoid repeated foreground refreshes when a system sheet or another app
    // briefly deactivates Refuel. A manual sync is always available.
    nonisolated static func foregroundSyncDue(lastAttempt: Date?, now: Date) -> Bool {
        guard let lastAttempt else { return true }
        let elapsed = now.timeIntervalSince(lastAttempt)
        return elapsed >= 60 || elapsed < 0
    }

    func automaticHealthSyncIfNeeded() async {
        guard ready, autoSyncHealth, healthEnabled, !healthMetrics.isEmpty, !busy,
              Self.foregroundSyncDue(lastAttempt: lastHealthAttempt, now: Date()) else { return }
        await readHealth(automatic: true)
    }

    private func recordHealthAttempt(_ message: String, repository: Repository) async {
        status = message
        do {
            try await repository.recordHealthSync(status: message)
            lastHealthSync = try await repository.lastHealthSync()
        } catch {
            // The import itself remains saved if writing its diagnostic fails.
            status = message + "\nCould not save the local sync diagnostic."
        }
    }

    private func readHealth(history: Bool = false, automatic: Bool = false) async {
        guard let repository, !busy else { return }
        busy = true
        lastHealthAttempt = Date()
        let prefix = automatic ? "Automatic sync: " : history ? "Historical sync: " : "Recent sync: "
        healthProgress = "Checking Apple Health permissions…"
        defer { busy = false; healthProgress = nil }
        // Recheck request status on every explicit sync so newly selected or
        // previously interrupted permissions do not leave the app stuck.
        do {
            if automatic {
                guard await health.canSyncWithoutPermissionPrompt(metrics: healthMetrics) else {
                    await recordHealthAttempt(prefix + "Permission request needs attention. Open Sources and choose read types.", repository: repository)
                    return
                }
            } else {
                try await health.requestReadAccess(metrics: healthMetrics)
            }
            healthEnabled = true // Request no longer necessary, not proof of read permission.
        } catch {
            let detail = error as NSError
            let guidance = HealthKitImporter.isAuthorizationNotDetermined(error)
                ? "Apple Health has not finished the permission request. In Apple Health, open your profile and find Refuel under Apps and Services, check the desired read types, then retry Choose read types in Refuel."
                : "Apple Health could not complete the permission request. Retry Choose read types in Sources."
            let message = "\(guidance) (\(detail.domain):\(detail.code))"
            await recordHealthAttempt(prefix + message, repository: repository)
            if !automatic { self.error = message }
            return
        }
        healthProgress = "Preparing Apple Health sync…"
        do {
            let result = try await health.sync(metrics: healthMetrics, repository: repository,
                                               since: history ? nil : recentHealthStart()) { [weak self] message, completed in
                guard let self else { return }
                self.healthProgress = message
                if completed {
                    // Show committed measurements incrementally; defer the expensive
                    // all-history inventory query until the sync completes.
                    let cal = Calendar.current
                    let start = cal.date(byAdding: .day, value: -89, to: self.day)!
                    let end = cal.date(byAdding: .day, value: 1, to: self.day)!
                    do { self.observations = try await repository.observations(from: start, to: end) }
                    catch { self.status = "Imported records are saved; dashboard refresh could not complete." }
                }
            }
            await recordHealthAttempt(prefix + result.description, repository: repository)
            healthProgress = "Refreshing source inventory…"
            try await refresh()
        } catch {
            let detail = error as NSError
            let message = "Apple Health import or dashboard refresh could not complete (\(detail.domain):\(detail.code)). Saved batches are preserved. Retry from Sources."
            await recordHealthAttempt(prefix + message, repository: repository)
            if !automatic { self.error = message }
            try? await refresh()
        }
    }

    func importCSV(_ preview: CSVPreview) async {
        await run { repository in
            let result = try await repository.applyImport(preview.records,
                source: preview.dailyNutrition ? "Cronometer Daily Nutrition" : "CSV",
                invalid: preview.invalid, replaceDailyNutrition: preview.dailyNutrition)
            status = result.summary
        }
    }

    func restoreBackup(_ preview: BackupPreview) async {
        await run { repository in
            let result = try await repository.restore(preview.bundle)
            status = result.description
        }
    }

    func deleteImported(_ kind: String) async {
        await run { repository in
            try await repository.deleteImported(kind: kind)
            if kind == "healthkit" { healthEnabled = false }
        }
    }

    func erase() async {
        await run { repository in
            try await repository.eraseAll()
            healthEnabled = false
            healthMetrics = []
            status = nil
        }
    }

    func exportData() async -> Data? {
        guard let repository, !busy else { return nil }
        busy = true
        defer { busy = false }
        do {
            let bundle = try await repository.export()
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(bundle)
        } catch { self.error = "Could not prepare the export."; return nil }
    }
}
