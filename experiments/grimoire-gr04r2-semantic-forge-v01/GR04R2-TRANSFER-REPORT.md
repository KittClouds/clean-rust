# GR-04R2 transfer report

Development evidence, proposed, produced and reviewed by AI only, not independently verified. No
terminal seed, no terminal claim. K0 and GR-00 to GR-04R were read and not changed. Ratios are time of
an arm over time of `S0` (guided search, no library), search plus certified confirmation, geometric
mean unless marked total. Below 1 is faster.

## Bottom line

- **The acquired knowledge does not transfer to independently written tasks in any dependable way.**
  On the 192 independent tasks the 109-definition library gives 0.979. Without three tasks where it
  returned a different program from the hidden one, it gives 1.013.
- **It does transfer to new tasks built from the same templates.** New instances: deepest unions 0.30,
  five entities 0.006. New compositions: 0.51. Matched random libraries get none of the composition
  gain.
- **Part of the familiar gain is generic enrichment.** Skeleton-matched random libraries and one
  unrelated-history library also speed up the deepest and five-entity tasks, by less.
- **The literal-cover guide is not a general gain either.** On independent tasks the inherited unguided
  search is faster overall (0.84 of `S0`): the guide helps by 5% up to 40 atoms and hurts above.
- **The library can make an answer worse.** On three ambiguous independent tasks it reports one wrong
  program where search without it reports the ambiguity.
- **What does transfer is verification:** certified confirmation is 27 times faster than the kernel on
  independent tasks.

## 1. Workload and how independent it is

| Set | Tasks | Written by | What it tests |
|---|---|---|---|
| `independent` | 192 | a separate agent from `independent/SPEC.md` | transfer |
| `familiar` | 158 | the generators the library was developed against, fresh seeds | new instances |
| `compositions` | 64 | the coordinator, from the history's templates | unseen compositions |

