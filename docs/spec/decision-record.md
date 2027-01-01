# Product and Architecture Decision Record

## Accepted decisions

### D-001 — Product identity
**Status:** Accepted  
Product name: Refuel. Domain: therefuel.app. GitHub organization/repository: therefuel/therefuel.app. Positioning: personal research lab for understanding longitudinal health data. Working line: “Understand your biology. Make better-informed decisions.” Refuel supersedes exploratory names including Soma, Baseline, Oryn, Aunoa, Signal, Atlas, Mito, Petri, and Helix.

### D-002 — Local-first native iOS MVP
**Status:** Accepted  
The initial product is a native iOS application with local persistence and no required backend, account, or cloud service. This supersedes the earlier exploratory server-backed health hub idea.

### D-003 — Provenance-first data model
**Status:** Accepted  
Every observation preserves source, measurement time, ingestion time, units, and origin/quality metadata. Derived values disclose formula and inputs.

### D-004 — Evidence-gated integrations
**Status:** Accepted  
HealthKit, Oura, Cronometer, Lumen, Hume, and Stelo are candidate sources, not guaranteed integrations. Verify official access and actual device behavior before committing to support. Use manual entry/file import as fallback.

### D-005 — AI optional and deferred
**Status:** Accepted  
Core functionality does not depend on AI. Future external processing must be user initiated, previewed, minimized, and explicitly confirmed.

## Product context
The project grew from a desire to combine personal data from wearables, glucose monitoring, nutrition tracking, body composition, fasting, activity, sleep, and recovery. The goal is to explore personal patterns and support informed self-experimentation—not optimize one metric or replace clinical care.

The initial source landscape discussed includes Oura Ring, Hume Band/scale, Dexcom Stelo, Lumen, and Cronometer. Availability and integration paths remain subject to verification.

The product must make incomplete data visible, distinguish measured values from estimates/manual entries, and avoid unsupported causal claims.

## Unresolved decisions
- Minimum supported iOS version.
- Bundle identifier and App Store identity.
- iPad support/layout priorities.
- Exact initial HealthKit types and permissions.
- Oura scopes/endpoints/history limits.
- Cronometer export formats and sample files.
- Actual HealthKit write behavior for Hume and Stelo apps.
- Lumen API/export availability and data semantics.
- Database encryption beyond platform protection.
- Backup/restore behavior.
- Whether optional encrypted sync is justified.
- Whether AI analysis belongs in a later release.

## Change process
Record material changes as numbered decisions with status, context, decision, consequences, and date. Update this document when an accepted decision is superseded. Keep decision summaries concise and link to detailed specifications.
