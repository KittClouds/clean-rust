# GR-04R2 knowledge economics, rung III: contextual recruitment

Status: development. AI-only work on one machine (16 cores), not independently reviewed. Proposed evidence.
Rung II is accepted as characterised; nothing in it was changed.

## Result

Keeping everything that was acquired and choosing what to bring to each task works better than any one
library, mainly on composed and first-environment tasks. Most of the composed gain comes from **keeping
more**, not from choosing well: the plain union of all definitions gets almost the same figure there.

Policy `R1`: nothing on tasks with a size bound below 7; otherwise try the first environment's 4 definitions,
then the compact measured-effect body, then everything retained, stopping at the first that answers. Policy
`R2` is the same using only bodies that needed no scoring tasks.

Fresh tasks, five acquisition histories, time as a fraction of no library (paired geometric mean, lower is
better; correct answers per 192):

| Set | no library | `AB.preq` | `AB.util` | `AB.archive` (union) | `R1` | `R2` |
|---|---|---|---|---|---|---|
| B (192) | 1; 164.0 | 0.753; 169.8 | 0.618; 167.6 | 0.688; 166.6 | **0.574**; 168.4 | 0.679; 169.4 |
| Composed B (192) | 1; 143.0 | 0.483; 153.0 | 0.553; 149.8 | **0.344**; 155.2 | 0.354; 156.6 | 0.442; 154.4 |
| A compositions (64) | 1; 189.0 | 0.496; 189.6 | 0.474; 189.0 | 0.602; 189.0 | **0.377**; 192.0 | 0.380; 192.0 |
| Familiar A (158) | 1; 179.8 | 0.654; 179.8 | 0.352; 179.8 | 0.387; 179.8 | **0.336**; 179.8 | 0.637; 179.8 |

`R1` against the single bodies, paired (interval over task families and histories):

| Set | against `AB.util` | against `AB.preq` |
|---|---|---|
| B | 0.929 [0.850, 1.008] | 0.763 [0.653, 0.858] |
| Composed B | 0.640 [0.446, 0.876] | 0.732 [0.456, 1.048] |
| A compositions | 0.796 [0.676, 0.907] | 0.761 [0.641, 0.918] |
| Familiar A | 0.955 [0.844, 1.081] | 0.514 [0.276, 0.807] |

On B the gain over `util` is small and its interval reaches 1. Total time against no library for `R1` is 0.458
(B), 0.644 (composed), 0.264 (compositions), 0.053 (familiar).

## 1. Utility estimators and what they cost

| What is predicted | How well | Cost of predicting |
|---|---|---|
| Whether the bounded step answers | exactly (tested) | 749 us, against 759 us for running the step |
| Time of the step | rung II fit: 170 us + 13.2 per call, non-negative; explains 0.79 of variance on new data (0.98 in sample) | needs the call count, so as above |
| Time of the primitive search from what levels 1-4 built | median error a factor 2.6, 90th percentile 12 | under 1 us |
| Complete search outcome, semantic correctness | not predicted | - |

An exact predictor **is** the invocation it was meant to avoid. It is useful offline only.

## 2. Deterministic activation

| Rule, measured on fresh B | Against the rule it replaces |
|---|---|
| Size bound 7 only (`R1` against the same bodies on every task) | 0.851 typical, 1.005 total |
| Same gate on a single body (`util`, `preq`, union) | 0.906, 0.872, 0.856 typical; 0.96-1.02 total |
| Gate on predicted primitive work instead of size | 1.053 [0.987, 1.131]: no better |
| Trigger after primitive level 5 instead of 4 | 1.207 [1.121, 1.319]: slower |

- The size gate improves the **typical** task only. On size 5 and 6 tasks the primitive search costs about what
  a step costs, so an attempt cannot pay; those tasks are a negligible share of total time.
- A declared size bound is not the minimum solution size. The gate works on these generators because the
  bound tracks difficulty, and that is a property of the tasks, not of the mechanism.
