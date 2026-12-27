# Temporal reader a004 | When can FORAGE detect a lie?

Proposed synthetic evidence. Qualification HOLD. No tile modification or live patch.

## Result

Across ten policies, the independent Python replay checked 633,600 trial rows. Every policy preserved all 34,555 initially correct (source offset, byte) answers among its 63,360 trials. The verifier also checks that a correct byte never becomes incorrect even when its source offset was wrong. The a003 control already had zero collateral damage. The main gain is detecting unreliable diagnoses. These are repeated counterfactuals, not independent field observations.

| Strategy | Unknown alarms / 9,600 | Stuck alarms / 7,498 | Wrong singleton on stuck | Clean repairs / 5,845 errors |
|---|---:|---:|---:|---:|
| a003 cost-aware | 4,545 | 0 | 5,023 | 5,205 |
| Adaptive repeat | 4,545 | 0 | 5,023 | 5,205 |
| Two distinct | 6,596 | 6,948 | 295 | 5,205 |
| Three distinct with one-error check | 7,148 | 7,109 | 0 | 5,203 |
| Full distinct, same first key | 8,960 | 7,471 | 18 | 5,205 |
| Full distinct with one-error check | 8,960 | 7,471 | 0 | 5,205 |

No clean alarms in 13,440 cases per policy. Stuck counts use cases with an actual changed reading. The compared arms here start on the same splitting key. Other orders can change exposure. A clean control with four possible hits cannot always supply history under a one-hit cap. Top-1 remains restricted.

The adaptive repeat detects all 7,498 transient lies that actually change an observation, with zero wrong singleton diagnoses on them. It takes a third read only on disagreement. It saves one third of clean reads relative to fixed triplication. It accepts a persistent lie repeatedly. Full distinct with the one-error check leaves the 27 undetected stuck cases ambiguous. Contradictions stop repair, so this policy makes zero repairs on the 7,498 stuck exposures. It is useful for containment, not recovery during deception.

## What can be observed?

The 192 original and 48 challenge streams are the frozen a002/a003 data, with 8 questions per stream. All profiles share the public event log. No new holdout. A003 already used these fixtures. The two optimization rounds were designed after observing earlier results. Results are exploratory.

Seven known behaviors are healthy Top-4, content-only, Walsh collisions, shuffled anchors, reversed recency, missing even-key coverage and Top-1. The first answer is a byte and offset, possibly absent. Further probes can obtain only values including absence on the other 15 keys. An impossible initial answer or an empty exact version space raises a contradiction. Repetition can also raise a conflict. An alarm says that observations conflict with the known model or with each other. It does not identify the cause. An uncontradicted singleton is a provisional explanation, never proof of device identity.

Five held-out mechanisms each generate 1,920 trials. Mixed uses shuffled anchors only on odd keys. Rare changes one key's byte. Crossed reads the next key. Constant reports 99. Odd loss hides odd keys. The full audit detects 1,280 mixed cases and all 7,680 others. For the remaining 640 mixed cases a known profile exactly explains all permitted observations. Of 8,960 detectable cases, 4,179 were rejected before any additional read. The full one-error policy detects 7,168/7,680 original and 1,792/1,920 challenge cases. It doesn't label any detectable unknown as a singleton. Three reads still leave 127 misleading singletons on detectable unknowns.

The transient adversary changes the first observation to a surviving rival's value when possible. The stuck adversary keeps doing this on the first key. Coherent mimicry instead chooses a single rival consistent with the initial witness and supplies all its values. Under full one-error checking, 0/7,498 changed mimic trials raise an alarm and 4,977 yield misleading singletons. See alias.json for a healthy device imitating reversed recency on every allowed key. The initial answer matches and all 15 follow-ups match the rival. No selector restricted to this interface can distinguish these two worlds with certainty. Require independent provenance for identity-sensitive action.

## Engineering choices

The Odin harness builds the frozen public model grid once per stream with Bolmo, CHRONO-DELTA and ATTENTION-LAW. The simulator draws synthetic sensor replies from a separate table derived from those predictions. Observations are deterministic simulations, not live hardware. Selection sees the public profiles and ticket. It cannot see the true profile or future replies. The a003 FORAGE-LAW V02 hard-posterior picker is checked against the compact partition selector on clean cases. The same selection logic operates under attack. CREDIT-LAW proposals are precomputed per question and profile. All enhanced arms permit a changed answer only if an independent visible-stream lookup agrees with the proposal and rejects the original. This Boolean veto is checked against direct replay. It never supplies a replacement answer or confirms identity. Ground truth is read offline. Noisy FORAGE sessions and simultaneous corruption of the monitor were outside this experiment.

Arm order in the CSV is a003, guarded, repeat, adaptive, full, ordered, matched, two, safe_full, safe_three. The first two use at most one probe. The latter adds the monitor. Full uses every permitted key in numeric order after initial admission. Ordered uses lowest tariff first, breaking ties by distinct output count, and stops at contradiction. Matched starts on the FORAGE key and selects a second separating key for the original hypotheses where possible, then uses tariff order. Two limits that sequence to two. Safe variants keep a bit mask of profiles with at most one disagreement on distinct follow-ups. Each step intersects this mask with the agreeing profiles and adds the previous zero-error mask. If exact consistency is lost, raise an alarm and withhold the diagnosis. Otherwise, require uniqueness in the larger mask. This prevents a false singleton for a known profile with a trusted initial witness and at most one changed key. It supplies no such guarantee for coordinated lies.

## Cost and routing

Use adaptive repetition for isolated flicker. Use three distinct keys for a cheap diagnostic screen. Escalate to full distinct checking when missing novelty is costly. Withhold identity claims if coordinated mimicry is possible. Clean full coverage costs 201,600 calls against 40,320 for three distinct. On unknowns the matched one-error audit used 30,462 calls and 81,687 synthetic tariff units versus 81,315 and 304,388 for numeric exhaustive scanning at equal detection. Ordered alone used 30,480 calls and 81,094 units. The cheaper three-key check consumed 12,376 calls and 14,474 units. Per-key prices 1, 2, 4 and 8 are synthetic. The price cap is per read. These savings do not establish a runtime speedup. The simulator pays separate preparation and monitor costs. Host load exceeded 15 percent. QUIET_HOST_BLOCKED. Native process peaks and CPU measurements are in receipt.json and usage.json. Initial compiler failure is retained in compile-first.log.

## Evidence and reproduction

Source lives in Orraea-Odin/temporal-reader-a004. Target is C:/orraea-odin-target/temporal-reader-a004. Run ./seal.ps1 to recheck a001 through a003, tile custody and this manifest. For reproduction use a separate target, change the a004 target path in build.ps1 and reference.py, and copy the frozen streams.bin and challenge/streams.bin from a003. Run ./build.ps1 with Odin dev-2026-12, then python -B verify.py and python -B witness.py. The optional summarize.py also needs the preserved pilot and distinct folders. Assertions must remain enabled. The pilot and distinct stages retain their implementations, native binaries, outputs and aggregate reports. Earlier policy counts match the final build. The first compiler error involved assignment to an immutable parameter. Using a local survivor mask fixed it.

The raw CSVs have no header. Columns are stream, question, key, scenario, profile, arm, initial offset, initial byte, initial mask, first probe, calls, tariff, changed replies, final mask, repeat conflict, delivered offset, delivered byte and shared setup ns. Scenario order is clean, transient, stuck, mimic, mixed, rare, crossed, constant, odd loss. report.json and comparison.csv include overlapping cohorts. Do not sum subtotal rows. The misleading count on unknowns refers to a singleton despite a detectable out-of-bank response vector.

