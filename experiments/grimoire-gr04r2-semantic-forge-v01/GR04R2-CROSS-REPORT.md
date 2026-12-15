# GR-04R2: acquisition and accumulation across environments

Development evidence. Proposed, AI-only, not independently reviewed. No terminal seed was used, the
frozen kernel and GR-00 to GR-04R were not changed, and nothing was pushed, merged or tagged. The
earlier independent-transfer report stands as written: it tested a library acquired in environment A,
not the acquisition method.

A is the original generator. B is the separately written one. Times are search plus certified
confirmation, as paired geometric means; below 1 is faster. `N0` is the better library-free search
(literal guide off above 40 atoms). `*` marks a library run under that same guide setting, which is
the like-for-like comparison.

Three runs on fresh or re-used tasks are cited:

| Run | Tasks | Status |
|---|---|---|
| `cross-a001` | first fresh set | predictions frozen beforehand |
| `cross-a002` | the same tasks again, with `*` arms and more controls | post-hoc |
| `cross-a003` | second fresh set, with the repaired selection (`+`) | predictions frozen beforehand |

## Answer in brief

The acquisition method does learn something useful from B. On new B tasks, a library learned from 192
B programs runs about 17% faster than the best library-free search (0.83 [0.70, 0.96]). With a
repaired stopping rule it runs 27% faster (0.73 [0.58, 0.88]), and 31% faster than random definitions
matched to it in shape. The gain is confined to the parts of B that have recurring structure.

The larger library has a price: it is slower on A's composed tasks, and gave a few more wrong unique
answers on B. Compact libraries do not carry across environments, and holding both works if
definitions are selected rather than pooled.

## 1. Does the method discover useful definitions in B?

Yes, where B recurs.

| New B tasks, against `N0` | `Bm*`, `a002` | `Bm*`, `a003` | `Bm+*`, `a003` |
|---|---|---|---|
| All 192 | 0.84 [0.72, 0.97] | 0.83 [0.70, 0.96] | 0.73 [0.58, 0.88] |
| Same answer as `N0` | 0.84 (191) | 0.86 (187) | 0.81 (181) |
| `families` | 0.61 | 0.50 | 0.62 |
| `computation` | 0.47 | 0.62 | 0.33 |
| `overlap` | 0.92 | 0.90 | 0.67 |
| `shallow`, `deep`, `evidence` | 1.06 to 1.14 | 0.95 to 1.14 | 0.99 to 1.13 |

Under the inherited guide setting the same library was 0.98 against `N0` in the first run (0.80
against `S0`, the guided search). The `*` comparison was first made after those tasks had been seen
(`a002`); `a003` repeats it on new ones.

Histories without recurring structure give nothing. A library learned from the `shallow`, `deep` and
`evidence` strata alone (`Bum`, 8 definitions) is 1.01 against `S0` on B, and libraries learned from
an unrelated generator are 0.98 and 1.06.

The system can also learn from its own answers. Selecting from the programs that library-free search
itself settled on (170 unique answers of 192, 169 correct) gives 0.79 against `S0`, the same as
learning from the hidden programs (0.80).

## 2. Does acquired content beat properly matched controls?

Yes. Controls keep the number of definitions, arity, parameter sharing and body cost, and redraw the
content. Where a matched partner could not be drawn, the control is smaller (noted).

| Library against its own matched control | `a002` (post-hoc) | `a003` (fresh) |
|---|---|---|
| `Bm*` on B | 0.80 [0.70, 0.90] | not re-run |
| `Bm+*` on B (3 control definitions unmatched) | | 0.69 [0.57, 0.82] |
| `Bm+*` on B composed | | 0.38 [0.23, 0.59] |
| `Bsm*` / `Bsm+*` on B composed | 0.36 [0.20, 0.59] | 0.37 [0.23, 0.55] |
| `Am*` on A familiar | 0.75 [0.65, 0.86] | 0.77 [0.66, 0.89] |
| `Am*` on A compositions | 0.40 [0.34, 0.48] | 0.40 [0.33, 0.48] |
| `Am*` on B | 1.06 [1.01, 1.13], worse than random | 1.05 [1.01, 1.10], worse |
| `Bm+*` on A compositions | | 1.24 [1.14, 1.35], worse |

