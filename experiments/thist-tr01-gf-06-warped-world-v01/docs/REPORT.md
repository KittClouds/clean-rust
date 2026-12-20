# THIST TR01 · Greenfield VI · R05 "The Warped World"

Campaign `thist-tr01-gf-06-warped-world-v01`. Exploratory. **Qualification HOLD.** Produced and checked by one AI
engineer (Claude); no human adjudication and no independent review. Numbers below are recomputed by
`scripts/claims.py` (see [CLAIMS.md](CLAIMS.md)). Derivations: [DERIVATIONS.md](DERIVATIONS.md). Failures:
[ATTEMPTS.md](ATTEMPTS.md).

## Short answer

A warped forest with vertex wells can be edited and observed exactly and cheaply. What makes it economical is
mostly ordinary: an immunity test that needs no cache, a theta-independent front pass, and Pass III's lower-bound
transport. The geometry showed **no retrieval benefit** on any task tested here.

## 1. Inheritance

GF05 was taken as base (tip `5c83f92993ee480052860ca4d797fca5eb83352a`); GF02 to GF05 organs are unchanged, and the
GF03 native crate was checked byte-identical to the base before being used as a dependency. The scientist's three
reference archives (SHA-256 `5c1cee89…`, `a7d93cc9…`, `027c5d2f…`) were not found on this machine. Everything here
is therefore a **reconstruction from the written mathematics, not a replay**.

## 2. Numerics and certificates (R05-A)

- A route certificate using only `+ - * / sqrt` with outward rounding had 0 enclosure failures against 140-bit
  rationals on 3000 routes, relative width at most 3.8e-15, at 0.6 us per case against 1.1 ms for the rational
  verifier. Under 1500 deliberately bad proposals it never lost containment; infeasible multipliers and incomplete
  allocations were refused.
- A plain f64 dual evaluation is not a certificate: it landed above the certified upper end 1293 times in 3000.
- **Correction to Pass III.** `ln D' >= ln a + ln D` applied to the half-angle log representation is not a lower
  bound (sinh(ax) <= a sinh x). It is a valid upper bound. It excluded the truth at all 27 sweep points. The
  correct transport is used instead.
- Exact cancellation of a shared word prefix gives certified relative distances to depth 1500 at 96 bits. The GF03
  word-level compiler loses them (error of order 100 at depth 100, NaN from depth 400) because float R^T R is not
  the identity. This concerns the word-level compiler only; GF03's tree observer cancels structurally at the LCA.
- Compiled and uncompiled float paths can agree and both be wrong. Agreement is not a certificate.
- The intrinsic path envelope held in 150 of 150 trials (median 1.44 times the actual change). The naive sum of
  parameter changes failed in 122, by up to 2066 times.

## 3. Warped forest (R05-B)

- The front DP equals enumeration on every population; fronts stayed small (at most 6 entries in that study,
  8 in the reattachment study).
- The dwell filter is safe and weak: it retained 91,402 candidates of which 65,514 did not improve anything.
- Heterogeneous routes: smaller length with smaller minimum warp does not imply dominance (counterexample kept).
- Two exact order certificates were added (warp tail; increasing concave order). The outward-rounded warp tail
  certifies 269 of 600 pairs at 0.2 us; a 32-cell grid certifies 347 at 13 us. A cheap first filter, not a
  replacement. The exact concave order is incomparable with the grid (2 pairs the grid misses, 29 it misses).
- Continuous bounded fields: flow capacity at a C2 isolated minimum is infinite (logarithmic divergence), finite
  for cusp exponent below 2. Step enclosures converge (width 0.0018 at 4096 cells). A layered Dijkstra, which
  knows nothing about the formula, never went below it (gap 0.05% at 96 fiber levels).

## 4. Continued validity (R05-C)

- **Witness floor (new here).** Every well term depends on one well, so an edit replaces one term. Keeping two
  exact witnesses and a floor per pair gives exact repair; pure decreases never unresolve a pair.
- All sound engines returned exactly the recomputed ranking in every sequence, including adversarial ones.
- **Immunity does not validate caches.** The control that assumes it does was wrong 0 times on six random
  workloads and 126 times under a three-step adversary (284 on fresh seeds). Random edit streams do not test this.
- **A bug the sequences missed.** Both engines checked immunity only for the newest edit, so a reader that skipped
  an observation could accept a stale ranking. A test with lagging cursors found it; fixed (F-05).
- Portal front: exact for all 4560 pairs inside moved subtrees while 1137 global distances changed. Restricted and
  global distances can differ after an external shortcut moves; the restricted value then stays put.
- A net revision ratio gives envelopes of mean width 1.04 against 6.75 when ten ratios are chained.

## 5. Field, publication and lifecycle (R05-D)

