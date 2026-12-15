# ORBITAL · GREENFIELD I · The Embedding Observatory Report

**Directive:** `OWNER GO · ORBITAL · GREENFIELD I · THE EMBEDDING OBSERVATORY`  
**Workspace:** [`C:\code land\clean-rust\experiments\orbital-greenfield-01`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01) (Rust target dir `D:\orbital-greenfield-target`)  
**Disposition:** Proposed developmental evidence (`DEV` only). Sealed/confirmatory `H1` assets, frozen visual Hopf (`phoenix-hopf-space`), canonical geometry crates (`phoenix-hyperbolic`, `phoenix-hybrid-space`), [`phoenix-hybrid-01`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01), and ORRÆA remain untouched.

---

## Executive Summary

We constructed a standalone mathematical and native Rust observatory over two real pretrained production embedding spaces — **EmbeddingGemma-300M** (`gemma300_q4`, 768D) and **Jina-v5-Nano** (`jina_v5_nano_q4f16`, 768D) — using pinned `.phxe1`/`.b4.phxq1` `H0` & `H0-SCALE` dev stores plus a newly embedded 540-item / 192-query multi-split relational corpus.

Three empirical conclusions govern what Orbital geometry actually does well versus where it fails:

1. **Historical Hopf & Cone Rescue Succeeds Without Magic Constants:** The historical zero-hit failure was caused by sequential double filtering (`58°` aperture rejection leaving only 36/37 on `H0` and 4/8 on `H0-SCALE`, followed by 100% height rejection because `QueryVector` apex resolution returned empty seeds with `hops = u8::MAX > 5`). Stripping spurious context duplication and namespace priors restores `1.000` sphere-cosine parity, and decoupling exhaustive Top-8 angular seeds from anchored 1-hop AST/V3 graph traversal **beats exact cosine on `H0-SCALE`**: Recall@10 improves **`0.5833 -> 0.6181`** (Gemma) and **`0.5556 -> 0.6597`** (Jina).
2. **Low-Rank `Local Orbit` + `Triangulation` Unlock Non-Destructive Relational Operators on Gemma, Not Globally or Template-Invariantly:**
   - Unconstrained `global_procrustes` achieves `1.000` inside pre-filtered same-entity 9-way role pools, yet **collapses to `0.3854` (`eval_entity`) and `0.2292` (`eval_campaign`)** on unconstrained 108-way cross-entity retrieval (`target_cos = 0.550 / 0.484`). Confining `R_theta` to a discovered `k = 6..8` relational subspace (`Local Orbit`, **`9.62 us`** in release Rust) **preserves entity identity and reaches `0.9688` (`eval_entity`) and `0.9583` (`eval_campaign`) on 108-way retrieval** (`target_cos = 0.856 / 0.836`).
   - On Gemma, 3-point Bargmann **Triangulation** (`Im B_3`) separates `sup` from `ref` on held-out pairs at **`95.83%` (23/24)** using a learned skew structure `J_sr`, versus **`45.83%`** scalar cosine, **`66.67%`** matched real bilinear, and **`58.33%`** canonical `J_0` in the same subspace.
3. **Clear Empirical Boundaries & Negative Results Preserved:**
   - **Template overfitting:** `Local Orbit` collapses (`0.0208`) when evaluating unseen phrasing template `t2`; jointly holding out both entities and templates drives `local_hopf`, `local_procrustes`, and `hopf_global` all to **`0.0000`**.
   - **Model dependence (`jina_v5_nano_q4f16`):** Jina compresses same-entity roles closer together (`mean_train_cos = 0.707–0.800` vs Gemma `0.628–0.751`), reducing `local_hopf_auto` to `0.2188` (`eval_entity`) and flipping `train_dev` Triangulation polarity so held-out `sup vs ref` drops to **`8.33%`**.
   - **Blind `J_0` projective similarity:** Adds no recall gain on `H0-SCALE` (`0.5833` Gemma / `0.5556` Jina) and slightly degrades MRR@10 (`0.5747 -> 0.5546`), confirming projective retrieval must only run with relation-justified `J` or TQ4 shortlist pre-filtering (`TQ4 M=8` runs in **`2.215 ms`** Gemma / **`2.458 ms`** Jina over 5,040 spans with **`1.000`** exact Top-10 projective agreement).

---

## 1. Historical Hopf & Cone Rescue (`rescue-replay`)

