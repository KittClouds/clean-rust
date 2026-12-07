# REGRESSION-VERIFICATION-REPORT · DV-RV-01 Stage RV4 Wave 2

- **Campaign:** `discovery-virus-dv-rv-01-deterministic-rendezvous-v01`
- **Qualification:** `HOLD` (runtime verification & differential parity only; recognition quality/publication qualification tracked separately)
- **Frozen DV7 Capsule:** `C:\code land\clean-rust\experiments\discovery-virus-dv-00a-03b-composition-v01\artifacts\DV7-FROZEN-GENERATION.dv7cap` (`877512` bytes, SHA-256 `4c5ae2d2d9e1cd5f6ad3945892b9097e812480f0ec79912a02b9cd832cced61a`)
- **Composed Universe:** `U_base = 15343`, `L_RF3 = 10465`, `L_RF1 = 9315` (`35123` total keys, `0` overlaps)

## 1. Differential Parity Summary (`REF0` / `REF1` / `REF2` / `REF3`)

Evaluated across **24** documents (**17104** total candidates, **1398** admitted, **1374** kept after `BC1`; `max_sort_order_logit_delta = 1.599e-14`).

| Backend / Executor | Lookup Bytes | Scratch Bytes | Elapsed (ms) | `max_abs_q_diff` | `max_abs_u_diff` | `max_abs_tp_diff` | Status |
|---|---:|---:|---:|---:|---:|---:|---|
| `REF2 (EK_K2_PER_NS_OPEN_ADDR)` | 2113568 | 4689955 | 466.752 | 0.000e0 | 0.000e0 | 0.000e0 | PASS |
| `REF2 (EK_K2_UNIFIED_OPEN_ADDR)` | 3162144 | 4689955 | 438.568 | 0.000e0 | 0.000e0 | 0.000e0 | PASS |
| `REF2 (EK_K3_DENSE_HYBRID)` | 1633932 | 4689955 | 518.524 | 0.000e0 | 0.000e0 | 0.000e0 | PASS |

- **Policy Separation (`DeferralOn` vs `DeferralOffOa10`):** `EntityTypeUnknown` emitted `88` times under `DeferralOn` vs `0` under `DeferralOffOa10`, with `0` mismatches across `REF0`, all 3 `REF2` backends, and `REF3` (`eps <= 1e-14`).

## 2. Adversarial Edge-Case & Lifecycle Rollback Suite

Passed **20/20** checks (`all_passed = true`).

