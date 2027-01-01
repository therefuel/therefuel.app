import Foundation
import HealthKit

enum HealthImportError: Error { case unavailable, incompleteResult }

final class HealthKitImporter {
    private let healthStore = HKHealthStore()
    static var available: Bool { HKHealthStore.isHealthDataAvailable() }

    static let supported: [Metric] = [.weight, .bodyFat, .leanMass, .glucose, .energy, .protein, .fiber,
                                      .carbohydrate, .fat, .water, .restingHeartRate, .hrvSDNN,
                                      .sleep, .steps, .activeEnergy]

    private static func quantityIdentifier(_ metric: Metric) -> HKQuantityTypeIdentifier? {
        switch metric {
        case .weight: .bodyMass
        case .bodyFat: .bodyFatPercentage
        case .leanMass: .leanBodyMass
        case .glucose: .bloodGlucose
        case .energy: .dietaryEnergyConsumed
        case .protein: .dietaryProtein
        case .fiber: .dietaryFiber
        case .carbohydrate: .dietaryCarbohydrates
        case .fat: .dietaryFatTotal
        case .water: .dietaryWater
        case .restingHeartRate: .restingHeartRate
        case .hrvSDNN: .heartRateVariabilitySDNN
        case .steps: .stepCount
        case .activeEnergy: .activeEnergyBurned
        default: nil
        }
    }

    static func sampleType(_ metric: Metric) -> HKSampleType? {
        if metric == .sleep { return HKObjectType.categoryType(forIdentifier: .sleepAnalysis) }
        guard let identifier = quantityIdentifier(metric) else { return nil }
        return HKObjectType.quantityType(forIdentifier: identifier)
    }

    private static func healthUnit(_ metric: Metric) -> HKUnit? {
        switch metric {
        case .weight, .leanMass: .gramUnit(with: .kilo)
        case .bodyFat: .percent()
        case .glucose: HKUnit(from: "mg/dL")
        case .energy, .activeEnergy: .kilocalorie()
        case .protein, .fiber, .carbohydrate, .fat: .gram()
        case .water: .literUnit(with: .milli)
        case .restingHeartRate: HKUnit.count().unitDivided(by: .minute())
        case .hrvSDNN: .secondUnit(with: .milli)
        case .steps: .count()
        default: nil
        }
    }

    func requestReadAccess(metrics: Set<Metric>) async throws {
        guard Self.available else { throw HealthImportError.unavailable }
        let types = Set<HKObjectType>(metrics.compactMap(Self.sampleType).map { $0 as HKObjectType })
        guard !types.isEmpty else { return }
        try await healthStore.requestAuthorization(toShare: [], read: types)
    }

    private struct Batch {
        var samples: [HKSample]
        var deleted: [HKDeletedObject]
        var anchor: HKQueryAnchor
    }

    private func query(_ type: HKSampleType, anchor: HKQueryAnchor?) async throws -> Batch {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKAnchoredObjectQuery(type: type, predicate: nil, anchor: anchor, limit: 1000) { _, samples, deleted, newAnchor, error in
                if let error { continuation.resume(throwing: error); return }
                guard let samples, let deleted, let newAnchor else {
                    continuation.resume(throwing: HealthImportError.incompleteResult)
                    return
                }
                continuation.resume(returning: Batch(samples: samples, deleted: deleted, anchor: newAnchor))
            }
            healthStore.execute(query)
        }
    }

    private static func normalized(_ sample: HKSample, metric: Metric) -> Observation? {
        let unit = metric.unit
        let numeric: Double
        if metric == .sleep {
            guard let sample = sample as? HKCategorySample,
                  let stage = HKCategoryValueSleepAnalysis(rawValue: sample.value),
                  [.asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM].contains(stage) else { return nil }
            numeric = sample.endDate.timeIntervalSince(sample.startDate) / 3600
        } else {
            guard let sample = sample as? HKQuantitySample, let healthUnit = healthUnit(metric) else { return nil }
            numeric = sample.quantity.doubleValue(for: healthUnit) * (metric == .bodyFat ? 100 : 1)
        }
        let source = sample.sourceRevision.source
        return Observation(id: "hk:" + sample.uuid.uuidString.lowercased(), metric: metric, value: numeric,
                           unit: unit, start: sample.startDate.timeIntervalSince1970,
                           end: sample.endDate.timeIntervalSince1970,
                           importedAt: Date().timeIntervalSince1970, sourceID: "hk:" + source.bundleIdentifier,
                           sourceName: source.name, origin: "healthkit",
                           timeZone: sample.metadata?[HKMetadataKeyTimeZone] as? String,
                           note: nil, sourceVersion: sample.sourceRevision.version)
    }

    struct SyncResult {
        var added = 0
        var duplicates = 0
        var removed = 0
        var invalid = 0
        var failed: [Metric] = []
        var remaining = false
        var description: String {
            var result = "\(added) added · \(duplicates) duplicates · \(removed) removed · \(invalid) invalid"
            if !failed.isEmpty { result += "\nCould not read: " + failed.map(\.title).joined(separator: ", ") }
            if remaining { result += "\nMore history may remain. Sync again to continue." }
            if added == 0 && failed.isEmpty { result += "\nNo new readable records. This does not establish permission status." }
            return result
        }
    }

    // Foreground, bounded incremental reads. Checkpoints are persisted with batch writes.
    // A failing metric does not prevent the other chosen types from being imported.
    func sync(metrics: Set<Metric>, repository: Repository) async throws -> SyncResult {
        guard Self.available else { throw HealthImportError.unavailable }
        var result = SyncResult()
        for metric in Self.supported where metrics.contains(metric) {
            try Task.checkCancellation()
            guard let type = Self.sampleType(metric) else { continue }
            do {
                var anchor: HKQueryAnchor?
                if let data = try await repository.anchor(for: metric) {
                    anchor = try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
                    guard anchor != nil else { throw HealthImportError.incompleteResult }
                }
                for index in 0..<20 {
                    try Task.checkCancellation()
                    let batch = try await query(type, anchor: anchor)
                    try Task.checkCancellation()
                    let observations = batch.samples.compactMap { Self.normalized($0, metric: metric) }
                    let data = try NSKeyedArchiver.archivedData(withRootObject: batch.anchor, requiringSecureCoding: true)
                    let report = try await repository.applyImport(observations, source: "Apple Health",
                        deletedIDs: batch.deleted.map { "hk:" + $0.uuid.uuidString.lowercased() },
                        checkpoint: (metric, data))
                    result.added += report.inserted
                    result.duplicates += report.duplicates
                    result.removed += report.deleted
                    result.invalid += report.invalid
                    anchor = batch.anchor
                    if batch.samples.count + batch.deleted.count < 1000 { break }
                    if index == 19 { result.remaining = true }
                }
            } catch is CancellationError { throw CancellationError() }
            catch { result.failed.append(metric) }
        }
        return result
    }
}