- The later trigger keeps the primitive answer for tasks solved at level 5 and adds no new wrong answers, but
  so does `R1` here (0.0 on B), and it gave 168.0 correct against 168.4. It was 1.4 to 1.7 times slower on the
  other three sets. Rejected as a speed mechanism.

**Unnecessary activation.** `R1` tried a body on 44% of B tasks and on 17% every body missed; there the
attempts added 9.0 ms to a mean 258 ms search (ratio 1.25 on those tasks). By B stratum, `R1` against no
library: deep 1.001, shallow 0.933, evidence 0.903, families 0.483, overlap 0.379, computation 0.233.

## 3. Active-library filtering

Definitions that cannot produce a demand-compatible call under any binding can be shown so from
per-predicate signature bounds and dropped before the step.

- It drops about 30% of definitions and **changed no answer** (0 of all tasks and histories on four fresh sets;
  also tested).
- It made recruitment slower, 1.03 to 1.09 times: the dropped definitions add no calls, and computing the
  bounds (106 us per task on B) exceeds the enumeration it saves. Rejected for speed; the contract holds.
- Dropping definitions that never took part in an answer on an ordinary task stream removes few (39-44 of
  43-46 kept; A keeps all 4). No effect in screening. Null.
- No heuristic filtering was adopted.

## 4. Complementarity between bodies

Share of invoked development tasks answered, accumulated bodies:

| Set | `preq` | `util` | both | archive (union) |
|---|---|---|---|---|
| B | 0.43 | 0.56 | 0.40 | 0.64 |
| Composed B (two sets) | 0.37 | 0.26-0.30 | 0.16 | 0.56-0.57 |

The acquisition rules buy different capabilities, most of all on composed tasks. Retaining them all and using
the union there is what removes rung II's composed regression.

Ordering against the union, fresh: 0.938 (B), 0.970 (composed), 0.761 (A compositions), 0.914 (familiar), with
more correct answers (168.4 against 167.4, 156.6 against 155.2, 192 against 189).

**Ordering is a different contract.** The answer is that of the first body that has one, not the union's
minimum over all retained definitions.

## 5. Bounded invocation and fallback

- The primitive search is now resumable (`guided::Staged`). A body that misses costs its own time only;
  levels already searched are not repeated. Against the earlier restart this is a small gain (screening: 1-2%).
- A step is always completed before its answer is read. Nothing is abandoned early, and no step has a budget:
  neither was implemented.
- The fallback is the exact primitive search to the declared bound. No search was incomplete.
- Not tried: library before the primitive levels (it changes answers that primitive search gets for almost
  nothing) and reusing one body's calls in the next (a cascade recomputes them).

## 6. Multiple histories and composed tasks

Per history, `R1` against no library: B 0.55-0.61, composed 0.32-0.38, compositions 0.36-0.39, familiar
0.29-0.40. `R1` is faster than `AB.util` in all five histories on every set, and faster than `AB.preq` in all
five.

Composed B now has 192 tasks (rung II scored every third one). Rung II's regression shows again at this size:
`AB.util` 0.553 against `AB.preq` 0.483.

Own-history bodies only (`B.util` then `B.archive`, size 7): B 0.532, composed 0.311, the best figures on
both; familiar 0.433; compositions 1.057, as expected of bodies that never saw that environment.

**Hindsight gap.** Per task, the best of no library and the six accumulated bodies, chosen after the fact
(optimistic: the same minimum over two identical runs already gives 0.87-0.92):

| Set | best in hindsight | share of the gap from `AB.preq` that `R1` recovers | from `AB.util` |
|---|---|---|---|
| B | 0.406 | 0.44 | 0.18 |
| Composed B | 0.221 | 0.40 | 0.49 |
| A compositions | 0.360 | 0.85 | 0.83 |
| Familiar | 0.249 | 0.69 | 0.13 |

## 7. Correctness and ambiguity

Per 192 tasks, against no library.

