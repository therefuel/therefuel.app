# Product Requirements

## Summary
Refuel is a private, longitudinal personal health research workspace. It consolidates nutrition, glucose, body composition, fasting, activity, sleep, and recovery data so users can inspect patterns over time. It is a research and reflection tool, not a diagnostic product, medical provider, calorie-counting competition, or prescriptive AI coach.

## Principles
- Personal research, not prescription.
- Local-first and private by default.
- Preserve source, timestamps, units, and measurement quality.
- Show whole-person context rather than optimizing one metric.
- Make uncertainty and missing data visible.
- Give users control over permissions, imports, corrections, export, and deletion.
- Avoid coercive gamification, streak pressure, shame, and simplistic health judgments.

## Goals
1. Unified longitudinal view of personal health observations.
2. Inspectable, trustworthy source data.
3. Daily context and trends across multiple domains.
4. User-directed period comparisons and documented experiments.
5. Data portability and ownership.
6. Core usefulness without cloud, account, or AI.

## Non-goals
- Diagnosing conditions or replacing clinical care.
- Medication selection, prescribing, titration, or dosing recommendations.
- Encouraging extreme fasting, under-fueling, dehydration, or aggressive weight loss.
- Social feeds, competition, leaderboards, streaks, or opaque wellness scores.
- Requiring subscription, account, cloud backend, or AI.

## Initial user and jobs
The initial user collects data from several consumer health devices and nutrition tools. They want to explore questions such as how meal timing relates to glucose observations, what changed around sleep/recovery changes, whether body measurements move alongside other measures, and how complete/reliable each source is. These are exploratory questions; correlation must never be presented as proof of causation.

## MVP scope
Included: native iOS app; local database and offline use; source/permission status; verified HealthKit reads; manual observations/events; CSV import beginning with documented Cronometer exports; longitudinal charts; date-range comparisons; import history; CSV/JSON export; contextual annotations.

Deferred: accounts, cloud sync, web app, social features, medical interpretation, medication recommendations, broad vendor integrations before verification, AI analysis, and clinician portal.

## Information architecture
- **Today:** daily overview, coverage, nutrition, glucose/context, activity/recovery, body measurements, fasting timeline, source freshness.
- **Trends:** metric and date selection, meaningful aggregation, period comparison, event overlays, sample counts, visible gaps.
- **Nutrition:** energy, protein, carbohydrate, fat, fiber, hydration, meal timestamps, source attribution, partial-day labeling.
- **Metabolic:** glucose series, units, timestamps, source, sensor gaps, optional meal/activity/sleep/fasting overlays.
- **Recovery and activity:** sleep, RHR, HRV, respiratory rate, temperature, steps, workouts, and verified metrics.
- **Sources:** permissions, sync freshness, import history, errors, retry, disconnect, source-scoped deletion.
- **Journal/experiments:** question, dates, context/confounders, annotations, descriptive before/after comparisons, uncertainty.

## Functional requirements
- Work offline after data has been imported.
- Preserve source identity and provenance for every imported observation.
- Keep measurement time separate from ingestion time.
- Normalize units while retaining source values/metadata where practical.
- Make imports idempotent and safely repeatable.
- Report inserted, skipped, duplicate, invalid, and failed records.
- Distinguish missing measurement, missing permission, source outage, stale data, import failure, and measured zero.
- Allow correction/deletion of manual records and understandable source-scoped deletion.
- Derived values disclose inputs, formula/version, and missing-data behavior.
- Export machine-readable data with timestamps, units, and provenance.
- Core browsing/analysis does not depend on AI or network availability.

## UX and success criteria
Use a calm, legible visual language. Always show units and time ranges. Empty states should explain how data can be added without implying a health problem. Permission education precedes system prompts. Destructive actions explain scope and offer confirmation/undo where feasible. A user must be able to trace values to sources, repeat imports without unintended duplicates, understand absent/stale data, compare periods without hidden interpolation, export their data, and use the app in airplane mode.

## Open questions
Minimum iOS version; iPad support; final metric catalog and preferred units; whether manual meal entry is required; whether experiments belong in v1; backup/restore expectations; optional sync; and AI strategy.
