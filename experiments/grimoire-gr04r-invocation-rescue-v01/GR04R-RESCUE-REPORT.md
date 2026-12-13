# GR-04R rescue report

Campaign `grimoire-gr04r-invocation-rescue-v01`, under `OWNER_GO__GRIMOIRE__GR04R__RESCUE_DEVELOPMENT_A001`. Development research only. Review: AI only. Q001 remains `INCONCLUSIVE`; nothing here amends it.

## Verdict

**The invocation cost was cut a great deal, but the library mostly stopped mattering once the no-library search got the same improvements.**

- Goal-directed search, which needs no library, is **4.4× faster** than the GR-04 enumeration on the exposed workloads (search time alone 119×) and about 130× on depth-6 targets.
- Against that fair comparator, library invocation is worth nothing on targets of inline cost 6 or less: there is too little search left to save.
- On **depth-7** targets a bounded library probe is genuinely cheaper: **0.62× to 0.72×** wall time with no lost answer, and about half the search time.
- On a pooled fresh mixture the best mechanism reached **0.86× total and 0.86 geometric**. The development objective (geometric <= 0.75 on a mixed workload) is **not met**.
- No terminal contract is proposed yet.

Ratios below are wall time (preparation, search, K0 verification of answers) against the no-library comparator unless stated. **Differences within about 15% of 1 are timer noise** on these small workloads.

## 1. Why GR-04 invocation was expensive

Each admissible argument binding of each definition enters the search as a new program of cost 1: about 54 per task on the exposed workloads, on top of the ground atoms. Composition is combinatorial in that first level.

