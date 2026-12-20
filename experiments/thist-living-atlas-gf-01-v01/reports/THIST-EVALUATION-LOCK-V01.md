# THIST-EVALUATION-LOCK-V01

Campaign `thist-living-atlas-gf-01-v01` · Greenfield I · Authority: proposed · Qualification: HOLD

Frozen on 2026-12-13 **before any basis was fitted or any held-out query was scored**. Later changes require a new lock version. Nothing in this lock was tuned on held-out results.

## 1. Admitted populations

All populations share one numerical space: `dfc27a77c95d1d329cb432fe04f8de45e261506969755900a581cd66d43f598a`. Its producer is `phoenix-embed/jina-embeddings-v5-text-nano-retrieval`, with configuration `61d7b3f6…0910`, 768 dimensions, `unit_l2` normalization and `inner_product_f32` scoring. Populations were read only, and every passport digest was verified (`results/T00-CENSUS-RAW-V01.json`).

| Id | Rows | Source | Partition unit |
|---|---:|---|---|
| FOX | 15,932 | Hall books A–H (8 First Breath generations, concatenated in book order) | Hall segment resource (576) |
| LIB | 512 | Live R03 Library generation | Library document (512) |
| NB | 512 | Live R03 Notebook generation | Notebook record (512) |

`foxglove-r03-live` (4 rows) is censused only. Populations are never mixed in one index. Cross-habitat use is limited to the declared shift controls (§5).

## 2. Partitions (lineage-grouped)

Each source resource is assigned by `u = sha256("thist-living-atlas-gf-01-v01|partition|" + resource_id)` → dev `u<0.5`, selection `0.5≤u<0.7`, held-out `u≥0.7`. Every row and every query inherits its resource's split. PHOENIX H1 and other protected packets are not used.

## 3. Query families

| Family | Construction | Role |
|---|---|---|
| `TQ` | Record title (Hall code prefix removed), embedded by the live encoder with `EmbedQuery` | Primary natural query population |
| `TD` | Same text, embedded with `EmbedBatch role=Document` | Role-shift control |
| `DQ` | Held-out document rows used as queries (FOX: 300 rows chosen by `sha256` order; LIB and NB: all held-out rows) | Distribution-shift control |

Title admission rule: at least two alphabetic tokens of 3+ letters, no file extension, and exact duplicate titles removed. Admitted counts (dev / selection / held-out): FOX 271/102/143, LIB 61/23/37, NB 253/99/160.

Semantic proxy: **known-item**. The target is every row of the titled resource. It is deterministic, non-AI and not human-adjudicated, and it is labelled exploratory. It measures whether a title retrieves its own source, nothing more.

## 4. Fitting rules

- Bases, centers, charts and query moments are fitted on **dev** rows and **dev** `TQ` queries only. Every row of the population is then encoded, so coverage stays complete.
- Charts: spherical k-means on dev rows (seed 20261213, 30 iterations). Each row is assigned to its nearest normalized center, and the chart center μᵢ is the mean of its dev rows.
- B2/B4/B7 basis: PCA of the chart's centered dev rows. Rank r is admissible only if the chart has at least 2r dev rows. Otherwise the configuration is reported as unavailable (sample support).
- B6: global orthogonal basis minimizing `tr[A(I−P)C(I−P)]` (A = dev `TQ` second moment, C = dev document covariance). Riemannian gradient descent from PCA, 300 iterations, QR retraction.
- B8: shared trunk U₀ = global PCA at rank r/2. Vᵢ = PCA at rank r/2 of the chart residual after U₀, orthogonalized against U₀.
- Certificates use f64 arithmetic on stored f32 values and are rounded up. η = spectral norm of `UᵀU − I`, rounded up. The bound needs no orthogonality assumption (see `crates/thist-atlas/src/lib.rs`).

## 5. Grid

Ranks {32, 64, 96, 128, 192}. Charts {1, 4, 8, 16} for FOX and {1, 4} for LIB and NB. k = 10, plus k = 1 for margins.

