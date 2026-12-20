# Learning & State Economics Report (`Stage M1–M5 · GA_ACQ`)

**Receipts:** [STAGE-M1-M9-RESULTS.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M1-M9-RESULTS.json) · [STAGE-M5-SUPERVISION.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/artifacts/receipts/STAGE-M5-SUPERVISION.json) · [SUPERVISION-LEDGER.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-mechanism-v01/SUPERVISION-LEDGER.json)

## 1. Retained State & Training Footprint

- **Primary `M4_BALANCED_BC3` pooled training (`384` `GA_ACQ` docs, `1,831` derived negatives, `2,024` `BC3` local pairs):** Retained serialized coefficient budget **`242,788` bytes** (`~237 KiB`), compact enough to fit entirely inside L2 CPU cache with zero neural parameters or embedding tables.
- **Stage M5 fixed `S32 + 32` training policies:**
  - `train_ms`: ranges from **`55.70 ms`** (`SG2_FIXED_DIVERSE_STRATA`) to **`77.72 ms`** (`SG0_SOURCE_ONLY`), keeping full CPU-only sparse SGD under **`100 ms`** even with counterfactual & group-balanced passes.
  - Retained feature state across `S32` policies: **`165,568 B`** (`SG3`, `3,762` unique features) to **`204,112 B`** (`SG0`, `4,638` unique features).
  - Paid acquisition ladder (`160 + 0/+8/+16/+32`): **`76.72 ms` (`204,112 B`)** at `+0` up to **`94.94 ms` (`221,316 B`)** at `+32` informative docs.

## 2. Selection Cost Accounting

- Zero-cost selection (`SG0`, `SG1_RANDOM`): `0` selection ops.
- Stratified / redundant selection (`SG2 = 32`, `SG5 = 33` ops).
- Uncertainty & Diversity-Density (`SG3`, `SG4`, and `INFORMATIVE_SG4` ladder): **`3,806` observable candidate scoring operations** over unlabeled `GA_ACQ` pools without touching labels prior to selection (`0` free oracle peeking).
