# GR-04R2: the economics of knowledge, first rungs

Development evidence. Proposed, AI-only, not independently reviewed. No terminal seed, no change to the
frozen kernel or to GR-00 to GR-04R, nothing pushed, merged or tagged. Earlier reports and results are
unchanged.

This covers measurement, the output contract and the reference codes (rungs 0 and I of the owner's GO).
Rungs II to V are not started. Environment C is not built.

A is the original generator, B the separately written one. Times are search plus certified
confirmation. Ratios are paired geometric means against `N0`, the better library-free search; below 1
is faster. A rule's figure is the geometric mean over five B histories.

## Answer in brief

- **Acquiring knowledge is now cheap.** Selection takes under 1.6 s where it took 125 s, and a library
  is repaid after about 40 to 130 ordinary B tasks, not thousands.
- **The power-of-two cliff was the problem worth fixing.** Any rule without it beats the old one. Among
  those rules, a shorter description did not buy faster search on B.
- **The prequential code is the best single choice so far**, mainly because it interferes less with A.
  It does not dominate.
- **Preference and identification are now kept apart in the output.** No speed figure here rests on a
  claim of identification.
- **Contextual activation has not been tried.**

## What is compared

| Rule | Cost of naming a definition in a call |
|---|---|
| `fixed` | `width(K)` bits (GR-04, inherited) |
| `across` | the same, with selection allowed to look past a power of two |
| `stable` | Elias gamma of its rank by use, so adding one changes no existing name |
| `prequential` | learned as the calls are read (Dirichlet, 1/2); nothing about frequencies is sent |
| `smoothed` | a table of counts is sent, then names are coded under smoothed frequencies |

Only the call name differs. All other bits are GR-04's. Frequency-code lengths are ideal lengths of a
decodable scheme; no arithmetic coder was written. Invocation is unchanged in every arm, so differences
come from what was acquired.

## The selector

Matching is done once; each program then holds, for every node and operand subset, the candidates that
apply. Selection is still exhaustive: every open candidate is scored at every step. Lazy greedy was not
used, because the objective has no diminishing returns. Your counterexample holds on the cover code the
kernel side uses (4, 3, 4 and 2 components).

Checks, in `tests/economics.rs`:

- Fixed-width lengths equal GR-04's on 96 random libraries over two histories.
- Indexed selection picks the same definitions as GR-04's full re-scoring, with and without looking
  across, on A and on a 48-program B history. On the full B history it reproduces the earlier 16 and 54
  definitions and 15,120 and 14,508 bits.
- The adaptive code's probabilities sum to one.

| Per B history | Time |
|---|---|
| Finding candidates (unchanged) | 1.4 to 3.7 s |
| Matching them once | 0.2 to 0.9 s |
| Selecting, `fixed` / `across` / `prequential` | 0.05 / 0.13 / 1.3 to 1.5 s |

Selection is several hundred times faster than the earlier `select_across`. End to end, including
finding candidates, it is about 30 to 70 times faster. The target was five.

## Fresh results

Predictions were frozen (`PREDICTIONS-KE-1.md`, commit `5cfeae25`) before these tasks existed. 192 B
tasks, 192 composed B tasks, 158 familiar and 64 composed A tasks. No search was incomplete.

| Against `N0` | B | B composed | A familiar | A composed |
|---|---|---|---|---|
| A alone | 1.10 to 1.12 | 1.08 | 0.82 | 0.44 |
| B library, `fixed` | 0.83 | 0.86 | | |
| B library, `across` | 0.76 | 0.47 | | |
| B library, `prequential` | 0.78 | 0.48 | | |
| B given A, `fixed` | 0.86 | | 0.72 | 0.46 |
| B given A, `across` | 0.83 | | 0.72 | 0.58 |
| B given A, `prequential` | 0.79 | | 0.69 | 0.54 |

| `prequential` against `across` | Ratio |
|---|---|
| B library on B | 1.03 [1.00, 1.06] |
| B library on B composed | 1.03 [0.96, 1.10] |
| B given A, on B | 0.96 |
| B given A, on A composed, each against A alone | 1.22 against 1.31 |

`fixed` against `across` is 1.09 [1.03, 1.16] on B and 1.84 [1.60, 2.14] on B composed.

The 0.75 objective was not met: the best rule is 0.76 on B (interval 0.63 to 0.90).

**The 5% limit on A is broken by every rule** when the accumulated library is compared with A alone on
A's composed tasks: 1.05 for `fixed`, 1.22 for `prequential`, 1.31 for `across`. Against no library it
is still 42 to 54% faster, and on familiar A tasks it is 12 to 15% faster than A alone.

### Variability between histories

Any two histories' libraries share about a quarter of their definitions. Their speeds differ less.

| Ratio per history | B | B composed |
|---|---|---|
| `fixed` | 0.78 to 0.89 | 0.73 to 1.01 |
| `across` | 0.72 to 0.79 | 0.33 to 0.58 |
| `prequential` | 0.73 to 0.80 | 0.40 to 0.55 |

On composed tasks the history matters more than the choice between `across` and `prequential`:
`prequential` / `across` runs from 0.78 to 1.26.

### How far to trust a ratio

- **Timing noise.** `N0` was run twice as separate arms: 0.95 to 1.03 across the fresh sets. Treat
  differences under about 5% as unresolved.
- **Task sets.** `across` on B was 0.86 on the development set and 0.76 on the fresh one. Comparisons
  within one set are sound; absolute figures move a lot between sets of 192.
- Intervals resample tasks, not histories or generator templates.

## By stratum

B libraries on fresh B tasks: `computation` 0.33 to 0.42, `families` 0.55 to 0.63, `overlap` 0.81 to
0.97, `shallow` and `deep` about 1.0, `evidence` 1.10 to 1.21. As before, only recurring structure pays,
and `evidence` tasks pay a tax.

## Answers, not only times

Labels: `identified` (one answer, and the reference certifies it within its bounded universe),
`preferred` (one answer because it is cheapest), `ambiguous` (several survive). The run stops if an
`identified` answer is wrong; none was.

Under `N0`, on fresh B: 23 identified, 143 preferred, 26 ambiguous. Means over five histories:

| B library on 192 B tasks | `fixed` | `across` | `prequential` | no library |
|---|---|---|---|---|
| Correct | 162.0 | 163.8 | 164.0 | 162 |
| Single wrong answers | 4.2 | 3.8 | 4.0 | 4 |
| Correct gained against `N0` | 1.4 | 3.2 | 3.2 | |
| Correct lost against `N0` | 1.4 | 1.4 | 1.2 | |
| New single wrong answers | 1.0 | 1.6 | 1.6 | |

The totals hide movement: each rule adds about one to two wrong answers that `N0` did not give and
removes about as many. The GO's target, no new wrong preference and no lost correct answer, is **not
met** per task.

All 23 identified answers stayed identified. On composed tasks `across` and `prequential` turn about 13
ambiguous answers into preferred ones, nearly all correct. Those remain preferences.

## Library size

Exploratory: one history, `prequential`, the first `K` definitions in selection order, on the
development B tasks (`receipts/ke-sweep-a001`).

| `K` | Time | Admitted calls | Programs built | Levels saved | Correct | Single wrong |
|---|---|---|---|---|---|---|
| 1 to 4 | 1.06 | 2 to 5 | 1.10 to 1.15 | 0.1 to 0.2 | 155 | 5 |
| 8 | 0.95 | 8 | 0.97 | 0.36 | 155 | 5 |
| 16 | 0.91 | 12 | 0.85 | 0.62 | 156 | 5 |
| 24 | 0.87 | 14 | 0.78 | 0.76 | 157 | 5 |
| 32 | 0.85 | 16 | 0.77 | 0.83 | 158 | 5 |
| 44 | 0.85 | 19 | 0.70 | 0.94 | 159 | 8 |

Small libraries cost more than they save. Gains level off near 32 definitions; the last twelve added
three wrong answers and no speed here. One history, so this is a lead for rung II and not a result.
Confirmation costs about 0.2 ms a task against about 80 ms of search.

## Predictions

**9 met, 3 missed.**

| # | Prediction | Result | |
|---|---|---|---|
| 1 | `prequential` on B within 0.78 to 0.93 | 0.779 | missed, barely |
| 2 | `prequential` / `across` on B within 0.95 to 1.05 | 1.03 | met |
| 3 | `fixed` / `across` on B above 1.02 | 1.09 | met |
| 4 | no rule reaches 0.75 on B | best 0.758 | met |
| 5 | `across` composed at most 0.65, `fixed` / `across` at least 1.4 | 0.47, 1.84 | met |
| 6 | `prequential` / `across` composed within 0.90 to 1.25 | 1.03 | met |
| 7 | `AB.prequential` / A on compositions within 1.12 to 1.40, below `across` | 1.22, 1.31 | met |
| 8 | `AB.prequential` / `AB.across` on B within 0.90 to 1.02 | 0.96 | met |
| 9 | every `AB` rule beats A alone on familiar | 0.85 to 0.88 | met |
| 10 | every rule on B keeps `N0`'s correct count, wrong within 2 | `AB.fixed` 161.4 against 162 | missed |
| 11 | `N0b` / `N0` within 0.97 to 1.03 on every set | 0.95 to 1.03 | missed |
| 12 | `prequential` histories on B within 0.12 | 0.07 | met |

Prediction 10 holds for the B libraries and fails for one accumulated rule.

## Departures and limits

- The fresh run covers `fixed`, `across` and `prequential` only. `stable` (0.91 on development B) and
  `smoothed` (0.86) showed nothing distinct.
- The recurrence filter (support of two) was not used: exhaustive scoring was cheap enough.
- Composed B tasks are mine, written knowing B's families. B's generator author was only partly blind.
- One machine, one B generator.

## Recommendation

Carry `prequential` forward as the comparator and move to rung II. The evidence says description length,
once the cliff is gone, no longer separates good libraries from better ones: three rules whose first-history
descriptions run from 14,445 to 14,581 bits searched alike on development B, the small-library end of the sweep is worse than nothing,
and the last definitions add errors without speed. A utility term (competition added against search
avoided), scored on development tasks, is the next thing to test. It should be judged on A's composed
tasks and on new wrong answers as much as on speed.
