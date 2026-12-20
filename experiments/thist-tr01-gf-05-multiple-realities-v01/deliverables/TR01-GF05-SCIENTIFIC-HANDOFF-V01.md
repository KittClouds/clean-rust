# TR01 · Greenfield V · R04 Multiple Realities · scientific handoff

Exploratory research · authority: proposed · qualification: HOLD · review: AI only.
No consultation with another model or reviewer took place. No production system, live graph or protected material was touched.

## Supported

1. **One identity can take part in several independent realities** without copying its semantic anchor: separate reality, occurrence, membership state, coordinate, revision and transition objects, published atomically.
2. **Dimension two should be recognised, not searched for.** Either two linear extensions or a checkable forcing chain; exact against brute force up to eight elements.
3. **Sufficient and cheap indexes usually exist below the closure**, but "narrow or wide" does not choose among them. Tree-cover intervals are the strongest general baseline; sparse thresholds win on some wide, tree-like orders; dense thresholds win on narrow ones. The break-even `w < N/16 − 2` holds for dense 16-bit thresholds only.
4. **Exact frame alignment needs only reflections** (derivations 1): rational, at most `rank` of them, with a complete statement of the ambiguity and of when a proper solution exists.
5. **A cycle test localises a single fault to its series class and no further** (derivations 2).
6. **Revision safety can follow polarity**: cached "yes" survives insertions, "no" survives deletions.
7. **Absence can be a point**: the anchored extension keeps a metric without moving any present distance.
8. **Real recorded relations are not interchangeable.** Lineage here is essentially one chain; both crate dependency graphs need at least three dimensions; containment has thousands of shared objects; containment plus dependency between crates has cycles.

## Rejected or limited

| mechanism | finding |
|---|---|
| two-dimensional coordinates as a general DAG encoding | fails on standard examples, random DAGs, trees with a few extra edges, both real dependency graphs |
| random-extension search for a realizer | does not finish even where two extensions suffice |
| chain-tight source maps as storage | exact, same size as thresholds, need the closure |
| partial realizers | a negative filter only; strength varies from 50% to almost all |
| a product distance over shared factors | not a metric once factors are missing |
| closest-pair distance between occurrence sets | not a metric |
| determinant or representative-point cycle checks | miss rotations and boosts |
| unpivoted floating-point reflections on noisy data | wrong component whenever the reflection count is odd |
| incremental chain covers without re-covering | stay exact but drift to several times the fresh width |
| chain maintenance as the default under mutation | the plain closure is often as fast or faster at n ≤ 8192 |

## Against the inherited Study I and Pass II

Rebuilt with this campaign's own code and seeds, because the archives were unavailable. Agreement is consistency, not replay.

| inherited claim | here |
|---|---|
| standard examples have dimension n; dimension two is polynomially recognisable | agrees; recogniser uses forcing classes, not Pass II's integer program |
| naive random realizers should not be the default | agrees |
| 16-bit threshold tables were all larger than the packed closure (n ≤ 512) | agrees for dense tables on wide orders; sparse thresholds and tree-cover intervals go below the closure, which Pass II did not measure |
| chain-tight maps give an atlas of about half the width; no economics claimed | agrees; measured storage equals the thresholds |
| product over shared factors and closest-pair distance are not metrics; Hausdorff is | agrees |
| insertion delta, extension invalidation, stale positives after deletion | agrees: zero delta mismatches, same pattern of stale answers |
| equal Gram matrices suffice for exact alignment; ambiguity of dimension m+1−r | agrees, and adds an explicit rational construction by at most r reflections |
| unconstrained noisy linear solve is not a valid isometry fit | agrees; its error scales with noise/separation at moderate noise |
| a cycle witness is not attribution to a culprit | agrees, and states exactly how far one fault can be localised |

## Open questions

- A persistent structure so that a structural edit does not copy the reality.
- When to re-cover or merge chains, and at what measured cost.
- An exact or certified index for orders that are both wide and dense in reachability (the standard example leaves only the interval index).
- Estimating a transition from noisy, clustered landmarks with a stated region of validity, not only a residual.
- Which evidence should break a symmetric landmark correspondence.
- Admitted edge exports for research lineage, artifact derivation and computational inheritance.
- Whether the sketch bounds pay for themselves when factors are genuinely expensive to acquire; here they were cheap.

## Boundaries

- Reference archives named in the GO were unavailable; nothing here replays them.
- Fresh-family confirmation uses post-lock constructions with answers known from theory, written by the same author in the same session.
- Timings are single runs on a shared Windows workstation.
- R05 and R06 were not started.

## Preservation and registration

- Branch `thist-tr01-gf05-snapshot-2026-12-13` (local only, not pushed, not merged), base `98b972fd8da0bb30c3ab195fb57d70571804daae`.
- Scientific commit `6fe464309c052201c6d6a8ed9eba28c23397c743`, tree `2472f7122c85b564a593c6f7285a4f079b4c6b87`, 66 files, all blobs checked against the manifest.
- Preservation manifest SHA-256 `184d09767281e89a900bdc5bd7c014707143458c56cd85daccfbda265e4ae356`.
- Every Library receipt returned `verified: true`; revisions and digests are in `receipts/REGISTRATION-GF05.json`.

| attempt | Notebook record | digest (first 16) | Library run |
|---|---|---|---|
| a001 | `research-run-thist-tr01-gf-05-multiple-realities-v01-development-a001` | `e92f639600e4eba5` | `research:run:thist-tr01-gf-05-multiple-realities-v01:a001:11244d40c5d5aab0295c` |
| a002 | `research-run-thist-tr01-gf-05-multiple-realities-v01-fp64-reflections-a002` | `1b9e7f626383aae2` | `research:run:thist-tr01-gf-05-multiple-realities-v01:a002:02a9f924e353e6be8277` |
| a003 | `research-run-thist-tr01-gf-05-multiple-realities-v01-confirmation-a003` | `85aa50d538f42d7b` | `research:run:thist-tr01-gf-05-multiple-realities-v01:a003:2de323201a04aba17829` |
| a004 | `research-run-thist-tr01-gf-05-multiple-realities-v01-reproduction-a004` | `1dc520b7ca012d19` | `research:run:thist-tr01-gf-05-multiple-realities-v01:a004:976f79d171e0cecef398` |
| a005 | `research-run-thist-tr01-gf-05-multiple-realities-v01-reproduction-a005` | `168028495cf05c44` | `research:run:thist-tr01-gf-05-multiple-realities-v01:a005:c8fac5446d8feeea4ef3` |
| a006 | `research-run-thist-tr01-gf-05-multiple-realities-v01-closeout-a006` | `d2139436f2ea50c1` | `research:run:thist-tr01-gf-05-multiple-realities-v01:a006:e29a56fd4d000823acdb` |

## Obligations that remain

- If the scientist's two reference archives can be supplied, replay them against this code; their digests are unverified here.
- An independent review of the derivations and of the claim checks.
- The checkout commit `531e4024` is needed to regenerate the real relations; it is not part of this branch.
