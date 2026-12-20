# THIST · TR01 · Greenfield VII · R06-P · Pathfinder

**The art of searching multiple realities: adaptive sufficient-observation search.**
Campaign `thist-tr01-gf-07-pathfinder-v01`, 2026-12-13. Qualification **HOLD**. Authority: proposed evidence.
Review: AI only (Claude Opus 5.5, one agent). This is exploratory evidence. It was not adjudicated by a human
and not independently verified. GPT-6.2 High (Sol) was not available and **was not consulted**; the
escalation packet is in `docs/ESCALATION-PACKET-SOL.md`.

Every number below comes from a file in `results/`. `docs/CLAIMS.md` tests each headline claim against those
files. Attempts that failed or were superseded are listed in `docs/ATTEMPTS.md` and registered.
Claims: 20 of 21 held. C16 (a one-edge structural move keeps the certificate in more than 20 % of moves) is
**rejected** by the post-hoc move-kind split (§7) and stays in the ledger. The frozen confirmation passed all
seven criteria (§9).

## 1. What was asked and what was done

The question: given a structural tree, an admitted population of occurrences with semantic anchors, and a warped
route field D(p, x), how little must a search observe to return a *certified* distinct-identity top-k, and
when does each organ pay? Everything runs in native Rust on the CPU, single-threaded, timed as the minimum of
repetitions. The actual First Breath 4-bit codec and kernel are used (`phoenix-turboquant-owned`, unmodified).
No new embeddings were made; admitted anchors were reused.

| track | done | main files |
|---|---|---|
| §3–5 inheritance, custody, archives | 11 Notebook records recovered and digest-checked; GF06 custody verified; companion archive replayed | `inheritance/`, `docs/RECONCILIATION-GF06.md`, `results/s0/` |
| §4 reconciliation | timing denominators, 444 refused spans, verifier contract | `docs/RECONCILIATION-GF06.md` |
| S2-1 census | anatomy of every development query; phase diagram | `results/s2/census-dev.json` |
| S2-2 competitive acquisition | exhaustive, scan, relaxed, single ball, incremental ball, grouped transforms, two-stream fusion, planner | `native/src/search.rs`, `results/s2/` |
| S2-3 scoped semantic acquisition | First Breath frontier, per-row interval, scopes 0.1–50 %, subtree regions | `native-fb/`, `docs/FB-BOUND.md`, `results/s3/` |
| S2-4 typed search and hypotheses | graph × automaton, A*, bridges, real tasks, crowding | `native/src/bin/p_typed.rs`, `results/s4/` |
| S2-5 persistent search | immunity, outsider frontier, skipped readers, stale-outsider sequence, query motion | `native/src/persist.rs`, `results/s5/` |
| §38 planner, §41 controls, confirmation, reproduction | frozen contract, fresh seeds | `docs/CONFIRMATION-CONTRACT.md`, `results/confirm/`, `results/reproduction.json` |

Not done: semantic cells (optional, §S2-3), filtered approximate-nearest-neighbour libraries other than First
Breath, hardware-certified rounding. Search Study I, the original Search Study II and Frolic camp00 archives
were not on this machine. Their results were not replayed; the stale-outsider sequence was rebuilt from the
GO text.

## 2. Reconciliation of GF06 (§4)

See `docs/RECONCILIATION-GF06.md`. In short:

- **9–50×** is GF06's *per-edit serve* ratio of the immunity control over the front-built lower-bound cache,
  on the two n = 100k loads where edits reach the rankings. Over build plus 40 edits it is 5–8×. On remote
  loads the cache is slower than immunity (down to 0.22×). "Per-edit caching cost" inverted the meaning.
- **444 refused spans** are the depth-0 spans. GF06 read GF02's hybrid rows, whose radius encodes depth, so
  those rows had radius 0 and no direction. Their canonical Gemma anchors are unit vectors. GF07 admits all
  5,040 spans.
- **1.22e-4 vs 2.0e-10**: GF03's two f64 frame-distance paths agree at 2^-13 and are both wrong; the
  certified value is 2.0e-10. It does not involve the route certificate.

## 3. S2-1 · the anatomy of a query

448 development queries (synthetic binary and irregular trees of 8,191 and 65,536 nodes with 32 or 1,024 wells;
GF02 real tree with 5,040 spans), four scales e. Phase diagram against ρ = U_k / (ecc · e)
(`results/s2/census-dev.json`):

