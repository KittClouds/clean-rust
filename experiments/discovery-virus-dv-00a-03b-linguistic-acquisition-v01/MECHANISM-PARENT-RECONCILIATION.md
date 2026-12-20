# Narrow Mechanism Parent Reconciliation (`Stage L0.4`)

**Machine Receipt:** [STAGE-L0-RECONCILIATION.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-linguistic-acquisition-v01/artifacts/receipts/STAGE-L0-RECONCILIATION.json)  
**Implementation:** [src/reconcile_l0.rs](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-03b-linguistic-acquisition-v01/src/reconcile_l0.rs)  
**Review Questions Addressed:** All six parent clarifications from Section 5 `L0.4` and `note_b505c75914494cc3` (append-only, strictly on controlled `DEV/R5/AR/GA`).

## 1. Occurrence-Level `BC0` vs `BC3` Diff (`L0.4a`)

Across all **`8,590`** `P6_B02` candidates in `GA_MECHANISM_FRESH` (`864` docs):
- `bc0_admitted = 781`, `bc3_admitted = 781`
- **`bc3_suppressed_events = 0`**, **`symmetric_occurrence_diff = 0`**, **`docs_with_any_diff = 0`**, **`per_occurrence_identical = true`**.
- **Conclusion:** `BC3` produces zero change even at the individual span level relative to `BC0` once `M4_BALANCED` is calibrated; **`BC0` is confirmed as the default boundary policy** until a natural-language contrast shows a nonzero `BC3` gain (`RV-H13`).

## 2. Actual `GA` Supervision Ledger (`L0.4b`)

| Source Split | Docs | Entity Pos | Type-Labeled | Derived Neg | Local Pairs | Notes |
|---|---:|---:|---:|---:|---:|---|
| `DEV_S32` (masked) | `S32` | `128` | — | `821` | `0` | Total `949` |
| `GA_ACQ` | `384` | `368` | `304` (`64` masked) | `1,831` | `2,024` | `GM08`/`GM09` mask type |
| `GA_CONTRAST` | `24` pairs | `80` | — | `16` | `0` | Total `96` examples |
| **Pooled `M4` Fit** | — | **`576`** | — | **`2,668`** | **`2,024`** | **`3,292` total examples** |

(`GA_CAL` adds `192` docs / `1,903` scored candidates for threshold/Platt fitting.)

## 3. Novel-Surface & Type Denominators (`L0.4c`, `L0.4d`)

- **`L0.4c` Novel Denominator:** In `GA_MECHANISM_FRESH`, `828` gold mentions include **`613` strictly novel-surface mentions** vs acquisition/dev lowercase vocabulary (`all_gold_novel_surface = false`, clarifying why `novel_entity_recall = 0.8563` only matched overall recall under `pop_ga`'s stem-family flag).
- **`L0.4d` Conditional Type Accuracy Denominators:** Out of `612` identifiable gold mentions (`540` accessible under `P6_B02`):
  - **Accessible Gold-Oracle Conditional Type Accuracy:** `513 / 540 = 0.9500`
  - **Admitted Identifiable Conditional Type Accuracy:** `464 / 493 = 0.9412`

## 4. Same-Model Source Calibration Ablation on `M4_BALANCED` (`L0.4e`)

Holding the trained `M4_BALANCED` weights **strictly fixed** and swapping only the Platt policy:

| Policy (Fixed `M4`) | Scale / Shift / `tau` | `DEV_ORIGINAL` eF1 (`P`) | `R5_EXPOSED` eF1 | `AR_FRESH` eF1 | `GA_FRESH` eF1 (`jF1`) |
|---|---|---:|---:|---:|---:|
| `CAL0_RAW_050` | `1.00 / 0.00 / 0.50` | `0.8479` (`0.7445`) | `0.8511` | `0.5394` | **`0.9000`** (`0.7262`) |
| `CAL2_DEV_ONLY` | `0.706 / -0.696 / 0.85` | **`0.9470`** (`0.9848`) | `0.5618` | `0.6291` | `0.8964` (`0.7174`) |
| `CAL3_GA_ONLY` | `0.539 / -0.855 / 0.76` | `0.9426` (`0.9888`) | `0.5116` | `0.6331` | `0.8813` (`0.6998`) |
| `CAL4_POOLED_DEV_GA` | `0.639 / -0.738 / 0.84` | `0.9426` (`0.9888`) | `0.5047` | `0.6325` | `0.8785` (`0.6978`) |

**Scientific Finding:** Calibrating `M4` directly on `DEV_CAL` alone (`0.9470`) or `DEV+GA` pooled (`0.9426`) still trails frozen `T11_CAL` (`0.9805`) by **`-0.0335` to `-0.0379`**, proving **`GA-G7` regression is predominantly learning/representation-induced (`M4` generalized features vs `T11` specialized `DEV` lexical weights), NOT merely shifted-Platt threshold drift**.

## 5. M10 Timing Model Identity (`L0.4f`)

Confirmed via `discovery-virus-dv-00a-03b-mechanism-v01/src/bench_m10.rs#L441-L466`: the Stage M10 arms labeled `P6_B02_M2_STREAMED_K3`, `COMPILED_K4`, and `BC3_FULL_K4` actually timed **`m4_model` (`M4_BALANCED`) + `CAL3_SHIFTED_PLATT`** (`+ bc3` for `BC3_FULL_K4`).
