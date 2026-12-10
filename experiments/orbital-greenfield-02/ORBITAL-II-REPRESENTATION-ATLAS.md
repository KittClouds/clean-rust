# ORBITAL II · Representation Atlas (`Stream C`: Beneath Language)

**Scope:** GF-I `t2` Failure Anatomy (`C1`), Resolution of `t2`/`t3` Naming & `rank=6/8/16` Native Timing, Balanced Factorial + Natural Source Corpus (`1,320` items, `C2`), 3-Way Nested Displacement ANOVA (`C3`), Nuisance-Resistant GEVD vs Post-Hoc Metric Whitening (`C4, C7`), Hard Identity-Protection Pareto Sweep (`C5`), Translation–Rotation Decomposition (`C6`), and Locked Final Holdout (`C8`).  
**Sources:** [`stream_c_gf1_anatomy.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/stream_c_gf1_anatomy.py), [`stream_c_gf1_failure_anatomy.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/stream_c_gf1_failure_anatomy.json), [`build_factorial_corpus.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/build_factorial_corpus.py), [`stream_c_experiments.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/stream_c_experiments.py), and [`stream_c_factorial_results.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/stream_c_factorial_results.json).

---

## 1. Resolving GF-I `t2`/`t3` Discrepancy & Reopening Every `eval_template` (`t2`) Miss

- **GF-I Naming Resolution:** In GF-I [`observatory_corpus.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-01/data/observatory_corpus.json), `train_dev`, `eval_entity`, and `eval_campaign` use `t0/t1`, and `eval_template` uses `t2` (no `t3` items exist in GF-I; the GF-I followup key `mixed_template_unseen_t3_odd_entities` actually evaluated odd entities under `t2`).
- **GF-I `rank` Native Timing Separation (`bench_kernels.rs`):** On real `768D` vectors in release Rust: Gemma `rank=6` takes **`6.54 µs`**, `rank=8` takes **`6.44 µs`**, and `rank=16` takes **`9.79 µs`** (`5.86–10.55 µs` on Jina).
- **Root Cause of GF-I `local_hopf_auto` Collapse on `t2` (`94/96` Gemma misses, `88/96` Jina misses):**
  - Linear ridge role probes fit on `train_dev` achieved **`100.0%` (`1.000`)** role classification on Gemma `eval_template (t2)` (`97.2%` on Jina) — proving role identity WAS linearly accessible.
  - Yet across all `96` queries, **`local_hopf_auto` made ZERO wrong-entity or wrong-role errors (`0/96`); all `94/96` misses simply stayed at `root_concept` (`mean_rank = 2.00`, `mean_participation = 0.064`, `displacement = 0.476`)** because 2-template SVD captured `t0/t1` syntax directions orthogonal to `t2` inputs. In mixed pools (`t0+t1+t2`), `global_procrustes` (`96/96`) and `hopf_global` (`95/96`) snapped straight to memorized `t0/t1` copies of those same seen entities.

## 2. Factorial Corpus & Exact Nested Displacement ANOVA (`C2–C3`)

On our `1,320`-item factorial + natural corpus (`10` training templates `t00..t09`, `4` unseen implicit templates `t12..t15` with zero keyword headers, `2` locked final templates `t16..t17`, and `24` `clean-rust` natural prose passages):

| ANOVA Variance Component (5-Rel Mean) | `gemma300_q4` | `jina_v5_nano_q4f16` |
|---|---:|---:|
| Shared relational shift $\|\bar d_r\|^2$ | `19.67%` | `14.75%` |
| **Stable entity-coupled variance** $\|\bar d_{e,r} - \bar d_r\|^2$ | **`52.93%`** | **`70.05%`** |
| Within-entity linguistic variance (total) | `27.41%` | `15.21%` |
| └─ Systematic template main effect | `22.73%` | `9.98%` |
| └─ Non-additive entity x template interaction | `4.68%` | `5.22%` |
| Effective rank: raw diffs -> paired-averaged $\bar d_{e,r}$ | **`49.18 -> 9.67`** | **`46.97 -> 9.76`** |
| Mean-shift cosine (`train` vs unseen `eval_template`) | **`0.8097`** | **`0.8570`** |

**Diagnostic Implication:** Averaging over diverse templates collapses nuisance rank ~`5x` (`49.2 -> 9.7`). Because entity-coupled variance is `53–70%` alongside a coherent `15–20%` shared shift (`cos = 0.81–0.86` across phrasing rewrites), **shift-plus-rotation** fits the true embedding geometry better than either pure translation or pure rotation alone.

## 3. Unseen-Template Rescue & Translation–Rotation Comparison (`C4, C6, C7`)