Reproducing [`geometry.rs`](file:///C:/code%20land/clean-rust/experiments/phoenix-hybrid-01/src/geometry.rs), [`hopf.rs`](file:///C:/code%20land/clean-rust/rust-native/phoenix/crates/phoenix-hyperbolic/src/hopf.rs), and [`v15cones.rs`](file:///C:/code%20land/clean-rust/rust-native/phoenix/crates/phoenix-hyperbolic/src/v15cones.rs) natively over `.phxe1` dev stores ([`artifacts/historical_hopf_rescue.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/artifacts/historical_hopf_rescue.json)):

### Cone Rejection Reconciliation (No Unsupported 3,104-Survivor Claim)

| Dataset | Model | Queries | Total Eval (`384/q`) | Rejected Aperture (`58°`) | Aperture Survivors | Rejected Height (`hops=u8::MAX>5`) | Total Hits |
|---|---|---:|---:|---:|---:|---:|---:|
| `h0` | `gemma300_q4` | 20 | 7,680 | 7,644 | 36 | 36 | 0 |
| `h0` | `jina_v5_nano_q4f16` | 20 | 7,680 | 7,643 | 37 | 37 | 0 |
| `h0_scale` | `gemma300_q4` | 28 | 10,752 | 10,748 | 4 | 4 | 0 |
| `h0_scale` | `jina_v5_nano_q4f16` | 28 | 10,752 | 10,744 | 8 | 8 | 0 |

### Isolated Scorer Ablations & Two-Stage Seeded Cone Rescue

| Method | H0 Gemma R@10 (Agree) | H0 Jina R@10 (Agree) | H0-SCALE Gemma R@10 (Agree) | H0-SCALE Jina R@10 (Agree) |
|---|---:|---:|---:|---:|
| `sphere_cosine_exact` (ref) | `0.7708` (`1.000`) | `0.7292` (`1.000`) | `0.5833` (`1.000`) | `0.5556` (`1.000`) |
| `hist_hopf_default_replay` | `0.6625` (`0.710`) | `0.6417` (`0.660`) | `0.3681` (`0.283`) | `0.4028` (`0.346`) |
| `ablation_no_dup_context` (bias active) | `0.5692` (`0.605`) | `0.5750` (`0.615`) | `0.1806` (`0.096`) | `0.1875` (`0.125`) |
| `ablation_no_fiber_namespace_bias` | `0.7708` (`1.000`) | `0.7292` (`1.000`) | `0.5833` (`1.000`) | `0.5556` (`1.000`) |
| `rescue_anchor_only_hopf` | `0.7708` (`1.000`) | `0.7292` (`1.000`) | `0.5833` (`1.000`) | `0.5556` (`1.000`) |
| `rescue_two_stage_cone_seeded_graph` | `0.7708` (`0.995`) | **`0.7542`** (`0.995`) | **`0.6181`** (`0.888`) | **`0.6597`** (`0.879`) |

On `h0_scale`, separating Top-8 angular seeds from anchored 1-hop AST/V3 graph expansion adds `+3.47 pp` R@10 (`+9.03 pp` R@20: `0.6667 -> 0.7569`, MRR@10 `0.5747 -> 0.6071`) on Gemma and **`+10.42 pp` R@10** (`0.5556 -> 0.6597`, MRR@10 `0.5594 -> 0.5725`) on Jina without any namespace bias.

---

## 2. Pass I & Pass II Synthetic Landmarks (`pass01_pass02_repro.json`)

Pure NumPy (`2.5.3`) reproduction in [`orbital_pass01_02_repro.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/python/orbital_pass01_02_repro.py) confirmed:
- **`T8` Narrow Margin (`N=1024, D=64`):** Real cosine Top-1 stays `1.000` across margin `1e-4..1e-2`, while phase-projective rises `0.9766` (`1e-4`) -> `0.9980` (`2e-3`) -> `1.000` (`>= 5e-3`).
- **`T9` Three Synthetic Regimes:** `shared_35deg_hopf` (`hopf_global = 0.9942` vs `procrustes = 0.9862`), `local_8d_rot75` (`procrustes = 0.9870`), and `translation_offset` (`mean_offset = 0.9962` vs `hopf_global = 0.8453`).
- **`T10` Rank-2 Compiled Operator Parity:** Max error `3.816e-17` against direct triangle linear sum.
- **`T11` Chordless Square Orientation:** `B4(+) = 1.57e-18 - 0.0256i` vs `B4(-) = 1.57e-18 + 0.0256i`.

---

## 3. Embedding Observatory Corpus & Model Profiles

Constructed via [`build_observatory_corpus.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/python/build_observatory_corpus.py) -> [`data/observatory_corpus.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/data/observatory_corpus.json): `540` items (`60` groups x `9` roles: `root_concept`, `impl`, `sup`, `ref`, `hyp`, `corr`, `spec`, `late`, `early`) across `train_dev` (`216` items, `E00..E11`, `t0/t1`), `eval_entity` (`108` items, `E12..E17`, `t0/t1`), `eval_template` (`108` items, `E00..E11`, `t2`), and `eval_campaign` (`108` items, `E18..E23`, unseen scientific campaigns, `t0/t1`), plus `192` queries. Both production ONNX encoders were executed natively via `embed-observatory` ([`observatory_embed_receipt.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/artifacts/observatory_embed_receipt.json)): `gemma300_q4` (`29.03 s`), `jina_v5_nano_q4f16` (`17.84 s`).

