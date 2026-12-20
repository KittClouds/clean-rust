# GR-04R2 Semantic Forge: consolidated development report

Development evidence, proposed, produced and reviewed by AI only, not independently verified. No
terminal seed, no terminal claim. K0 and GR-00 to GR-04R were read and not changed.

## Bottom line

- **The 0.75 wall-time objective is not met.** Against a no-library comparator with every general
  optimisation, the library arm costs 0.758 of the time (geometric mean; totals 0.775) on the unseen
  primary workload.
- **The gain is real but narrow.** It is large where targets reuse the history's conjunctive shapes
  (`deep7` 0.30, five entities 0.007), absent or negative on shallow work (`w4` 1.01, `deep6` 1.22).
  Random definitions of the same size give none of it on those two large cases.
- **It comes from all 109 history candidates in a bounded probe, not from the 4 retained definitions.**
  The four, invoked always, cost 1.33 geometric and 2.25 total.
- **Two larger gains need no library:** certified evaluation (confirmation about 37× faster) and
  literal-cover guided search (search total 0.53). Together: 0.22 of the inherited no-library cost.

## 1. Where native verification time goes

`receipts/decompose-a001`, exposed `fresh-*` seeds, 19,728 K0 queries, 1,290 ms.

| Stage | Share |
|---|---|
| Context preparation | 1.2% |
| Parse | 14.6% |
| Validation, excluding parse | 23.1% |
| Identity hashing (SHA-256) | 39.0% |
| Normalisation | 11.2% |
| Evidence lookup | 0.5% |
| Evaluation (residual) | 10.9% |

About 89% does not depend on the world and was repeated for all 48 worlds of every program.

## 2. The unresolved cost-six answer from GR-04R

`deep6/template-or-literal-08` is not a completeness defect. Without the library the search returns the
hidden program (size 5). With it, cost counts a definition call as cheap, so two inequivalent programs
tie at encoding cost 3 (sizes 5 and 6). The library changes the objective, and the answer becomes
ambiguous while still containing the target (`receipts/lost-a001`).

## 3. Independent mathematical checks

`math/verify_forge_math.py`, `receipts/math-a001`: no failures over antichain algebra, evidence
duality, expressibility, extremal functions, minimum-cover DP against enumeration, semiring laws,
minimum certificates, delta formulas, pair counts and convolutions. The scripts behind Passes II and III
were not supplied, so their hashes were not checked. Three qualifications:

- Without `True`/`False`, which GR-04's universe lacks, 58 of 766 "expressible" sets are satisfiable only
  by constants.
- The canonical family join is idempotent only additively.
- `R(c) = (r − c)/(1 − c)` moves away from 1 on both sides: removing common work worsens a ratio above 1
  as well as improving one below it.

One adaptation was derived and checked: a literal set admits a consistent monotone program exactly when
it distinguishes every target-true point from every target-false point. The guided search uses it.

## 4. Semantic bodies and preservation

| Body | Represents | Preserves | Does not preserve |
|---|---|---|---|
| Certified body (`body.rs`) | K0's normal form as a shared node list, two bit planes | Four-valued status in every world, K0 logical step count, admission refusals | Quantifiers, types, equality (refused) |
| Literal covers (`support.rs`) | Minimal literal supports | Which literal sets can fit, hence safe pruning within the size bound | Program count |
| Flat family (`family.rs`) | ZDD of conjunctive literal sets | Membership, count, minimum weight, signature equality | Semantic equivalence, composition, nesting |
| Interval (`interval.rs`) | Lower and upper monotone functions over a support | Which unobserved inputs are undetermined | Anything outside the support |

Operational limits are kept: oversized and quantified sources are refused, not simplified.

## 5. Certificates

Structural (K0 admission), semantic (re-encoding equals K0's canonical form) and evaluation (planes plus
evidence generations) certificates are kept apart. A search certificate exists only for non-existence
(section 7). The key binds registry generation, canonical source, worlds and evidence generations.

- **Checking costs as much as building:** `check` recompiles. It guards identity and staleness and saves
  no work.
- **Gap:** the key does not bind the K0 revision, definition identities, limits or search universe.
- Compiler and checker have one author. K0 shadow comparison is the only separate reference.

## 6. Canonical families

Exact against enumeration on 320 of 320 rows after one defect (below). Sharing is large: 4.7×10²¹
members in a few thousand nodes at 4 worlds, and 19 derivation histories per canonical set
(`sparse8`, 48 worlds). But:

- At 48 worlds on `fresh-w4` most families have one member, so there is nothing to compress.
- Random families with 40 or more components and 24 or more points mostly exceed one million states.
- Up to size four, building the diagram is slower than enumerating from 8 worlds on.
- Replacing the flat levels with families saves 3% of search total on the unseen primary workload.

## 7. Expressibility and the semantic interval

- Identified (all admissible functions agree): `w4` 85/128, `deep6` 80/80, `deep7` 76/80, `sparse7` 1/80.
  Wherever identified, the cheapest programs also agreed on unobserved inputs.
- Corrupted observations (`forge-noisy7`): an unrestricted contradiction explains 4 of 80. A bounded
  obstruction, at median 17 observation points, was certified and rechecked on 40. The other 40 have no
  program and no certificate.
- The certificate costs about 16 ms a task, roughly 13 times the guided search that finds nothing.
- Choosing new worlds to split the survivors needed 4.2 added worlds against 6.4 at random (`sparse8`),
  2.1 against 4.7 (`sparse16`). Exposed data, one run.

## 8. Incremental repair

34,000 programs, unseen `deep7`, 15 rounds per case, 0 mismatches, stale certificates refused.