Exact reuse of whole history programs, with no parameters, does not help anywhere (1.05 to 1.15
against `S0`).

**The two large full libraries do carry some content across.** Every candidate from A (109) helps the
`overlap` stratum of B (0.87 against its control). Every candidate from 24 B programs helps A (0.50
against its control on familiar, 0.78 on compositions; 19 control definitions unmatched), while being
slower than `N0` on B itself (1.34). These are `a002` figures. I have no explanation for which
definitions do this.

### Composed tasks are weak evidence

B composed tasks are 64 B programs with one added literal.

- On the first set, `Bm` measured 0.70 against `S0`, meeting its prediction, and `Bm*` 0.73 against
  `N0`. On identical answers it was 1.02 [0.91, 1.13]: the gain came almost entirely from four tasks
  where the library returned one program and library-free search returned several.
- On the second set the same library was 0.68 overall and 0.74 [0.53, 0.95] on identical answers.

The first set did not show faster computation and the second did. With this spread, 64 tasks cannot
settle one figure. On the second set the repaired library is 0.45 [0.28, 0.70] on identical answers,
and the gain sits in the composed-families half (0.22, against 0.69 for composed computation).

## 3. Does previous knowledge help or hinder later acquisition?

In this mechanism it cannot help discover anything: candidates come only from the history being read.
It changes which candidates are worth keeping. Given A's 4 definitions, selection keeps 12 new B
definitions where it kept 16 alone, and with the repaired rule 50 where it kept 54. A's definitions
stand in for a few of B's. I do not read that as measured assistance.

Hindrance appears in invocation: large when definitions are pooled without selection, smaller but
real when a large selected library is carried into tasks it was not learned for.

## 4. Can knowledge accumulate without disproportionate cost?

Yes with selection, at a cost that grows with how much is added. No by pooling.

| Against `N0`, fresh (`a003`, `*` arms) | A familiar | A compositions | B | B composed |
|---|---|---|---|---|
| A only (`Am`) | 0.77 | 0.43 | 1.07 | 1.07 |
| B only (`Bm`) | 1.05 | 1.08 | 0.83 | 0.68 |
| B selected given A (`ABm`) | 0.79 | 0.47 | 0.84 | 0.88 |
| B only, repaired (`Bm+`) | 1.03 | 1.21 | 0.73 | 0.39 |
| B given A, repaired (`ABm+`) | 0.81 | 0.59 | 0.76 | 0.41 |
| All A candidates (`Af`) | 0.45 | 0.46 | 1.00 | 1.03 |

| Against `S0`, pooled (`a001`) | A familiar | A compositions | B | B composed |
|---|---|---|---|---|
| Union of the two compact libraries (`ABu`) | 0.82 | 0.46 | 0.79 | 0.71 |
| Union of all candidates (`ABf`) | 2.05 | 3.37 | 4.76 | 3.54 |

`ABm` keeps each environment's gain to within about 10%, except on B composed, which is the unstable
set. `ABm+` gets more on B and gives up more of A: on A's composed tasks it is 38% slower than `Am`
alone (1.38 [1.22, 1.57]) while still 41% faster than no library. Pooling every candidate is far
worse than either: 4.7 to 7 times slower than `Af` on A's own tasks in `a001`.

`Af` is the other side. The compact `Am` leaves part of A's available gain unused: `Af` is nearly
twice as fast on familiar.

## 5. What separates successful transfer from unsuccessful?

What the evidence supports:

- **Recurrence in the history.** Gains are large on strata built from reused parts and absent on
  strata that are not.
- **Matching structure, not matching environment.** Compact libraries help only the environment they
  came from. The exceptions are full libraries, where something in a larger set happens to match.
- **Size of the library against the search it replaces.** Invocation cost grows with the number of
  definitions and parameters: `Bf` (1,218 definitions, 15,481 admitted calls) is 4.7 times `S0` on B.
  Restricting it to four parameters or fewer brings it to 1.67, still a loss. But small is not best
  either: 54 definitions beat 16 on B.
- **Deep tasks only.** At size bound 5 and 6, `Bm` was 1.27 and 1.02 on B; at bound 7 it was 0.64
  (`a001`).

