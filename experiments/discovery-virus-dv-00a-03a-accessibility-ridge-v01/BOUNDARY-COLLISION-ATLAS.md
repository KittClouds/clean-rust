# Boundary Collision & Structural Preservation Atlas

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipts:** `STAGE-B-PROPOSAL-ARMS.json`, `NEGATIVE-CONTROL-RECEIPT.json`, `STAGE-E-FACTORIAL.json`

## 1. Abstraction & Boundary Collisions

- **Distributional Context Class Collisions (`P4_G2_ASSOCIATION`):** Projecting `Acquisition` vocabulary into `32` distributional bins collided **`949` distinct lexical identities** across shared buckets (`p4_association_collisions = 949`), degrading literal anchor specificity (`G2_ASSOCIATION = 4.17%` vs `G_SHAM = 8.33%`).
- **Source Coordinate Integrity:** All candidate origins (`P0`, `BF4`, `BF5`, `BILOU`, `G1_SHAPE`, `G2_ASSOC`, `P5`, `P6`) retain exact UTF-8 byte offsets (`NC06: bad_utf8=0`, `NC07: bad_slice=0`, `NC05: exact span dedup`).

## 2. Preservation of Difficult Structural Cohorts (`AR03`, `AR06`, `R05`)

- **Lowercase & Ordinary-Word Entities (`AR03`):**
  - `BF5_B02`: `0.5000` accessibility (`BF5_B03 = 0.5563`; `BF5_B04 = 0.7563`)
  - `G1_SHAPE` & `P6_UNION_B02/B03`: **`0.8125`** accessibility (`65 / 80` across lowercase targets vs `0.0000` under `BF4_B02` and `BILOU`)!
  - Downstream classifier impact: in `DEV_ORIGINAL`, `T11_RAW050` raised `lowercase_entity_recall` from `0.7083` (`T00`) to `0.8333`; on `AR_FRESH`, all `lowercase_entity_recall` was rejected by `A3_LOGISTIC` (`0.0000`) because `C0_SHAPE` penalizes unseen lowercase starts.
- **Nested & Overlapping Entities (`AR06`):**
  - Flat `P3_BILOU_GREEDY`: **`0.0000`** nested accessibility; `P3_BILOU_CONSTRAINED_DP`: `0.5000`.
  - **`BF5` & `P6_UNION_B02/B03`**: **`1.0000`** accessibility (`20/20` nested docs preserved simultaneously in `NC11`), though downstream `A3` rejected nested `AR06` entities on `AR_FRESH` (`nested_entity_recall = 0.0000` in `STAGE-E`).
- **Frozen `A0` Lexical Output (`NC10`):** All `1,364` R05 lexical matches on `Shortrun` are preserved across all combined pipelines (`reconcile_spans`).
