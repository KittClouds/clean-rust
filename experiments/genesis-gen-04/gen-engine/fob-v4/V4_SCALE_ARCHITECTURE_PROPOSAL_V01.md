# V4-SCALE architecture proposal (V01)

**Status:** DESIGN_ONLY. Architecture for the shared V4-01B and V4-SCALE work. Nothing is implemented. Numbers are SINGLE_HOST_DESCRIPTIVE (AMD Ryzen 7 5800X3D, 31.9 GB installed, 3.9 GB free at start) unless marked DERIVED.

## 1. Measured resource behaviour (SCALE-DEV-V01)

| Measure | Value | Source run |
|---|---:|---|
| Index retained, 6.40 M tokens (100 K docs × 64) | 249.8 MB (≈ 39 bytes per token) | `S2_docs100k_len64_mixed_g8` |
| Index build time, same | 4,980 ms (V3-A) | same |
| Index build peak, same | 376 MB | same |
| Workspace retained, 100 K docs | 54.7 MB (≈ 547 bytes per doc) | same |
| Dense winner storage predicted, 16 × 32 × 100 K | 51.2 MB (93.6 % of workspace) | DERIVED |
| Index retained, 15 M tokens (10 K × 1,500) | 390 MB | `S3_docs10k_len1500_mixed_g8` |
| Index retained, 5.1 M tokens (10 K × 512) | 190 MB | `S3_docs10k_len512_mixed_g8` |
| Warm p50 query, V3-AB, 100 K short docs (touched 84 %) | 6.6 ms | same |
| Warm p50 query, V3-AB, 10 K short docs, touched 84 % | 0.64 ms | `S2_docs10k_len64_mixed_g8` |
| Warm p50 query, V3-AB, 10 K, rare regime (touched 1.1 %) | 0.03 ms | `S5_docs10k_len64_rare_g8` |
| Warm p50 query, V3-AB, 10 K, ubiquitous regime (touched 99.98 %) | 1.34 ms | `S5_docs10k_len64_ubiquitous_g8` |
| Warm p50 query, V3-AB, 10 K, 32 groups vs 8 groups (same corpus) | 1.78 ms vs 0.61 ms | `S4_docs10k_len64_mixed_g32` / `_g8` |

**Reading.** Latency is governed by touched-document count and by query-group count, not by corpus size alone. Index memory is linear in tokens (≈ 39 bytes per token). Dense winner storage is the dominant workspace term (≈ 94 %).

**Not measured:** build and query cost beyond 100 K documents; 1 M documents (analytic dry-run was skipped by preflight: estimate 2,368 MB against a 2,000 MB ceiling); query groups 64 and 128 (generated and preserved; not executed under the cap-32 reference); internal split of acquire.

## 2. Shared components

### 2.1 Posting representation
Existing `DensePosting` (8 bytes) and positions are shared by all arms. The index-time addition for V4-01B is `M_e` (per-list maximum impact), which requires a corpus pass. The addition is optional and is only needed for the corpus-derived lexical envelope (E27). V4-SCALE must not change posting layout without a separate authorization.

### 2.2 Candidate workspace
Two storage models, both kept:
- **Dense (comparison arm):** `16 × N × MAX_GROUPS` bytes for winner slots (VERIFIED layout), plus per-document scalars.
- **Touched-only sparse (proposal):** winner slots only for touched documents, indexed by a document-to-slot map with generation bookkeeping. DERIVED benefit depends on touched fraction: in the rare regime (1.1 %) the sparse winner storage would be about 1 % of dense; in the mixed and ubiquitous regimes (84 to 100 %) it offers little.

The sparse design is justified only where the touched fraction is small. It must reproduce dense accumulation order and the `cand_sc > prev_sc` winner rule exactly.

### 2.3 Score envelope service
Provides `U_lex(q)` (E27), `cs_i` (exact pre-structural key) and `U_i = cs_i × (1 + coh_max)` (E31). Each envelope declares its covered operators, observations, numerical assumptions and unsupported cases (physics spec §3). The existing query-level `score_bound` remains the normalization reference.

### 2.4 Structural evaluator
One interface returns the exact E20–E22 score for a candidate, optionally with M1 observations. Existing arithmetic and field loop order are preserved.

### 2.5 Scheduler
`FixedDepth { depth }` (historical behaviour), `Exhaustive` (reference), `CompetitiveBound { k, tie_rule }` (V4-01B). Scheduler choice is a parameter of the query plan, never a global switch.

### 2.6 Diagnostic sink
FOB-0B sink (caller-owned, default off). Measured cost: +6.35 % warm p50 disabled, +24.21 % enabled on R23 T1 (single host). The sink must not be the default in any performance measurement.

### 2.7 Resource accounting
Per-stage allocation (acquire, select_menu, pack); algorithmic counts (postings, touched, structural evaluations, menu, delivered) separate from wall time; index build time, retained and peak bytes.

## 3. Interaction constraints

- **Normalization** (`S_hat = S / S_max`) changes thresholds and adaptive selection, not within-query ordering. Its effect is isolated and not combined with pruning in the first experiment (lock proposal §1).
- **Block-level skipping** requires block-max metadata; it is not a prerequisite for candidate-level bounds and is deferred.
- **Sparse workspace** and **competitive scheduling** change memory and work, and must each be measured against the dense FixedDepth reference.

## 4. Scale regimes for future measurement

| Regime | Source | Status |
|---|---|---|
| 1 K – 100 K docs, short (64 tokens) | SCALE-DEV S1, S2 | executed |
| 10 K docs, 512 and 1,500 tokens | SCALE-DEV S3 | executed |
| 100 K docs, 512 tokens | SCALE-DEV S3 | skipped by preflight (estimate 1,536 MB > 1,000 MB ceiling) |
| 1 M docs, 64 tokens | SCALE-DEV S3 analytic | dry-run; skipped by preflight (2,368 MB > 2,000 MB) |
| Query groups 64, 128 | SCALE-DEV S4 | generated and preserved; not executed (cap-32) |
| Long prose (101 sections, 77 K words) | LONGPROSE-DEV | executed as a computational stress instrument |

## 5. Preflight rule for future scaling

Estimate the index, dense winner storage, scratch, corpus materialization and build peak before each step. Declare a ceiling with headroom against the measured free memory at start (3.9 GB here). Abort rather than provoke out-of-memory. The in-generator formula over-predicts retained index memory (conservative pre-gate); the calibrated retained rate (≈ 39 bytes per token) should replace it in future preflights.

## 6. Open architecture questions

1. Is a corpus pass for `M_e` acceptable given index build cost (4.98 s for 6.4 M tokens, V3-A)?
2. At what touched fraction does the sparse workspace pay for its indirection? The current measurements bracket it between 1 % and 26 %.
3. Should the scheduler be exposed through the query plan or remain internal to the engine?