| Arm | Mode |
|---|---|
| B0 | Exact scan: f64 contract and f32 8-lane |
| B1 | Live PHXTQ001 4-bit payloads, approximate (per generation, merged), refined depth 32 / 128 per generation |
| B2 / B4 | Global / regional PCA, fp32 coordinates: approximate, plus certified exact |
| B3 / B5 | Global / regional PCA coordinates in the First Breath 4-bit codec, approximate only (no certificate established) |
| B6 | Query-aware global basis, approximate and certified |
| B7 | Regional Residual Atlas certified with chart envelopes. B7q8 = int8 coordinates, certified |
| B8 | Shared trunk + local extension, certified |

Shift controls: FOX-fitted global basis evaluated on LIB and NB, and vice versa. `TD` and `DQ` are run against bases fitted with `TQ`.

## 6. Metrics

Fidelity is measured against the f64 exact contract: Recall@10, top-1 agreement and exact ordered top-10. Score error is reported as |s−ŝ| (p50/p99/max), along with bound E and slack E/|err|.

Certificate checks: violations over every (query, row) pair, certified top-k omissions, refined fraction and charts opened.

Known-item proxy: hit@10 and MRR@10.

Cost: native single-thread latency per query (best of 3 repetitions, everything inside the boundary: preparation, envelopes, scan, bounds, refinement, top-k), and p50/p95/p99. Bytes are reported per component (coordinates, bases and centers, certificates, exact backing, codec metadata).

## 7. Selection and held-out rule

The whole grid runs on dev and selection queries. On **selection `TQ`** queries, per arm family:

- certified families select the configuration with the lowest median latency, among those with zero violations and zero omissions;
- approximate families select the configuration with the highest Recall@10 under a per-row payload of at most 384 bytes (the incumbent's 4-bit code size).

Held-out queries are scored **once**, for B0, B1 and each selected configuration. Any violation or omission blocks admission of that mechanism.

## 8. Resource limits

numpy is capped at 4 BLAS threads and Rust search is single-threaded (codec builds use 2 Rayon threads). Peak memory stays under 4 GiB. The live encoder received only the one sequential embedding pass (2,298 requests, 7.1 s), and no further encoder load is planned. No model downloads, no new producer, no production writes.

## 9. Frozen input digests (SHA-256)

```
partitions.json             0a7dfec4111a9dfa7b0bf647c0fc05e6c91e9334609f90b41f9685af6467ef66
queries.json                5d759ba5055398b02de23567b5f14ddde397edd620b0d3a127e38edd66969101
queries.query-role.f32      a1e8fe270c59a0336def95cb70f1e739980b8dfe1faf245469d2faafb2840352
queries.document-role.f32   fa33fb376b4c6b8c881fc4ae0bdddd7203d7904bdf43411878e236d59dfccd9f
embed-receipt.json          a599fff727fddc0c51dfd4abf1e2082b9c50f50d16f3da3a220626f98407d560
library.vectors.npy         3438eb8ba97a57fead5d070a279dffc794074be5790fa97c518d09885239aab6
notebook.vectors.npy        2ca01b5e1020bfdf1f15c7d77d91baaf9f8452c2f4951c5c6efc7ed3f686ccb1
foxglove-{A..H}.vectors.npy see manifests/THIST-GF01-DATA-MANIFEST-V01.json
```

## Addendum A — recorded after the freeze, before any held-out query was scored

- **A-FIT-01 (implementation fix, not a rule change).** The first B6 fit used a gradient whose first term lacked the factor 2 (−(AC+CA)U instead of −2(AC+CA)U). The optimizer could not descend and returned the PCA basis unchanged. It was fixed and checked against a central finite difference (FOX: −1.519498939e-4 vs analytic −1.519498936e-4). Only B6 was refit (`scripts/t01_refit_b6.py`). No evaluation result had been produced at that point.
- **D-01 (deviation from §6).** Dev-split latencies are single-repetition. The best-of-3 grid projected to about 2.7 h. Dev latencies drive no decision. Selection-split and held-out latencies keep best-of-3 as locked.
- The first grid attempt was stopped after about 18 FOX dev arms, before any metric was computed. Its partial runner output was overwritten. Recorded in the attempt ledger.
