# Architecture

## Direction
Build a native, local-first iOS application. The local database is the source of truth for imported, manual, normalized, and derived records. HealthKit and vendor services are integration boundaries, not the only location where app data exists. The MVP requires no backend, account, or cloud service.

## Proposed technology
- Swift and SwiftUI for native UI.
- SQLite via GRDB for persistence, migrations, and transactions.
- Swift Charts for longitudinal visualization.
- HealthKit for verified supported Apple Health samples.
- Keychain for OAuth credentials.
- async/await and actors with a documented database concurrency boundary.
- BGTaskScheduler/background URLSession for best-effort refresh only.
- XCTest/Swift Testing for automated tests.

Confirm deployment target and pin dependency versions during bootstrap. Evaluate license, maintenance, privacy, and platform support before adding dependencies.

## Layers
1. **Presentation:** SwiftUI screens, navigation, view state, reusable components, accessibility.
2. **Domain:** metric definitions, normalized values, units, aggregation, provenance, date logic, use cases. No SwiftUI/GRDB/vendor imports.
3. **Data:** GRDB records, migrations, repositories, transactions, import history, export serialization.
4. **Integrations:** HealthKit, vendor, and file adapters translating external formats to domain import records.
5. **Design system:** typography, spacing, chart conventions, components, empty states, accessibility helpers.

## Suggested feature boundaries
Today, Trends, Nutrition, Metabolic, Recovery, Sources, Settings, Domain, Persistence, Integrations/HealthKit, Integrations/Imports, DesignSystem, Tests. Start with a single Xcode project and split into Swift packages only when boundaries/build times justify it.

## Persistence rules
- Access GRDB through a documented repository/database actor boundary.
- Related import writes are transactional.
- Migrations are ordered, versioned, and tested from empty and prior schemas.
- Database work never blocks the main actor.
- Store instants in UTC and preserve source timezone/offset metadata.
- Use explicit canonical units and retain source values/units when useful.
- Daily summaries are rebuildable caches, never the only copy of observations.

## Import pipeline
Acquire -> parse -> normalize -> validate -> deduplicate -> preview/confirm for user files -> transactional persist -> checkpoint after commit -> report results. Failed imports must not advance checkpoints or leave partial batches.

## Domain contracts
Metric identifiers are stable. Units are explicit and conversions tested. Observation time and ingestion time are separate. Source identity is never discarded. Missing values are not numeric zero. Aggregation is metric-specific. Derived values include formula version and sufficient input provenance to reproduce them.

## State and errors
Every data feature models loading, loaded, empty, partial coverage, permission missing/revoked, source unavailable/stale, recoverable error, and import in progress. Do not conflate authorization denial with an empty query result.

## Background work
Background refresh is opportunistic. Correctness must not depend on iOS granting execution time. Sync needs cancellation, bounded retries, rate-limit handling, and observable last-success timestamps.

## Security
Use iOS data protection and Keychain. Keep tokens out of logs, crash metadata, analytics, and exports. No third-party analytics SDK in MVP. Any future backend/sync requires a separate architecture and threat-model decision.

## Open decisions
Minimum iOS version; supported device matrix; database encryption beyond platform protection; backup/restore; optional sync; exact HealthKit types/query strategy; modularization strategy.