| New records | Repair / full flat recomputation |
|---|---|
| 1 | 0.26 to 0.33 |
| 4 | 0.55 to 0.68 |
| 16 | 1.17 to 1.45 |
| 64 | 1.31 to 1.50 |

Full recomputation takes about 0.4 ms; asking K0 would take about 85 s (extrapolated from a sample).
Building the family takes 1.4 s. K0 cannot retract, so withdrawal and changes of domain or scope mean
rebuilding.

## 9. Invocation and demand selectivity

The bounded probe (primitive levels first, then the library to cost 3, then primitive search) is what
makes the library affordable. Choosing per task between `S0` and `S1` with hindsight would give 0.688
geometric, 0.701 total: the headroom for a perfect selector. No selector from interval cardinalities or
demand budgets was built.

## 10. Factorial, unseen primary workload (368 tasks, median of 5)

| GO arm | Here | Search ms | Confirm ms | Sum ms | Correct |
|---|---|---|---|---|---|
| G0 | `G0`, K0 | 1097 | 1371 | 2467 | 326 |
| G1 | `G1`, K0 | 700 | 1359 | 2059 | 326 |
| V0 | `G0`, certified | 1097 | 38 | 1134 | 326 |
| V1 | `G1`, certified | 700 | 37 | 737 | 326 |
| (guided) | `S0`, certified | 579 | 37 | 616 | 326 |
| (guided, library) | `S1`, certified | 441 | 37 | 477 | 326 |
| F0 | `F0`, certified | 563 | 37 | 600 | 326 |
| F1 | `F1`, certified | 422 | 37 | 459 | 326 |
| 4 definitions, lazy | `L1`, certified | 7495 | 37 | 7532 | 325 |

`F0` and `F1` include guided search; families without it were not run. An eager comparator was not run.

Attribution (geometric / total): certified confirmation 0.298 / 0.460; guided search 0.837 / 0.779 with
K0 confirmation; acquired definitions given both, 0.758 / 0.775; families after that, 0.910 / 0.963.
Per-population tables are in `receipts/forge-arms-a001/analysis.txt` and `forge-adverse-a001/analysis.txt`.

## 11. Cold, warm and lifecycle

- Preparing history and the candidate library takes 13.6 ms; selecting the four definitions, 158 ms.
- Break-even for the candidate probe at 0.376 ms saved per task: about 36 tasks pooled, 9 on `deep7`,
  1 on five entities, never on `w4` and `deep6`.
- Certified figures are cold (a new body per task). Warm repeated queries are section 8.
- Peak working set: 49 to 56 MiB on `deep6`/`deep7`, 121 MiB on `wide7`; guided without library
  129 MiB there. CPU time was not measured apart from wall time.

## 12. Correctness, ambiguity, completeness

No unresolved task in the primary workload. The library arm matched `G0`'s survivor set and correct
count on all four primary populations. On `sparse7` it returns different survivors on 17 tasks and is
correct on 61 against 48: a preference for history-shaped programs, not more evidence. On `noisy7` no
arm finds a program.

## 13. Adverse controls and detected defects

Eight controls and three parity tests pass: forged status, exchanged support and opposition, wrong step
count and identity, other bindings, stale evidence, truncated worlds, oversized and quantified sources,
lost or invented family members, wrong minimum weight, equal observations with unequal meaning,
obstruction witnesses, truncated cover lists and a missed dependency.

Defect found: the family diagram counted the empty conjunction (`family-a002`, caught by comparison with
enumeration, fixed in `family-a003`). Not controlled: a changed registry generation, domain completeness,
search-universe identity. All controls have the same author as the code.

## 14. Scaling limits

- Guided search is slower than inherited search on five entities (1.46 total): many more literal covers.
- Guide effect also shrinks with few worlds.
- Families blow up with components and points (section 6).
- Always invoking the four definitions reaches 8.6× total on five entities.

## 15. Surviving organs

Certified bit-plane evaluation; literal-cover guide (deep, narrow domains); bounded probe over history
candidates; incremental repair below about ten changed records, with full recomputation above; interval
identification test; disagreement-chosen observations; bounded obstruction witness as a diagnostic.

## 16. Rejected mechanisms and negative findings

Always invoking the four selected definitions; lazy four-definition search; ZDDs for levels up to four;
flat families as a speedup; obstruction certificates as a speedup; certificate checking as cheaper than
building; the guide on wide domains; acquisition as an explanation of the `dual7` gain.

## 17. Headroom

- Search is now 94% of the certified guided arm's time.
- A perfect per-task selector: 0.688.
- `dual7`: the history lacks disjunctive shapes that random draws supply, so a candidate vocabulary with
  both connectives is the obvious test.
- A guide that skips itself when covers are numerous would remove the wide-domain loss.

## 18. Frozen kernel

No modification is requested. K0 repeats world-invariant work per query (section 1); a prepared-query
entry point (admit once, evaluate many contexts) would remove it. The alternative is the external body
kept in shadow, which costs nothing in trust. Relying on the external body for acceptance would make it
trusted code; it is not qualified for that.

## 19. Next contract

Justified, as development: test whether the gain survives targets **not** drawn from the history's own
template generator, with a random-definition arm that keeps the connective preregistered, and with a
candidate set between 4 and 109. Without the first, the gain may be a property of the generator. No
terminal execution is proposed.

## Limits of this report

- History and targets come from one template generator: the recurrence is built in.
- The random-definition control also redraws connectives, so it is not matched on them.
- One machine, one operating system.
- Literature positioning is from background knowledge, not a search. The ingredients are established
  (Belnap–Dunn connectives, rough-set discernibility and reducts, extension of partial monotone
  functions, ZDDs, version spaces, certified compilation, self-adjusting computation, library learning);
  no novelty is claimed.
- No sibling-lab code was used.
