# Supervision Geometry Atlas (`Stage M5 · SG0..SG5 · GA-H05`)

**Artifact:** [STAGE-M5-SUPERVISION.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M5-SUPERVISION.json)  
**Cross-Lab Link:** [CROSS-LAB-INHERITANCE.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/CROSS-LAB-INHERITANCE.md) (FIREFLY `CA-3` & `CA-4`)

## 1. Fixed Budget Comparison (`S32 = 160` Grounded Base + `32` New Acquisition Docs)

Every Stage M5 arm includes exact selection-cost (`selection_ops`), derived-negative (`base_dev_negatives = 789`), training compute (`train_ms`), and retained model state (`retained_bytes`) accounting:

| Policy (`SG0..SG5`) | New Acq Docs | Selection Ops | Train (ms) | Examples | Unique Feats | Distinct Sigs | Redundant Sigs | Spectral Cov. Proxy | Eval P | Eval R | Eval eF1 | Eval AP |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `SG0_SOURCE_ONLY` | `0` | `0` | `77.72` | `949` | `4,638` | `877` | `72` | `61.40` | `0.6434` | `0.2222` | **`0.3303`** | `0.6136` |
| `SG1_RANDOM_PERMISSIBLE` | `32` | `0` | `61.19` | `777` | `4,021` | `668` | `109` | `61.35` | `0.8545` | `0.5109` | **`0.6395`** | `0.7762` |
| `SG2_FIXED_DIVERSE_STRATA` | `32` | `32` | `55.70` | `789` | `3,989` | `674` | `115` | `61.13` | `0.8159` | `0.3853` | `0.5234` | **`0.8078`** |
| `SG3_UNCERTAINTY_SELECTED` | `32` | `3,806` | `56.18` | `793` | `3,762` | `610` | `183` | `60.10` | `0.7391` | `0.4106` | `0.5280` | `0.6175` |
| `SG4_DIVERSITY_DENSITY` | `32` | `3,806` | `57.88` | `796` | `3,947` | `676` | `120` | `59.91` | `0.5979` | **`0.5423`** | `0.5687` | `0.5399` |
| `SG5_REDUNDANT_CONTROL` | `32` | `33` | `58.73` | `760` | `3,784` | `639` | `121` | `61.48` | `0.6925` | `0.3237` | `0.4412` | `0.5988` |

## 2. Geometry & FIREFLY Synthesis

1. **Outperforming source-only (`GA-H05` SUPPORTED):** Diverse (`SG2 = 0.5234` eF1 / `0.8078` AP) and diversity-density (`SG4 = 0.5687` eF1) outperform both source-only (`SG0 = 0.3303`) and redundant control (`SG5 = 0.4412`) at zero hidden label cost.
2. **Honest non-monotone finding (`Q17`):** At the 32-doc budget on uniform strata, `SG1_RANDOM_PERMISSIBLE` (`0.6395` eF1) actually outperformed both fixed strata (`SG2 = 0.5234`, though `SG2` led in `AP = 0.8078`) and uncertainty/diversity (`SG3 = 0.5280`, `SG4 = 0.5687`). Consistent with FIREFLY `CA-3` & `CA-4`, uncertainty selection (`SG3`) accumulated higher signature redundancy (`183` vs `115–120`) without matching random/diverse AP, confirming that raw uncertainty alone stalls under correlated candidate redundancy.