| ρ_ecc | n | competitive ball (median share of nodes) | ball beats relaxed scan | ball / relaxed time | queries with a direct winner |
|---|---|---|---|---|---|
| < 0.25 | 131 | 0.2 % | 100 % | 0.02 | 82 % |
| 0.25–0.5 | 62 | 4.3 % | 98 % | 0.14 | 52 % |
| 0.5–0.75 | 76 | 16.7 % | 74 % | 0.75 | 33 % |
| 0.75–1 | 68 | 20.4 % | 38 % | 1.11 | 7 % |
| ≥ 1 | 111 | 100 % | 4 % | 1.30 | 0 % |

The regime is set by U_k relative to the eccentricity, as the Search Study expected. The **real GF02 span
queries sit in the weak regime**: median ball share 88.6 % against 1.5 % for the synthetic populations.
Structural seeds give U close to U_k (median U_seed / U_k 1.14); semantic seeds are far worse on synthetic
data (3.8) and close on real data (1.13).

## 4. S2-2 · the stateless portfolio

All arms are exact: 0 mismatches against the exhaustive arm on every development query
(`results/s2/search-dev.json`, `planner-dev.json`) and in 400 seeded randomized cases with duplicate
occurrences, coarse ties and scopes (`native/tests/controls.rs`).

- The **exhaustive** arm costs one traversal per well: 32 → 1,024 wells multiplies its time by about 17–23.
  The **relaxed scan** (one structural traversal, one bound per occurrence, exact evaluation in bound order)
  stays flat: about 3 ms at 8,191 nodes and about 30 ms at 65,536 nodes, whatever the number of wells.
- The **single competitive ball** is the best arm when ρ is small: 0.02–0.6 ms against about 3 ms. In the
  weak regime it pays the traversal and loses (about 1.2–1.4× relaxed).
- The **incremental ball** (stop when the next structural distance alone is excluded) beats the single ball in
  the middle band (bin8191 diffuse e = 0.25: 0.41 against 0.79 ms; clustered e = 0.05: 1.48 against 4.22 ms)
  and is 1.2–1.4× slower in the weak regime (`results/s3/fb-quick.json`).
- **Grouped transforms** and **two-stream fusion** (TA, ratio 1, 8 or adaptive; prefix-envelope unseen bound)
  are exact and match the relaxed scan within about 10 %, but never approach the ball where it wins. The scan
  they must pay for dominates their cost.
- The **planner** (§38): structural seeds give U₀; the ball's nodes are collected with an abort at a cap; a
  small ball runs the ball arm, a large one the relaxed scan. The cap was chosen on development cells by a
  rule written before the sweep: 25 %. Median regret 0.98 over min(relaxed, ball), maximum 2.38, maximum
  2.09 over the relaxed scan. The worst cells are GF02 document identity. The first planner (map-based probe)
  is attempt a004.

## 5. S2-3 · scoped semantic acquisition with the actual First Breath codec

`docs/FB-BOUND.md` derives a per-row angle interval for the 4-bit codec:
|t − s| ≤ η + r √(1 − s²), widened by the kernel's lookup-table rounding. A *frontier* follows from it. The
kernel's top-K′ score τ gives one angle floor θ₀ for every row it did not return, and the structural route
bound then excludes those rows wholesale.

- The interval held on every audited row (169,576 checks on the quick set; confirmation below). The first audit
  had 2 violations, both self-matches with s = 1.00000004, which is attempt a002.
- The kernel scores from the 8 live FOX First Breath payloads equal GF07's re-encoding of the raw admitted
  vectors bit-for-bit on 63,728 of 63,728 rows.
- The interval is wide (median width 0.31–0.34 in cosine), because 4-bit residuals are about 0.13. The
  frontier therefore pays only in the **middle regime**. bin8191 at e = 0.05: frontier 1.1 ms against relaxed
  2.7 ms and ball 3.1 ms. GF02 spans at e = 0.05: 1.2 against 2.0. Where structure is strong the ball wins
  (0.02 ms). Where it is weak and the population is a flat star (FOX), every row must be touched and the
  frontier (8.7 ms) loses to the relaxed scan (6.6 ms).
- First Breath top-32 with exact rerank (approximate class) has recall 0.0–1.0 depending on regime. It is
  never certified.
- **Scopes** (0.1, 1, 10, 50 % admitted; random bitmaps, subtree unions near and far from the query, and
  overlaps; `results/s3/scope-dev.json`): the exact scoped scan follows the admitted set (0.05 ms at 0.1 %,
  1 ms at 50 %). The First Breath kernel has no scope pushdown, so it costs the full population every time.
  Post-filtering its top-512 keeps 5–35 % of the exact top-10 at 0.1 % admitted (cell means). Subtree-region exclusion
  (Euler intervals with the frontier floor) is exact and slightly cheaper than the row frontier.

