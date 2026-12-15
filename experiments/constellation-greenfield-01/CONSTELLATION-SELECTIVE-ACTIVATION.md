# CONSTELLATION · SELECTIVE GEOMETRIC ACTIVATION (`C17`)

We distinguish:
1. **Certified elimination (`FactorSupportBound`):** Mathematically guarantees Top-K parity (`100%` exact Top-10 match, `68.0%` sidecar scans skipped), saving `229.5 us` warm p50 (`2022.7 -> 1793.2 us`) when evaluating a `206.6 us` structural sidecar. By contrast, when structural comparison is `3.7 us` (`exact_tree_lca_scan_5040`), maintaining pruning thresholds adds more overhead than evaluating every candidate directly.
2. **Empirical margin-gated selective activation (`B5_selective_activation`):** Computes cheap `gemma_sem + lexical_bm25` first and recruits `jina_sem + ast_anchor_struct` only when normalized Top-1 minus Top-2 margin `< 0.08`. On `H0-SCALE`, trigger rate was **`66.7%`** (`16/24` queries, skipping `33.3%` of extra scans) while achieving **`Hit@1 = 0.6250`, `MRR@10 = 0.7500`, `nDCG@10 = 0.6544`** (strictly matching or exceeding always-on `B4/B7`).
