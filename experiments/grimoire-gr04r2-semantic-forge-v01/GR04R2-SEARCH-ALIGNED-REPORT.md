# GR-04R2 knowledge economics, rung II: choosing a library by what it does to search

Status: development. AI-only work on one machine (16 cores), not independently reviewed. Proposed evidence.

## Result

Choosing definitions by their measured effect on search beats choosing them by description length on fresh
tasks from the same distribution as the scoring tasks. On other tasks it does not, and it gives back some
correct answers.

| On fresh B tasks (192), five histories | `preq` (description length) | `util` (measured effect) |
|---|---|---|
| Time against no library, paired geometric mean | 0.723 [0.589, 0.871] | 0.615 [0.492, 0.761] |
| Same, per history | 0.693-0.789 | 0.592-0.648 |
| Total time against no library | 0.567 | 0.531 |
| Correct answers (no library: 158) | 161.4 | 158.4 |
| Single wrong answers (no library: 4) | 4.2 | 3.0 |
| Correct answers lost against no library | 0.8 | 3.4 |
| Definitions | 43-46 | 33-37 |

`util` against `preq`, paired by history: **0.851** on B, 0.879 for accumulated libraries on B, 0.564 on
familiar A tasks, 0.953 on A compositions, **1.319 on composed B tasks**.

The 0.75 development objective is met on this set, but `preq` meets it here too (0.723), so it is not
evidence for rung II. Compare rules within a set only.

## What was done

The library is consulted in one bounded step. It either answers, saving the whole primitive search, or costs
its own time for nothing. Whether it answers follows from the calls each definition admits, so any library
can be scored without searching. `utility.rs` computes that; only the step's time is fitted
(`base + per_call x calls + ...`, non-negative terms, 98% of variance). `tests/utility.rs` checks the model's
answer level, distinct calls and single wrong answers against the real step.

| Rule | Selection |
|---|---|
| `preq` | prequential description length (rung I) |
| `across` | fixed width, looking past a power of two (rung I) |
| `fan<lambda>` | description length plus a penalty per admitted call |
| `joint<lambda>` | description length plus `lambda` bits per nat of predicted log time |
| `util` | predicted time alone; each definition must newly answer two scoring tasks |
| `safe` | `util`, refusing any definition that adds a single wrong answer on scoring tasks |

Scoring tasks: 768 B tasks (seeds `7320001`-`7320004`), 222 A tasks (seeds `7320005`, `7320006`). They are
never history or evaluation tasks.

`util` and `joint` read only a scoring task's observations. `safe` also reads its hidden program, which a
deployment would have only for tasks with verified answers.

## Fresh evaluation

Predictions committed at `a130c793`, libraries at `49b08b34`, then the tasks were generated (B `7320101`,
composed B `7320102`, familiar `7320103`, compositions `7320104`). Two timing repeats. Identical-arm noise
(`N0b` against `N0`) 0.967-1.012. No incomplete search. Every answer the reference labels identified stayed so.

### Time against no library (`N0`)

| Set | `preq` | `across` | `fan4` | `joint3` | `util` | `safe` |
|---|---|---|---|---|---|---|
| B, own-history libraries | 0.723 | 0.714 | 0.715 | 0.628 | 0.615 | 0.715 |
| B, accumulated (`AB`) | 0.708 | 0.742 | 0.680 | 0.627 | 0.623 | 0.650 |
| Familiar A, `AB` | 0.677 | 0.710 | 0.661 | 0.364 | 0.382 | 0.391 |
| Familiar A, A library alone | 0.793 | 0.793 | 0.793 | 0.436 | 0.451 | 0.451 |
| A compositions, `AB` | 0.527 | 0.556 | 0.483 | 0.520 | 0.502 | 0.494 |
| A compositions, A library alone | 0.432 | 0.432 | 0.432 | 0.437 | 0.447 | 0.447 |
| Composed B (64 tasks), B libraries | 0.387 | 0.371 | 0.443 | 0.418 | 0.510 | 0.395 |

### Correct and single wrong answers, per library

| Set (no library: correct, wrong) | `preq` | `joint3` | `util` | `safe` |
|---|---|---|---|---|
| B (158, 4) | 161.4, 4.2 | 159.8, 2.8 | 158.4, 3.0 | 160.4, 2.4 |
| B with `AB` (158, 4) | 161.4, 4.0 | 159.2, 2.8 | 159.2, 2.8 | 159.4, 3.4 |
| Familiar (148, 0) | 148.0, 0 | 148.0, 0 | 148.0, 0 | 148.0, 0 |
| A compositions (61, 0) | 62.4, 0 | 62.0, 0 | 62.2, 0 | 63.4, 0 |
| Composed B (43, 1) | 49.0, 0.6 | 47.0, 0.6 | 45.2, 0.6 | 46.2, 0.6 |

On the B tasks `util` moves 5.6 answers per 192 from preferred to ambiguous and 5.0 the other way; `preq`
moves 1.0 and 4.6.

### Seen and unseen programs

No B evaluation task shares a hidden program with a scoring or history task. The A-family generators draw
from a small space: 71 of 158 familiar and 44 of 64 composition tasks share a program (never a whole task)
with a scoring task.

