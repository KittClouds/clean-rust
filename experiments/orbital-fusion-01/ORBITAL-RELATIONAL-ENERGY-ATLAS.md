# ORBITAL · Relational Energy Atlas (`Stream II`)

**Instruments:** [`adaptive_energy.rs`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/crates/orbital-fusion/src/adaptive_energy.rs), [`stream2_adaptive_energy.py`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/python/stream2_adaptive_energy.py)  
**Receipt:** [`stream2_adaptive_energy_results.json`](file:///C:/code%20land/clean-rust/experiments/orbital-fusion-01/artifacts/stream2_adaptive_energy_results.json)

---

## 1. Exact Feasible $\kappa = \lambda_\parallel / \lambda_\perp$ Interval Atlas

Solving $\kappa (a_t - a_j) > b_j - b_t$ across all non-paraphrase pool competitors with source `root_concept` retained inside the candidate pool (extended to exact $W$-normalized scores via $a_y^{(W)} = f_\parallel^\top W y / n_y$, $b_y^{(W)} = f_\perp^\top W y / n_y$):

| Model & Split (`W` metric) | Feasible | Empty | Narrow `<1` | Broad `>=2` | Median `[k_min, k_max]` | Lower Blocker Mode | Upper Blocker Mode |
|---|---:|---:|---:|---:|---|---|---|
| Gemma `train_dev` (`500`) | `0.958` | `0.042` | `0.028` | `0.920` | `[0.531, 17.62]` *(64% unb.)* | `source_ret` `395` | `none` `321`, `wrong_ent` `123` |
| Gemma `eval_entity` (`80`) | `0.375` | `0.625` | `0.038` | `0.250` | `[3.452, 6.381]` | `source_ret` `53`, `role` `27` | `wrong_ent` `71`, `role` `9` |
| Gemma `eval_campaign` (`80`) | `0.675` | `0.325` | `0.150` | `0.363` | `[3.052, 5.285]` | `source_ret` `55`, `role` `25` | `wrong_ent` `69`, `role` `11` |
| Gemma `eval_template` (`200`) | `0.870` | `0.130` | `0.020` | `0.830` | `[0.805, 18.51]` *(56% unb.)* | `source_ret` `145`, `role` `53` | `none` `111`, `wrong_ent` `52` |
| Gemma `eval_joint` (`160`) | `0.369` | `0.631` | `0.125` | `0.125` | `[3.524, 5.424]` | `source_ret` `95`, `role` `65` | `wrong_ent` `126`, `role` `34` |
| Gemma `eval_natural` (`20`) | **`0.000`** | **`1.000`** | `0.000` | `0.000` | `[null, null]` | `wrong_ent` `15`, `src` `5` | `wrong_ent` `19` |
| Gemma `eval_final_reserved` *(exposed)* | `0.300` | `0.700` | `0.050` | `0.175` | `[3.747, 6.072]` | `source_ret` `33` | `wrong_ent` `36` |
| Gemma **`fresh_holdout`** *(unexposed, `160`)* | **`0.594`** | `0.406` | `0.188` | `0.275` | **`[4.061, 6.412]`** | `source_ret` `148` | `wrong_ent` `151` |
| Jina `eval_entity` (`80`) | **`0.200`** | `0.800` | `0.038` | `0.125` | `[5.372, 10.81]` | `wrong_role` `58`, `src` `18` | `wrong_role` `48`, `ent` `27` |
| Jina `eval_campaign` (`80`) | **`0.088`** | `0.913` | `0.050` | `0.013` | `[2.965, 4.472]` | `wrong_role` `64` | `wrong_role` `51`, `ent` `24` |
| Jina **`fresh_holdout`** *(unexposed, `160`)* | **`0.119`** | **`0.881`** | `0.019` | `0.069` | `[4.850, 6.796]` | `wrong_role` `84`, `src` `72` | `wrong_ent` `79`, `role` `72` |

**Structural Finding:**
- On **Gemma**, lower boundaries are set by **`source_retention`** (`92.5%` of `fresh_holdout`) while upper boundaries are set by **`wrong_entity`** (`94.4%` of `fresh_holdout`). Seen-entity DEV intervals lie near `k >= 0.53`, whereas novel entities shift the feasible window up to **`kappa in [3.4, 6.4]`**.
- **Negative Participation Slope:** Because low-participation queries ($p = \|P_V x\|^2 \approx 0.05..0.10$) have smaller active component $a_y$, overcoming $b_y = f_\perp^\top y$ requires higher $\kappa$ (`corr(part, k_min) = -0.309` raw / `-0.397` `eval_template`, OLS slope $\kappa(p) = -6.01 p + 5.16$).
- On **Jina**, `80–91%` of unseen-entity queries have **empty** feasible $\kappa$-intervals regardless of tuning because `wrong_role` and `wrong_entity` invert both bounds simultaneously.

---

## 2. Non-Oracle Weighting Policy Evaluation (Fitted Strictly on Macro DEV, Tested on `fresh_holdout`)

Note: `eval_final_reserved` was previously exposed during GF-II's closing audit; **`fresh_holdout`** (`F01..F08 x t20..t23`) remained completely unexposed until locked policies ran once (`root_concept` kept inside candidate pool):

| Policy (Gemma, `W` metric) | DEV `train_dev` | DEV `eval_entity` | `eval_campaign` | `eval_template` | `exposed_dev_reserved` | Unexposed **`fresh_holdout`** (`root / wrE`) |
|---|---:|---:|---:|---:|---:|---|
| `fixed_1_0_baseline` | `0.852` | `0.000` | `0.000` | `0.785` | `0.000` | `0.000` (`1.000 / 0.000`) |
| `fixed_dev_optimal` (`k=4.50`) | `0.940` | `0.425` | **`0.625`** | `0.945` | **`0.375`** | `0.362` (`0.356 / 0.281`) |
| **`participation_conditioned_dev`** | `0.938` | `0.425` | **`0.625`** | `0.945` | `0.350` | **`0.388`** (`0.275 / 0.338`) |
| **`relation_specific_dev`** *(oracle-free)* | `0.940` | **`0.487`** | `0.550` | **`0.950`** | `0.325` | **`0.475`** (`0.312 / 0.213`) |
| `margin_conditioned_dev` | `0.938` | `0.362` | `0.600` | `0.945` | `0.275` | `0.263` (`0.562 / 0.175`) |
| `adaptive_with_abstain_fallback` | `0.938` | `0.425` | `0.625` | `0.945` | `0.350` | `0.388` (`abstain = 0.000`) |

On **Jina `fresh_holdout`**, `fixed_dev_optimal` (`k=1.75`) stays stuck (`0.000`, `root=0.988`), `participation_conditioned` reaches only `0.106` (`wrE=0.425`), and `abstain_fallback` abstains `3.1%` (`exec_H1=0.110`). Thus non-oracle relation-specific and participation-conditioned policies deliver **`+38.8` to `+47.5 pp`** Hit@1 over default `(1,1)` on Gemma `fresh_holdout`, while Jina remains bounded near `~0.11`.
