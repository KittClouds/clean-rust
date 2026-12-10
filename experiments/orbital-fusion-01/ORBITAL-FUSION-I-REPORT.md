# ORBITAL · FUSION I · Hopf's Last Charge

**Workspace:** [`C:\code land\clean-rust\experiments\orbital-fusion-01`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01) (Build Target: `D:\orbital-fusion-01-target`)  
**Predecessors:** `orbital-greenfield-01@86dd6ffa`, `orbital-greenfield-02@a836a83c`, and GF-II Closing Audit `04f51a55` (all preserved unmodified)  
**Custody Posture:** Standalone exploratory engineering (`DEV` + freshly generated unexposed `fresh_holdout` [`fresh_holdout_corpus.json`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/data/fresh_holdout_corpus.json)). `H1`, canonical crates (`phoenix-hyperbolic`, `phoenix-hybrid-space`, `phoenix-turboquant`), visual `phoenix-hopf-space`, `phoenix-hybrid-01`, and ORRÆA remain untouched. Zero remote push or production promotion.

---

## Executive Synthesis Across Streams I–V

Orbital Fusion I compiled cleanly (`cargo clippy --offline --all-targets -- -D warnings` with `0` warnings; `5/5` integration tests in [`fusion_identities.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/crates/orbital-fusion/tests/fusion_identities.rs)) and executed end-to-end native experiments across real `507` (`h0`), `1,520` (`factorial + fresh_holdout`), and `5,040` (`h0_scale`) `768D` `.b4.phxq1` populations under live `gemma300_q4` and `jina_v5_nano_q4f16`:

1. **Stream I · The Warped Relational Query ([`ORBITAL-FUSED-RELATIONAL-QUERY.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-FUSED-RELATIONAL-QUERY.md)):**
   - **Woodbury Factorization Eliminates Dense `768x768` Bottleneck:** Within-entity covariance $C_T$ on `train_dev` has exact algebraic rank `450` (`eff_rank = 47.53` Gemma, `65.84` Jina). Using `WoodburyMetricW` at `rank=32` cuts query-side fusion `q* = W L f_r(x)` + normalization from **`545.1 µs` (dense `768x768`) -> `48.8 µs` (Gemma) / `44.2 µs` (Jina)** (`11.2x–12.4x` speedup, `q_unit` rel err `4.58e-3 / 2.71e-3`).
   - **Sub-Millisecond Hypothesis Confirmed Without Re-Indexing TQ4:** Recruiting unmodified raw `.b4.phxq1` (`5,040 x 768D` `h0_scale`) with a tiny `10,080 B` (`2 B/item`) FP16 candidate norm sidecar $n_y = \sqrt{y^\top W y}$ (`max rel err 8.83e-4`) executes complete fused query prep + TQ4 scan + sidecar rerank in **`314.0 µs` warm (`p95 = 380.5 µs`) on Gemma and `394.2 µs` (`p95 = 563.0 µs`) on Jina** (`~11x–12x` faster than `3.84–4.23 ms` exhaustive $s_W$, reaching `0.833–0.917` R@1 / `0.921–0.925` R@10 vs exact $s_W$, or **`1.000 / 0.992` at `329.6 µs` (`L=20`) exact FP32 rerank**).
   - **10-Arm Causal Disentanglement:** Neither `f_r` alone (`0.000`), `L` alone (`0.000`), nor `W` alone (`0.000`) moves unseen entities off `root_concept`; `transform + two-band` drives the leap (`0.388` `eval_entity`, `0.588` `eval_campaign`, `0.945` `eval_template`, `0.375` `fresh_holdout` Gemma), while unmodified TQ4 exact-rerank (`arm09c`) reproduces exhaustive $s_W$ oracle identically (`0.388 / 0.600 / 0.945 / 0.350`) in **`~231 µs` (`r=32`)–`643 µs` (`r=450`)**.

