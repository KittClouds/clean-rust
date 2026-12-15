# ORRÆA · Engineering Block III · Regression, Workload & Verification Report

**Branch:** `codex/orraea-grand-foundation-v01`  
**Block II Reference Predecessor:** `56c4170b2993795a3206b972dc234ecb092b3864`  
**Receipts:**
- Block III Living Mind Arena: [ORRAEA-III-INTEGRATED-TOURS-RECEIPT.json](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/docs/ORRAEA-III-INTEGRATED-TOURS-RECEIPT.json)
- Block II Tours Regression: [ORRAEA-III-BLOCK2-TOURS-REGRESSION-RECEIPT.json](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/docs/ORRAEA-III-BLOCK2-TOURS-REGRESSION-RECEIPT.json)
- Block II `LongMemEval-S` Regression: [ORRAEA-III-LONGMEMEVAL-S-REGRESSION-RECEIPT.json](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/docs/ORRAEA-III-LONGMEMEVAL-S-REGRESSION-RECEIPT.json)

---

## 1. Workspace Verification & Fault-Injection Results

- **Clippy:** `cargo clippy --offline --workspace --all-targets -- -D warnings` passed with `0` warnings across `orraea-foundation`, `orraea-recall`, `orraea-mind`, and `orraea-arena`.
- **Workspace Test Suite (`27 / 27` passed, `0` failed):**
  - `orraea-foundation`: `6` `bedrock_inheritance` + `3` `lifeboat_continuity` (`v1/v2/v3/v4 -> v5` migrations included) + `5` `memory_contract` = `14 / 14` passed.
  - `orraea-mind`: `5 / 5` `living_mind_contract` tests passed (normal build AND `--features "orraea-mind/test-fault-injection,orraea-foundation/test-fault-injection"`).
  - `orraea-recall`: `8 / 8` `recall_contract` tests passed.

---

## 2. Section 42 Integrated Scenarios (`A..K`) & Section 43 Focused Workloads

Executed in release mode via `orraea_living_mind_arena.exe` (`all_passed = true`, `total_elapsed_ms = 255.72 ms`, `external_model_calls = 0`):

- **Scenarios A–K (`11 / 11` passed):** Observation consolidation (`A`), supersession & late historical preservation (`B`), transitive closure revalidation & oracle parity (`C`), negative absence invalidation (`D`), maintained KnowledgeView lifecycle (`E`), capability contracts & CAS reuse (`F`), failed experience preservation (`G`), task/obligation lifecycle (`H`), Lifeboat persona continuity (`I`), bounded maintenance & simulated crash `UncertainSideEffect` recovery (`J`), and zero-leak boundary isolation (`K`).
- **Focused Workloads (`8 / 8` passed):** `conflicting_observations` (`4862 us`), `knowledge_updates` (`5256 us`), `historical_preferences` (`5163 us`), `supporting_evidence_withdrawal` (`11991 us`, `dirty_nodes = 6`), `maintained_view_freshness` (`6958 us`, `refresh_us = 6581`), `complete_supporting_set_delivery` (`14` blocks), `capability_applicability` (`4054 us`, `reused_us = 1028`), `capsule_continuity` (`1144 us`).
- **Measured Economics:**
  - `oracle_agreement_rate = 1.0` (`closure_dirty_nodes = 6`)
  - `view_staleness_check_us = 377 us` vs `view_initial_build_us = 5313 us`
  - `capability_reused_exec_us = 1028 us` vs `capability_fresh_exec_us = 4054 us`
  - `sqlite_file_bytes = 483328`
  - `external_model_calls = 0`

---

## 3. Block II & `LongMemEval-S` Full-Scale Regression Preservation

Executed live in release mode against `D:\phoenix-memory-cut0\longmemeval-small.plmw` (`PHXLMW01`, `500` total questions = `470` answerable + `30` `_abs`, `23,867` sessions on RTX 3080 CUDA via `phoenix-embedd.exe`, `gold_firewall_verified = true`, eval wall `899,350.26 ms`):

- **Block II Integrated Tours (`orraea_recall_arena`):** `7 / 7` passed (`total_elapsed_ms = 3744.19 ms`).
- **Official Cleaned `LongMemEval-S` Five-Arm Parity (`470` Answerable Cases):**

| Arm | Block II (`56c4170b`) `Hit@10` / `DelivHit` | Block III Current `Hit@10` / `DelivHit` | `Hit@1` | `Hit@5` | `MRR` | `p50` (us) |
|---|---|---|---|---|---|---|
| **Arm A** (BM25F) | `0.9660` / `0.9660` | **`0.9660` / `0.9660`** | `0.8213` | `0.9426` | `0.8751` | `35,694` |
| **Arm B** (`Plug` CUDA TQ4) | `0.9830` / `0.9830` | **`0.9830` / `0.9830`** | `0.8553` | `0.9660` | `0.9062` | `38,030` |
| **Arm C** (Lex+Num RRF) | `0.9894` / `0.9894` | **`0.9894` / `0.9894`** | `0.8191` | `0.9660` | `0.8771` | `63,310` |
| **Arm D** (Full Cooperative) | `0.9894` / `0.9894` | **`0.9894` / `0.9894`** | `0.8170` | `0.9532` | `0.8764` | `65,408` |
| **Arm E** (Arm D + Weaver `5/20KiB`) | `0.9894` / `0.9532` | **`0.9894` / `0.9532`** | `0.8170` | `0.9532` | `0.8764` | `64,807` |

Result: Exact parity (`both_delivered = 448`, `lost_due_to_byte_or_token_budget = 0`, `lost_due_to_max_items_cap = 17`) with zero degradation from Block II.