| Familiar tasks | `A.preq` | `A.util` | `AB.preq` | `AB.util` |
|---|---|---|---|---|
| Program seen in scoring (71) | 0.779 | 0.663 | 0.748 | 0.516 |
| Program not seen (87) | 0.805 | 0.330 | 0.624 | 0.299 |

The familiar gain does not come from seen programs. A's history is 24 programs and description length keeps
four definitions from it; measured selection keeps five that answer far more. On the 20 compositions with
unseen programs there is no gain (`A.preq` 0.551, `A.util` 0.600).

## Factors

| Change | Effect on fresh B, against `preq` |
|---|---|
| Coding (`across` for `preq`) | 0.987 |
| Fanout penalty (`fan4`) | 0.989 |
| Measured effect added to description length (`joint3`) | 0.868 |
| Measured effect alone (`util`) | 0.851 |
| Measured effect refusing new wrong answers (`safe`) | 0.989 |

- **Call count is not the quantity to penalise.** `util` admits more calls than `preq` (30 against 25) with
  fewer definitions, and is faster because more tasks are answered. `fan4` cuts calls to 17 and gains nothing.
- **The refusal costs the speed.** `safe` has the fewest single wrong answers on B but loses `util`'s gain.

## Interference and the 5% guardrail

Accumulating B into A still slows A's composition tasks: `AB` against `A` is 1.22 for `preq`, 1.12 for `util`,
1.10 for `safe`, 1.12 for `fan4`, 1.19 for `joint3`, 1.29 for `across`. All break the 5% limit. `AB.util`
also loses about two of the 64 correct answers `A.util` gets. On familiar tasks accumulation helps (0.846).

## Cost

Wall time, selection on 14 threads.

| | `preq` | `util` |
|---|---|---|
| Scoring set: library-free search on 990 tasks, three repeats, and the fit (shared by every selection) | - | 166 s |
| Selection for one B library | 1.2 s | 43-77 s |
| Mean time saved per B task | 38.7 ms | 42.0 ms |

Against no library, `util` breaks even after about 5,500 B tasks and `preq` after about 100. `util` repays its
extra cost over `preq` only after about 70,000 tasks, because total time differs much less than the typical
task does (0.531 against 0.567, against 0.615 and 0.723). It pays where the typical task matters more than the
total, or over long service.

The step-time fit used by the selector reads measured times, so selection is not bit-reproducible. The chosen
definitions are recorded and evaluation loads them.

The model's predicted ratios for `util` on scoring tasks (0.55-0.57) were optimistic against fresh timing
(0.59-0.65), as expected of figures from the tasks selected on. Those for `preq` (0.72-0.79) were not.

## Predictions

| # | Prediction | Outcome |
|---|---|---|
| 1 | B against `N0`: `util` 0.68-0.82, `joint3` 0.70-0.84, `preq` 0.75-0.90 | **Missed**: all three faster (0.615, 0.628, 0.723) |
| 2 | `util` at most 0.93 and `joint3` at most 0.95 against `preq` | Met: 0.851, 0.868 |
| 3 | `util` faster than `preq` in at least 4 of 5 histories | Met: 5 of 5 |
| 4 | `fan4` within 0.94-1.06 | Met: 0.989 |
| 5 | `safe` has no fewer than `preq`'s new wrong answers minus 1.0 | Met, but it tested nothing: 0.4 against 0.8 |
| 6 | `util` has at least as many new wrong answers and no more correct | Met: 1.2 against 0.8; 158.4 against 161.4 |
| 7 | `AB.util` against `AB.preq` on B at most 0.93 | Met: 0.879 |
| 8 | Familiar `AB.util`: at most 0.70 of `AB.preq`, 0.50 of `N0` | Met: 0.564, 0.382 |
| 9 | Familiar `A.util` at most 0.60, `A.preq` at least 0.70 | Met: 0.451, 0.793 |
| 10 | Compositions `AB.util` within 0.85-1.20 of `AB.preq` | Met: 0.953 |
| 11 | `N0b` against `N0` within 0.93-1.07 | Met |
| 12 | No search is incomplete | Met |

Composed B was deliberately not predicted. There `util` came out worst.

## Attempts and corrections before evaluation

- `al-select-a001` failed: a negative fit coefficient predicted negative step times.
- `al-select-a002` superseded: the model counted shared calls once per definition, and time rules took nothing
  from B alone because one definition cannot repay the step's fixed cost.
- `al-select-a003`: development libraries. `al-select-a004`: the same rules on five histories, evaluated fresh.
- The runner now treats a library with no definitions as not running the step. No earlier run had one.

## Limits

- The measured rules need a sample of the target distribution, 768 tasks here. Smaller samples were weaker on
  development (192 tasks: no gain on B), and composed B shows the gain does not carry off that distribution.
- One weight of `joint` (3) and one of `fan` (4) were taken to fresh tasks, chosen on development.
- The same generators produced scoring and evaluation tasks. Environment C is still not built.
- Times are from one machine; the fit would have to be refitted elsewhere.

## Reproducing

```
cargo test --release -p grimoire-forge            # in workspace/
bash receipts/al-fresh.sh                          # loads the recorded libraries
python -I -B -X utf8 analysis/knowledge.py receipts/al-b-a001 receipts/al-held-a001 receipts/al-composed-a001
python -I -B -X utf8 analysis/aligned.py
```
