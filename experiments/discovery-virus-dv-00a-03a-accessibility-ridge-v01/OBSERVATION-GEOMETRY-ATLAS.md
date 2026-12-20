# Observation Geometry Atlas (`P4`: `G0..G3` & `G_SHAM`)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipt:** `artifacts/receipts/STAGE-B-PROPOSAL-ARMS.json`, `HYPOTHESIS-DISPOSITION.json`

## 1. Geometry Inventory & Resource Accounting

- Learned strictly from unlabeled `Split::Acquisition` documents (`1,920` docs, zero `Qualification`/`Calibration`/`Eval`/`AR_FRESH` contact):
  - `G0_LITERAL`: Exact compiled `A0 + A1` triggers (`P0`).
  - `G1_SHAPE`: Structural/delimiter boundaries (`"..."`, `(...)`, `[...]`, `` `...` ``, `, ...,`) and orthographic/prepositional frames preserving lowercase eligibility and exact source byte offsets.
  - `G2_ASSOCIATION`: `32` corpus-derived token-association classes projected from left/right directional co-occurrence signatures (`table_bytes = 43,724 B`).
  - `G3_HYBRID`: Combined `G0 + G1 + G2`.
  - `G_SHAM`: Frequency-matched permutation of `G2_ASSOCIATION` classes within identical frequency bins (`NC13` verified).
- **Abstraction Collisions Measured:** `949` distinct acquisition vocabulary tokens collapsed into shared association buckets (`p4_association_collisions: 949`). Unlike FPI finite-field frames, linguistic distributional projection is explicitly lossy and non-invertible.

## 2. Empirical Results (`AR-H03: NOT_SUPPORTED`, `AR-H10: FALSIFIED_WITHIN_SCOPE`)

| Geometry Arm | `R5_EXPOSED` Acc (`320`) | `AR_FRESH` Supported Acc (`960`) | Key Outcome |
|---|---:|---:|---|
| `P4_G0_LITERAL` | `0.4000` (`128/320`) | `0.1458` (`140/960`) | Literal triggers fail on unseen frames |
| `P4_G1_SHAPE` | **`1.0000` (`320/320`)** | **`~0.8854` (`850/960`)** | Delimiter & structural cues generalize strongly |
| `P4_G2_ASSOCIATION` | `0.5500` (`176/320`) | **`0.0417`** | Collapses when literal anchor triggers drift into ambiguous bins |
| `P4_G3_HYBRID` | `1.0000` (`320/320`) | `~0.8854` (`850/960`) | Driven entirely by `G1_SHAPE` + `G0`, zero net contribution from `G2` |
| `P4_G_SHAM` | `0.6000` (`192/320`) | **`0.0833`** | Outperforms `G2_ASSOCIATION` (`FALSIFIED_WITHIN_SCOPE` for `AR-H10`) |

## 3. Scientific Verdict

Preserving negative evidence transparently: coarse `32`-class dominant-signature clustering on synthetic `Acquisition` docs lost too much discriminative specificity (`949` collisions), causing `G2_ASSOCIATION` to trail both `G0_LITERAL` (`AR-H03: NOT_SUPPORTED`) and `G_SHAM` (`AR-H10: FALSIFIED_WITHIN_SCOPE`). Simple `G1_SHAPE` structural geometry plus `BF5` cheap interval scoring cleanly beat learned `G2` context abstractions at lower cost.