## 6. S2-4 · typed search, hypotheses and occurrences

**Authority versus priority** (`results/s4/typed-dev.json`). On the GF05 dependency population (1,699 nodes;
contains and depends-on edges), three automata define which typed paths are admissible: dep+, up*·dep·down*,
and dep_any+. On the product graph, A* with the untyped distance as heuristic (admissible because every
typed path is an untyped path) agrees with Dijkstra on all 200 tasks per automaton and settles 10–72 % of
Dijkstra's states. A beam that lets semantic similarity *decide admission* (refusing intermediates below
cosine 0.3) loses 84–97 % of the targets behind a low-similarity bridge. Priority may order the search; it
must not prune it.

**Real informational tasks** (the 28 phoenix-hybrid-01 H0-scale development queries, labels written before
this campaign; 24 non-abstention). Queries have no structural anchor, so hypotheses are recruited from the
best semantic span. Document recall@10 is 0.938 for semantic order alone and 0.958 for one recruited anchor
or a union of three (e = 0.25 or 0.05), a gain of one query. On this suite structure adds little: semantic
order is already near the ceiling. n = 24, so no inference is drawn. The union of three hypotheses computed
through the certified organs equals the direct union in 84 of 84 checks. Anchored hypotheses are not
available for these queries and were not invented.

**Occurrence crowding.** An occurrence top-10 holds a median of 7 distinct documents (minimum 3), and a
median of 14 occurrences must be read to reach 10 documents (maximum 23). Distinct-identity ranking is
therefore not optional. The truncated-occurrence instrument is caught by the controls.

## 7. S2-5 · persistent search

`native/src/persist.rs`, `results/s5/persist-dev.json` (summary `results/s5/persist-dev-summary.txt`). Four
populations, edit streams of 120 edits (remote, mixed, local), 12 readers reading after every edit or with
probability 0.2 (skipped revisions), two scales. Every read is checked against a fresh canonical scan.

- **Immunity only** (reuse when every pending edit is structurally out of reach) and the **stateless**
  baseline are the mandatory references. **Outsider frontier** adds repair: it re-evaluates every occurrence
  of the ranked identities, resolves outsiders whose route through a decreased or added well can fall below
  the stored floor (one pruned ball per such well), lowers the floor for immune decreases, and falls back to
  stateless recomputation when the floor no longer separates (circuit breaker).
- Stateless, immune and frontier engines: **0 wrong reads and 0 invalid floors** in all 48 development
  cells.
- Frontier against immunity, lifecycle time: 1.0–16× faster where edits reach the rankings (bin8191, irregular
  trees at e = 0.05, GF02). It is slower (0.75–0.96×) in all 12 irregular-tree cells at e = 0.25, where
  immunity alone already serves 73–100 % of reads.
- **Broken controls are caught.** The stale frontier (never lowers its floor, ignores decreases) returned
  wrong rankings in 47 of 48 cells. The latest-entry-only reader returned wrong rankings at cadence 0.2 in 19
  of 24 cells and never at cadence 1, as expected: it fails only when a reader skips.
- **The stale-outsider sequence** reproduces exactly: A = 1.079444 wins over B = 3.605551; a remote well
  takes B to 2.098889 without changing the winner; removing A's well gives A = 2.6 and B must win. The
  frontier returns B, immunity returns B (it recomputes), and the stale control returns A.
- **Query motion.** D is 1-Lipschitz in each route length and W-Lipschitz in θ, so a move of δ edges and
  α radians changes every value by at most δe + Wα. The ranked set is unchanged if 2(δe + Wα) < f − U. The
  computed angle of f32-normalised vectors is not a metric. The rule needs a slack of
  3 · acos((1 − η)² − 1e-13), and a test caught the original 4e-8 slack (attempt a003). **Result (post-hoc,
  attempt a008): motion reuse almost never fires.** A labelled follow-up on a fresh seed counted moves by kind.
  No one-edge structural move kept the certificate (0 of 1,950), nor any combined move (0 of 1,967); semantic
  moves kept it in 47 of 5,713. Only null moves (the query did not change) were reused, 1,890 of 1,890. The
  census explains why: the gap f − U between the k-th and (k+1)-th identity is a median 2–13 % of one edge
  length (`results/s2/search-dev.json`), and the rule needs more than two. The rule is sound (0 wrong reads,
  0 invalid floors), but at these population densities it has no economic value.

## 8. Certificates, numerics and controls (§39–41)

- **Certified** (exact real-number argument, f64 evaluation with a 1e-12 relative guard, integer lengths
  times one scale): every exact arm, the frontier engine, motion reuse.
