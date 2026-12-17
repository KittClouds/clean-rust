# GR05 AD-DF-04: closeout (exposed development evidence)

Status: CLOSED. Exposed development evidence only. Local only. Nothing pushed, merged, tagged or promoted. No Environment C access. No freeze, no fresh seed.
Owner concurrence: 2026-12-16, on `0b373b9b` and `c880ef2c`.

Return notes: `GR05-AD-DF-04-TWO-PROBE-RETURN.md` (natural rate, Family W preflight); `GR05-AD-DF-04-FAMILY-W-ARMS-RETURN.md` (A-E, R0-R4, quota, router).

## Caveats, verbatim in substance

- **Family W is a constructed curriculum.** Its results are kept strictly separate from the natural AC chasm rate of about 0.13% (8 of 6,000 barrier targets, 95% interval 0.06%-0.26%). They are never combined, and neither figure is a prevalence for the other.
- **`T_test` optimality below size 11 is unverified.** Only that no form of size 8 or less was found. Sizes 9 and 10 are open, so 11 is not called optimal.
- **Unsupported or null:**
  - `M8` (rare quota): the hybrid helps only at 2% prevalence with a 4-slot budget, and hurts at 15% (-1.91 nodes [-2.90, -0.94]). Not supported as a general policy.
  - `R3` and `R4` (folded mirror and reread): retired. Under the kill rule, folded R3 falls 2.13 nodes behind exact-key R2 with three witnesses (interval [1.37, 2.96]) and misses real witnesses. Rereading (R4) cannot recover them and scores the same as R3.
  - `L* + M*` alternate-route recovery: not observed. Every contaminated history that recovered did so through a copy of `P*` already in the background.

## Post hoc checks run after the sweeps

- **Arm B, background `P*`:** barring a background copy of `P*` or its dual drops the recovery to 0 in all three histories where it had appeared (`receipts4/family-w-posthoc-exposed-a001.json`). Result: recovery was the background `P*`, not an independent route.
- **`D = x|y` trace, 15%, budget 4** (`receipts4/family-w-quota-trace-15pct-exposed-a001.json`, ten histories). The hybrid keeps the top three laws by firings and gives the fourth slot to the highest nodes saved per firing. A narrow `D = x|y` special case saves 9 nodes per firing and fires only 5-7 times, so it wins the slot over a `D*dual` (8.8 nodes per firing, 15-17 firings) that covers more targets. Across ten histories the `D*` laws kept fall from 19 under frequency to 16 under the hybrid, and the hybrid keeps 2 special cases against 1. This is a mechanism, not a tuned fix: the slot rewards per-firing savings, not coverage.

## Carried forward as verified engineering gains

These were verified during AD-DF-04 and are kept as baselines.

1. **`F2` renaming-class canonicalization** on entry and exit of the rewriter. This fixed the earlier wrong-result cause and is the canonical boundary for all AD-DF-04 matching (commits `0122f06d` and `99987efb`).
2. **Subprocess-per-`V` memory isolation**, so each task runs in its own process and memory cannot accumulate across runs.
3. **Per-history effect-based parent gating.** Parents are defined by what they do, wherever they were learned, not by the stage that taught them. Strata are fixed before scoring: clean, background-`P*`, background-`L*`.
4. **Exact-key `R2` replay** as the baseline for any future replay design, over the folded `R3` and `R4`.

## Carried-forward design rules for the next substrate

- Define a parent by effect. Report clean and contaminated strata separately.
- Score descendants by lineage and nodes saved on the target, not by syntactic match.
- Do not rank a reserved slot by per-firing savings alone. Coverage must enter the score.
- A rare family and the natural rate are separate claims and are never pooled.

## Stopped

GRIMOIRE's next substrate, beyond flat four-valued propositional trees, is for the owner to design. No successor experiment is authorised by this record.
