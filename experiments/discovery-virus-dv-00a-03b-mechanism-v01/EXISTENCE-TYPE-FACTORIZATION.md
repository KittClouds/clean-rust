# Existence-Type Factorization Report (`Stage M0–M5 · GA_MECHANISM_FRESH`)

**Artifact:** [STAGE-M1-M9-RESULTS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M1-M9-RESULTS.json)  
**Population:** `GA_MECHANISM_FRESH` (`864` docs, `8,590` `P6_B02` candidates, `828` gold entities, `756` accessible)

## 1. Factorization Hypothesis Test (`GA-H01`)

We separate **algebraic joint factorization** (`q_joint = 1 - p_NE(x)` from the 5-class joint softmax) from **genuine independently learned binary admission** (`q(x) = sigma(w_e^T x + b_e)` decoupled from 4-way conditional typing `r_k(x) = softmax_4(W_t x + b_t)`):

| Model Arm | Exact P | Exact R | Exact F1 | Joint F1 | Ident. Type Acc | Lowercase (`36`) | Nested (`144`) | Brier | ECE | AP |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `M0_FROZEN_T11_CAL080` | `1.0000` | `0.2464` | `0.3953` | `0.2907` | `0.5909` | `0.0000` | `0.0000` | `0.0389` | `0.0334` | `0.7761` |
| `M0_ALG_FACTOR_T11_050` | `0.6818` | `0.4348` | `0.5310` | `0.3894` | `0.6667` | `0.0000` | `0.0000` | `0.0389` | `0.0334` | `0.7761` |
| `M1_JOINT_REFIT_ARGMAX` | `0.6077` | `0.8043` | `0.6923` | `0.5551` | `0.9540` | `0.5000` | `1.0000` | `0.0405` | `0.0643` | `0.8935` |
| `M1_JOINT_ALG_FACTOR_050` | `0.6223` | `0.8913` | `0.7329` | `0.5303` | `0.9540` | `0.5000` | `1.0000` | `0.0405` | `0.0643` | `0.8935` |
| `M2_FACTORIZED_PARENT_ABI` | `0.9085` | `0.8635` | `0.8854` | `0.6254` | `0.9399` | `0.5000` | `1.0000` | `0.0206` | `0.0454` | `0.8446` |
| `M2_FACTORIZED_GEN_ABI` | `0.9089` | `0.8671` | `0.8875` | `0.7132` | `0.9442` | `0.8056` | `1.0000` | `0.0196` | `0.0386` | `0.8420` |
| `M4_BALANCED_BC3` | `0.9078` | `0.8563` | `0.8813` | `0.6998` | `0.9412` | `0.7500` | `1.0000` | `0.0200` | `0.0398` | `0.7769` |
| `M5_SHARED_LOCAL_BC3` | `0.8253` | `0.9130` | `0.8670` | `0.7271` | `0.9481` | `1.0000` | `1.0000` | `0.0313` | `0.0422` | `0.7420` |

## 2. Key Findings

1. **Matched parent-ABI proof (`M2_FACTORIZED_PARENT_ABI` vs `M1_JOINT`):** Even holding features strictly to the frozen `C0..C4` ABI and identical `GA_ACQ` supervision (`384` docs, `1,831` derived negatives), decoupling binary admission from 4-way typing lifts exact F1 from `0.6923` (`M1_JOINT_REFIT_ARGMAX`) / `0.7329` (`M1_JOINT_ALG_FACTOR_050`) to **`0.8854`** (`+0.1525..+0.1931`) and joint F1 to **`0.6254`** (and **`0.7132`** with Generalized ABI).
2. **Type-uncertainty non-veto (`GA-H02`):** In `M4_BALANCED_BC3`, `15/72` ambiguous-type cases are flagged `ENTITY_TYPE_UNKNOWN` while admission remains `q(x)`-governed (`eF1 = 0.8813`, `explicit_ne_false_admissions = 0`).
3. **Negative result (`GA-H08 = NOT_SUPPORTED`):** Adding shared+mode-residual parameters (`M5_SHARED_LOCAL_BC3`) increased recall (`0.9130`, `36/36` lowercase), yet lowered exact precision (`0.8253`) and overall exact F1 (`0.8670` vs pooled `M4 = 0.8813`), and lost all out-of-ontology/unknown abstentions (`0/72`).
