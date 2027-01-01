# Analytics and Insights

## Purpose
Help users explore longitudinal data and formulate better questions. Present observations, context, coverage, and uncertainty before interpretation.

## Descriptive analytics
Support time-series charts with explicit units/ranges, meaningful daily/weekly/monthly aggregation, user-selected period comparisons, event overlays, distribution summaries where sample size permits, coverage/sample counts, and source-level comparisons without silently combining unlike methods.

## Aggregation
Aggregation is metric-specific. Nutrient totals may be summed only with clear partial-day labeling. Rates/continuous measures need documented sample- or time-weighted summaries. Sleep is interval-aware. HRV, glucose, and body-composition summaries disclose sampling/method limits. Event counts remain counts. Vendor scores are not interchangeable.

Every chart should expose sample count, coverage, unit, source, and aggregation method where relevant.

## Missing data
Keep gaps visible. No silent interpolation/extrapolation. Label partial days. Missing is not zero. Make source transitions and sensor gaps inspectable. Comparisons disclose unequal coverage.

## Associations and experiments
Users may compare selected metrics or annotate experiments. Describe temporal co-occurrence or association only; uncontrolled personal observations cannot establish causality. Show baseline/comparison windows, sample counts, coverage, and recorded context changes. Avoid automatic success labels and causal wording. Explain confounding and selection bias plainly.

## Fasting
Fasting intervals are descriptive events. Show start/end/duration only when supported. Do not frame longer fasting as better, create streak pressure, encourage extending a fast, or use fasting duration as a proxy for health.

## Weight and body composition
Show trends with source and method. Do not praise rapid weight loss, predict target dates, or imply lower is always better. Do not interpret short-term fluctuations as fat change.

## Glucose
Present measured series, source, units, timestamps, context, and sensor gaps. Avoid unsupported diagnoses, clinical thresholds, or treatment instructions. Do not optimize glucose/ketones in isolation from nutrition, activity, sleep, and wellbeing.

## Future AI
AI is out of scope for core MVP and optional/user-initiated if added later. No remote processing by default. Preview exact date range/categories/records, minimize data, require confirmation, label generated content and uncertainty, and provide source inspection. No diagnosis, prescription, medication changes, or claims that generated summaries are measured facts.

## Safety language
Avoid shame, “bad day,” “longer is better,” encouragement to under-eat/dehydrate, medication titration, overconfident causal claims, and opaque composite scores. Prefer neutral terms: recorded, observed, associated in this period, coverage incomplete, or discuss with a qualified clinician.

## Validation
Test time zones/DST, partial logging, missing/irregular samples, unit conversions, duplicates, different source methods, formula version changes, small sample sizes, and unequal coverage.