| Check ID | Category | Status | Detail |
|---|---|---|---|
| `ADV_STRESS_NULL_EK_K2_PER_NS_OPEN_ADDR_DEFER_ON` | `stress_null_parity` | PASS | docs=8 spans=154 max_q=0.000e0 max_u=0.000e0 max_tp=0.000e0 mismatches=0 |
| `ADV_STRESS_NULL_EK_K2_UNIFIED_OPEN_ADDR_DEFER_ON` | `stress_null_parity` | PASS | docs=8 spans=154 max_q=0.000e0 max_u=0.000e0 max_tp=0.000e0 mismatches=0 |
| `ADV_STRESS_NULL_EK_K3_DENSE_HYBRID_DEFER_ON` | `stress_null_parity` | PASS | docs=8 spans=154 max_q=0.000e0 max_u=0.000e0 max_tp=0.000e0 mismatches=0 |
| `ADV_DIAG_STRESS_NULL_DEFER_ON` | `stress_null_parity` | PASS | docs=8 cands=2934 max_q=0.000e0 max_u=0.000e0 max_tp=0.000e0 max_logit=0.000e0 mismatches=0 |
| `ADV_STRESS_NULL_EK_K2_PER_NS_OPEN_ADDR_OA10_OFF` | `stress_null_parity` | PASS | docs=8 spans=154 max_q=0.000e0 max_u=0.000e0 max_tp=0.000e0 mismatches=0 |
| `ADV_STRESS_NULL_EK_K2_UNIFIED_OPEN_ADDR_OA10_OFF` | `stress_null_parity` | PASS | docs=8 spans=154 max_q=0.000e0 max_u=0.000e0 max_tp=0.000e0 mismatches=0 |
| `ADV_STRESS_NULL_EK_K3_DENSE_HYBRID_OA10_OFF` | `stress_null_parity` | PASS | docs=8 spans=154 max_q=0.000e0 max_u=0.000e0 max_tp=0.000e0 mismatches=0 |
| `ADV_DIAG_STRESS_NULL_OA10_OFF` | `stress_null_parity` | PASS | docs=8 cands=2934 max_q=0.000e0 max_u=0.000e0 max_tp=0.000e0 max_logit=0.000e0 mismatches=0 |
| `ADV_LONG_SPAN_GT_256B_RF1_FALLBACK` | `rf1_stack_fallback` | PASS | span_bytes=281 rf1_count=5 exact_match=true |
| `ADV_BOUNDARY_U64_KEYS_ALL_BACKENDS` | `hash_table_edge_keys` | PASS | tested_keys=5 all_exact=true |
| `ADV_BC1_TIE_008_PRESERVED_REF1_VS_REF2_ALL_BACKENDS` | `bc1_boundary_kernel` | PASS | ref1_vs_all_3_backends_exact=true |
| `ADV_BC1_STRICT_SUPPRESSED_REF1_VS_REF2_ALL_BACKENDS` | `bc1_boundary_kernel` | PASS | ref1_vs_all_3_backends_exact=true |
| `ADV_BC1_SHORT_3TOK_PRESERVED_REF1_VS_REF2_ALL_BACKENDS` | `bc1_boundary_kernel` | PASS | ref1_vs_all_3_backends_exact=true |
| `ADV_BC1_NESTED_3_CHAIN_REF1_VS_REF2_ALL_BACKENDS` | `bc1_boundary_kernel` | PASS | ref1_vs_all_3_backends_exact=true |
| `LC_DV7_DECODE_AND_BYTE_RECONCILE` | `abi_lossless` | PASS | dv7_roundtrip_and_ledger_reconciled=true |
| `LC_DV7_TO_DVRVGEN2_ROUNDTRIP_AND_RECEIPT_BINDING` | `abi_lossless` | PASS | v2_roundtrip_and_receipt_binding=true |
| `LC_EK01_DECODE_ANTISPOOF_AND_DVRVGEN2_ROUNDTRIP` | `abi_lossless` | PASS | ek01_verified=true |
| `LC_LIFECYCLE_LOAD_VERIFY_ACTIVATE_DV7` | `lifecycle` | PASS | unverified_then_cleanroom_verified=true |
| `LC_LIFECYCLE_SWITCH_RETIRE_RESTORE_ROLLBACK` | `rollback` | PASS | rollback_to_baseline_dv7_exact=true |
| `LC_ATOMIC_CORRUPTION_PRESERVATION` | `corruption_atomicity` | PASS | rejected_and_preserved=11/11 |

## 3. Structural Negative Controls (`RV-NC01..RV-NC32`)

Passed **32/32** controls.

