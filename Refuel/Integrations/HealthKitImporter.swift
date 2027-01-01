import Foundation
import HealthKit

enum HealthImportError: Error { case unavailable, incompleteResult, queryTimedOut }

/// A HealthKit completion and its watchdog may race. Resume the continuation only once.
private final class HealthQueryCompletion<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Value, Error>?
    init(_ continuation: CheckedContinuation<Value, Error>) { self.continuation = continuation }
    @discardableResult
    func finish(_ result: Result<Value, Error>) -> Bool {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        guard let pending else { return false }
        pending.resume(with: result)
        return true
    }
}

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

    static func isAuthorizationNotDetermined(_ error: Error) -> Bool {
        let detail = error as NSError
        return detail.domain == HKErrorDomain && detail.code == HKError.Code.errorAuthorizationNotDetermined.rawValue
    }

    // This status is about whether a permission request is necessary, not
    // whether a user granted read access. Keep the presentation on the UI actor.
    @MainActor
    private func authorizationRequestStatus(for types: Set<HKObjectType>) async -> HKAuthorizationRequestStatus {
        await withCheckedContinuation { continuation in
            healthStore.getRequestStatusForAuthorization(toShare: [], read: types) { status, error in
                continuation.resume(returning: error == nil ? status : .unknown)
            }
        }
    }

    @MainActor
    func canSyncWithoutPermissionPrompt(metrics: Set<Metric>) async -> Bool {
        guard Self.available else { return false }
        let types = Set<HKObjectType>(metrics.compactMap(Self.sampleType).map { $0 as HKObjectType })
        guard !types.isEmpty else { return false }
        return await authorizationRequestStatus(for: types) == .unnecessary
    }

    @MainActor
    func requestReadAccess(metrics: Set<Metric>) async throws {
        guard Self.available else { throw HealthImportError.unavailable }
        let types = Set<HKObjectType>(metrics.compactMap(Self.sampleType).map { $0 as HKObjectType })
        guard !types.isEmpty else { return }
        if await authorizationRequestStatus(for: types) == .unnecessary { return }
        do {
            // The app reads only: no requested share/write types.
            try await healthStore.requestAuthorization(toShare: [], read: types)
        } catch {
            // The system may have recorded the user's choices even if the
            // permission callback failed. Never infer actual read access.
            if Self.isAuthorizationNotDetermined(error),
               await authorizationRequestStatus(for: types) == .unnecessary { return }
            throw error
        }
    }

    private struct Batch {
        var samples: [HKSample]
        var deleted: [HKDeletedObject]
        var anchor: HKQueryAnchor
    }

    private static let batchSize = 500

    private func query(_ type: HKSampleType, predicate: NSPredicate?, anchor: HKQueryAnchor?) async throws -> Batch {
        try await withCheckedThrowingContinuation { continuation in
            let completion = HealthQueryCompletion(continuation)
            let query = HKAnchoredObjectQuery(type: type, predicate: predicate, anchor: anchor, limit: Self.batchSize) { _, samples, deleted, newAnchor, error in
                if let error { completion.finish(.failure(error)); return }
                guard let samples, let deleted, let newAnchor else {
                    completion.finish(.failure(HealthImportError.incompleteResult))
                    return
                }
                completion.finish(.success(Batch(samples: samples, deleted: deleted, anchor: newAnchor)))
            }
            healthStore.execute(query)
            DispatchQueue.global().asyncAfter(deadline: .now() + 30) { [healthStore] in
                if completion.finish(.failure(HealthImportError.queryTimedOut)) {
                    healthStore.stop(query)
                }
            }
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
            guard let sample = sample as? HKQuantitySample, let healthUnit = healthUnit(metric), sample.quantity.is(compatibleWith: healthUnit) else { return nil }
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
        var failed: [String] = []
        var remaining = false
        var description: String {
            var result = "\(added) added · \(duplicates) duplicates · \(removed) removed · \(invalid) invalid"
            if !failed.isEmpty { result += "\nCould not read: " + failed.joined(separator: ", ") }
            if remaining { result += "\nMore records may remain in this sync range. Sync again to continue." }
            if added == 0 && failed.isEmpty { result += "\nNo new readable records. This does not establish permission status." }
            return result
        }
    }

    // Each predicate has its own checkpoint. Never reuse the old unfiltered
    // checkpoint for the recent range, including on existing installations.
    static func checkpointKey(metric: Metric, since: Date?) -> String {
        guard let since else { return metric.rawValue }
        return "recent:\(Int64(since.timeIntervalSince1970)):\(metric.rawValue)"
    }

    // A bounded pass across every selected metric rather than exhausting one
    // large historical source before displaying anything from the others.
    func sync(metrics: Set<Metric>, repository: Repository, since: Date?,
              progress: @escaping @MainActor (String, Bool) async -> Void) async throws -> SyncResult {
        guard Self.available else { throw HealthImportError.unavailable }
        let chosen = Self.supported.filter { metrics.contains($0) }
        let predicate = since.map { HKQuery.predicateForSamples(withStart: $0, end: nil, options: []) }
        var result = SyncResult()
        for (position, metric) in chosen.enumerated() {
            try Task.checkCancellation()
            guard let type = Self.sampleType(metric) else { continue }
            await progress("Reading \(metric.title) (\(position + 1)/\(chosen.count)) · \(result.added.formatted()) added", false)
            let key = Self.checkpointKey(metric: metric, since: since)
            let previousChanges = result.added + result.removed
            do {
                var anchor: HKQueryAnchor?
                if let data = try await repository.anchor(forKey: key) {
                    anchor = try NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
                    guard anchor != nil else { throw HealthImportError.incompleteResult }
                }
                for index in 0..<2 {
                    try Task.checkCancellation()
                    let batch = try await query(type, predicate: predicate, anchor: anchor)
                    try Task.checkCancellation()
                    let observations = batch.samples.compactMap { Self.normalized($0, metric: metric) }
                    let data = try NSKeyedArchiver.archivedData(withRootObject: batch.anchor, requiringSecureCoding: true)
                    let report = try await repository.applyImport(observations, source: "Apple Health",
                        deletedIDs: batch.deleted.map { "hk:" + $0.uuid.uuidString.lowercased() },
                        checkpoint: (metric, data), checkpointKey: key)
                    result.added += report.inserted
                    result.duplicates += report.duplicates
                    result.removed += report.deleted
                    result.invalid += report.invalid
                    anchor = batch.anchor
                    if batch.samples.count + batch.deleted.count < Self.batchSize { break }
                    if index == 1 { result.remaining = true }
                }
            } catch is CancellationError { throw CancellationError() }
            catch {
                let error = error as NSError
                result.failed.append("\(metric.title) [\(error.domain):\(error.code)]" + (Self.isAuthorizationNotDetermined(error) ? " — permission request incomplete" : ""))
            }
            await progress("Read \(position + 1)/\(chosen.count) types · \(result.added.formatted()) added", result.added + result.removed > previousChanges)
        }
        return result
    }
}