2. **Stream II · Adaptive Relational Energy ([`ORBITAL-RELATIONAL-ENERGY-ATLAS.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-RELATIONAL-ENERGY-ATLAS.md)):**
   - **Exact Feasible Ratio Atlas:** Keeping `root_concept` inside the pool, `train_dev` (`seen`) has `95.8%` feasible queries (`med k_min = 0.53`), whereas unseen Gemma splits drop to **`37.5%` (`eval_entity`), `59.4%` (`fresh_holdout`, `med k_min = 4.06`, `med k_max = 6.41`)**, and `0.0%` (`eval_natural`). On **Jina**, novel-entity feasible rate collapses to **`11.9%` (`fresh_holdout`) / `8.7%` (`eval_campaign`)**.
   - **Non-Oracle Policies Tested Zero-Leakage on `fresh_holdout`:** Baseline `k=1.0` scores `0.000` (`root=1.00`); macro-DEV `fixed_dev_optimal` (`k_W=4.50`) lifts Gemma `fresh_holdout` to **`0.362`**; `participation_conditioned_dev` (`k(p) = -6.01*p + 5.16`) reaches **`0.388`** (`eval_entity 0.425`, `eval_campaign 0.625`); `relation_specific_dev` reaches **`0.475`** (`eval_entity 0.487`, `eval_template 0.950`).

3. **Stream III & IV · Anchored Projective & 3D Polytope ([`ORBITAL-ANCHORED-PROJECTIVE-ATLAS.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-ANCHORED-PROJECTIVE-ATLAS.md)):**
   - **Honest Scientific Discovery on Phase Orbits:** Closed-form `S = c + sqrt(a^2+b^2)` agrees with 360-angle max to `2.18e-6` (`skew_err 6.66e-16`), cold `tq4_anchored_static_m4_l20` runs in **`1.27 ms` (`1.000` R@10 vs `10.89 ms` exhaustive 3-proj)**, and the 3D `(c, a, b)` polytope bound has **`0` soundness violations** (`25% / 37.5%` cert on `m8_l40`, slack `0.058`). **However**, on multi-role discovery tasks (`eval_entity`, `eval_template`, `fresh_holdout`), pure zero-bias anchored projective scores `0.000` (`stayed_root = 1.000`), while bias-bearing `matched_real_local_shift_rot_mean` reaches `1.000` (`eval_template` `ex_root`) — proving relations are bias-shifted transforms, not zero-bias phase orbits.

4. **Stream V · Cooperation, Policy Selection & Disposition ([`ORBITAL-FINAL-DISPOSITION.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-FINAL-DISPOSITION.md)):**
   - Audited multi-scale scaling (`507 / 1,520 / 5,040`), caught a genuine abstention gap where raw 16D random-projection energy (`2–6%`) missed `7–8/8` `fresh_unrelated` distractors without a margin gate, and showed Gemma + Jina `rrf_gemma_prior_15_05` helps on shared strong splits (`eval_template`: `0.945 -> 0.965`, `wrong_entity = 0.000`) while degrading unseen-entity splits where Jina fails (`0.388 -> 0.250`).

### Full Report Index
- [`ORBITAL-FUSED-RELATIONAL-QUERY.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-FUSED-RELATIONAL-QUERY.md)
- [`ORBITAL-RELATIONAL-ENERGY-ATLAS.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-RELATIONAL-ENERGY-ATLAS.md)
- [`ORBITAL-ANCHORED-PROJECTIVE-ATLAS.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-ANCHORED-PROJECTIVE-ATLAS.md)
- [`ORBITAL-FINAL-ACQUISITION-ECONOMICS.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-FINAL-ACQUISITION-ECONOMICS.md)
- [`ORBITAL-FUSION-NEGATIVE-RESULTS.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-FUSION-NEGATIVE-RESULTS.md)
- [`ORBITAL-FINAL-COMPUTATIONAL-ORGAN-INVENTORY.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-FINAL-COMPUTATIONAL-ORGAN-INVENTORY.md)
- [`ORBITAL-FINAL-DISPOSITION.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-FINAL-DISPOSITION.md)
- [`ORBITAL-CONFIRMATORY-GATE-PROPOSAL.md`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-CONFIRMATORY-GATE-PROPOSAL.md)
- [`ORBITAL-FUSION-I-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/ORBITAL-FUSION-I-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json)
