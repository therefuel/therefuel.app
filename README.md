# Refuel

**Understand your biology. Make better-informed decisions.**

Refuel is a private, local-first personal health research workspace for bringing together nutrition, metabolic, body composition, fasting, activity, sleep, and recovery data.

It is designed to help people inspect their own longitudinal data, understand context, and explore personal questions. Refuel is not a diagnostic product, medical provider, social fitness app, or prescriptive AI coach.

## Product direction

- Native iOS application.
- Local-first storage; no account or backend required for the MVP.
- Provenance-first observations with source, timestamp, unit, and quality metadata.
- HealthKit and documented file/vendor integrations, subject to verification.
- Trends and contextual comparisons with visible gaps and uncertainty.
- User-controlled import, correction, deletion, and export.
- No required AI, cloud sync, advertising, or third-party analytics.

## Documentation

The implementation-ready product specification lives in [docs/spec](docs/spec/README.md).

Start here:
- [Product requirements](docs/spec/product-requirements.md)
- [Architecture](docs/spec/architecture.md)
- [Integrations](docs/spec/integrations.md)
- [Data model](docs/spec/data-model.md)
- [Analytics and insights](docs/spec/analytics-insights.md)
- [Privacy and security](docs/spec/privacy-security.md)
- [Testing and release](docs/spec/testing-release.md)
- [Coding-agent workstreams](docs/spec/agent-workstreams.md)
- [Decision record](docs/spec/decision-record.md)

## Current status

The first native iOS implementation (0.1.0) lives in `Refuel.xcodeproj`. See the [iOS getting-started guide](docs/getting-started-ios.md) for setup, test commands, privacy choices, and prototype limitations. Implementation decisions that remain open are recorded in the decision record. Vendor integrations must be verified against current official documentation and actual device behavior before being treated as supported.

## Safety and privacy

Refuel supports personal observation and research. It does not diagnose, prescribe, recommend medication changes, or replace professional care. It must not encourage extreme fasting, under-fueling, dehydration, or aggressive weight loss.

Never commit real health records, exports, local databases, private screenshots, credentials, or API tokens. Use synthetic fixtures only.
