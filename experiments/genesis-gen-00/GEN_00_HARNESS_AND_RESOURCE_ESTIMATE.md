# GEN-00 · Proposed Baseline Harness, Existing Component Reuse Audit, and Resource Estimate (DESIGN ONLY)

**Document ID:** `GEN-00-HARNESS-RESOURCE-V01`  
**Status:** `DESIGN_ONLY` (**Not compiled or executed in Flight 00**)

---

## 1. Existing Harness & Component Reuse Audit (Clean-Rust Repo)

Per Section 12, we audited existing `QPS`, `NEON`, and `phoenix-memory-lock` infrastructure before proposing any new tooling. **Zero new general-purpose experimentation framework is warranted.** Nearly every execution, packing, safety-guard, and statistical primitive already exists and is verified:

| Audited Component | Exact Path & Verified Digest / Symbol | Reusable Primitives | Exact Missing Gap for `GEN-00` | Disposition |
| :--- | :--- | :--- | :--- | :--- |
| **`neon_lexical_substrate`** | [experiments/neon-standalone/crates/neon_lexical_substrate](file:///C:/code%20land/clean-rust/experiments/neon-standalone/crates/neon_lexical_substrate/Cargo.toml) (`14` byte-identical files from `phoenix-lexical-qps` V2.01) | `QpsBuilder`, `QpsIndex`, `search_into`, `search_evidence_into`, `search_exhaustive_into`, `tokenize`, `SearchStageNanos`, `SearchHit` | Already exposes un-modified V2.01 scoring, deterministic tie-breaking, and stage nanos! | **REUSE VERBATIM** via `--offline` Cargo path dep |
| **`qps_residual_map`** | [phoenix-native/apps/phoenix-memory-lock/src/bin/qps_residual_map/measure.rs](file:///C:/code%20land/clean-rust/phoenix-native/apps/phoenix-memory-lock/src/bin/qps_residual_map/measure.rs) & [input.rs](file:///C:/code%20land/clean-rust/phoenix-native/apps/phoenix-memory-lock/src/bin/qps_residual_map/input.rs) | `Workload` / `Witnesses` / `Passage` / `Query` / `Judgment` / `Shape` / `Validity` schemas; `minimum_bytes` oracle fit; greedy whole-passage text-first + attachment `arm()` packer; per-depth & per-shape aggregation | (1) `bm25f` only re-ranks QPS's `menu` (misses `coverage_floor`/`pool` deaths); (2) single `"content"` field only (no multi-field `BM25F` vs single-field `BM25`); (3) lacks ranked IR metrics (`nDCG@10`, `Recall@k`, `MRR@10`), `P1..P5` precedence, deterministic counterfactuals (`CF_RankRescue` / `CF_PackRescue`), and `G1..G6`/`G-A..G-F` stratification | **ADAPT SCHEMA & PACKER** into isolated `gen_00_atlas` (~300 LOC shared packer/validator pattern) |
| **`neon_s01_eval` & Custody Guard** | [experiments/neon-standalone/crates/neon_revc_reference/src/bin/neon_s01_eval.rs](file:///C:/code%20land/clean-rust/experiments/neon-standalone/crates/neon_revc_reference/src/bin/neon_s01_eval.rs) | `ensure_opened_only` protected-path guard pattern; `summarize_lat` (`p50/p95/p99`); paired bootstrap CI & optimistic/pessimistic unjudged bounds | Replace broad word blocks with explicit SHA-256 allowlists + specific protected-identity deny-list (`fob01-p4`, `h1-qual`, `128-jev`, `custody-v02`, `ff-wtns-`, `beir_held_out`, `KammiV3`) so `GEN-00` `witnesses.json` / validation files never collide | **ADAPT ALLOWLIST + GUARD** |
| **`perf_probe` & `redline_freeze`** | [examples/perf_probe.rs](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/examples/perf_probe.rs), [tests/redline_freeze.rs](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/tests/redline_freeze.rs) | Warm zero-alloc `allocations_grew == false` check; `SearchStageNanos` (`accumulation`, `selection`, `coherence`, `ordering`) | Reuse measurement discipline inside `gen_00_atlas` bench/timing pass | **REUSE TIMING PROTOCOL** |
| **`H1-QUAL-v04` Statistical Spec** | [experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V04.md](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/reports/H1_QUAL_PROTOCOL_V04.md) | Dual-plane `nDCG@10` + `WitnessSetComplete` decoupling; temporal sub-slice (`explicit / historical_as_of / implicit_current`) & `StaleEvidenceAdmissionRate`; Holm-Bonferroni control | Reuse reporting structure with pure lexical budgets (`32,768` B / `1,500` tok) | **REUSE METRIC CONTRACT** |

---

## 2. Minimal Proposed `GEN-00` Execution Layout (No New Framework)

When Owner authorizes `GEN-00` execution (separate future `GO`), create only:
```
experiments/genesis-gen-00/
  ├── Cargo.toml                        # Standalone offline workspace linking ../neon-standalone/crates/neon_lexical_substrate
  ├── Cargo.lock                        # Locked build dependency graph (SHA-256 bound pre-execution)
  ├── crates/gen_00_atlas/
  │   └── src/
  │       ├── main.rs                   # CLI: run --allowlist <manifest.json> --packet <json> --out <receipt.json>; records rustc/bin digests & deterministic vs telemetry hashes separately
  │       ├── bm25_ref.rs               # ~210 LOC: Independent full-corpus BM25F & Single-Field BM25 over tokenize.rs + separate QPS_LEXICAL_POOL_ONLY diagnostic + cross-check vs QpsIndex::lexical_score
  │       ├── pack_and_oracle.rs        # ~210 LOC: Exact UTF-8 byte & tokenize.rs token budgeting, greedy packer, and CF_RankRescue / CF_PackRescue counterfactuals
  │       └── taxonomy.rs               # ~240 LOC: LexObs/BagCollision/FullRepCollision/ScorerCollision decomposition + P1..P5 + secondary tags + G1..G6/G-A..G-F aggregation
  ├── generators/
  │   ├── gen_tier1_procedural.py       # Tier 1 families (G-A..G-D) + structural ground-truth verifier
  │   ├── gen_tier1_independent_ge.py   # Separate clean-room G-E procedural generator
  │   └── audit_leakage_and_stats.py    # 5-gram leakage check, bootstrap CIs, McNemar symmetry tests, Holm-Bonferroni
  └── data/ (PROSPECTIVE_FROZEN kept SHA-256 locked until prospective gate)
```
**Estimated custom Rust + Python code needed:** `~600 LOC` Rust (thin binary over `neon_lexical_substrate`) + `~800 LOC` Python (procedural generators + bootstrap verifier), zero general-purpose framework bloat!

---

## 3. Concrete Resource Estimate (`GEN-00` Execution Phase Only)

| Resource Dimension | Tier 1 (`49` families, `392` queries, ~`2,500–4,000` passages across G1–G6 sweeps) | Tier 2 (`G-F`, `~60` natural-prose queries, `~150–250` technical doc sections) | Total Estimated `GEN-00` Budget |
| :--- | :--- | :--- | :--- |
| **Offline Rust Build Time** | `< 25 s` (`cargo build --release --offline` reusing `D:\cargo-targets` cache + `neon_lexical_substrate`) | Uses same compiled binary | **`< 30 s`** |
| **End-to-End Atlas Execution Runtime** | `< 5 s` for full 3-arm (`QPS_V201`, `BM25F_FULL`, `BM25_SINGLE`) evaluation + `50`-iter warm latency sweep per query (`< 15 s` total) | `< 3 s` | **`< 25 s` compute wall-clock** |
| **Statistical Bootstrap (`10,000` cluster replicates)** | `< 4 s` in vectorized NumPy | `< 1 s` | **`< 5 s`** |
| **Disk / Corpus Footprint** | `~25–60 MiB` JSON workloads + receipts; `< 80 MiB` peak index RAM | `~10–25 MiB` open technical prose + witness ledger | **`< 100 MiB` disk, `< 150 MiB` RAM** |
| **Human Effort — Generator Audit & Blinded Adjudication (`R6` Reconciled)** | `~4–6` reviewer-hours for **stratified `min 2/family` + `>= 5/cell` review (`98` / `392` queries, `25%`)** alongside `100%` automated structural verifier; *(optional deep `min 5/family` = `245` queries requires `~10–12` hrs)* | **`~8–12` reviewer-hours** (two blinded annotators judging pooled candidates + witness spans over `60` `GEN-00` Tier 2 queries + `~1–2` hr conflict adjudication) | **`~12–18` human review hours** *(or `~18–24` hrs if deep `5/family` Tier 1 audit is selected; compute remains `< 25 s`)* |
| **GPU / ML Accelerator Compute** | `0` (strictly zero ML/neural components) | `0` | **`0 GPU hours`** |