| Exposed workloads, 896 tasks | No library (`E0`) | Library (`E1`) | Ratio |
|---|---:|---:|---:|
| Operand combinations built | 8.34 M | 50.78 M | 6.1× |
| Distinct programs examined (GR-04's T5 measure) | 8.41 M | 11.02 M | 1.31× |
| Wall time | 13.1 s | 25.7 s | 1.96× |

GR-04's measure understated the cost: the same program is rebuilt many times through different component choices, and only distinct programs were counted.

A library can repay this only by lowering the level at which the first consistent program appears.

## 2. Portfolio landscape and Promotion Debt

All 16 subsets of the four acquired definitions on 896 tasks: 14,336 rows (`census-a003`). The identity `C_S - C_0 = promoted - avoided` holds on **every row**, against the frozen GR-04 enumerator. The census also reproduces the 768 recorded GR-04 counts that overlap it.

Programs examined by the full library against none:

| Stratum | Avoided | Promoted | Net |
|---|---:|---:|---:|
| beneficial, instance | 1,162,560 | 10,752 | -1,151,808 |
| beneficial, wrapped | 757,920 | 195,424 | -562,496 |
| ambiguous | 290,304 | 14,336 | -275,968 |
| mimic (not counted as utility) | 90,720 | 4,480 | -86,240 |
| competitor | 472,416 | 1,511,944 | +1,039,528 |
| near-miss | 0 | 1,177,288 | +1,177,288 |
| irrelevant, applicable vocabulary | 0 | 2,471,936 | +2,471,936 |
| irrelevant, inapplicable | 0 | 0 | 0 |

Definitions: `d0 = Q(x,hub) or R(y,x)`, `d1 = P(x) and R(x,y)`, `d2 = R(x,y) and not Q(x,y)`, `d3 = R(x,y) and Q(y,x)`.

| Portfolio (programs examined) | Total | Geometric | Incorrect unique answers |
|---|---:|---:|---:|
| all four | 1.311 | 0.439 | 70 |
| best single (`d2`) | 0.931 | 0.647 | 0 |
| best fixed (`d1`, `d2`), chosen after seeing the data | 0.916 | 0.533 | 0 |
| worst single (`d0`) | 1.420 | 1.024 | 0 |
| retrospective per-task optimum | 0.681 | 0.224 | 70 |

- Every portfolio containing `d3` makes the 70 mimic tasks return a unique wrong program.
- Pairwise interactions are mostly negative (definitions substitute for each other), with positive cases; no additivity is assumed.
- The feature "which definitions have a goal-compatible binding" reaches the per-task optimum, including leave-one-population-out. That led to the compatibility gate below.

## 3. Mathematics

The restricted results of Mathematical Pass I were checked independently and no discrepancy was found: [math/MATH-VERIFICATION.md](math/MATH-VERIFICATION.md). The pass's own control counts were not reproducible as such because its scripts were not supplied.

## 4. Mechanisms built

| Name | What it does | Contract |
|---|---|---|
| Demand (`D`) | at cost >= 3, builds only programs that can equal the target | exact |
| Factored (`F`) | combines operands of equal cost and signature once | exact |
| Goal (`G`) | demand, plus filtering intermediate levels nothing later composes from | exact |
| Lazy (`L`) | reads a call's signature from the definition body; expands it only if usable | exact |
| Compatible gate | only calls whose signature covers the target or is covered by it | minimum cost under the gated library |
| Adaptive (`A`) | primitive search to cost 4; then the gated library | primitive minimum if <= 4, else gated-library minimum |
| Bounded probe (`A-probe`) | primitive to 4; gated library to cost 3 only; then primitive in full | primitive minimum unless the library finds cost <= 3 where primitive found nothing <= 4 |

"Exact" means the same set of consistent programs at the same minimum cost as eager search. It is tested for every portfolio and gate on the exposed tasks, and for the full and empty library on samples of depth-5 and depth-6 tasks (against eager search) and depth-7 tasks (against demand-directed search). Every returned program is verified by the frozen K0 kernel. Signatures are agreement on the supplied worlds, never equivalence.

Not built: quantified or environment-indexed demand, and a general contextual demand compiler. The universe used has no quantifiers.

## 5. Factorial comparison on the exposed workloads

| Arm | Wall (s) | vs its comparator | vs `E0` |
|---|---:|---:|---:|
| `E0` no library, eager | 13.08 | 1 | 1 |
| `E1` library, eager (the GR-04 mechanism) | 25.71 | 1.965 | 1.965 |
| `D0` no library, demand | 2.94 | 1 | 0.225 |
| `D1` library, demand | 3.24 | 1.102 (vs `D0`) | 0.248 |
| `G0` no library, goal | 2.96 | 1 | 0.226 |
| `L1` library, lazy | 2.88 | 0.972 (vs `G0`) | 0.220 |
| `L1-compatible` | 2.86 | 0.965 (vs `G0`) | 0.218 |
| `L-placebo` (matched to B2) | 2.98 | 1.008 | 0.228 |
| `L-oracle` (privileged) | 2.93 | 0.989 | 0.224 |
| `E1-compatible` | 10.40 | 0.795 | 0.795 |

`E1-compatible` (0.795 total, 0.671 geometric) would look like a rescue against the unoptimized `E0`. It is not one: `D0` beats it 3.5 times over, and it returns the 70 wrong mimic answers.

On these workloads no target is deeper than cost 4. After goal direction, K0 verification is about 83% of wall time and search after level 1 is about 30 µs per task. The sub-1 lazy ratios come from verifying fewer answers, not from searching faster: search time alone is 1.6 to 1.8× `G0`.

## 6. All other results, favourable and not

| Experiment | Result |
|---|---|
| Signature factoring (R-III) | **null**: signatures rarely collide; 0.98× at best, slower with the library |
| Direct-only and definition-level gates | no gain over the compatible gate |
| Lazy invocation, depth 6 (`stress-a002`) | `L1` 1.49×, compatible 1.05×, `G1` 1.52× |
| Sparse evidence, 8 and 16 worlds | library gives more correct picks and more confidently wrong ones (sparse16 wrong uniques 14 vs 2) |
| Arity-3 definitions | eager library 37× (`E1`); lazy 1.15×; compatible 1.09× |
| Eight definitions, half placebo | eager 3.18×; lazy 0.99× |
| Greedy selection with K = 8 | **null**: still selects four definitions |
| All ~99 candidate definitions, compatible, depth 7 | 0.62×; on shallow workloads 1.13 to 6.4×, losing answers |
| Expanding every call at depth 7 (`L1`) | **4.97×**: deferred calls all expand past cost 4 |

### Depth 7: the regime where the library pays

| Population | `A-probe-every` | `A-B2` | `A-every` |
|---|---:|---:|---:|
| `deep7` design | 0.616 | 0.842 | 0.595 |
| `held-deep7` | not yet built | 0.871 | 0.645 |
| `fresh-deep7` | **0.718** | 0.852 | 0.630 |
| `dual7` design (post hoc) | 0.930 | 0.938 | 7.950 |
| `held-dual7` | not yet built | 0.902 | **10.17** |
| `fresh-dual7` | **0.870** | 0.857 | 1.001 |

`deep7` was added after the shallow results, to test the one remaining hypothesis; four of its five target kinds give the library little or nothing by construction.

### Held-out predictions

- **Confirmation 1** ([predictions](HELD-OUT-PREDICTIONS.md), [outcomes](HELD-OUT-RESULTS.md)): five of seven met. The unbounded library fallback failed at 10× on conjunctions of disjunctions, where disjunctive definitions cover almost any target. The other miss showed timer noise of about 15%.
- **Confirmation 2** ([predictions](HELD-OUT-PREDICTIONS-2.md)): Q1, Q2, Q4, Q5 met. Q3 met for the probe (0.870) but its second clause missed: the unbounded blow-up did not repeat (1.001), so it depends on which candidates a history yields.

| Q | Population | `A-probe-every` | Lost answers |
|---|---|---:|---:|
| Q1 | `fresh-w4` | 0.991, identical answers | 0 |
| Q2 | `fresh-deep7` | 0.718 | 0 |
| Q3 | `fresh-dual7` | 0.870 | 0 |
| Q4 | `fresh-deep6` | 1.023 | 0 |
| Q5 | pooled | 0.858 total, 0.864 geometric | 0 |

### Attempts that did not complete

`census-a001` (slow baseline), `census-a002` (single-threaded), `stress-a001` (out of memory certifying a large universe) and `deep7-a001` (generator built cost-8 targets) are kept with their reasons in `receipts/`.

## 7. Complete economics

`fresh-deep7`, 80 tasks:

| Measure | `G0` | `A-B2` | `A-probe-every` | `A-every` |
|---|---:|---:|---:|---:|
| Bindings attempted | 0 | 2,880 | 47,440 | 47,440 |
| Applications admitted | 0 | 64 | 178 | 178 |
| Programs constructed | 330,741 | 238,919 | 165,519 | 111,874 |
| Signature operations | 3.49 M | 2.43 M | 1.67 M | 1.06 M |
| K0 verification steps | 27,216 | 27,216 | 27,216 | 26,880 |
| Preparation (ms) | 17.8 | 17.2 | 17.6 | 17.6 |
| Invocation, level 1 (ms) | 4.1 | 12.7 | 19.3 | 17.9 |
| Search, total (ms) | 490.7 | 384.1 | 259.8 | 186.3 |
| K0 verification (ms) | 368.8 | 346.3 | 352.7 | 349.2 |

**Acquisition and break-even** (history preparation plus selection, median of five):

| Library | Acquisition | Saving per task, fresh pooled | Break-even |
|---|---:|---:|---:|
| all candidates | 12 to 20 ms | about 0.9 ms | about 20 tasks (4 to 15 at depth 7) |
| greedy B2 | 130 to 160 ms | about 0.65 ms | about 200 tasks |

On shallow or depth-6 workloads there is no saving, so no break-even.

**Peak memory:** about 62 to 65 MiB for every goal-directed arm on the depth-7 populations. On the exposed run the process holds 896 task environments (about 774 MiB), and eager search adds 27 to 52 MiB. At this scale memory does not separate the arms.

No recruitment policy was trained; the gates are fixed rules, and their cost is inside invocation time.

## 8. Correctness and ambiguity

- Adaptive and probe arms return **exactly the no-library answers** whenever the primitive search succeeds by cost 4. So they add no library bias on shallow tasks: no wrong mimic answers, which every always-on library arm has (70 of 896).
- Lost answers (correct without the library, not with it): none for `A-B2` anywhere. `A-every` and `A-probe-every` lost 1 on the design `deep6` run. Large libraries with no primitive-first rule lost up to 9.
- Lower cost is never treated as correctness, and a unique minimum-cost answer is not identification. Depth-7 populations have no identification certificate (the universe is too large to enumerate), so "correct" there means a single class equivalent to the hidden program.

## 9. Organ inventory

| Organ | Status |
|---|---|
| Goal-conditioned synthesis (demand pools, intermediate-level filtering) | **survives**, and is library-independent. The largest gain found |
| Compiled, lazy invocation | **survives**: removes most invocation overhead, essential at arity 3 |
| Compatibility gate | survives for small libraries; not selective for disjunctive definitions against conjunctive targets |
| Bounded library probe (budgeted scheduler) | **survives** as the safest way to use a large library |
| Promotion Debt ledger and interaction analyzer | survives as diagnostics |
| Signature factoring | rejected (null) |
| Unbounded adaptive fallback | rejected (10× failure) |
| Contextual demand compiler | not built |

## 10. Remaining headroom

- **Verification**, not search, is now 40 to 96% of wall time. Verifying one representative per signature, or batching worlds in K0, would change more than any library mechanism; both touch frozen or new territory.
- At depth 7 the privileged oracle is at 0.59 to 0.64 on the two-template structure and 0.84 on the dual, against 0.62 to 0.72 and 0.87 to 0.93 achieved. Choosing definitions by body shape and polarity is the open selection problem.
- Deeper than 7, the library's level reduction should matter more. Untested.

## 11. Terminal contract

**Not proposed.** On the GR-04 workload there is nothing left for invocation to win against an equally optimized comparator, and on the depth-7 mixtures the objective was missed. A future contract, if the owner wants one, would have to:

1. use goal-directed search as the comparator;
2. declare the depth mixture in advance, since the whole effect depends on it;
3. judge search work as well as wall time, because of verification share and noise;
4. use a generator and history not written by the mechanism's author.

## Exposure and reproduction

Workload exposure is listed in [GR04R-CHARTER.md](GR04R-CHARTER.md); `held-*` and `fresh-*` populations are now exposed too. No terminal seed was generated. GR-00 to GR-03 and every GR-04 source, receipt and freeze file are unchanged.

```powershell
cargo test --release --offline --manifest-path experiments\grimoire-gr04r-invocation-rescue-v01\workspace\Cargo.toml
```

Runner: `grimoire-gr04r census|arms <experiments-dir> <populations.json> <out>` and `grimoire-gr04r stress <out> <repeats> <population> [arms]`. Receipts are gzipped JSON lines; the scripts in `analysis/` read them directly.
