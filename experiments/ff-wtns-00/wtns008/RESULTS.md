# WTNS-008 · Polarity & Conflict-Bundle Grounding Repair — Development Report

**Disposition:** `WTNS_008_DEV_EXIT_PASSED_COMBINED_STACK_ELIGIBLE_FOR_FREEZE_DECISION`  
**Combined candidate eligible for freeze decision:** `menu_v07.py` (`f78193534556e952e82eb8292b3abd5a1a5664c40071ee3f1ec83d7681de2589`, held 100% fixed) + `proposer_v08.py` (`wtns008_grounded_fast`, `ae0fae67aad90dbdeb51f2b798094f61f4b551d723d743ca686472341d5c44a2`)  
**Unseen fresh-source qualification:** `HOLD` (DEV exit only; zero fresh qualification packets opened, zero neural models added, zero State 4/5 promotions, zero post-unblinding edits).

**Parent frozen artifacts verified byte-for-byte unchanged:**
- `D:\wtns004\v01-freeze` (`9731cc24fac02784cee271639a346967c65a505a6f128eadcb7db9f85a1565a7`)
- `D:\wtns005\v01-freeze` (`7043861ce5a74c1eb66e3effc5c073b68369c846d7a137b2eb919b488b4d2014`)
- `wtns006/proposer_v06.py` (`226883de6914509cbc43364df39e0a6ffd3f75596eb5d33334a8a091ef4432bf`)
- `wtns007/menu_v07.py` (`f78193534556e952e82eb8292b3abd5a1a5664c40071ee3f1ec83d7681de2589`)

---

## 1. Three Implemented Repairs (`proposer_v08.py`)

1. **Decision A · Structural (Not Lexical) Conflict-Grounding Contract (`validate_contradiction_bundle`):**
   - A proposal may carry `role="contradiction"` / `statement_polarity="conflicted"` **only** when its own `evidence_bundle` contains **two distinct, non-overlapping source-backed spans** on the same revision side, sharing concrete subject/property/scope anchors and demonstrating incompatible propositions under one of four conservative structural classes (opposing imperative directives on the same target, incompatible value/drive assignment for the same named variable, single-factor change attribution vs structural multi-factor method specification, or explicit contradiction paired with an opposing directive).
   - Single-region standalone sections are deterministically prevented from emitting `role="contradiction"`. Cross-region conflict pairs are consolidated into a **single grounded contradiction bundle** containing both opposing spans.
2. **Decision B · Orthogonal Three-Axis Semantics (`statement_polarity` × `epistemic_status` × `lifecycle_status`):**
   - Explicitly separates `statement_polarity` (`affirmed | denied | qualified_affirmed | conflicted | unresolved`), `epistemic_status` (`demonstrated | untested | unresolved | conditional`), and `lifecycle_status` (`active | withdrawn | superseded | deprecated | proposed`) without case-specific word exceptions:
     - Active procedural rules describing conditional actions (e.g. `r03` Future-stability observer `"retracts"`) remain `lifecycle_status="active"`, `statement_polarity="qualified_affirmed"`.
     - Untested regimes (`r02` `"(untested)"`) remain `epistemic_status="untested"`, `statement_polarity="qualified_affirmed"`, `lifecycle_status="active"`.
     - Declarative claim withdrawals (`r01-c2`) receive `lifecycle_status="withdrawn"`, `extended_polarity="withdrawn"`.
     - Open comparative gates (`r05-c2`) receive `epistemic_status="unresolved"`, `statement_polarity="unresolved"`.
3. **Decision C · Separate Performance Pass (`wtns008_grounded_unopt` vs `wtns008_grounded_fast`):**
   - Precomputes `O(N)` per-region conflict profiles once, eliminates the redundant second conflict pass, and caches subblock profiles during bundle validation while guaranteeing **byte-exact semantic identity** (`wtns008_grounded_fast == wtns008_grounded_unopt`) across every case, slice, and `N = 4..24` sweep.

---

## 2. Cross-Reviewer Calibration (Before Scoring WTNS-008)

Receipts: [`BLIND_RUBRIC_V08.md`](BLIND_RUBRIC_V08.md) · [`artifacts/calibration_packet_v08.json`](artifacts/calibration_packet_v08.json) · [`artifacts/calibration_reconciliation_v08.json`](artifacts/calibration_reconciliation_v08.json)

