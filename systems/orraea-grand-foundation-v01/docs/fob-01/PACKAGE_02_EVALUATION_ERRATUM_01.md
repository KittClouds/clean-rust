# KAMMI FRONTIER · Package 02 Append-Only Evaluation Erratum 01

**Erratum ID:** `PACKAGE_02_EVALUATION_ERRATUM_01`  
**Disposition:** Append-only measurement reconciliation (`FOB_01_B3_ATTRIBUTION_RECEIPT.json` and `FOB_01_B3_PER_QUERY_COMPARISONS.json` preserved unmodified)  
**Scope:** Reconciles `R5_bounded_sufficiency_over_r4` (`N = 20`, `dev_queries_b3_fresh_dev.json`) packet-conditioned sufficiency and defeater-flag accounting identified during independent Scientist 1 reconstruction.

---

## 1. Reconciled R5 Confusion Matrix (`N = 20`)

In Package 02, `eval_arm_on_fresh` scored `R5_bounded_sufficiency_over_r4` against **corpus-level `expected_sufficient`** (`16` answerable, `4` insufficient controls), yielding end-to-end metrics (`sufficiency_accuracy = 0.700`, `FSuf = 0.000`, `FAbst = 0.375`). That endpoint masked errors where `R5` marked an **incomplete packet** (`witness_delivery_complete < 1.0`) as `predicted_sufficient = true`.

Reconciling the `20` `R5` rows directly against **actual packet completeness (`witness_delivery_complete == 1.0`, `5` complete packets, `15` incomplete/unanswerable)**:

| Metric | Package 02 Label (Corpus-Conditioned End-to-End) | Reconciled Packet-Conditioned Value |
|---|---|---|
| True Positives (`TP`) | `10` | **`4`** |
| False Positives (`FP`) | `0` | **`6`** (`B3Q03`, `B3Q05`, `B3Q07`, `B3Q11`, `B3Q12`, `B3Q16`) |
| True Negatives (`TN`) | `4` | **`9`** |
| False Negatives (`FN`) | `6` | **`1`** (`B3Q01`) |
| Accuracy | `14 / 20 = 0.700` | **`13 / 20 = 0.650`** |
| Sufficiency Precision | `1.000` | **`4 / 10 = 0.400`** |
| False-Positive Rate (`FPR`) | `0 / 4 = 0.000` | **`6 / 15 = 0.400`** |
| False-Abstention Rate (`FAbst`) | `6 / 16 = 0.375` | **`1 / 5 = 0.200`** |

---

## 2. Independent Packet-Content Adjudication of the `6` False Acceptances & `1` False Abstention

Inspected the exact delivered `R4` span payloads inside `1,500` tokens (`crates/p3-runner`, `p3_0_erratum_r4_packet_inspection` in `PACKAGE_03_RAW_RESULTS.json`):

1. **`B3Q01` (`FN`, True False Abstention):** `R4` delivered **both** gold spans (`span:c7ad7ccf413c159f`, `span:f70f8e6dc68fd9ef`, `1,431` tokens total, `2/2` complete), yet `R5` rejected (`max_entailment = 0.1426 < 0.22`). Confirmed false abstention (`1/5`).
2. **`B3Q03` (`FP`, True False Acceptance):** Delivered `8` spans (`1,481` tokens) containing `BANK-06-TERMINAL-CLOSEOUT-REPORT-v1.3.md` / `v1.3` addendum (`0` pre-v1.3 `BANK-06-DEV-REPORT.md` Table 1 gold spans). Missing the explicitly requested historical target.
3. **`B3Q05` (`FP`, Partial Sibling Only):** Delivered `10` spans (`1,498` tokens) including `1` gold span plus `span:4df601cd84359225` (`43 Python spans and 43 Rust spans` parity section in `experiments/phoenix-gliner25-eval/RESULTS.md`), omitting the remaining target delta row.
4. **`B3Q07` (`FP`, Incomplete Header Witness):** Delivered `span:9e186d95ad7e4ea2` (`BANK-06-DEV-REPORT-v1.3.md` Section 1 table, `1/2` gold spans) and `BANK-06-TERMINAL-CLOSEOUT-ADDENDUM-v1.3.md`, omitting `span:8d721dff5a7e12ff` readiness status header.
5. **`B3Q11` (`FP`, Incomplete Multi-Hop):** Delivered `1/3` gold spans (`span:2cda56ca28139971`) + `CF-03` audit section `span:6542d319c88a4541`, missing the 7-crate default test verdict (`span:b7584852d0bed9db`).
6. **`B3Q12` (`FP`, Incomplete Cross-Date):** Delivered `2/3` gold spans (`span:38e736c7b06482f4` cost section + `probe/RESULTS.md`), omitting the `2026-08-25` shadow 43/43 parity row (`span:60d4aca17414143a`).
7. **`B3Q16` (`FP` on strict IDs; Alternative Sibling Evidence):** Delivered `0` exact gold `span_id`s, **but** delivered alternative sibling witnesses (`span:6542d319c88a4541` `Phase 4 — CF-03: Production Connectivity Audit` and `span:f17d8594b184a6ad` in `GATE1-GATE2-GATE3-REPORT.md`) establishing the `CF-03` limit directly. Even under lenient sibling adjudication for `B3Q16`, `5/15` incomplete packets were falsely accepted.

---

## 3. Root Causes of Defect & Calibration Collapse

1. **`clause_coverage = 1.0` on all `16/16` answerable queries:** `run_r5_sufficiency` checked `matches / clause_len >= 0.45` over concatenated spans inside a `~1,450`-token packet, allowing common lexical words across unrelated spans to saturate `clause_coverage = 1.0` even when mandatory evidence was missing.
2. **Unselective `defeater_flag` (`TP = 3, FP = 17, TN = 0, FN = 0` -> `Precision = 0.15`, `Recall = 1.00`, `FPR = 1.00`):** `max_contradiction >= 0.45` fired across unrelated packed passages (`max_contradiction` ranged `0.596..0.981` across all `20` queries), alongside unconditioned keyword matches (`retired`, `disconnected`, `cf-03`).

**Disposition:** Package 02 artifacts remain immutable; `R5` is permanently retired as a negative reference baseline (`P3.5`).