Timings on this machine, **with another laboratory's single-threaded run active throughout** (`r05d-load.txt`).

- Skipping immune edits with no pair cache already cuts serve time 4 to 7 times against stateless front
  recomputation (n=100k, central and mixed edits).
- Pair-bound caches gain a further 9 to 50 times over that control, at 10.2 MB (lower bound) or 25.6 MB (witness)
  for 8 queries over 100k candidates.
- Build caches from one front pass: about 0.45 s at n=100k with 1000 wells instead of 31 to 34 s of per-pair
  scans. With front-built caches the break-even against stateless recomputation is about one edit; with scan-built
  caches it was 65 to 100 edits.
- **Witness floor against lower-bound transport: not a win.** It does fewer itinerary evaluations in adversarial
  and central loads, but median serve time is 1.33 times that of lower-bound transport (range 0.53 to 1.72) at 2.5
  times the memory. Recommended configuration: immunity + lower-bound transport + front build. Witness floor stays
  as an option for adversarial churn.
- Publication per update at n=1M: dense copy 2249 us, chunked copy-on-write 29 us, persistent radix 1.8 us. At 10k
  they are within about 1.5 us of each other in this run, and dense varied from 2 to 19 us between runs. The reported `chunk_payload_unique` counts the shared initial chunk
  once; a populated field retains `8n + 20 x 2048` bytes over 21 generations, against `168n` for dense.
- Atomic snapshot publication: 0 mixed reads in 613k; the torn control produced 267k. A synced 12-byte delta cost
  2.1 ms against 3.7 ms for a full 800 KB snapshot on C:.
- The adaptive reseed selector is exercised by tests but never triggered in the measured workloads, so its economic
  value is unmeasured.

## 6. Real structure and semantic acquisition (R05-E)

- GF02's 8,488-node AST tree with its span anchors: every engine exact. 444 of 5040 spans are stored as zero
  vectors (Poincare radius 0); they have no direction and are refused. The warped top 10 overlaps the angle order
  by about 0.12 and the tree order by about 0.67: with unit edges and W=3, structure dominates. No labels exist for
  this arm, so nothing is claimed about which order is better.
- Actual Phoenix TQ4 codec, 15,932 foxglove vectors, 200 dev queries. A deterministic angle interval from one
  residual norm per row (derivation D5) held in 3,186,400 of 3,186,400 checks. **It is too loose to pay**: 37% of
  rows survive at 4 bits and 100% at 2 bits, while the f32 exact scan takes 2.6 ms and the codec's own scan 0.48 ms
  with full top-10 recall at 64. An empirical band keeps 0.14% of rows but certifies nothing.
- Title retrieval, weights chosen on dev, reported on selection, held-out never scored. Resource-context product:
  +0.014 MRR@10 on foxglove, 95% interval [-0.002, +0.033]; zero on the other two, which are saturated. The
  recruited-anchor tree arms are identical to cosine, which follows from their construction (D6). **No quality
  claim.**

## 7. Organs

| organ | disposition | evidence |
|-------|-------------|----------|
| Outward-rounded route certificate | keep | A1, A2 |
| Exact rational verifier | keep as reference | A1 |
| Prefix-cancelling frame observer, intrinsic envelope | keep | A4, A5 |
| Tagged log distance observation | keep, with the corrected transport | A3 |
| Front DP forest observer | keep; also the right way to build caches | B1, D4 |
| Query immunity | keep; the largest single saving | D2 |
| Lower-bound transport (Pass III) | keep, fixed for lagging readers | C1, D3 |
| Witness-floor repair | optional | C1, D5 |
| Exterior portal front | keep, homogeneous W only | C3 |
| Warp-tail order certificate | keep as cheap first filter | B4 |
| Chunked copy-on-write publication | keep for large fields | D6, D7 |
| TQ4 angle bound | reject as an acquisition step | E3 |
| Dwell filter as a selector | weak | B2 |
| Warped retrieval | no benefit shown | E4 |

## 8. What this does not show

- No independent review; the Python reference has the same author as the Rust.
- No habitat-permeability or bridge-mediated tasks (R05-E regimes I and II): no independently labelled data with
  that structure was available. GF05 membership relations and the 951-node tree were not used.
- No region index or tube aggregate, no anisotropy, no heterogeneous portal elimination.
- Forest lengths in every exactness test are dyadic (unit or quarter-integer). For arbitrary lengths the front and
  scan paths may differ in the last bit, so ranking equality at ties is not established.
- Concurrency was tested with one writer and three readers on one machine; this is not a memory-model proof.
- Lifecycle timings are single runs under background load.
- GPT-6.2 High was not consulted; no obstruction required it.
- A full rebuild and rerun reproduced every non-timing field (`results/reproduction.json`): same machine and
  author, so this shows determinism only.
