# Integrations

## Strategy
Treat every source as a replaceable adapter. Verify current official documentation, authorization scopes, account eligibility, device behavior, historical availability, and HealthKit sample types before implementing or promising support. Prefer HealthKit, then documented file import, then official vendor APIs, then manual entry. Never scrape private endpoints or bypass access controls.

## Adapter contract
Each adapter exposes stable source metadata, supported metric capabilities, authorization/connect/disconnect, sync/import, cancellation, cursor/checkpoint where applicable, structured errors/retryability, last attempt/success, source-scoped deletion support, and provenance mapping. Adapters return normalized candidate records and diagnostics; persistence remains in the application data layer.

## HealthKit
HealthKit is the primary boundary for data written by Apple Health and compatible apps.
- Verify every HKObjectType and unit against current Apple documentation.
- Request only read permissions needed for enabled features.
- Explain permission rationale before prompting.
- Handle revoked/restricted permissions.
- Use anchored/incremental queries where appropriate and persist anchors safely.
- Preserve UUID, source/revision metadata, dates, and units.
- Handle deletions/updates where supported.
- An empty query does not prove permission was denied; HealthKit limits what apps can learn about read authorization.
- Confirm which metrics each companion app actually writes.

Potential categories include body mass/composition, dietary intake, blood glucose, heart rate, resting heart rate, HRV, respiratory rate, sleep, steps, workouts, and active energy. Verify each type individually.

## Oura
Candidate direct OAuth integration, subject to current API access and terms. Verify API version/endpoints, developer registration, production access, minimum scopes, historical windows, rate limits, token refresh/revocation, and metric availability. Preserve original vendor names/provenance and label scores as vendor scores.

## Cronometer
Initial approach: user-initiated CSV import. Obtain representative current exports and document formats, columns, delimiters, date/locale behavior, and units. Handle unknown columns, partial days, edits, repeated exports, and timezone differences. Preview date range/counts. Never assume unlogged meals mean zero. Use synthetic fixtures. Do not claim a public API exists unless verified officially.

## Lumen
Start with manual entry or documented export if available. Verify official API/HealthKit paths. Record value, unit/scale, timestamp, protocol/context, and source. Preserve proprietary labels; do not convert a vendor score into a clinical measurement.

## Hume
Verify exact device/app model and metrics written to HealthKit or exposed through an official API/export. Do not assume all body-composition/recovery values are accessible. Retain vendor provenance and measurement method.

## Dexcom Stelo
Verify supported official pathways and current companion-app behavior. Determine whether desired glucose samples are written to HealthKit, and confirm timestamps, cadence, units, gaps, and history. No undocumented endpoints or account scraping.

## Manual entry
Capture metric/value/unit, measurement time, optional interval, method/context, notes, and explicit manual origin. Support edit/delete and updated timestamps.

## Verification checklist
For each source record official documentation URL/review date, auth/scopes, eligibility, verified metrics/units, history, rate limits/pagination, update/deletion semantics, token storage/revocation, user-visible limitations, and automated fixtures.
