# Refuel iOS prototype (0.1.0)

This first implementation slice is a native app, not a web dashboard or a server. It requires Xcode 16 or newer and a device/simulator running iOS or iPadOS 17+. GRDB 7.5.0 is pinned as an exact dependency; Xcode resolves it via Swift Package Manager. There is no backend or account.

## Run

1. Clone the repository and open `Refuel.xcodeproj` in Xcode.
2. Wait for Swift Package Manager to resolve GRDB.
3. Select the shared **Refuel** scheme and an iPhone simulator, then Run.
4. For a physical iPhone, select your Apple developer signing team under Signing & Capabilities; the preliminary bundle ID is `app.therefuel.Refuel`. A provisioning profile supporting HealthKit is required. Use a developer account with that capability enabled.
5. Open Sources → Choose read types to request explicit HealthKit read access. Then use Sync now to import incremental batches on demand. Check the actual source labels against Apple Health on your device.

## Initial implementation

- Today: daily overview with date selection, source-separated nutrient/metabolic/body/recovery/activity cards, and contextual timeline.
- Trends: 7/30/90-day source-filtered charts, measured glucose points, daily summaries, coverage counts, 7/30-day period comparisons, recent readings. Missing days remain missing.
- Journal: manual measurements and notes, meal/workout/medication/symptom/fasting events, editing and confirmed deletion.
- Sources: per-type Apple Health read request, foreground anchored queries, duplicate handling and deletion processing, file preview and import, import history, group deletion, JSON export, erase all.
- Local storage: GRDB migrations and actor-owned SQLite queue, transactionally committed import changes and anchors, iOS file protection, excluded from backups. Export before uninstalling. User-initiated JSON restore is available.
- Branding: the existing Refuel R mark is included as an opaque 1024×1024 app icon.

## CSV exchange format

This is **Refuel's own** format, not a claimed vendor-specific importer. UTF-8, comma separator, header required, ISO 8601 timestamp including UTC offset, metric and exact canonical unit. Optional external ID is stable within the source and metric. Repeated imports skip existing IDs; corrected source values with the same ID are not applied in this prototype. Invalid rows are counted/skipped; malformed quoting rejects the file. A 10 MB limit protects import UI.

```csv
metric,value,unit,timestamp,source,external_id
protein,42,g,2026-01-01T12:30:00Z,Synthetic,meal-1
glucose,100,mg/dL,2026-01-01T12:30:00Z,Synthetic,glucose-1
```

Metric keys/units are listed in Sources and in `Refuel/Domain/Models.swift`. All example readings are synthetic. No personal health data belongs in Git.

## Tests

Run `bash scripts/test-ios.sh` on macOS with Xcode and at least one installed iPhone simulator. The shared scheme contains domain, CSV and persistence unit tests. No health records or credentials are necessary for tests. A real device is necessary to validate vendor sharing and HealthKit permission behavior.

## Known limitations / next milestones

- Xcode compilation/simulator tests are required before release. The initial Linux workspace cannot run the Apple SDK.
- HealthKit supports selected read-only quantity samples and sleep stages, but vendor write support is not verified on a real device. No direct Oura, Hume, Stelo, Cronometer or Lumen API claims. Cronometer daily CSV is supported for documented layouts with recognized columns. See [integration spec](spec/integrations.md).
- HealthKit sync is foreground and bounded; repeat Sync now to continue long histories. No background delivery or automatic refresh. Disconnect stops app reads, not system permissions. Existing cached records remain until deleted. Revocations are not detectable from empty reads.
- The app loads a 90-day window ending on the selected day; the database/export retains all imported history. Imported file edits, multi-source normalization/prioritization, individual source deletion, richer event overlays and experiments remain follow-up work.
- Display units are user-selectable for body mass and water; canonical storage/export units remain kg, mg/dL, g, mL, etc. Sleep intervals group by ending date; totals are per source and can have incomplete/overlapping samples. No clinical thresholds, fasting targets, dietary goals or medication recommendations.
- JSON exports are user-directed and include record provenance, not tokens; restore is insert-only and limited to v1 archives. File protection does not protect data after it is exported. Storage is excluded from backups, allowing data loss on uninstall or device loss.
- No TestFlight signing, distribution or on-device verification yet.

## Technical references

