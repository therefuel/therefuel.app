# Testing and Release

## Quality goals
Correctness, provenance, privacy, and safe failure take priority over feature breadth. No release may depend on undocumented vendor behavior or real personal health data in fixtures.

## Unit tests
Cover unit conversion/formatting; metric catalog; time normalization and DST; aggregation and partial days; deduplication; derived formula/versioning; CSV parsing/malformed rows; missingness/quality; import checkpoint behavior.

## Persistence and integration tests
Test fresh database, all migrations, transaction rollback, repeat-import idempotency, source deletion/cache rebuild, export round-trip, HealthKit mappings with synthetic fixtures, OAuth refresh/revocation for vendor adapters, and interrupted/cancelled imports.

## UI tests
Test first launch/permission education; denied/revoked permissions; empty/partial/stale/full dashboards; source connect/disconnect; import preview/confirmation/progress/error report; manual entry/edit/delete; trend/date comparisons; export; Dynamic Type and VoiceOver.

## Device/resilience tests
Test fresh install/upgrade, offline operation, low storage, large history, interrupted background refresh, timezone travel, permission changes, app termination during import, unavailable background execution, accessibility, and supported screen sizes.

## Test data
Synthetic fixtures only. Include irregular sampling, missing data, multiple sources, duplicates, DST, partial nutrition logs, sensor gaps, and invalid values. Never commit real records, exports, database files, or private screenshots.

## Release gates
All unit/integration tests pass; migrations tested; imports idempotent; no secrets/private data; permission/privacy behavior reviewed; export documented; accessibility smoke test passes; integration claims verified; known limitations visible.

## Milestones
- M0 Foundation: iOS target, identity, design language, metric catalog, repository, CI, ADR process.
- M1 Domain/persistence: types, units, GRDB schema/migrations, repositories, tests.
- M2 Manual data/portability: manual records, export, Cronometer format research, import pipeline.
- M3 HealthKit: permission education, verified read types, incremental queries, provenance, revocation.
- M4 Core experience: Today, Trends, Nutrition, Metabolic, Recovery, Sources.
- M5 Verified vendor integration: implement only after access/endpoint verification; retain manual fallback.
- M6 TestFlight hardening: performance, accessibility, privacy, device tests, migration validation, docs.

## Definition of done
Behavior/limitations documented; domain tests added; loading/empty/partial/error/permission states exist; provenance/units visible; no private data/secrets; accessibility considered; no unsupported medical or causal claims.
