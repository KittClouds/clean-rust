# Append-Only Erratum & R0 Reconciliation for DV-00A.2 V01 (`DV00A2R-APPEND-ONLY-ERRATUM-FOR-V01`)

**Applies to:** `research:run:discovery-virus-dv-00a-02-contextual-field:dv-00a-02-contextual-field-v01:a001` (preserved untouched)  
**Receipt:** [`artifacts/receipts/R0-RECONCILIATION.json`](file:///C:/code%20land/clean-rust/experiments/discovery-virus-dv-00a-02r-anatomy-of-admission-v01/artifacts/receipts/R0-RECONCILIATION.json)

---

## 1. Resolution of the `1,016/1,040` (`7.93`) vs. `1,040/1,040` (`8.12`) Discrepancy

1. **Verified Authoritative Post-Fix State on Disk (`V01` JSONs):**
   - `POPULATION-MANIFEST.json` (`manifest_sha256: b718de066aa674cea2874d9e2a37305e64d370ea7eceb7b6cd51cd9b1a561e56`), `CANDIDATE-ACCESSIBILITY.json`, and `STAGE-C-COMPARISON.json` in `discovery-virus-dv-00a-02-contextual-field-v01` were generated **after** the cross-family uniqueness fix (`corpus_synth.rs`, `task-596`).
   - Independent reconstruction across all `960` locked `Eval` docs reproduces **bit-for-bit identical figures**:
     - Gold `Eval` mentions: **`1,040`** (`784` entities + `256` `NONENTITY`)
     - Native `A1` accessible mentions (`S32`): **`1,040 / 1,040` (`100.00%`)** — all from `NativeSlot` CSR patterns (`0` additional unique hits needed from `TrainLexicon`)
     - Total native candidates over `960` `Eval` docs: **`7,796`** → mean **`8.1208` candidates/doc**
2. **Origin of Stale Prose (`1,016/1,040`, `7.93`):**
   - An earlier mid-run snapshot (`task-542`, prior to the cross-family counterfactual uniqueness patch that raised `NC1_ANTI_LEAKAGE` from `leaked_us=4` to `leaked_us=0`) produced `1,016 / 1,040` (`97.69%`) and `7.928` (`7.93`) cands/doc.
   - When authoring V01 markdown summaries after `task-596`, `CANDIDATE-ACCESSIBILITY-ATLAS.md` (`sha256: d7d4dfb9...`) retained the stale `1,016 / 1,040` (`97.69%`) and `7.93` numbers (`SCIENTIST-HANDOFF.md` also cited `97.69%` / `7.93`, and the V3 registration text carried `97.69%`), even though `CANDIDATE-ACCESSIBILITY.json` and `STAGE-C-COMPARISON.json` already recorded `1,040 / 1,040` (`100%`) and `8.12` (`7,796` cands).

---

## 2. Independent Reconstruction of `S32` Evaluation Metrics (`960` Locked Docs)

Every scalar, denominator, and 5,000-resample root bootstrap statistic reconstructed independently matches `V01` `STAGE-C-COMPARISON.json` (`exact_match_with_v01_stage_c_json: true`):

| Model (`S32`) | Gold Ent | Pred Ent | `TP_u` | `FP_u` | `FN_u` | `TP_j` | Exact F1 | Joint F1 | Cond Acc | `nov_tp / nov_pred` (`novP`, `novR`) | `NONENTITY` FA | Matches V01 JSON? |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---:|---|
| `A1_NATIVE_BASELINE` | 784 | 7,796 | 784 | 7,012 | 0 | 216 | 0.1828 | 0.0503 | 0.2755 | `392 / 7,276` (`0.0539`, `1.0000`) | 256 | **YES** |
| `A2_GLOBAL_COSINE` | 784 | 489 | 485 | 4 | 299 | 485 | 0.7620 | 0.7620 | 1.0000 | `269 / 273` (`0.9853`, `0.6862`) | 0 | **YES** |
| `A3_PERCEPTRON` | 784 | 947 | 768 | 179 | 16 | 766 | 0.8873 | 0.8850 | 0.9974 | `386 / 565` (`0.6832`, `0.9847`) | 0 | **YES** |
| **`A3_LOGISTIC`** | 784 | 885 | 775 | 110 | 9 | 775 | **0.9287** | **0.9287** | **1.0000** | `387 / 497` (`0.7787`, `0.9872`) | **0** | **YES** |
| `A4_BOUNDED` | 784 | 5,101 | 784 | 4,317 | 0 | 782 | 0.2664 | 0.2658 | 0.9974 | `392 / 4,646` (`0.0844`, `1.0000`) | 136 | **YES** |

- **5,000-Resample Paired Root Bootstrap (`A3_LOGISTIC` − `A1`):** Exact point delta **`+0.7459`** (`95%` CI **`[+0.7344, +0.7580]`**, matches `V01` JSON `true`).
