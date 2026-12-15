# ORBITAL · Computational Organ Inventory

**Campaign:** `orbital-greenfield-01`  
**Custody Posture:** Standalone greenfield research workspace under [`experiments/orbital-greenfield-01`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01). Canonical [`phoenix-hopf-space`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-hopf-space), [`phoenix-hybrid-space`](file:///C:/code%20land/clean-rust/phoenix-native/crates/phoenix-hybrid-space), [`phoenix-hyperbolic`](file:///C:/code%20land/clean-rust/rust-native/phoenix/crates/phoenix-hyperbolic), [`phoenix-hybrid-01`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01), ORRÆA, and confirmatory `H1` assets remain unmodified and isolated.

---

## 1. Native Rust Library Organs (`crates/orbital-kernels`)

Clean `no_std`-compatible math patterns over `f32` / `f64` slices (`serde`-serializable structs; zero ORT/LLM runtime dependencies):

| Module | Public Entry Points / Types | Mathematical Responsibility | Measured Native Benchmark (`h0_scale`, 5,040 x 768D) | Promotion Status |
|---|---|---|---|---|
| [`orbit.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/crates/orbital-kernels/src/orbit.rs) | `dot_f64`, `phase_conditioned_dot`, `projective_similarity`, `apply_canonical_j`, `normalize_f32`, `SubspaceComplexStructure`, `fit_shared_angle` | Phase-conditioned scoring `(cos theta x + sin theta Jx) . y`, projective norm `sqrt(a^2 + b^2)`, exact constraint residual diagnostics | Residuals `[0.0, 0.0, 0.0]` (`J^T=-J`, `J^2=-I`, `V^TV=I`) | **Promote Candidate** (clean deterministic kernel) |
| [`local_orbit.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/crates/orbital-kernels/src/local_orbit.rs) | `LocalOrbitalTransform::apply`, `participation_coeff` | Identity-conserving subspace rotation `I + V (R_k - I_k) V^T` in `O(Dk + k^2)` without `D x D` allocation | Rank-16 apply: **`9,623 ns` (9.62 us)** Gemma / **`9,049 ns` (9.05 us)** Jina | **Promote Candidate** (for relation-mode transforms where templates match) |
| [`triangulation.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/crates/orbital-kernels/src/triangulation.rs) | `complex_inner_paired`, `bargmann_3_paired`, `bargmann_imag_bound`, `triangulation_score`, `CompiledReferenceOperator` | Gauge-invariant 3-point Bargmann invariant `B_3(q,a,d)`, sharp upper bound `0.5 rho sqrt(1-rho^2)`, exact O(D) rank-2 reference operator | Bound error `0.0`; compiled rank-2 max error **`5.20e-18`** (Gemma) / **`3.25e-18`** (Jina) | **Promote Candidate (Exploratory Polarity Witness)** on Gemma-like spaces |
| [`holonomy.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/crates/orbital-kernels/src/holonomy.rs) | `bargmann_cycle_paired` | Gauge-invariant `l`-cycle product `B_l` returning `(Re, Im, |B_l|, arg B_l)` for cyclic orientation / memory consistency | 4-cycle gauge invariance error **`4.97e-9`** (Gemma) / **`1.46e-8`** (Jina) (`f32` vertices) | **Keep Exploratory** (geometrically exact; retrieval utility unproven) |
| [`sync.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/crates/orbital-kernels/src/sync.rs) | `SyncEdge`, `SyncResult`, `spectral_angular_sync` | Degree-normalized Hermitian connection iteration `I + D^{-1} H` reporting coherent phases, mean degree, `has_cycles`, and `edge_consistency` | 12-node clean ring concentration **`1.000`** (`0.9999999999999999`); dense vs tree frustration verified | **Promote Candidate** (for cyclic witness diagnostics; never use on trees) |
| [`aperture.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/crates/orbital-kernels/src/aperture.rs) | `ScoredCandidate`, `CertifiedApertureResult`, `exhaustive_cosine_topk`, `exhaustive_projective_topk`, `certified_orbital_topk` | `M`-direction fiber shortlist `(M=8,16)` with exact omitted-candidate upper bound `t_max / cos(pi / M)` and certification bit | `M=8, L=20`: `recall@10 = 1.000`, mean union `110.8 / 5,040` (Gemma) & `108.9 / 5,040` (Jina), cert `17.9%` / `25.0%` | **Pair with TQ4** (`M=8` on `VerifiedQuantizedIndex`) |

### Unit & Clippy Verification Summary

- `cargo clippy --offline --all-targets -- -D warnings`: **passed (0 errors, 0 warnings)**.
- `cargo test --offline -p orbital-kernels`: **5/5 integration tests passed** in [`crates/orbital-kernels/tests/algebraic_identities.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/crates/orbital-kernels/tests/algebraic_identities.rs).

---

## 2. Rust Evaluation & Embedding Harness (`crates/orbital-harness`)

Subcommands built into `D:\orbital-greenfield-target\release\orbital-harness.exe`:

1. `rescue-replay` ([`rescue.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/crates/orbital-harness/src/rescue.rs)): Replays `phoenix-hyperbolic::hopf` and `phoenix-hyperbolic::v15cones` over real `.phxe1` `h0` and `h0_scale` vectors (`gemma300_q4` & `jina_v5_nano_q4f16`), reconciles exact cone rejection counts, runs single-factor vs combined scorer ablations, and runs Two-Stage Top-8 Angular Seed + 1-Hop AST/V3 Graph Expansion.
2. `export-phxe1` ([`corpus_io.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/crates/orbital-harness/src/corpus_io.rs)): Materializes verified `.phxe1` `h0` and `h0_scale` dev vectors + metadata to `data/` without touching protected source files.
3. `embed-observatory` ([`observatory_embed.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/crates/orbital-harness/src/observatory_embed.rs)): Embeds the `540`-item + `192`-query Observatory corpus using live ONNX models (`D:\phoenix-models\embeddinggemma-300m-ONNX\onnx\model_q4.onnx` and `D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval\onnx\model_q4f16.onnx`) with official task prefixes.
4. `bench-kernels` ([`bench.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/crates/orbital-harness/src/bench.rs)): Executes release-mode Rust latency & precision benchmarks across flat F32 cosine, flat projective, `aperture_m8_l20`, `aperture_m16_l10`, and `.b4.phxq1` `VerifiedQuantizedIndex` TQ4 `M=8` (`2.215 ms` Gemma / `2.458 ms` Jina for 5,040 spans, `1.000` Top-10 agreement with exact F32 projective!).

---

## 3. Experimental Python Suite (`python/`)

- [`build_observatory_corpus.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/python/build_observatory_corpus.py): Generates [`data/observatory_corpus.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/data/observatory_corpus.json) (`540` items = `60` entity-template groups x `9` roles across `train_dev`, `eval_entity`, `eval_template`, `eval_campaign`; `192` queries).
- [`orbital_pass01_02_repro.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/python/orbital_pass01_02_repro.py): Reproduces synthetic Pass I & II mathematical landmarks (`T8`, `T9`, `T10`, `T11`) using pure NumPy (`2.5.3`).
- [`observatory_experiments.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/python/observatory_experiments.py): Executes all 6 Orbital Mechanism studies + 11 controls/nulls + cross-producer Gemma $\leftrightarrow$ Jina alignment + H0-SCALE `5,040`-span aperture scans -> [`artifacts/observatory_experiments.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/artifacts/observatory_experiments.json).
- [`observatory_followup.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/python/observatory_followup.py): Isolates joint unseen-entity + unseen-template generalization (`odd_ents` on `t2`), Triangulation `J_sr` vs `J_0` structure ablations, and H0-SCALE 24-query ground-truth retrieval under scalar cosine vs blind `J_0` projective -> [`artifacts/observatory_followup.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/artifacts/observatory_followup.json).
- [`generate_manifest.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/python/generate_manifest.py): Emits chronological [`artifacts/experiment_ledger.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/artifacts/experiment_ledger.json) and SHA-256 [`ORBITAL-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/ORBITAL-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json).