| Set, arm | correct | single wrong | new wrong | correct lost | correct gained | preferred to ambiguous | ambiguous to preferred |
|---|---|---|---|---|---|---|---|
| B `R1` | 168.4 | 2.2 | 0.0 | 0.6 | 5.0 | 0.6 | 4.2 |
| B `AB.preq` | 169.8 | 3.8 | 2.0 | 1.2 | 7.0 | 1.2 | 7.8 |
| B `AB.util` | 167.6 | 3.6 | 1.4 | 1.0 | 4.6 | 1.0 | 5.2 |
| Composed `R1` | 156.6 | 3.0 | 1.2 | 0.6 | 14.2 | 3.0 | 13.6 |
| Composed `AB.preq` | 153.0 | 3.6 | 0.6 | 0.4 | 10.4 | 0.8 | 8.4 |
| Composed `AB.util` | 149.8 | 6.4 | 1.2 | 0.4 | 7.2 | 0.8 | 8.0 |

- No identified answer stopped being identified, and no search was incomplete.
- On B `R1` adds no new wrong unique answer, because the size gate leaves the size 5 and 6 tasks, where
  libraries created them, to the primitive search. It also gives up 1.4 correct answers there against `preq`.
- Runtime restricted to tasks whose answer is unchanged (B): `R1` 0.613, `AB.util` 0.654, `AB.preq` 0.835.
- None of this makes a recruitment policy correctness-preserving. Preferred answers under a library remain
  preferences under that library's cost.

## 8. Interference and the 5% guardrail

On A compositions, against the first environment's own library: `AB.preq` 1.357, `AB.util` 1.297, `R1`
**1.032 [0.968, 1.107]**. The point estimate is inside the limit for the first time; the interval is not.
Unseen programs (30 tasks): 1.014.

This comes from trying the first environment's body first: without it the same policy is 1.24 times slower
here. That order uses where a definition was acquired, never what family a task belongs to. It costs 4% on B
and 6% on composed.

## 9. Lifecycle economics

Acquisition per history: `preq` 1.1 s, `util` 67 s, `safe` 92 s, `joint3` 82 s, `fan4` 47 s, plus 166 s of
scoring searches shared by the scored rules. Bodies are built once (under 0.1 ms) and hold up to 97
definitions, about 10 KB of canonical text. Recruitment itself costs 0.1 us; confirmation of answers changes no
total by more than 0.05.

Tasks needed to repay acquisition against no library, from mean time saved:

| Set | `AB.preq` | `AB.util` | `R1` | `R2` |
|---|---|---|---|---|
| B | 27 | 4,400 | 8,200 | 1,200 |
| Composed B | 28 | 4,800 | 5,500 | 800 |
| A compositions | 1,200 | 257,000 | 447,000 | 48,000 |
| Familiar | 110 | 11,600 | 22,700 | 5,100 |

`R1`'s extra acquisition over `preq` repays after about 29,000 B tasks, and over `util` after about 77,000.
47 of `R2`'s 49 acquisition seconds are `fan4`, which rung II found adds nothing by itself; a plain body
without it was not measured. Scoring is charged in full to each scored rule; shared among them it is smaller.
The scoring-free route keeps `preq`'s economics only in part: `R2` is 0.902 of `preq` on B and 0.914 on
composed, far less than `R1`.

## 10. Remaining limits

- Screening chose the policy from simulations on tasks already seen, and the same generators made the fresh
  tasks. The composed generator predates this rung but was written by the same author. Environment C is not built.
- The A-family generators draw from a small space: 69 of 158 familiar and 34 of 64 composition tasks share a
  hidden program (never a whole task) with a scoring task. The `R1` figures hold on unseen programs
  (familiar 0.330; compositions 0.546 against 0.685 for `AB.util`).
- Few task families, so composed intervals are wide; `R1` against `preq` there reaches 1.
- Cold and warm recruitment are not separated: recruitment keeps no cache.
- The share of tasks more than 5% slower than no library says nothing at this timing noise (identical runs:
  0.30-0.38).