Two independent read-only reviewers evaluated 6 frozen WTNS-006/WTNS-007 bundles covering the known `r02`, `r03`, `r05` defects plus clean `r01`/`r06` controls under the pinned rubric:
- **`unsupported_interpretation` agreement:** **`6/6` (100.0%, Cohen's $\kappa = 1.000$)** with identical `proposal_idx` violation sets on `cal_01`–`cal_04` and zero false positives on `cal_05`–`cal_06`.
- **Claim-axis cell agreement:** **`75/75` (100.0% exact match)**; `0` substantive disagreements to reconcile.

---

## 3. Dual Calibrated Blinded Review Results (Fixed `menu_v07.py`)

Receipts: [`artifacts/blind_review_commitment_v08.json`](artifacts/blind_review_commitment_v08.json) · [`artifacts/blind_judgments_v08.json`](artifacts/blind_judgments_v08.json) · [`artifacts/blind_review_score_v08.json`](artifacts/blind_review_score_v08.json)

| Slice & Reviewer | Arm | Unsupported Interp. | All-Axis Exact Claims | Prop Exact Claims | Polarity Errors |
|---|---|---:|---:|---:|---:|
| **Matched · Reviewer 1** | `wtns006_frozen_k8` | 2 / 6 | 5 / 15 | 9 / 15 | 6 |
| **Matched · Reviewer 1** | **`wtns008_grounded_fast`** | **`0 / 6` (PASS)** | **`9 / 15`** | 9 / 15 | **`1`** (vs 6) |
| **Matched · Reviewer 2** | `wtns006_frozen_k8` | 2 / 6 | 6 / 15 | 11 / 15 | 6 |
| **Matched · Reviewer 2** | **`wtns008_grounded_fast`** | **`0 / 6` (PASS)** | **`10 / 15`** | 11 / 15 | **`2`** (vs 6) |
| **Full · Reviewer 1** | `wtns006_frozen_k8` | 3 / 6 | 7 / 15 | 11 / 15 | 6 |
| **Full · Reviewer 1** | **`wtns008_grounded_fast`** | **`0 / 6` (PASS)** | **`11 / 15`** | 11 / 15 | **`2`** (vs 5 in WTNS-007) |
| **Full · Reviewer 2** | `wtns006_frozen_k8` | 3 / 6 | 7 / 15 | 11 / 15 | 6 |
| **Full · Reviewer 2** | **`wtns008_grounded_fast`** | **`0 / 6` (PASS)** | **`11 / 15`** | 11 / 15 | **`2`** (vs 5 in WTNS-007) |

- **Inter-reviewer agreement on WTNS-008:**
  - `wtns005_primary_matched`: `12/12` (100.0%) on `unsupported_interpretation`, `143/150` (95.3%) on claim-axis cells.
  - `wtns005_primary_full`: `12/12` (100.0%) on `unsupported_interpretation`, `150/150` (100.0%) on claim-axis cells.
- **Remaining 2 polarity marks on Full (`r01-c3` and `r02-c2`):** `r01-c3` is an implicit arithmetic sign discrepancy (`+0.0004` implied vs `-0.0004` printed) not stated in prose, and `r02-c2` depends on `r02/a1` & `r02/a3` omitted by the primary menu (known honest LoopUS menu boundary).

---

## 4. Five-Slice Ablations & Conflict Preservation (Fixed `menu_v07.py`)

Receipt: [`artifacts/wtns008_ablation_results_v01.json`](artifacts/wtns008_ablation_results_v01.json)

| Slice | Arm | Witnesses (T) | Excerpts (R/T) | Adverse (R/T) | Conflict (R/T/M) | Claims (T) | Ungrounded Conflicts |
|---|---|---:|---:|---:|---:|---:|---:|
| `wtns005_primary_matched` | `wtns006_frozen_k8` | 3 / 6 | 11 / 10 (/19) | 7 / 6 (/12) | 0 / 0 / 0 (/1) | 7 / 15 | 8 |
| `wtns005_primary_matched` | **`wtns008_grounded_fast`** | **3 / 6** | **11 / 11 (/19)** | **7 / 7 (/12)** | 0 / 0 / 0 (/1) | **7 / 15** | **`0`** |
| `wtns005_primary_full` | `wtns006_frozen_k8` | 3 / 6 | 13 / 12 (/19) | 9 / 8 (/12) | 0 / 0 / 0 (/1) | 9 / 15 | 12 |
| `wtns005_primary_full` | **`wtns008_grounded_fast`** | **3 / 6** | **13 / 12 (/19)** | **9 / 8 (/12)** | 0 / 0 / 0 (/1) | **9 / 15** | **`0`** |
| `wtns003_full` | **`wtns008_grounded_fast`** | **2 / 5** | **20 / 19 (/28)** | **5 / 4 (/7)** | **`1 / 1 / 1` (/1)** | **19 / 28** | **`0`** (vs 6) |
| `wtns004_full` | **`wtns008_grounded_fast`** | **2 / 4** | **16 / 14 (/16)** | **7 / 5 (/7)** | **`1 / 1 / 1` (/1)** | **14 / 16** | **`0`** (vs 3) |
| `wtns005_oracle_diag` | **`wtns008_grounded_fast`** | **5 / 6** | **19 / 16 (/19)** | **12 / 9 (/12)** | **`1 / 1 / 1` (/1)** | **13 / 15** | **`0`** (vs 5) |

- **Total ungrounded contradictions across all 5 slices:** **`34 → 0`**.
- **Genuine conflicts preserved:** `1/1` on `wtns003_full`, `1/1` on `wtns004_full`, `1/1` on `wtns005_oracle_diag`. Primary LoopUS `r02` remains honestly `0/1` (zero invented synonyms).

---

## 5. Measured Runtime Scaling (`N = 4..24`, Decision C)

Receipt: [`artifacts/runtime_scaling_v08.json`](artifacts/runtime_scaling_v08.json)

| Exact `N` | `wtns006_frozen_k8` p50 | `wtns008_unopt` p50 | **`wtns008_fast` p50 (p95)** | Speedup vs `v06` | Speedup vs `unopt` |
|---:|---:|---:|---:|---:|---:|
| 4 | 9.15 ms | 13.87 ms | **8.52 ms** (16.83 ms) | 1.07× | 1.63× |
| 8 | 23.76 ms | 33.35 ms | **18.67 ms** (36.58 ms) | 1.27× | 1.79× |
| 12 | 33.12 ms | 47.14 ms | **20.44 ms** (42.30 ms) | 1.62× | 2.31× |
| 16 | 49.01 ms | 69.34 ms | **22.71 ms** (42.12 ms) | 2.16× | 3.05× |
| 20 | 77.94 ms | 110.05 ms | **26.66 ms** (43.63 ms) | 2.92× | 4.13× |
| **24** | **103.38 ms** (154.26 ms p95) | **144.99 ms** | **31.03 ms (52.62 ms p95)** | **`3.33×`** | **`4.67×`** |

- **Empirical scaling exponent (`N = 4 → 24`):** $\alpha = 1.353$ (frozen `v06`) → **$\alpha = 0.721$** (`wtns008_grounded_fast`).
- **Bounded-24 E2E (`menu_v07` + proposer):** Proposer p50 `59.39 ms → 38.80 ms` (p95 `119.90 ms → 63.96 ms`, `1.87×`); E2E p50 `131.09 ms`, p95 `188.48 ms`.
- **Semantic equivalence (`wtns008_grounded_fast == wtns008_grounded_unopt`):** Verified byte-exact across all cases, all 5 slices, and every `N ∈ {4..24}`.

---

## 6. Deterministic Contract Tests & Authority Controls

- **Deterministic negative-control & contract unit tests ([`test_proposer_v08.py`](test_proposer_v08.py)):** **`12/12` PASS** in 9 ms.
- **Frozen Rust verifier (`D:\wtns005\v01-freeze\wtns-verify-hardened.exe`):** `0` rejected across `wtns005_primary_matched`, `wtns005_primary_full`, and `wtns005_oracle_diag` (`100%` State 3 `proposed`, `0` State 4/5 promotions).
- **Hardened sandbox authority controls ([`artifacts/authority_replay_v08.json`](artifacts/authority_replay_v08.json)):** **`38/38` PASS byte-exact** (`fresh_source_cases: 0`, `operational_keys: false`).
- **Programmatic exit-gate audit ([`artifacts/wtns008_exit_audit_v01.json`](artifacts/wtns008_exit_audit_v01.json)):** **8/8 exit checks PASS** — combined stack (`menu_v07.py` + `proposer_v08.py` `wtns008_grounded_fast`) is now **eligible for an owner freeze decision** (fresh qualification remains on HOLD until authorized).
