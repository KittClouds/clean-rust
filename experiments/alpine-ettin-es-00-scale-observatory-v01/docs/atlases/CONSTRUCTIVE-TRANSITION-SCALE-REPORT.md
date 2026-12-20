# ES-00I Constructive transition scale report

> Campaign `alpine-ettin-es-00-scale-observatory-v01` · authority **proposed** · qualification **HOLD** · review: AI-only, single agent; nothing here is human-adjudicated or independently reviewed. Timing is provisional (shared desktop host). Tables below the narrative are generated from raw data by `runs/es00_report.py`.

**Design.** The AE-04R REC01 constructive engine (`ae04r/constructive.py`: repeatable actions, state transitions, state-dependent reward,
shared hard budget). Literal W1/W2 were reproduced in AE-04R Reconciliation 01 and re-admitted in ES-00A (parity P-receipts). The model is unchanged.
One-axis sweeps vary components m (1..8), prerequisite depth d (1..32), actions per component k (1..16) and budget B (1..32). No DEFINE_MACRO,
DEFINE_PROBE or other new operators.

**Growth.** DP time is ≤ 0.12 s at every point and no ladder stopped. The memo state count grows exponentially in m (local α rising from 1.3 to
3.9, ~3^m) and linearly in B. It saturates in d (231 states for d ≥ 16, because the budget cannot reach deeper) and in k (110 states for
k ≥ 4, because extra actions merge). The nominal unmerged tree (e.g. 3.4e34 at B = 32) bears no relation to the measured work: merging carries
the engine.

**Exactness.** Independent policy enumeration confirms the DP only at m = 1 (33,673 policies, 3.5 s) and at B ≤ 2. The m = 2 enumeration timed
out at 120 s in attempt 2, and is recorded as an enumeration boundary, not a DP failure. Beyond those points, exactness rests on the DP's
construction alone.

**Value.** Adaptive gain over the best open-loop plan is small (≤ 0.21). Greedy regret is large and grows with budget (up to 1.5 at B ≥ 16).
Constructive transitions do impose measurable planning pressure beyond observation-only models: greedy fails where it did not in E. Within the
tested ranges, however, the exact DP stays cheap.

---

## Constructive transition engine

| axis | m | d | k | B | nominal_states | memo_states | dp_s | nominal_unmerged_tree | adaptive_gain_f | greedy_regret_f | dp_equals_enumeration | enumeration_policies | enumeration_s | cell_peak_commit_mib |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| components | 1 | 2 | 2 | 4 | 3 | 13 | 3.32e-04 | 256 | 0.000 | 0.062 | yes | 33673 | 3.494 | 12.348 |
| components | 2 | 2 | 2 | 4 | 9 | 33 | 8.68e-04 | 4096 | 0.000 | 0.297 | — | — | — | 11.789 |
| components | 3 | 2 | 2 | 4 | 27 | 81 | 0.004 | 20736 | 0.000 | 0.115 | — | — | — | 12.242 |
| components | 4 | 2 | 2 | 4 | 81 | 189 | 0.009 | 65536 | 0.000 | 0.062 | — | — | — | 12.352 |
| components | 5 | 2 | 2 | 4 | 243 | 405 | 0.016 | 160000 | 0.000 | 0.050 | — | — | — | 12.797 |
| components | 6 | 2 | 2 | 4 | 729 | 793 | 0.032 | 331776 | 0.000 | 0.042 | — | — | — | 12.562 |
| components | 8 | 2 | 2 | 4 | 6561 | 2421 | 0.117 | 1048576 | 0.000 | 0.031 | — | — | — | 12.898 |
| depth | 2 | 1 | 2 | 6 | 4 | 24 | 8.39e-04 | 262144 | 0.000 | 0.000 | — | — | — | 11.758 |
| depth | 2 | 2 | 2 | 6 | 9 | 51 | 0.001 | 262144 | 0.000 | 0.098 | — | — | — | 11.590 |
| depth | 2 | 4 | 2 | 6 | 25 | 115 | 0.003 | 262144 | 0.141 | 0.391 | — | — | — | 11.734 |
| depth | 2 | 8 | 2 | 6 | 81 | 211 | 0.007 | 262144 | 0.000 | 0.453 | — | — | — | 12.402 |
| depth | 2 | 16 | 2 | 6 | 289 | 231 | 0.005 | 262144 | 0.000 | 0.000 | — | — | — | 12.238 |
| depth | 2 | 32 | 2 | 6 | 1089 | 231 | 0.005 | 262144 | 0.000 | 0.000 | — | — | — | 12.484 |
| actions | 2 | 4 | 1 | 5 | 25 | 21 | 2.88e-04 | 1024 | 0.000 | 0.000 | — | — | — | 11.477 |
| actions | 2 | 4 | 2 | 5 | 25 | 90 | 0.002 | 32768 | 0.141 | 0.266 | — | — | — | 11.605 |
| actions | 2 | 4 | 4 | 5 | 25 | 110 | 0.006 | 1048576 | 0.000 | 0.149 | — | — | — | 11.723 |
| actions | 2 | 4 | 8 | 5 | 25 | 110 | 0.011 | 33554432 | 0.000 | 0.149 | — | — | — | 11.523 |
| actions | 2 | 4 | 16 | 5 | 25 | 110 | 0.021 | 1073741824 | 0.000 | 0.149 | — | — | — | 11.520 |
| budget | 3 | 3 | 2 | 1 | 64 | 8 | 1.33e-04 | 12 | 0.000 | 0.000 | yes | 7 | 1.38e-04 | 11.613 |
| budget | 3 | 3 | 2 | 2 | 64 | 30 | 6.16e-04 | 144 | 0.000 | 0.000 | yes | 169 | 0.005 | 11.535 |
| budget | 3 | 3 | 2 | 4 | 64 | 129 | 0.004 | 20736 | 0.208 | 0.333 | — | — | — | 12.684 |
| budget | 3 | 3 | 2 | 8 | 64 | 384 | 0.018 | 429981696 | 0.104 | 1.279 | — | — | — | 12.574 |
| budget | 3 | 3 | 2 | 16 | 64 | 896 | 0.044 | 184884258895036416 | 0.000 | 1.500 | — | — | — | 12.391 |
| budget | 3 | 3 | 2 | 32 | 64 | 1920 | 0.109 | 34182189187166852111368841966125056 | 0.000 | 1.500 | — | — | — | 12.645 |

## Ladder stops

| ladder | last_ok | first_stop | outcome | not_executed |
|---|---|---|---|---|
| I:components | 8 | — | complete | — |
| I:depth | 32 | — | complete | — |
| I:actions | 16 | — | complete | — |
| I:budget | 32 | — | complete | — |