- Preference is untouched: a cheapest survivor is still not an identified one.

## 11. What survives

| Organ | State |
|---|---|
| Retained archive with ordered, compact-first recruitment | survives, candidate |
| Size-bound gate | survives for typical latency; not for total; depends on the generators |
| Union of retained definitions on large tasks | survives; most of the composed gain |
| Resumable primitive fallback | survives |
| Exact applicability exclusion | contract holds, rejected for speed |
| Predicted-work gate | no better than the size gate |
| Later (progress) trigger | rejected for speed |
| Specialisation by observed use | null |
| Online exact hit prediction | rejected: it is the step |

`preq`, `across`, `util`, `joint3`, `safe` and the union all remain competing bodies. No default is promoted.

## 12. Recommended disposition before rung IV

1. Accept rung III as proposed development evidence, with `R1` and `R2` as candidates and no promotion.
2. Go to rung IV. Ordering bodies now changes which preference is returned, so how preferences are accepted is
   the next thing that decides whether the speed can be used.
3. Before any claim beyond these generators, build environment C with an author who has seen none of this.

## Predictions

Committed at `aeac7383` before the fresh tasks were generated. 13 of 14 met; 9 was half met.

| # | Prediction | Outcome |
|---|---|---|
| 1 | B: `R1` / `util` 0.90-1.10 | Met: 0.929 |
| 2 | B: `R1` / `preq` at most 0.95; `R2` / `preq` 0.90-1.03 | Met: 0.763; 0.902 |
| 3 | Composed: `R1` / `util` at most 0.75 | Met: 0.640 |
| 4 | Composed: `R1` / `preq` at most 0.95; `R2` / `preq` 0.85-1.03 | Met: 0.732; 0.914 |
| 5 | Composed: `R1` at least 3 more correct than `util` | Met: +6.8 |
| 6 | Familiar: `R1` / `preq` at most 0.65 | Met: 0.514 |
| 7 | Compositions: `R1` / `A.preq` at most 1.05, `util` above 1.10 | Met: 1.032; 1.297 |
| 8 | B: `R1` correct within 2 of `util`, no more than `preq` | Met: 168.4, 167.6, 169.8 |
| 9 | B: later trigger at least 1.05 slower, with at least as many correct | **Half missed**: 1.207, but 168.0 against 168.4 |
| 10 | Exclusion changes no survivor and is not faster | Met |
| 11 | Predicted-work gate within 0.93-1.07 of size gate | Met: 1.053 |
| 12 | `R1` / ungated at most 0.97 on B | Met: 0.851 |
| 13 | Composed: ordered / union at most 1.05 | Met: 0.970 |
| 14 | Identical arms within 0.93-1.07; nothing incomplete or de-identified | Met |

## Attempts

- `cr-bodies-a001`, `a002`: bodies built from the rung II libraries (`a002` adds `plain`).
- `cr-screen-fit-a001`/`a002`, `cr-screen-dev-a001`/`a002`: pieces timed for simulation; exposed sets only.
- `cr-check-a001`: the implemented policies on seen tasks.
- A first run of the whole test suite was stopped: a new test searched a 40-definition library to the full
  size bound. The test now searches it as far as the step goes.
- `cr-fresh-a001`: the fresh evaluation.

## Reproducing

```
cargo test --release -p grimoire-forge            # in workspace/
bash receipts/cr-screen.sh && bash receipts/cr-screen2.sh
bash receipts/cr-fresh.sh
python -I -B -X utf8 analysis/recruit_sim.py receipts/cr-screen-fit-a001 receipts/cr-screen-dev-a001
python -B -X utf8 analysis/recruit.py receipts/cr-fresh-a001
python -B -X utf8 analysis/recruit_pairs.py receipts/cr-fresh-a001
```

Figures: `receipts/cr-figures.txt`. Policy code: `workspace/crates/grimoire-forge/src/recruit.rs`.