I have no criterion that predicts, from a library and a task, whether invocation will pay. Choosing
per task with hindsight between library-free search and the two compact libraries would have given
0.67 on B and 0.40 on compositions (`a001`).

## 6. What remains unresolved in semantic identification?

**The Semantic Interval disagreement was a false identification.** Task `w4-harmful-04`: the interval
found one inclusion-minimal cover and no open inputs, and reported the program identified. The
reference found two consistent, inequivalent programs; the second contains the cover plus one literal.
The claim quantified only over minimal supports. The field is now named
`unique_over_minimal_supports`. Across 45 reference-checkable tasks the two agree on 44.

**The three wrong unique selections were preference, not identification.** On `overlap-23`, `-26` and
`-27`, library-free search held the hidden program and the library's program among its survivors. The
library's one has encoding cost 3 and the hidden one 4, 5 or 7, so the minimum-cost contract returns
it alone. The contract behaves as written. A unique answer under it means "cheapest in this library",
not "the only program the evidence allows".

Libraries add to these. On the 192 new B tasks of `a003`, wrong unique answers were 3 for
library-free search and for `Am`, 4 for `Bm`, `Bsm+` and `ABm+`, 5 for `Bsm` and 6 for `Bm+`. The
counts are small, but no library did better than library-free search and the repaired B library did
worst. In the other
direction, on the first set of composed tasks `Bsm` resolved 8 tasks that `N0` had left ambiguous and
got all 8 right (2 of 2 on the second). Both are preferences and should be reported as preferences.

Unrestricted identification would need determinacy over all literals, which these tasks almost never
give. The reference can certify only small tasks.

## 7. Which organs deserve retention?

| Organ | Disposition | Evidence |
|---|---|---|
| Acquisition by anti-unification and description length | Keep | sections 1, 2 |
| Selection that looks across a step of the call code | Keep as the better rule for B; not free elsewhere | section 8 |
| Compact selection for accumulation | Keep | section 4 |
| Certified confirmation | Keep | every survivor in 54,970 rows accepted by K0 and the certified body with the same step counts; no incomplete search |
| Pooling all candidates | Reject for invocation; keep as an archive to select from | 1.7 to 4.8 times slower |
| Literal-cover guide | Restrict to at most 40 atoms | on B above 40 atoms, unguided is 0.64 of guided; at or below 40, 1.00 |
| Semantic Interval | Keep as a bound on what is open, not as an identification certificate | section 6 |
| Minimum-cost preference | Keep, labelled as preference | section 6 |
| Incremental repair | Unchanged from the transfer report; not re-measured here | repair up to 8 changed records, else recompute |

## 8. Hill-climbing: a defect in acquisition

A call is encoded as a fixed-width index into the library. The definition that takes a library past a
power of two therefore adds a bit to every call, and one definition seldom repays it. Selection that
adds one definition at a time stops at 2, 4, 8 or 16. Every compact library in the first run did,
including A's original four.

`select_across` carries on to the next power of two and keeps the additions if the description gets
shorter. On B it keeps 54 definitions instead of 16 (history 14,508 bits instead of 15,120). A stays
at 4, so A's stop is real. GR-04's code is unchanged; the rule is in the study crate only.

I predicted that the extra definitions would not pay for themselves in search time. On B they did.

| `cross-a003`, fresh | `Bm+*` against `Bm*` |
|---|---|
| B | 0.88 [0.76, 1.01] |
| B composed | 0.57 [0.37, 0.83] |
| A familiar | 0.98 [0.92, 1.05] |
| A compositions | 1.12 [1.06, 1.19] |

The B interval just includes 1. In total time the step is larger: against `N0`, 0.56 for the repaired
library and 0.78 for the old one. The extra definitions help `computation` (0.33 against 0.62) and
`overlap` (0.67 against 0.90), cost something on `families` (0.62 against 0.50), and cost 12% on A's
composed tasks, where B's definitions are of no use. The library from B's two recurring strata barely
changed (16 to 20 definitions) and neither did its times (0.99 on B, 1.01 on composed).

Selecting the repaired library takes 125 s on 14 threads against 22 s. The extra is repaid after
about 6,000 B tasks.

A check on timing noise came free: `Am+` is the same library as `Am`, run as a separate arm. The two
built the same number of programs and returned the same answers on every task, and their time ratios
were 1.02, 0.97, 1.01 and 0.98 on the four sets. Differences of a few percent here are noise.

