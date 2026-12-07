# Counterfactual Invariance Atlas (`Stage M3 · GA-H04`)

**Artifact:** [STAGE-M1-M9-RESULTS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M1-M9-RESULTS.json)  
**Population:** `GA_CONTRAST` (`24` counterfactual pairs: `16` semantic-preserving case/surface invariance pairs + `8` label-changing lexical/context contrast pairs)

## 1. Controlled Ablation (`M3_CF_ORDINARY_NO_LINV` vs `M3_CF_INVARIANT_WITH_LINV`)

To test whether explicit counterfactual consistency regularization `L_inv` adds value over grounded counterfactual augmentation + orthographic masking alone, we compare both variants under identical `GA_ACQ` + Generalized Feature ABI:

| Arm | Exact F1 (`GA_FRESH`) | Joint F1 | Lowercase (`36`) | Ident. Type Acc | Contrast Invariance (`16`) | Label Contrasts (`8`) |
|---|---:|---:|---:|---:|---:|---:|
| `M2_FACTORIZED_PARENT_ABI` | `0.8854` | `0.6254` | `0.5000` | `0.9399` | **`0 / 16`** | **`0 / 8`** |
| `M2_FACTORIZED_GEN_ABI` | `0.8875` | `0.7132` | `0.8056` | `0.9442` | — | — |
| `M3_CF_ORDINARY_NO_LINV` | **`0.8889`** | **`0.7198`** | `0.7778` | `0.9425` | **`16 / 16`** | `2 / 8` |
| `M3_CF_INVARIANT_WITH_LINV` | **`0.8889`** | **`0.7198`** | `0.7778` | `0.9425` | **`16 / 16`** | `2 / 8` |
| `M4_BALANCED_BC3` (group-balanced + masked aug) | `0.8813` | `0.6998` | `0.7500` | `0.9412` | **`16 / 16`** | **`8 / 8`** |

## 2. Scientific Verdict

1. **`GA-H04` SUPPORTED WITHIN SCOPE:** Generalized invariance features + counterfactual supervision jump semantic-preserving contrast invariance from **`0/16`** (`M2_PARENT_ABI`) to **`16/16` (`100%`)**, and `M4_BALANCED` achieves **`8/8` (`100%`)** label-changing contrast sensitivity (vs `0/8` in `M2_PARENT_ABI` and `2/8` in un-balanced `M3`).
2. **Negative ablation finding (Honest Collapse):** Explicit `L_inv` penalty (`M3_CF_INVARIANT_WITH_LINV`) produced **exact identity** with `M3_CF_ORDINARY_NO_LINV` (`0.8889` vs `0.8889` eF1, `16/16`, `2/8`), showing that ordinary grounded counterfactual augmentation + masked channels already captures the invariance gain and `L_inv` adds unnecessary training complexity unless stronger non-aligned shift stresses it.