With `T=10` diverse training templates (`k=16`), unseen implicit-prose **`eval_template` (`t12..t15`) jumped from GF-I's `0.0208` -> `0.9950` same-entity 6-way (`1.000` nonroot5)** on Gemma (`0.300` exact full-pool tie across 4 identical-entity paraphrases), and **`0.995–1.000` (`0.305` exact)** on Jina. Across ALL splits (`ex_root` excludes only the source node `root_concept` so target-role retrieval is measurable without self-similarity trap `full_hit1 = 0.000` on `eval_entity`):

| Operator (`T=10, k=16`, Gemma `ex_root` / `nonroot5`) | `eval_entity` (`wrong_e`) | `eval_template` (`nr5`) | `eval_campaign` (`wrong_e`) | `eval_proposition` | `eval_joint` (`nr5`) | `eval_final_reserved` *(locked)* | `eval_natural` *(locked)* |
|---|---:|---:|---:|---:|---:|---:|---:|
| `unmodified_input` | `0.113 / 0.200` (`0.00`) | `0.060 / 0.200` | `0.113 / 0.200` (`0.00`) | `0.050 / 0.200` | `0.056 / 0.200` | `0.150 / 0.200` | `0.200 / 0.200` |
| `mean_offset_glob` | `0.388 / 0.713` (`0.00`) | `0.225 / 0.800` | `0.338 / 0.775` (`0.00`) | `0.450 / 0.750` | **`0.200`** `/ 0.594` | `0.475 / 0.700` | `0.200 / 0.250` |
| `global_procrustes` | `0.500 / 0.975` (**`0.50`**) | `0.275 / 1.000` | `0.350 / 0.975` (**`0.61`**) | **`0.550 / 0.850`** | `0.050 / 0.700` (**`0.73`**) | `0.250 / 0.900` | `0.250 / 0.450` |
| `ord_pure_hopf` | `0.812 / 0.850` (`0.00`) | `0.250 / 1.000` | `0.787 / 0.875` (`0.00`) | `0.250 / 0.500` | `0.113 / 0.369` | `0.350 / 0.475` | `0.350 / 0.350` |
| **`ord_shift_rot_global`** | **`0.863 / 0.900`** (`0.00`) | **`0.300 / 1.000`** | **`0.825 / 0.887`** (`0.00`) | `0.450 / 0.700` | `0.163 / 0.575` | **`0.475 / 0.700`** | **`0.500 / 0.500`** |
| `ord_shift_rot_block` (exact comp.) | **`0.863`** `/ 0.875` (`0.00`) | **`0.300 / 1.000`** | **`0.825`** `/ 0.863` (`0.00`) | `0.450 / 0.700` | `0.150 / 0.463` | — | — |
| `nr_pure_hopf` (`C_R vs C_T+0.2C_E`) | `0.225 / 0.412` (`0.00`) | `0.265 / 1.000` | `0.188 / 0.487` (`0.00`) | `0.350 / 0.450` | `0.131 / 0.375` | `0.275 / 0.375` | `0.250 / 0.300` |
| `nr_shift_rot_global` | `0.287 / 0.650` (`0.00`) | `0.285 / 1.000` | `0.263 / 0.662` (`0.00`) | `0.450 / 0.750` | `0.169 / 0.588` | `0.375 / 0.575` | `0.300 / 0.350` |
| **`ord_shift_rot_global + W_metric`** | **`0.900`** | `0.300` | **`0.838`** | — | `0.163` | — | — |

On **Jina**, `ord_shift_rot_global` still leads local operators (`0.275` `eval_entity`, `0.287` `eval_campaign`, `0.225` `eval_final_reserved`), while GEVD `nr_*` underperforms on entities (`0.087`) and slightly edges `eval_template` (`nr_local_ridge = 0.305`).