## 9. Economics

Development learning curves (one repeat; `receipts/cross-curves-a001/curves.json`). Times are against
`S0` on exposed tasks.

| History | Candidates | Kept (inherited rule) | Select, 1 thread | Compact on own environment | All candidates on own environment |
|---|---|---|---|---|---|
| A 8 | 26 | 4 | 0.03 s | 1.05 | 0.96 |
| A 16 | 52 | 4 | 0.08 s | 0.78 | 0.53 |
| A 24 | 109 | 4 | 0.29 s | 0.81 | 0.44 |
| A 48 | 202 | 4 | 0.85 s | 0.81 | 0.59 |
| B 24 | 88 | 2 | 0.22 s | 1.09 | 0.98 |
| B 96 | 567 | 8 | 18.8 s | 1.03 | 2.08 |
| B 192 | 1,233 | 16 | 150 s | 0.87 | 5.72 |
| B 384 | 2,497 | 16 | 613 s | 0.82 | 10.90 |

Break-even against `N0`, in tasks, counting selection time on 14 threads, from mean time saved:
`Am` 12 to 120 tasks on A across runs and task sets; on B, `Bm` 1,200 to 2,000, `ABm` 700
to 1,000, `Bm+` about 3,500, `ABm+` about 2,600. These rest on heavy-tailed mean times and move by
almost a factor of two between runs. Selection is the acquisition cost that grows fastest: doubling
the history costs four to eight times more. B needs far more history than A before anything compact
pays.

## 10. Predictions

`PREDICTIONS-CROSS-1.md`, frozen before the first fresh tasks existed: **13 met, 1 missed.** Missed:
number 14, that both unrelated-history libraries would be at least 1.0 on B (`U1` was 0.98, within
noise). Number 4 (composed tasks) was met as written but overstates the gain, as section 2 explains.
The ranges were informed by development curves, so this is weak support.

`PREDICTIONS-CROSS-2.md`, frozen before the second fresh set: **5 met, 2 missed.**

| # | Prediction | Result | |
|---|---|---|---|
| 1 | `Bm+*` / `Bm*` on B at least 1.0 | 0.88 | missed |
| 2 | `Bm+*` correct on B at least `Bm*` minus 2 | 165 against 167 | met, nothing to spare |
| 3 | `Bm+*` / matched control on B below 1, interval too | 0.69 [0.57, 0.82] | met |
| 4 | `Bm+*` / `Bm*` on B composed within 0.7 to 1.3 | 0.57 | missed |
| 5 | `ABm+*` / `Am*` on compositions within 1.0 to 1.6, most of the gain kept | 1.38 | met |
| 6 | `Bsm+*` / `Bsm*` within 0.10 of 1 on B and B composed | 0.99, 1.01 | met |
| 7 | `Bm+*` / `N0` at least 1.0 on A familiar and compositions | 1.03, 1.21 | met |

Both misses are in the repair's favour. My working idea that a shorter description would not mean a
faster search was wrong for B.

## 11. Limits

- AI-only. No human has reviewed code, generators, controls or this text.
- The B generator was written by another agent but the same model family, partly independent only.
- The composed B tasks are mine, written knowing B's families.
- The repair was found and tested on B, with one B history. Fresh tasks, same generator.
- `Bfa` (the four-parameter cap) was chosen from development data and is not inherited.
- `cross-a002` re-ran seen tasks. Its guide-matched and matched-control figures are post-hoc where
  `a003` did not repeat them.
- One machine. Another session on it was given work while `cross-a001` was running. Arm order is
  shuffled within each task, and `a002` reproduced the ratios to within 0.06 and every answer.
- Anti-unification does not look inside calls, so learned definitions are flat.
- Stale zero-byte Git index locks appeared in this checkout three times during the work and were
  removed by hand. I do not know what leaves them.

## 12. Next steps (not authorised here)

1. Label a library-level answer as a preference in the output, or confirm it against primitive search.
2. Find a rule for when to invoke, from library and task features, tested on new tasks.
3. Test the repaired stopping rule on a third environment, or on several B histories.
4. Let definitions call definitions, which is the only route by which old knowledge could help
   discover new structure.
