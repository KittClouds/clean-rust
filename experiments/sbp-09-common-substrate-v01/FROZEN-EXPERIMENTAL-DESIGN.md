# FROZEN-EXPERIMENTAL-DESIGN · FIREFLY XI (`SBP-09`)

**Frozen Prior to Stage B–F Evaluation Execution**

## 1. Preregistered Hypotheses (`XI-S1` .. `XI-S9`)

- **`XI-S1` (Common distinctions):** Exact shared informational factors reduce fixed-field representation costs (`sum (|S|-1)*ceil(log2 q_S)`) relative to duplicated per-role layouts ONLY when agreement and lifecycle requirements hold without divergence.
- **`XI-S2` (Functional occupancy):** Multiple computational roles can coexist inside shared representations, bounded by sparsity, overlap, precision, decoding interference, and permitted read/write operations.
- **`XI-S3` (Read/write asymmetry):** High readout compatibility (`accuracy`) does not establish independent write feasibility (`R @ delta_z = delta_target` with zero protected leakage).
- **`XI-S4` (Selective organization):** Shared-private factorization (`FSP`), orthogonal organization, or structured superposition can improve the capability-resource frontier over disjoint/unstructured baselines in scoped regimes, OR tie compact unified baselines with equivalent factorization.
- **`XI-S5` (Shared authority):** Mutable shared state requires scoped read/write permissions and explicit `(entity, generation, field, purpose)` version bindings; stale/unscoped writes or rollback omission corrupt shared or protected state.
- **`XI-S6` (Common-mode failure):** Sharing a representation shifts fault variance from `K*p*(1-p)` (independent copies) to `K^2*p*(1-p)` and increases `P(all damaged)` from `p^K` to `p` under shared corruption, requiring explicit detection/recovery billing.
- **`XI-S7` (Substrate integrity):** Bounded shared substrates can sustain `K=2..8` responsibilities across `T=1..500` trajectories within declared peak/protected tolerances when write permissions and version bindings hold.
- **`XI-S8` (Shared computational economy):** Any storage/bandwidth benefit must survive complete all-in accounting (shared+private state, metadata, codebooks, readout/write operators, sparse indices, scratch/transactional staging, recovery overhead).
- **`XI-S9` (Spectral reference connection):** Exact common-label tensor constructions satisfy `H(target) <= H(initial) + H(new_wire)` with binary `Delta_ABC(2)` log2 flattening rank `1.0`, while dynamic/conflicting relationships return `SPECTRAL_PRICE_NOT_ESTABLISHED`.

## 2. Preregistered Seed Split & Sample Plan

- **`DEV_CAL_FAM`:** `[5601, 5602, 5603]` (used exclusively to select ridge/threshold/FSP hyperparameters prior to `EVAL`).
- **`EVAL_PRIMARY_FAM`:** `[5701, 5802, 5903, 6004, 6105]` x `24` paired episodes/seed = **`120` paired episodes per stochastic regime cell**.
- **Exhaustive Determinism:** Stage A finite hypergraphs and Stage D interleaving automata are verified exhaustively (100% reachable states/transitions via dual independent analyzers, zero synthetic sampling).

## 3. Preregistered Acceptance Gates

- **Exact Reference Gate:** `0` deterministic invariant violations, `0` ABI latent-field violations, complete distinguishing witnesses, `0` `known_stale` or prohibited duplicates, `0` silent protected corruption, strict no-op purity.
- **Primary Declaration for Stage C & Stage F Comparators:**
  - **Primary Economy Gate (for `FSP` vs `duplicated_cache` / `separate_states`):** `>= 20%` reduction in ALL-IN persistent bytes at equal or better declared per-role capability thresholds, peak `<= 2x` persistent cap (and `<=` comparator peak), `<= 0.02` normalized target/protected error regression, `<= 0.02` valid coverage loss, with paired 95% intervals.
  - **Comparator Tie Boundary (for `FSP` vs `compact_unified_factorized`):** Matching `compact_unified` utility/footprint proves compatibility (`Architectural Gain = 0.0`), NOT modular/tissue superiority.
  - **Alternative Occupancy Gate (for fixed-budget occupancy at equal bytes in Stage B/C):** `>= +0.05` absolute joint capability improvement over unstructured fixed superposition/concatenated baseline at matched persistent+peak cap, with noninferior protected integrity and valid coverage.
  - **Failure Integrity Gate:** Tail corruption (`P(all)`, peak intermediate exposure, silent vs detected errors) evaluated explicitly independent of mean utility.