- [Apple: HealthKit authorization](https://developer.apple.com/documentation/healthkit/hkhealthstore/requestauthorization(toshare:read:))
- [Apple: HKAnchoredObjectQuery](https://developer.apple.com/documentation/healthkit/hkanchoredobjectquery)
- [Apple: HealthKit glucose samples](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/bloodglucose)
- [Apple: HRV SDNN](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/heartratevariabilitysdnn)
- [GRDB 7.5.0 release](https://github.com/groue/GRDB.swift/releases/tag/v7.5.0)

## Bootstrap decisions to review

- Deployment target iOS/iPadOS 17 and Swift 5 language mode with Xcode 16+ were chosen to support modern native components and GRDB 7.5.0.
- Bundle identity is provisional until the developer account is configured.
- No backup by default; explicit export is available with an explicit insert-only restore flow.
- HealthKit import is opt-in, per metric, and manual-first. Vendor names are source candidates, not diagnostic or interoperability claims.

### Refuel JSON restore

In Sources → Privacy & data, restore a JSON archive exported by Refuel v1. Preview the measurement and journal-entry counts before importing. The archive is validated before any write; invalid or unsupported archives are rejected. The transaction inserts missing IDs only (existing local edits win), makes repeated restores idempotent, and preserves original source and measurement times. Apple Health anchors, device permissions and app preferences are intentionally not included. Restore accepts files up to 100 MB; retain the original export if a large archive cannot be restored. There is no cloud sync or automatic backup.

### Cronometer Daily Nutrition CSV

Cronometer's documented web Account Data → Export Data feature supports Daily Nutrition totals. Disable **Include diary group rows**; Refuel rejects duplicate calendar dates instead of guessing whether rows are totals or meal subgroups. See [Cronometer Account Settings](https://support.cronometer.com/hc/en-us/articles/360018760151-Account-Settings).

Choose **Import Cronometer daily nutrition** in Sources. The adapter accepts a UTF-8 CSV with Date/Day (YYYY-MM-DD) and recognized, unit-labelled energy (kcal/kJ), protein, total carbohydrate, fat and fiber columns. Ambiguous duplicate columns are rejected; unknown columns and blanks are not inferred. Net carbohydrate and food-water mass are not treated as total carbohydrate or beverage intake. Supported data stays separate from Apple Health to avoid summing copies; imported values are recorded daily totals, not individual meals or proof that a day was fully logged. Repeated exports update changed totals for the same date and metric without duplicating them; absent cells leave previous observations unchanged. Day keys preserve calendar dates across timezones. This adapter is based on documented daily export behavior and synthetic headers, not yet verified against an actual user's export; if the headers differ, the app rejects unsupported layouts without guessing.

### Display units

Sources → Display preferences switches body mass and lean mass between kilograms and pounds, and water between milliliters and US fluid ounces. The default follows the device's region, and the preference stays on-device. All charts, dashboard values and manual readings share the selected presentation; file exchange and persistence always retain canonical units. Glucose remains mg/dL and nutrients remain g/kcal. Editing a note without changing the presented reading preserves the exact stored value.

### Weekly body review and glucose context

Today shows two adjacent seven-day windows for weight, body-fat estimate and lean-mass estimate, separately per source, using the mean of each day's latest measurement. Both columns disclose recorded-day coverage; no observations means no value. Values are descriptive, not a health score, a target-date prediction, or proof of body tissue changes.

In Trends, choose Glucose and enable **Show journal context**. Dashed chart markers show actual logged event starts (up to the 30 most recent in the visible range), and the separate list includes overlapping events. Individual readings are never interpolated. The app does not infer fed/fasted states or assign causality to meals or exercise from glucose patterns.

### Source inventory

Sources → Available data reports all stored source/metric combinations, record count, most recent measurement or date-only total, and original import/entry time. This is independent of the selected dashboard day. A recent import of old readings is not a recent reading. A restored archive preserves original times. Apple Health's last completed read batch (if any) is distinguished from its most recent measurement; neither proves current permission, device connectivity or completeness.

### Daily timeline

Today includes journal event starts and actual measurement groups by local hour, with separate source-specific metric summaries and sample counts. Expand each hour for recorded intervals and select a metric domain (journal context remains visible). Ongoing intervals begun earlier are labelled separately. Date-only nutrition totals are listed above the hours with no invented measurement time. The timeline is descriptive, not a fasting detector or interpretation of the glucose response to a meal.

### Nutrition review

Today prioritizes protein and fiber, then energy, carbohydrate, fat and water. Select one source and granularity (timed entries or date-only totals); Refuel never sums potentially duplicated data across them. The table shows the selected date's recorded sum, the average of available daily totals over seven calendar days, and the number of days with data per metric. The chart preserves gaps and explicit recorded zeros. These are records of intake, not evidence of adequacy, prescribed goals, deficits, or prompts to restrict intake.

### Custom research comparison

Trends → Compare custom periods opens an exploratory comparison for one metric, one source, and one granularity. Choose 3/7/14/30-day windows ending on different dates; non-overlap and full containment in the loaded 90-day lookback are validated. An adjacent-window shortcut resets both dates. The view shows each range's recorded-day mean, coverage, samples and journal context (including overlapping intervals). This is exploratory and not a saved experiment protocol, predictive model, medication comparison tool or causal analysis.

### Dashboard navigation and accessibility

Use previous/next day, the date picker or Today to move the dashboard. The header shows recorded metrics, source and journal counts, not a score. Quick entry controls remain separate; entries default to the actual current time, and the editor allows an earlier date. The app uses adaptive brand colors, larger day-navigation targets, and stacked measurement and nutrition layouts at accessibility text sizes. The app icon remains the supplied Refuel mark. Physical-device visual and VoiceOver acceptance remain to be performed.

### Release verification

Run `bash scripts/archive-ios.sh` on a Mac with Xcode for a credential-free, unsigned device Release archive check. See [Internal beta release](testflight.md) for actual device acceptance and owner-controlled signing, validation and internal TestFlight upload. No deployment, signing, or invitation is automated by this change.


### First Apple Health sync and troubleshooting

Recent sync imports from a fixed date 89 days before the initial sync day, then continues reading changes using separate checkpoints. Each pass reads up to two batches of 500 records per selected type. The Sources and Today tabs show the current type and count; committed records appear as each type finishes. Sources remains scrollable, although write actions stay disabled during the operation.

Use **Sync recent data** to continue a partial pass or check for new samples. Use **Continue full history** to import older records; this retains any previous unfiltered checkpoints and deduplicates against recent records. No existing samples are erased by the change. HealthKit query callbacks have a 30-second timeout per batch. If a type fails, later types are still attempted; capture any error domain/code shown in Last operation when reporting a bug. Do not include health measurements or personal identifying information in issue reports.

Force-closing the app preserves successfully committed batches. Existing data is not uploaded. Current implementation is foreground/manual sync, not scheduled background sync.

### HealthKit authorization error 5

HealthKit error `com.apple.healthkit:5` means the authorization request has not been determined. Refuel now waits until its measurement-selection sheet dismisses before asking HealthKit for permission. Each explicit sync checks whether Apple requires a new request and only then presents it. This does not reveal whether read access was granted. If the error persists, open Apple Health's profile and locate Refuel under Apps and Services. Check the selected read types, return to Refuel and retry with a single type (e.g., Weight) before expanding selection. Avoid deleting the app or any health records. Sources shows the app version/build and retains the most recent operation message while the app is running. Report the error domain and code, not health data.

### Apple Health first-launch setup

After the local database opens on a new installation, Refuel offers Apple Health setup if HealthKit is available. Select all supported read types by default, review or customize the selection, and tap Continue to open Apple's system permission form after the Refuel sheet has dismissed. On Apple's form, enable the read types you want and choose Allow All Data if offered and you want historical insights. Apple controls the grant and historical data range; Refuel never assumes that selecting all in its own sheet means permission was granted. Users may select fewer types or choose Not now, then open Sources to connect later. Existing installations that have already requested access are not forced through onboarding again. Recent sync runs after the permission request, and full history remains a separate resumable action.

The Continue action invokes Apple's native HealthKit permission request, which can display the data-type page and then the historical-data page. iOS only shows these screens when it determines a request is necessary. An already configured grant cannot be forcibly reset or re-presented by Refuel. Sources includes an **Open Refuel Settings** shortcut using the public UIApplication app-settings URL; it opens the app's Settings page, not a guaranteed deep link into Apple Health's private permission page. To review the exact Health grant and history range, navigate in Apple Health to profile → Apps and Services → Refuel. No private settings URL schemes are used.

### Automatic foreground sync and diagnostics

Refuel attempts a bounded recent HealthKit sync when it becomes active after the local database is ready, if the user has connected HealthKit and automatic sync is enabled. It checks authorization-request status without triggering an unexpected permission prompt; manual sync remains available at any time the app is not already working. Automatic attempts are throttled to once per minute per running app session; no scheduled background delivery is enabled in this version. Sources displays the last sync attempt separately from a completed read batch, and lists selected types that have no stored samples without inferring permission. Diagnostic summaries (stage, counts, metric names and error domain/code only) stay in the protected on-device database, retain the last 50 sync attempts, and are cleared when Apple Health copies are deleted. No raw health values or full error payloads are logged. Use Sources to turn foreground sync off or manually retry. The shared operation lock still prevents conflicting write/delete actions during sync; scrolling remains available.
