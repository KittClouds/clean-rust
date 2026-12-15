# Acquired developmental state (AE-03D)
Covers the commissioned ACQUIRED-DEVELOPMENTAL-STATE-ATLAS, DEVELOPMENTAL-TWIN-REPORT and PRESERVATION-ADAPTATION-FRONTIER.
Evidence: `manifests/d_developmental_summary.json`, `d_stress_summary.json`, `d_baseline_summary.json`; per-step trajectories in the raw bank.

Setting: one function (n=3, K=3) observed as a 40-step stream, noise 0.1. A **capture id** names one physical measurement: a replay repeats it; an independent corroboration does not.

## Specimens
M0 point overwrite (execution state only) · M1 version space · M2 Bayes, static, capture dedup · M3 Bayes, static · M4 change-point filter (hazard 0.025; none / capture / content dedup) · M4b two-strike hand rule · M5 learned controller (1,346 parameters) · M6 shared-weight edge GRU (2,329) · INFORMED_REFERENCE (told the true change time).

## What each piece of developmental information buys (fixed schedule)
| Specimen | clean accuracy | kept after 1 corrupted obs | kept after 6 replays of it | median steps to adapt |
|---|---|---|---|---|
| M0 point only | 0.79 | 0.14 | 0.14 | 2 |
| M1 version space | 0.73 | 0.12 | 0.10 | 2 |
| M3 Bayes static | 1.00 | 1.00 | 0.33 | never (21) |
| M2 + capture dedup | 1.00 | 1.00 | 1.00 | never (21) |
| M4 change-point | 0.99 | 0.62 | 0.14 | 3 |
| M4 + capture dedup | 0.99 | 0.62 | 0.60 | 3 |

- Evidence counts protect competence. Execution state alone does not.
- Capture identity is what protects against replayed corruption.
- A change model is what permits adaptation; a static learner never recovers.

## The first learned result was a shortcut
M5 and M6 first appeared to match the informed reference. Training and test streams always had the corruption at step 10 and the change at step 20, and both models could count steps. On a late schedule the frozen M5 (seed 31) kept 0.37 after replayed corruption (was 0.999) and 0.21 after a burst (was 0.95). **Those v1 numbers are not evidence of acquired trust.**

## Successor: random event times (one permitted refit), fresh seeds
| Specimen | kept after 1 corrupted obs (4 schedules) | adapt | kept after 3-obs burst |
|---|---|---|---|
| M4 fixed hazard | 0.58–0.63 | 3 | 0.15–0.17 |
| M4b two-strike rule | 0.97–0.99 | 4 | 0.47–0.52 |
| M5 learned controller | 0.97–1.00 | 4 | 0.36–0.48 |
| M6 edge GRU | 0.93–0.99 | 5 | 0.37–0.55 |

M5 meets the precommitted preservation–adaptation bar (retention ≥ 0.95, latency ≤ 4). So does the two-strike rule, which has one dev-chosen threshold and no training. The rule was added after the successor results were seen, so it is a post-hoc comparator. **What mattered was waiting for a second surprise, not learning.**

A burst of three consistent, independent observations from another function is, to any learner without provenance beyond capture id, evidence of change. Low burst retention is not by itself an error.

## Preservation–adaptation frontier (change-point filter, capture dedup)
| hazard | kept after 1 corrupted | kept after burst | steps to adapt |
|---|---|---|---|
| 0 | 1.00 | 0.98 | never |
| 0.001 | 0.93 | 0.27 | 3 |
| 0.005 | 0.79 | 0.19 | 3 |
| 0.025 | 0.62 | 0.18 | 3 |
| 0.1 | 0.42 | 0.13 | 2 |

No fixed hazard in this grid meets both bounds. A constant forgetting rate is the wrong shape; forgetting conditional on repeated surprise is better.

## Developmental twins
Same present answer, three pasts (one observation · ten independent · one replayed ten times), same contradicting observation.
- M0 and M1 behave identically across pasts: they cannot represent the difference.
- The filters differ by design: capture-deduplicated filters treat ten replays like one observation, ten independent like ten.
- Content-based dedup treats ten genuine corroborations as one. **Replay and corroboration are indistinguishable from content; provenance is required.**
- No learned specimen agrees with either reference filter on ≥ 95 % of twins (max 0.29). The two references also disagree with each other (0.198): "should behaviour differ" has no answer without a stated model of change.

## Can trust arise from experience?
Two sources with unknown error rates (0.02 and 0.35). A joint posterior over function and both rates:

| observations | bad source ranked correctly | accuracy: joint / assume equal / informed |
|---|---|---|
| 4 | 0.92 [0.90, 0.94] | 0.77 / 0.74 / 0.79 |
| 8 | 0.99 | 0.97 / 0.96 / 0.98 |
| 16 | 1.00 | 1.00 / 0.99 / 1.00 |

Yes: reliability is inferred from agreement alone, with a small accuracy benefit that disappears once evidence is plentiful. This is the exact model; no learned component was needed.

## Not admitted
Guarded nonlinear host, CTM and Recurloop candidates: no deficit localized to host nonlinearity.