| ID | Description | Status | Detail |
|---|---|---|---|
| `RV-NC01` | Reject bad DV7CAP01 magic even with valid SHA-256 | PASS | `rejected=true` |
| `RV-NC02` | Reject truncated DV7CAP01 header | PASS | `rejected=true` |
| `RV-NC03` | Reject 1-byte truncated DV7CAP01 payload | PASS | `rejected=true` |
| `RV-NC04` | Reject trailing unparsed body bytes (with valid SHA-256) | PASS | `rejected=true` |
| `RV-NC05` | Reject body bitflip via trailing SHA-256 check | PASS | `rejected=true` |
| `RV-NC06` | Reject trailing SHA-256 bitflip | PASS | `rejected=true` |
| `RV-NC07` | Reject reserved DV7CAP01 config flag bits | PASS | `rejected=true` |
| `RV-NC08` | Reject w_e/w_t/w_u dimension mismatch against config flags | PASS | `rejected=true` |
| `RV-NC09` | Reject duplicate key inside Base namespace | PASS | `rejected=true` |
| `RV-NC10` | Reject duplicate key inside RF3 or RF1 namespace | PASS | `rejected=true` |
| `RV-NC11` | Reject key overlap between Base and RF3 | PASS | `rejected=true` |
| `RV-NC12` | Reject Base^RF1 overlap and preserve deterministic argmax tie behavior | PASS | `rejected_and_tie_ok=true` |
| `RV-NC13` | Reject key overlap between RF3 and RF1 | PASS | `rejected=true` |
| `RV-NC14` | Reject NaN in f32 weights or biases | PASS | `rejected=true` |
| `RV-NC15` | Reject +/-Inf in f64 calibration or threshold scalars | PASS | `rejected=true` |
| `RV-NC16` | Reject non-finite logit in clean_stable_sigmoid | PASS | `rejected=true` |
| `RV-NC17` | Reject non-finite logit in clean_stable_log_softmax_4 | PASS | `rejected=true` |
| `RV-NC18` | Enforce exact tau_exist boundary (q == tau_exist admits, q < tau_exist rejects) | PASS | `boundary_ok=true` |
| `RV-NC19` | Enforce exact tau_u boundary (u < tau_u -> EntityOutOfOntology) | PASS | `boundary_ok=true` |
| `RV-NC20` | Enforce exact tau_defer boundary (bp < tau_defer -> EntityTypeUnknown) | PASS | `boundary_ok=true` |
| `RV-NC21` | BC1 exact tie (q_inner == q_outer + 0.08) preserves outer span | PASS | `tie_preserved=true` |
| `RV-NC22` | BC1 strictly above margin suppresses outer span when tok_len >= 4 | PASS | `suppressed=true` |
| `RV-NC23` | BC1 preserves outer span with tok_len < 4 regardless of inner q | PASS | `short_outer_preserved=true` |
| `RV-NC24` | BC1 nested chain (outer < mid < inner) keeps deepest survivor active | PASS | `chain_ok=true` |
| `RV-NC25` | Adversarial u64::MAX key handled accurately by ScalarRefEvaluator | PASS | `max_key_ok=true` |
| `RV-NC26` | Adversarial 0u64 key handled accurately by ScalarRefEvaluator | PASS | `zero_key_ok=true` |
| `RV-NC27` | Empty and whitespace-only text produce zero spans without error | PASS | `empty_ws_ok=true` |
| `RV-NC28` | Zero-candidate punctuation text produces zero spans cleanly | PASS | `zero_cand_ok=true` |
| `RV-NC29` | Multibyte Unicode text preserves valid UTF-8 char boundaries | PASS | `unicode_ok=true` |
| `RV-NC30` | REF0 (HashMapUndeferred) vs REF1 (clean-room scalar f64) exact parity <= 1e-12 | PASS | `ref0_vs_ref1_ok=true` |
| `RV-NC31` | Emission-order vs sorted-fid logit accumulation delta < 1e-12 | PASS | `sort_order_stability_ok=true` |
| `RV-NC32` | Explicit separation of deferral policy vs no-deferral comparator | PASS | `defer_vs_nodefer_ok=true` |

## 4. Generated Verification Receipts

- `receipts/COMPOSED-GENERATION-PARITY-RECEIPT.json`
- `receipts/ADVERSARIAL-VERIFICATION-RECEIPT.json`
- `receipts/NEGATIVE-CONTROL-RECEIPT.json`
- `receipts/INDEPENDENT-VERIFICATION-RECEIPT.json`
- `receipts/SAMPLE-CANDIDATE-TRACE-EXPORT.json`
