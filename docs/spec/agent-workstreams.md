# Coding-Agent Workstreams

## Purpose
Divide implementation into parallel tracks with stable boundaries and shared domain contracts.

## Shared rules
Every agent reads the product/architecture specs first; preserves local-first MVP; does not add backend/account/cloud/analytics without accepted ADR; uses synthetic data only; never commits real health records, exports, screenshots, tokens, or credentials; avoids undocumented endpoints; preserves provenance/time/units/missingness; tests domain behavior and failure paths; keeps changes scoped; reports assumptions and unresolved issues.

## Workstreams
- **A — App foundation/design system:** app bootstrap, navigation, typography, spacing, components, accessibility, feature scaffolding. Does not independently define persistence/domain schema.
- **B — Domain/metric catalog:** stable metric keys, units, conversions, observation/event types, aggregation contracts, validation. Agree contracts before UI/persistence depend on them.
- **C — Local persistence:** GRDB schema/migrations, repositories, transaction boundary, import-run storage, tests. No vendor response models in DB schema.
- **D — Import/export:** generic pipeline, CSV parsing, preview/reporting, serialization, idempotency, synthetic fixtures.
- **E — HealthKit:** permission education, verified sample mapping, incremental queries, source metadata, deletion/update handling where supported, adapter tests.
- **F — Feature UI:** Today, Trends, Nutrition, Metabolic, Recovery, Sources, Settings; consume shared domain/repository contracts.
- **G — Vendor research:** Oura, Cronometer, Lumen, Hume, Stelo. Produce evidence note per source: official docs, scopes, availability, limitations, device behavior, fallback. Implement only after verification/approval.
- **H — Quality/privacy:** CI, secret scanning, privacy/log review, accessibility, release checklist, resilience tests.

## Sequence
1. Agree metric, observation, event, and repository contracts.
2. Build app foundation and domain catalog in parallel.
3. Implement persistence against agreed contracts.
4. Build import/export and UI against repository interfaces.
5. Add HealthKit after contracts stabilize.
6. Add vendor APIs only after evidence/access verification.
7. Run end-to-end, privacy, accessibility, and release review.

## Coordination
Review shared contracts before parallel work depends on them. Avoid multiple agents editing schema/project config simultaneously. Use focused branches/PRs. Keep one source of truth for metric keys/units. Add tests at the owning layer. If a requirement conflicts with privacy/safety, stop and request a decision.

## Completion report
Report summary, changed files, interfaces/contracts, tests/results, assumptions/unverified behavior, privacy/security implications, follow-up work, and blockers.