### Mechanism 1 & 2 · Orbit and Local Orbit (8-Relation Means Across `9-Way` vs `108-Way` Retrieval)

| Method (`train_dev` fit) | Gemma `eval_entity` (`cos` / `same9` / `full108`) | Gemma `eval_campaign` (`cos` / `same9` / `full108`) | Gemma `eval_template` (`cos` / `full108`) | Jina `eval_entity` (`cos` / `same9` / `full108`) |
|---|---|---|---|---|
| `unmodified_input` | `0.6568 / 0.0000 / 0.0000` | `0.6519 / 0.0000 / 0.0000` | `0.6631 / 0.0000` | `0.7702 / 0.0000 / 0.0000` |
| `canonical_j0` | `0.6569 / 0.0000 / 0.0000` | `0.6520 / 0.0000 / 0.0000` | `0.6633 / 0.0000` | `0.7702 / 0.0000 / 0.0000` |
| `mean_offset` | `0.8145 / 0.4167 / 0.2188` | `0.7987 / 0.3438 / 0.1771` | `0.7139 / 0.0000` | `0.8340 / 0.0625 / 0.0521` |
| `global_ridge` | `0.7035 / 1.0000 / 0.2812` | `0.6395 / 0.9896 / 0.2500` | `0.8267 / 1.0000` | `0.6931 / 0.6354 / 0.1250` |
| `global_procrustes` | `0.5500 / 1.0000 / 0.3854` | `0.4836 / 1.0000 / 0.2292` | `0.7604 / 1.0000` | `0.5237 / 0.7292 / 0.2396` |
| `hopf_global` (rank 768 `J`, 1 `theta`) | `0.7542 / 0.9375 / 0.9375` | `0.7250 / 0.8229 / 0.8229` | `0.7497 / 0.8750` | `0.7638 / 0.3229 / 0.3125` |
| **`local_hopf_auto` (`k=6..8`)** | **`0.8559 / 1.0000 / 0.9688`** | **`0.8364 / 1.0000 / 0.9583`** | `0.7326 / 0.0208` | `0.8096 / 0.2500 / 0.2188` |
| `local_procrustes_ctrl` (`k=6..8`) | `0.8602 / 0.9896 / 0.9583` | `0.8396 / 1.0000 / 0.9583` | `0.7383 / 0.0208` | `0.8143 / 0.1771 / 0.1667` |
| `local_ridge_ctrl` (`k=6..8`) | `0.8708 / 0.8958 / 0.8958` | `0.8593 / 0.9167 / 0.8958` | `0.7343 / 0.0000` | `0.8333 / 0.0833 / 0.0833` |
| `entity_permuted_null` (fresh `V_k`) | `0.7797 / 0.9375 / 0.1458` | `0.7624 / 0.9375 / 0.1771` | `0.4044 / 0.0000` | `0.7740 / 0.1250 / 0.0208` |
| `role_permuted_null` (fresh `V_k`) | `0.7146 / 0.0625 / 0.0521` | `0.6836 / 0.0938 / 0.0729` | `0.6649 / 0.0000` | `0.7924 / 0.0000 / 0.0000` |

**Multitask Subspace Compatibility (Gemma `k=16` shared):**
- `temporal_state_family` (`early`, `late`): Shared Hopf Hit@1 **`1.0000`** with opposing angles **`+115.65°`** and **`-115.01°`**, matching separate local Hopf (`1.0000`).
- `opposing_evidence_family` (`sup`, `ref`): Shared Hopf degrades to **`0.5833`** vs separate local Hopf **`1.0000`** and unconstrained shared-subspace Procrustes **`1.0000`**.
- `engineering_positive_family` (`impl`, `spec`, `sup`): Shared Hopf **`0.6667`** vs separate **`1.0000`** (`shared_procrustes = 0.9722`).