The generator author is **partly independent only**. It was the same model family on the same
machine, and memory index lines with earlier results ("library pays only at depth 7", "gain needs
recurrence") were in its context; `independent/AUTHOR-NOTES.md` quotes them. It opened nothing outside
its folder (13 tool calls, checked in its transcript). The coordinator, who knows the history, wrote
the specification and so chose the six strata. The author also selected worlds so that each target
differs from its single-edit neighbours somewhere (except the `evidence` stratum), which makes targets
easier to identify than random evidence would.

Predictions, code, generator and task file were committed (`531e4024`) before any arm ran on them. The
acquisition history (`0x67048001`) was not changed.

## 2. Where the acquired content matters

"Demand" tasks are those with no primitive answer up to cost 4, where the library is consulted.
"Answered" means a library call gave a cheaper level than primitive search.

| Set | Demand tasks | History answers | Random answers (`RS` / `RP`) | History | `RS` | `RP` | `U0` / `U1` |
|---|---|---|---|---|---|---|---|
| independent | 139 | 22 | 20 to 30 / 12 to 16 | 0.979 | 1.085 | 1.049 | 1.099 / 0.984 |
| familiar | 118 | 61 | 20 to 22 / 2 | 0.437 | 0.813 | 1.098 | 1.102 / 0.773 |
| compositions | 40 | 40 | 0 / 0 | 0.507 | 1.170 | 1.132 | 1.077 / 1.107 |

- **Compositions:** only the history library answers them all. This is by construction: they are built
  from templates the history contains. The exception is `product-of-unions`, where a library with
  redrawn connectives (`RF0`, 0.284) matches history (0.239): disjunctions in the vocabulary suffice.
- **Familiar, deepest unions:** history 0.301, `RS` 0.69, `RP` 1.06, `U1` 0.64.
- **Familiar, five entities:** history 0.006, `RS` 0.14, `RP` 1.02, `U1` 0.13.
- **Independent:** history answers about as many tasks as random libraries. Content is not
  distinguishable from matched random content.

## 3. Where generic enrichment suffices, and where not to invoke

| Situation | History library | Reading |
|---|---|---|
| Size bound 5 or 6, independent | 1.19, 1.22 | do not invoke |
| Independent `families`, `evidence`, `deep` | 1.21, 1.16, 1.08 | the attempt mostly fails and is pure overhead |
| Independent `deep` (cost 6 and 7) | answers 0 of 32 | no construction is bypassed |
| Independent `shallow` | 0.989, never consulted | invocation unnecessary |
| Familiar dual-form unions | 0.82, `RF0` 0.87, four definitions 0.75 | vocabulary with disjunctions does most of it |
| Independent `computation` | 0.87, `RS` 0.72, `RP` 0.74 | random libraries do better |

**The forge report's case against acquisition is explained.** There, random definitions beat history on
dual-form unions. That control redrew connectives. With connectives preserved, random libraries give
1.15 (`RS`) and 1.13 (`RP`) against history's 0.82; with connectives redrawn, 0.87.

On the 139 independent demand tasks, the 22 the library answers run at 0.39 and the other 117 at 1.16.

**The adaptive arm** (`A`: library only at size bound 7; guide off above 40 atoms; both rules fixed
on exposed data) against the same guide rule without a library (`N0`):

| Set | `A`/`N0` geometric | total |
|---|---|---|
| independent | 0.939 | 0.991 |
| compositions | 0.511 | 0.394 |
| familiar | 0.427 | 0.067 |

The independent 0.939 is mostly the `overlap` stratum (0.650), where the wrong answers are.

**Hindsight selection** between `S0` and the history library gives 0.837 geometric, 0.963 total on
independent tasks. The best of all arms per task gives 0.425 and 0.497, an optimistic figure: it takes
the minimum of 18 noisy timings.

## 4. The four original definitions, the 109, and the controls

- The four selected definitions answer 2 of 139 independent demand tasks (1.099), but are the fastest
  arm on compositions (0.445) and help on familiar dual-form unions.
- Matched controls: `RS` keeps cardinality, parameter count, body cost, connective tree, negations and
  constants; `RP` also keeps each atom's argument pattern (106 of 109 found a partner).
- **Matching those does not match overlap.** Distinct expansions over three entities: history 921,
  `RS` 725 to 782, `RP` 871 to 888, `RF0` 702. A control study must report it, or match it. Within
  these libraries the count does not track how many tasks they answer.
- The unrelated-history libraries are not matched on size (58 and 92 definitions).

## 5. Correctness and ambiguity

- All 7,038 rows: every survivor accepted by K0, with the certified body giving the same statuses and
  step counts. No arm ended incomplete. `G0` and `N0` returned the same programs as `S0` on all 414
  tasks.
- Reference certification (exhaustive, independent crate) is affordable only at size bound 5 with at
  most 42 atoms: 28 tasks identified, 17 observationally insufficient, **369 uncertified**. On
  identified tasks no arm gave a wrong or ambiguous answer.
- **The library turns honest ambiguity into a confident wrong answer.** On `overlap-23`, `-26` and
  `-27`, `S0` reports two or three inequivalent programs including the hidden one. The library reports
  one, at a cheaper encoding level, and it is not the hidden one. Unique answers that miss the hidden
  program on independent tasks: library 6, `S0` 2.
- On compositions the same preference helped: 64 correct against 62.

### The cost-six answer from GR-04R

The declared contract (GR-04 design 5.2, amendment D7) is minimum component cost over legal encodings,
the whole level finished, and `AMBIGUOUS` when survivors differ. With the library, two inequivalent
programs, the hidden one among them, share encoding cost 3. Reporting both is what the contract
requires. It is not a lost answer and not a wrong selection: the task has two consistent programs in
the universe, so no answer was ever identified. What the library changes is the preference order. The
three `overlap` cases above are the same effect in its harmful direction.

## 6. Mathematical correction

A program without `true` or `false` is zero when all its literals are zero and one when all are one.
`math/verify_constant_free.py` reproduces the corrected theorem on the original 3,000 observation
sets: of 766 satisfiable with constants, 708 remain, and the 58 refused are exactly the
constant-dependent cases recorded before. Criterion, extremal functions, identification and the
literal-support criterion: no failures (`receipts/math-a002`). The cover search and the interval now
use the two extra points, checked against every literal subset on 12 small tasks. The 58 cases stay in
the earlier receipt as a scope correction.

**Effect on the search:** none measured. On `deep6`, `deep7`, `wide7` and `sparse7` the corrected guide
found the same number of minimal covers, built the same number of programs and returned the same
answers as the forge-run binary; time ratios moved exactly as the unchanged `G0` did
(`receipts/correction-a001`). The correction is required for the theorem and inert for this guide.

## 7. Computational gains kept apart from the library

| Mechanism | Status after this study |
|---|---|
| Certified confirmation | transfers: 27 times faster than the kernel on independent tasks (20 ms against 577 ms over 283 programs; `receipts/confirm-a001`) |
| Literal-cover guide | narrow domains only; harmful above 40 atoms |
| Guide switched off above 40 atoms | independent 0.835, familiar 0.972 (total 0.726) |
| Semantic interval | identifies 105 of 192 independent tasks (20 truncated); agrees with reference certification on 44 of 45 and once calls identified what the reference calls insufficient, so it is not a certificate |
| Cover optimisation, canonical families | retained as before, not remeasured here |
| Incremental repair | below |

**Incremental repair**, five independent tasks, every program up to cost 5: no mismatches, stale
certificates refused, K0 agrees on a sample.

| Changed records | Repair / recompute |
|---|---|
| 1 | 0.25 to 0.42 |
| 4 | 0.66 to 0.81 |
| 8 | 0.82 to 1.19 |
| 16 | 1.09 to 1.55 |
| 64 | 1.34 and 1.40; 0.89, 0.01 and 0.03 on three small tasks |

The last three are an instrument artefact: by the cell counts, 15 rounds of 64 records fill those
tasks' evidence, so the median round changes little or nothing. A rule should count records actually
changed. "Repair up to 8, else recompute" is within 1.19 of the better choice apart from those cases.

## 8. Economics

| Item | 109 definitions | 4 definitions |
|---|---|---|
| Acquisition from 24 history programs | 20.8 ms | 202 ms |
| Admission into a library | 2.3 ms | 0.07 ms |
| Encoded size | 4,330 bits | 160 bits |
| Working set per admitted copy | about 82 KB (`receipts/retention-a001`) | not measured |

- **Invocation:** where the library does not answer a demand task, the attempt adds about 16%.
- **Cold** (acquire, admit, then tasks) breaks even against `N0` after about 32 independent tasks on
  the mean saving of 0.73 ms, 29 compositions, or 2 familiar tasks (the five-entity ones).
- **The independent figure is not dependable:** the net saving over 192 tasks is 140 ms, against losses
  of 665 ms, and five tasks supply 609 ms of the gains. The median task saves 0.01 ms against `S0`. The
  replicate gives 3.07 ms a task, so break-even is somewhere between 8 and 32 tasks.
- **Warm:** with the library retained, only the per-task access and its overhead remain.
- Selection (the adaptive rules) reads the atom count and size bound and costs nothing measurable.
  Compilation and verification are inside each arm's time (certified confirmation). Execution of the
  returned program is not part of this benchmark.

## 9. Timing replicate

`transfer-a003` repeats the independent set with the same binary. Every arm returned the same program
on every task.

| | scored (`a002`) | replicate (`a003`) |
|---|---|---|
| History library | 0.979 | 0.956 |
| Same, without the three wrong answers | 1.013 | 0.989 |
| `RP` mean | 1.049 | 1.024 |
| `G0` | 0.841 | 0.822 |
| `A`/`N0` geometric, total | 0.939, 0.991 | 0.911, 0.964 |
| Hindsight `S0`/library | 0.837 | 0.837 |

Overall geometric means move by 2 to 3%, single strata by up to 9%.

## 10. Predictions

13 met, 1 missed. The bands were wide and informed by exposed data, so this is weak support.

| # | Claim | Result | Verdict |
|---|---|---|---|
| T1 | independent library 0.90 to 1.30 | 0.979 | met |
| T2 | within 15% of `RP` | 0.933 | met |
| T3 | compositions at most 0.75 | 0.507 | met |
| T4 | faster than every `RS`, `RP` on compositions | yes | met |
| T5 | shallow 0.97 to 1.03 | 0.989 | met |
| T6 | four definitions above 1.0 | 1.099 | met |
| T7 | `A`/`S0` at most 1.02, `A`/`N0` at most 1.10 | 0.784, 0.939 | met |
| T8 | unrelated libraries at least 0.90 on compositions | 1.077, 1.107 | met |
| T9 | no wrong unique answer on identified tasks | none | met |
| T10 | hindsight `S0`/library at most 0.90 | 0.837 | met |
| T11 | no new incomplete | none anywhere | met, vacuously |
| T12 | repair rule never over 1.3 times the better choice | up to 99 times | **missed** |
| T13 | familiar deepest unions at most 0.6 and beats random | 0.301 | met |
| T14 | familiar five entities at most 0.05 | 0.006 | met |

## 11. Attempts and limits

- `transfer-a001` was stopped when the session ended, at about 144 of 192 tasks, with no result rows
  written. `transfer-a002` is the same binary and inputs, and is the scored run.
- One machine. The guide-gain and library-gain figures of the forge report stand for its generator
  only.
- "Wrong" means inequivalent to the hidden program while consistent with the evidence. On uncertified
  tasks the evidence may not determine the hidden program at all.
- The diagnostics on certified confirmation, the correction's effect and memory were added after the
  scored run and are not predictions. So was the replicate.
- No hidden target was used to build a control or a selector.
- The `families` stratum is new to its author, not proven absent from the history's shapes.

## 12. Next contract (not authorised)

Justified, as development:

1. Label a library-level answer a preference, or confirm it against primitive search before reporting
   it as unique, and measure what that costs.
2. A new, separately labelled study: acquire from a history drawn by the independent generator and test
   on further independent tasks. It asks whether the acquisition **procedure** transfers, which this
   study, holding the history fixed, does not.

No terminal execution is proposed.