- **Certified under stated numerical assumptions**: the First Breath frontier (f32 rotation error, kernel
  arithmetic; `docs/FB-BOUND.md`).
- **Approximate**: First Breath top-K′ with exact rerank, post-filtered scopes. Recall is reported, with no
  certificate.
- **Unresolved**: none returned. Every certified arm resolved every query.
- GF06's outward-rounded interval verifier is carried unchanged in `native/src/iv.rs` (`route::Warp::f_iv`).
- Broken instruments, each caught by the same comparison that passes the correct arms: occurrence truncation,
  envelope-as-dominance, 20 % omission in a pseudo-ANN, wrong m* (max warp), the stale frontier, the
  latest-entry reader, and the 4e-8 motion slack.

## 9. Confirmation (frozen contract, fresh seeds)

Contract `docs/CONFIRMATION-CONTRACT.md` (SHA-256 `95d8501cdc26236188dca18413cf1a08c862063ce60dd95a5086857f3be5cf8d`), frozen with the hashes of 23 source files and 5
binaries in `receipts/CONFIRMATION-FREEZE.json` before any confirmation output existed. Seeds never run before. Run
2026-12-14 04:30–04:48 UTC (`results/confirm/`). Verdict `results/confirm/verdict.json`: **all seven criteria passed.**

| criterion | required | observed |
|---|---|---|
| K1 exactness | 0 mismatches, 0 invalid floors | 0 and 0 over 12,990 arm runs (search, First Breath, scopes) |
| K2 First Breath bound | 0 interval violations; FOX live identical | 0 of 1,017,456 row checks; 63,728 of 63,728 live scores identical |
| K3 persistence | 0 wrong reads; broken controls caught; stale-outsider | 0 wrong or invalid in all 48 cells and all motion moves; stale frontier caught in 30 of 32 non-remote cells; latest-entry reader in 20 cadence-0.2 cells; sequence correct |
| K4 planner regret | median ≤ 1.25, max over relaxed ≤ 2.0 | median 0.98, max over relaxed 1.92 (max over min(relaxed, ball) 2.67, GF02 document identity) |
| K5 frontier economy | not slower than immunity in ≥ 75 % of local/mixed cells at e = 0.05 | 16 of 16 |
| K6 typed search | A* = Dijkstra distances; A* ≤ Dijkstra states; beam misses > 50 % of bridges | 600 of 600 agree; states 805/1,850, 603/864, 1,149/13,452; beam found 16/416, 19/91, 253/8,333 |
| K7 tests | all pass | 6 of 6 tests (plus empty harnesses) |

Outside the contract, the confirmation also shows the following. Frontier against immunity in lifecycle time
ranges from 0.86× to 29× over all 48 cells; it is slower in 9 cells, all where immunity alone serves almost
every read. The confirmation's motion section reported 927 reuses. The post-hoc split (§7, attempt a008)
shows that all of them were steps in which the query did not move: in the "structural" condition the query
took a one-edge step only half the time. Criterion K3 asked only for correctness of motion reuse, and that
holds. The reuse count must not be read as evidence that motion reuse pays.

After the confirmation, two files were changed for the post-hoc follow-up: `native/src/persist.rs`
(`motion_alpha` returns 0 for a bit-identical query vector) and `native/src/bin/p_persist.rs` (move-kind
counts, a motion-only set). The exact files that ran in the confirmation are kept in
`native/frozen-confirmation/`, and their SHA-256 values match `receipts/CONFIRMATION-FREEZE.json`. All tests
pass after the change.

## 10. Reproduction

`scripts/reproduce.py`, `results/reproduction.json`. The quick sets of all five drivers were run with the
frozen binaries; both crates were rebuilt from an empty target directory and the same sets were rerun. All 12
steps exited zero. Every non-timing field is identical in all five outputs. The rebuilt binaries are not
byte-identical to the frozen ones (the target directory path is embedded); their behaviour is. Same machine,
toolchain and author: this is not an independent reproduction.

## 11. What this does not show

- No production readiness, no deployment, no change to any live First Breath file or index (the live FOX
  payloads were opened read-only).
- No task-quality claim beyond 24 development queries. No held-out or protected (H1) data was read.
- Timings are from one machine shared with another session's processes, single-threaded.
- The First Breath bound is audited, not hardware-certified.
- Same author for development, confirmation and reproduction.

## 12. Successor work (not started)

R07 or any successor needs its own GO. Candidates the evidence points to: a scope-aware First Breath kernel
(pushdown of admitted bitmaps or subtree intervals); a planner that uses the incremental ball and a ρ
estimate; GF02-scale persistence with real edit logs.