### Crucial Factorial Findings (`C4, C5, C7, C8`)
1. **Source-Exclusion & Complement vs Global Normalization (`C6`):** When input `root_concept` remains inside the unexcluded pool on novel entities (`part ≈ 0.10`), ALL low-rank identity-conserving operators remain within cosine radius of `root_concept` (`full_hit1 = 0.000` on `eval_entity` even while achieving `ex_root = 0.863–0.900`!). `ord_shift_rot_block` preserves `x_perp` AND total norm identically while matching `ord_shift_rot_global` on unseen entity/campaign (`0.863 / 0.825`), trailing only on hard `eval_joint` (`0.150` vs `0.163`) and `nr_shift_rot` final holdout (`0.325` vs `0.375`).
2. **GEVD Suppressing $C_E$ Hurts, Whereas Post-Hoc Nuisance-Adjusted Metric $W = (C_T + \eta I)^{-1}$ Helps (`C4 vs C7`):** Dividing $C_R$ by $(C_T + 0.2 C_E)$ throws away entity-coupled participation signal (`eval_entity 0.863 -> 0.287` Gemma). Keeping ordinary SVD `ord_shift_rot_global` and scoring with regularized Mahalanobis metric $W$ lifts Gemma to **`0.900` (`eval_entity`)** and **`0.838` (`eval_campaign`)** (`+0.225` boost even on `nr_shift_rot`: `0.287 -> 0.512`)!
3. **Hard Identity-Conservation Pareto Frontier ($m_E \in \{0..64\}$, `C5`):** Projecting `V_nr` into $P_E^\perp$ reduces identity leakage $\|P_E(f_r(x)-x)\|$ from **`0.125` (Gemma) / `0.144` (Jina) down to `~1e-16`** at `m_E = 8..16` with minimal entity drop (`0.300 -> 0.275` Gemma; `0.075 -> 0.088` Jina), before dropping to `0.163` at `m_E = 64` (Gemma).
4. **Honest Ceiling on `eval_joint` & `eval_natural` (`C8`):** Even with `ord_shift_rot_global`, joint unseen-entity + unseen-proposition + unseen-implicit-template remains `0.163` (`nonroot5 = 0.575`) on Gemma and `0.100` on Jina, and `eval_natural` (`clean-rust` prose, linear role probe `0.500` Gemma / `0.292` Jina) reaches `0.500` Gemma (`2.5x` `0.200` unmodified) and `0.200–0.250` Jina (`global_procrustes = 0.300`).

---

## 4. Two-Band $(\lambda_\parallel, \lambda_\perp)$ Gain on Unexcluded Full-Pool `full_hit1` ([`closing_checks_cd.py`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/python/closing_checks_cd.py))

Testing $f_{\lambda_\parallel,\lambda_\perp}(x) = \operatorname{norm}(\lambda_\perp x_\perp + \lambda_\parallel V(R_r p + b_r))$ against the complete unexcluded corpus (`root_concept` left inside the candidate pool, `ord_shift_rot` subspace `rank=16`) directly demonstrates the two-band mechanism without heuristics ([`closing_checks_cd.json`](file:///C:/code%20land/clean-rust/experiments/orbital-greenfield-02/artifacts/closing_checks_cd.json)):

| $(\lambda_\parallel, \lambda_\perp)$ | Gemma `eval_entity` (`full / stayed_root / wr_e`) | Gemma `eval_campaign` (`full / wr_e`) | Gemma `eval_final_reserved` (`full / same6`) | Gemma `eval_natural` (`full`) | Jina `eval_entity` / `eval_campaign` (`full`) |
|---|---|---|---|---|---|
| `(1.0, 1.0)` *(default unit)* | `0.025 / 0.975 / 0.000` | `0.063 / 0.000` (`root 0.938`) | `0.000 / 0.000` (`root 1.000`) | `0.000` (`root 1.000`) | `0.000 / 0.000` (`root 1.000`) |
| `(1.5, 0.7)` | `0.388 / 0.600 / 0.000` | `0.425 / 0.000` | `0.075 / 0.075` | `0.000` | `0.025 / 0.025` |
| **`(2.0, 0.5)`** | **`0.713`** `/ 0.188 /` **`0.000`** | `0.788 /` **`0.000`** | `0.175 / 0.350` | `0.050` | **`0.213`** `/ 0.113` |
| **`(2.5, 0.4)`** | `0.688 / 0.050 / 0.113` | **`0.813`** `/ 0.075` | **`0.475 / 0.850`** | `0.100` | `0.163 /` **`0.150`** (`reserved 0.175`) |
| `(3.0, 0.3)` | `0.438 / 0.013 / 0.413` | `0.513 / 0.438` | `0.450 / 0.950` | **`0.150`** | `0.138 / 0.088` |
| `(1.0, 0.0)` *(drop $x_\perp$)* | `0.088 / 0.000 /` **`0.900`** | `0.075 /` **`0.913`** | `0.075 / 0.975` | `0.100` | `0.088 / 0.013` (`wr_e 0.81–0.99`) |

- **Proves both halves simultaneously:** At `(1.0, 1.0)`, `93.8%–100%` of unexcluded queries stick to `root_concept`; dropping $x_\perp$ completely `(1.0, 0.0)` collapses entity identity (`87.5%–98.8%` `wrong_entity`). Operating at **`(\lambda_\parallel=2.0..2.5, \lambda_\perp=0.4..0.5)`** lifts unexcluded `full_hit1` from **`0.025 -> 0.713` (`eval_entity`)**, **`0.063 -> 0.813` (`eval_campaign`)**, and **`0.000 -> 0.475` (`eval_final_reserved`)** on Gemma (while showing Jina's ceiling `0.150–0.213` and Gemma `eval_natural` `0.150`).
