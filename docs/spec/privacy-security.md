# Privacy and Security

## Default posture
Health data is highly sensitive. The MVP is local-first and private by default. Do not upload health records to a Refuel backend; no backend is required for core product functionality.

## Minimize collection
Request only HealthKit types/vendor scopes needed for enabled features. Explain permission rationale. Do not collect contacts, location, advertising identifiers, or unrelated data. Avoid third-party analytics and advertising SDKs. Keep diagnostics free of health values and notes.

## Local storage
Use iOS data protection for database/files and Keychain for OAuth credentials. Never store secrets in preferences, source, project config, prompts, or logs. Consider stronger database encryption only after documenting threat model, key lifecycle, recovery, and performance. Clean temporary import/export files appropriately.

## Logging
Never log raw health observations, user notes, OAuth tokens, authorization headers, full health payloads, export contents, or database contents. Use sanitized diagnostics with safe source identifiers, error categories, and counts.

## Export and sharing
Export is user initiated. Explain exported files may no longer have app-level protection. Do not upload/share automatically. Document portable formats. Exclude credentials and unnecessary device metadata.

## Future external processing
Any AI/external processor is off by default. Show exactly what date range/categories leave the device, minimize fields, identify recipient and retention policy, require explicit confirmation, and offer a no-upload alternative.

## Threat model
Consider lost/stolen device, unlocked-device access, compromised vendor account, stolen OAuth token, accidental export/share, backups, malicious import files, dependency compromise, and future backend/sync compromise.

## Repository hygiene
Never commit real health records/exports, real SQLite databases, identifiable screenshots, OAuth tokens/API keys/credentials, or personal notes/medical documents. Use synthetic fixtures only. Ignore local databases, exports, secrets, and build artifacts; enable secret scanning where available.

## User controls
Users should inspect sources/permissions, disconnect sources, delete imported data by source, correct/delete manual entries, export data, understand local storage, and confirm future external processing.

## Future backend gate
Cloud sync/accounts/remote analytics/AI requires a separate ADR covering data flow/residency, encryption, key management/recovery, authz, deletion/retention, backups/incident response, subprocessors, threat model, and consent.
