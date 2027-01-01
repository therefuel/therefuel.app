# Refuel Product Specification

**Product:** Refuel  
**Repository:** `therefuel/therefuel.app`  
**Domain:** `therefuel.app`  
**Positioning:** Personal research lab for understanding longitudinal health data.

> Understand your biology. Make better-informed decisions.

Refuel is a private, local-first personal health research platform. It brings together nutrition, metabolic, body composition, fasting, activity, sleep, and recovery data so a person can inspect their own patterns over time. It is a research and reflection tool—not a diagnostic product, medical provider, calorie-counting competition, or prescriptive AI coach.

## Specification set

This directory contains the product and implementation specifications:

- [Product requirements](product-requirements.md) — vision, principles, users, scope, workflows, and functional requirements.
- [Architecture](architecture.md) — native iOS architecture, local-first boundaries, technology choices, and module contracts.
- [Integrations](integrations.md) — HealthKit, Oura, Cronometer, Lumen, Hume, and Stelo integration strategy and verification requirements.
- [Data model](data-model.md) — normalized observations, sources, events, imports, provenance, and derived metrics.
- [Analytics and insights](analytics-insights.md) — trends, comparisons, experiments, uncertainty, and health-safety rules.
- [Privacy and security](privacy-security.md) — data ownership, permissions, storage, secrets, export, and threat model.
- [Testing and release](testing-release.md) — test strategy, quality gates, and delivery milestones.
- [Agent workstreams](agent-workstreams.md) — parallel implementation tracks and rules for coding agents.
- [Decision record](decision-record.md) — current product and architecture decisions, rationale, and unresolved questions.

## Product guardrails

1. **Local-first:** the MVP must be useful without an account, backend, or cloud service.
2. **Private by default:** health records stay on-device unless the user explicitly chooses an export or external processing flow.
3. **Evidence before interpretation:** preserve source, timestamps, units, measurement method, and data quality.
4. **Whole-person context:** never optimize one metric in isolation from nutrition, activity, sleep, recovery, and wellbeing.
5. **Honest uncertainty:** distinguish measured, imported, estimated, manually entered, and calculated values.
6. **User agency:** the user controls permissions, imports, corrections, deletion, retention, and export.
7. **No coercive gamification:** no streak pressure, badges, shame, or “longer fasting is better” messaging.
8. **No medical claims:** Refuel does not diagnose, prescribe, recommend medication changes, or replace clinical care.

## Current MVP direction

- Native iOS app using Swift and SwiftUI.
- Local persistence using SQLite/GRDB.
- HealthKit as an integration boundary for supported Apple Health data.
- Swift Charts for longitudinal visualization.
- Keychain for integration credentials where applicable.
- Manual entry and file import/export as durable fallbacks when vendor APIs are unavailable.
- No required backend, account, advertising SDK, or third-party analytics SDK.

## Important implementation rule

Vendor integrations are candidates, not promises. Verify current official API documentation, authorization scopes, account eligibility, device behavior, historical data availability, and actual HealthKit sample types before implementing or documenting support. Do not scrape private endpoints or infer that a device writes data to HealthKit merely because it has an iOS app.

## Safety note

Refuel is intended for personal observation and research. It must not encourage extreme fasting, under-fueling, dehydration, aggressive weight loss, or medication changes. It must not present associations as causal findings or vendor wellness scores as clinical measurements.