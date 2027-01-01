# Data Model

## Principles
Preserve observation meaning and provenance while enabling normalized cross-source analysis. Do not collapse source records into opaque daily scores. Keep imported observations immutable where practical; corrections/deletions should be explicit.

## Core entities

### Source
Stable local id; kind (HealthKit/vendor/file/manual); provider key; display name; connection state; created/updated times; last attempt/success; versioned non-secret metadata.

### ImportRun
Id; source id; start/completion times; status; requested range; inserted/updated/duplicate/skipped/error counts; opaque source checkpoint before/after; sanitized structured diagnostics.

### Observation
Id; source id; nullable external id; metric key; numeric and/or text value; canonical unit; optional source value/unit; observed time; optional interval end; ingestion time; timezone/offset metadata; origin kind (measured/imported/estimated/manual/calculated); quality metadata; dedup key; optional import run; versioned sanitized source metadata; deletion/tombstone metadata if needed.

Do not force categorical/textual values into numbers. Define constraints by metric.

### Event
Contextual point or interval: meal, workout, sleep interval, fasting interval, user-recorded medication event, symptom/context note, custom annotation. Include id, optional source, type, start/end, title/summary, structured payload, created/updated times. Medication events are descriptive only and must not generate dosing/treatment recommendations.

### DailySummary
Rebuildable dashboard cache containing date/timezone context, aggregates, sample counts, coverage, generation version, and generated time. It must be reproducible from observations/events.

### MetricDefinition
Stable metric key, display name/category, canonical unit, value type, aggregation strategy, formatting rules, source capability mapping, explanatory text, limitations, and version.

### Annotation / Experiment
Question/hypothesis, dates, baseline/comparison windows, context/confounders, user notes, selected metrics, timestamps.

## Metric categories
Nutrition (energy, protein, carbohydrate, fat, fiber, hydration, meal timing); metabolic (glucose and verified related measures); body (mass and verified composition); recovery (sleep, RHR, HRV, respiratory rate, temperature); activity (steps, workouts, active energy, duration); device-specific vendor measures; context events.

Vendor-specific scores must remain distinguishable from standardized measurements.

## Time and units
Store instants in UTC; preserve source timezone/offset. Preserve interval start/end. Never assume date-only records mean midnight UTC. Use explicit canonical units and tested conversions. Retain source values/units where conversion may lose precision. Aggregation is metric-specific.

## Deduplication
Prefer stable source external ID, then HealthKit UUID/provider ID, then deterministic fingerprint of source + metric + timestamp/interval + value + unit. Never merge different sources merely because values match.

## Derived metrics
Store metric/value/unit, formula identifier/version, calculation time, input observation IDs or reproducible query window, sample count/coverage, missing-data policy, and calculated origin. Recompute when inputs or formula versions change.

## Missingness and quality
Represent separately: no measurement; permission unavailable/revoked; source not synced; source stale/unavailable; import failed; invalid/excluded value; measured zero. Never encode missingness as zero or silently fill gaps.

## Deletion and schema evolution
Support manual deletion and source-scoped imported-data deletion. Remove dependent caches and rebuild. Version migrations and serialized metadata; test upgrades from every supported schema; avoid destructive migrations without explicit data handling.