### Mechanisms 3, 4 & 5 · Triangulation (`B_3`), Holonomy (`B_4`), and Synchronization

| Metric (`eval_entity + eval_campaign`, `n=24`) | `gemma300_q4` | `jina_v5_nano_q4f16` |
|---|---:|---:|
| Max Triangulation Gauge Error | `1.69e-16` | `2.33e-16` |
| `mean(Im B_3(root, hyp, sup))` vs `ref` | `+0.1044` vs `-0.0323` | `+0.0861` vs `-0.0056` |
| `triangulation_sup_vs_ref_pair_acc` (`J_sr`, train sign) | **`0.9583`** (23/24) | `0.0833` *(sign inverted on `train_dev`)* |
| `arbitrary_J0_in_Vsr` / `arbitrary_J0_full_768d` | `0.5833` / `0.7917` | `0.6250` / `0.7083` |
| `plain_cosine` / `matched_real_bilinear` control | `0.4583` / `0.6667` | `0.7500` / **`0.8333`** |
| 4-Cycle Holonomy `|arg B4_fwd - arg B4_rev|` | `0.5378 rad` (`|B4|=0.160`) | `0.2193 rad` (`|B4|=0.441`) |
| Sync Corrupted Tree Consistency / Clean Phase Err | `1.0000` / `1.079 rad` | `1.0000` / `1.063 rad` |
| Sync Corrupted Dense Consistency / Clean Phase Err | `0.7186` / **`0.266 rad`** (4.05x) | `0.6726` / **`0.094 rad`** (11.33x) |

### Mechanism 6 · Aperture Scanning, TQ4 Shortlists, & Native Rust Benchmarks (`h0_scale`, `5,040 x 768D`)

From [`artifacts/rust_kernel_benchmarks.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/artifacts/rust_kernel_benchmarks.json) and [`artifacts/observatory_experiments.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/artifacts/observatory_experiments.json):
- Empirical cosine quantiles (`50/90/99/99.9%`): Gemma `[0.2536, 0.3434, 0.4294, 0.5041]`; Jina `[0.2216, 0.3133, 0.4028, 0.4981]`. Fraction `cos >= 58°` is `0.056%` / `0.051%`.
- `aperture_m8_l20`: Top-10 recall vs exact F32 projective = **`1.000`** (`union = 110.8` Gemma / `108.9` Jina of `5,040`), `cert_rate = 17.86%` Gemma / `25.00%` Jina; `M=16, L=10` shrinks union to `70.6` / `69.4` at `1.000` recall (`0.0%` cert).
- Native release Rust latency per query (`28` queries):
  - Exact F32 Cosine Exhaustive: **`3.501 ms`** (Gemma) / **`3.460 ms`** (Jina).
  - Exact F32 Projective Exhaustive: **`7.083 ms`** (Gemma) / **`7.109 ms`** (Jina).
  - **`tq4_m8` 4-Bit ADC Shortlist (exact `1.000` Top-10 agreement with F32 projective):** **`2.215 ms`** (Gemma) / **`2.458 ms`** (Jina) — **~3x faster than exhaustive F32 projective** and **~35% faster than flat F32 scalar cosine**.
  - **`LocalOrbitalTransform::apply` (rank-16, 768D):** **`9,623 ns`** (Gemma) / **`9,049 ns`** (Jina).

### Cross-Producer Correspondence (`Gemma-300M <-> Jina-v5-Nano`)

Over `216` held-out (`eval_entity + eval_campaign`) items using orthogonal Procrustes trained on `216` `train_dev` items: raw cross-producer cosine `-0.0128` rises to **`0.5207`**, yielding **`53.24%`** zero-shot cross-model Top-1 identity matching.

---

## 4. Recommendations for Next Phase

1. **Candidate Organs to Advance:** Adopt the decoupled **Two-Stage Seeded Cone** (`Top-K` exhaustive seeds -> 1-hop AST/V3 graph expansion), **rank-`k` `LocalOrbitalTransform`** (`k=6..16`, for non-destructive role/relation operations where templates are represented in calibration data), **`tq4_m8` Orbital Shortlist** when projective similarity is paired with a relation-specific `J`, and **Dense Connection Synchronization** (`has_cycles == true`) as frustration detectors.
2. **Do Not Promote Yet:** Do not replace standard scalar cosine retrieval with blind `J_0` projective similarity; do not deploy low-shot `Local Orbit` without multi-template diversity; do not rely on Triangulation polarity on compressed embedding families like Jina-v5-Nano without per-model polarity calibration checks.
