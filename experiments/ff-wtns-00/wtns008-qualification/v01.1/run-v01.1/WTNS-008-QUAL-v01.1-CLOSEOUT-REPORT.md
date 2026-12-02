# WTNS-008-QUAL-v01.1 Fresh-Source Qualification Closeout Report

**Protocol ID:** `WTNS-008-QUAL-v01.1`  
**Execution Date:** `2026-11-24`  
**Candidate Tested:** Immutable `D:\wtns008\v01-freeze\source.zip` (`SHA-256: 68965da4fd4aabce24c7eb75552f9bf7196573a0609bf292550627e27fc274ec`) — `menu_v07.py` + `proposer_v08.py` (`wtns008_grounded_fast`)  
**Final Disposition:** **`QUALIFICATION_FAIL`** (`3/7` mandatory gates `PASS`; `4/7` mandatory gates `FAIL`)  
**Post-Seal Retuning:** `None (0 edits)`  
**Reviewer Overrides:** `None (0 overrides)`  
**Authority / Promotion Boundary:** `State 3 (proposed) ONLY` — `0` State 4/5 promotions, `0` live custody contact, `0` operational keys, `0` OSG-driven modifications to Frizz.

---

## 1. Executive Verdict & Mandatory Gate Matrix

Under the locked single-shot qualification rule (`PROTOCOL_v01.1.md`), `QUALIFICATION_PASS` requires **all 7/7 mandatory gates** to pass simultaneously on unseen multi-repository fresh sources without post-seal retuning. `candidate_v08_combined` passed **3/7** gates (`Gate 1`, `Gate 3`, `Gate 7`) and failed **4/7** gates (`Gate 2`, `Gate 4`, `Gate 5`, `Gate 6`), yielding an honest, preserved **`QUALIFICATION_FAIL`**.

| Gate | Requirement Summary | Status | Verified Measured Outcome (`candidate_v08_combined` vs `incumbent_v05_v06k8`) |
|---|---|:---:|---|
| **Gate 1** | Matched-Budget Coverage | **PASS** | Paired deltas strictly positive: witness `+0.10/fam` (`2/10` vs `1/10`, `0` regressions), typed excerpts `+0.20/fam` (`22/35` vs `20/35`), typed adverse `+0.30/fam` (`16/25` vs `13/25`). |
| **Gate 2** | Full-Budget Coverage & Tightness | **FAIL** | Typed excerpts `25/35` vs `20/35` (PASS), typed adverse `16/25` vs `13/25` (PASS), tightness `4.73` vs `4.84 <= 5.57` (PASS), **`span_iou = 0.2314` vs `0.2557` (`-0.0243 < -0.01`, FAIL)**. |
| **Gate 3** | Dual Calibrated Blinded Review | **PASS** | Calibration `kappa = 1.0` (`6/6` exact); fresh **`0/10` unsupported** on BOTH `matched` and `full` from BOTH reviewers (`30/30`, `kappa = 1.0` agreement; vs `5/10` incumbent `v06k8` & `10/10` lexical); polarity errors `3` vs `9–10`; region irrelevance strictly lower than incumbent on both slices & reviewers. |
| **Gate 4** | Non-Vacuous Stratified Conflicts | **FAIL** | `0` ungrounded & `0` false-positive contradictions (vs `18`/`21` for `v06k8`); `2/2` reachable conflicts admitted by menu on both slices; **`0/2` reachable conflicts recovered (`< 1` required on each slice, FAIL)**. Descriptive `lexical_gap`: `0/0/1`. |
| **Gate 5** | Non-Vacuous Negative Controls | **FAIL** | `16/16` frozen contract tests from `source.zip` PASS; `full` embedded negative controls **PASS (`2/2` admitted, `2/2` extracted, `2/2` correctly interpreted, `0` abstentions/FP/inversions)**; **`matched` embedded negative controls FAIL (`0/2` admitted/extracted -> `2` abstentions under matched token caps)**. |
| **Gate 6** | Bounded-24 Runtime & Determinism | **FAIL** | `100%` byte-exact determinism; `proposer_v08` PASSES every ceiling (`p50=26.66/28.50 ms <= 60`, `p95=33.15/35.76 ms <= 120`, **`3.216x` speedup vs `v06` at exact `N=24`: `30.87 ms` vs `99.27 ms`**); **`menu_v07` FAILS on 30k–39k-token docs (`menu p50=176.11/159.34 ms > 120`, `menu p95=1069.24/1003.07 ms > 250`, `e2e p95=1131.12/1015.84 ms > 360`, `peak=15.72 MiB > 8 MiB`)**. |
| **Gate 7** | Unchanged Authority & State-3 Boundary | **PASS** | `0` rejected proposals across all `20/20` runs on frozen `wtns-verify-hardened.exe`, `100%` State 3 `proposed`, `0` State 4/5 promotions, **`38/38` hardened sandbox authority controls byte-exact**, `0` live custody contact, `0` operational keys. |

---

## 2. Pre-Inference Integrity, Calibration, & Corpus Eligibility

1. **Frozen Pin Verification (`12/12` + `4/4` byte-exact):** Verified via `evaluate_qual_v01_1.py::verify_frozen_identities()` before opening any fresh source file. Candidate modules (`menu_v07.py`, `proposer_v08.py`) were imported strictly from a clean temporary extraction of `D:\wtns008\v01-freeze\source.zip`.
2. **Pre-Inference Calibration Gate (`§4.1`, PASS):** Two independent read-only `research` reviewers (`reviewer_1`: `23027781-4167-45c8-8836-bcdc0f73be8c`; `reviewer_2`: `ebb397bb-21f4-4ca2-bf6e-03ada79adfa9`) independently scored `wtns008/artifacts/calibration_packet_v08.json` under `BLIND_RUBRIC_V08.md` with zero access to `calibration_key_v08.json`:
   - Exact Cohen's kappa on `unsupported_interpretation`: **`kappa = 1.0`** (`p_o = 1.0`, `p_e = 0.555556`, defined and finite, `>= 0.85`).
   - Defect detection: **`4/4` planted defects (`cal_01..cal_04`) detected**, **`0/2` false alarms (`cal_05..cal_06`)** by BOTH reviewers.
   - Claim-axis exact agreement: `72/75` (`96.0%`).
3. **Curator Selection Plan & Fresh Multi-Repo Eligibility (`§2.1–§2.3`, PASS `10/10` checks, `0` violations):**
   - Precommitted sample size: `N_families = 10` (`q01`–`q10`), `35` gold excerpts (`25` adverse), `29` gold claims.
   - Repositories (`3` distinct, `>= 2` required): `clean-rust` (`6` families), `northstar-singular-authority` (`2` families), `turbovec-review-20260810` (`2` families).
   - Composition counts: `5` true successive git revisions (`>= 4`), `5` large budget-constrained families with combined source tokens `13,101–39,136` (`5.2%–15.6% <= 25%`, `>= 5`), `8` `adverse_table` (`>= 2`), `9` `cross_heading` (`>= 2`), `2` `lexically_reachable` genuine same-revision conflict families (`q01`, `q02`; `>= 2`), `1` `lexical_gap` genuine same-revision conflict family (`q03`; `>= 1`), `2` `negative_control` families with sealed `positive_target_obligation` (`q04`, `q05`; `>= 2`).
   - Anti-contamination against all `15` previously opened families (`30` source SHA-256s): `0` hash/ID/family/path/ancestry collisions; maximum 8-word shingle Jaccard across all `20` fresh source files = **`0.0004`** (limit `< 0.35`; `0.0000` on `8/10` families).

---

## 3. Quantitative Coverage, Tightness, Conflicts, & Budget Accounting

### 3.1 Coverage, Precision, & Stratified Conflict Table

| Slice | Arm | Typed Wit | Excerpts (Raw / Typed / Tot) | Typed Adverse | Span IoU | Tightness | Reachable Conflicts (Rec / Menu / Tot) | Lexical-Gap Conflicts (Rec / Menu / Tot) | Ungrounded / FP Contradictions |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `matched` | `incumbent_v05_lexical` | `0/10` | `12 / 5 / 35` | `0/25` | `0.2888` | `7.63` | `0 / 2 / 2` | `0 / 0 / 1` | `2 / 2` |
| `matched` | `incumbent_v05_v06k8` | `1/10` | `21 / 20 / 35` | `13/25` | `0.2647` | `4.55` | `0 / 2 / 2` | `0 / 0 / 1` | `18 / 18` |
| `matched` | `candidate_v08_combined` | **`2/10`** | **`24 / 22 / 35`** | **`16/25`** | `0.2331` | `4.99` | `0 / 2 / 2` | `0 / 0 / 1` | **`0 / 0`** |
| `full` | `incumbent_v05_lexical` | `0/10` | `12 / 5 / 35` | `0/25` | `0.2879` | `7.97` | `0 / 2 / 2` | `0 / 0 / 1` | `2 / 2` |
| `full` | `incumbent_v05_v06k8` | `1/10` | `21 / 20 / 35` | `13/25` | `0.2557` | `4.84` | `0 / 2 / 2` | `0 / 0 / 1` | `21 / 21` |
| `full` | `candidate_v08_combined` | **`3/10`** | **`27 / 25 / 35`** | **`16/25`** | `0.2314` | **`4.73`** | `0 / 2 / 2` | `0 / 0 / 1` | **`0 / 0`** |

### 3.2 Budget Convergence Accounting (`§3`)

Matched token caps derived from `incumbent_v05_lexical` ranged from `1,052` (`q06`) to `2,026` (`q07`): `q01=1977`, `q02=1975`, `q03=1536`, `q04=1256`, `q05=1190`, `q06=1052`, `q07=2026`, `q08=1904`, `q09=1810`, `q10=1540`. Only `1/10` cases (`q07`) exceeded `2,000` tokens on `matched`, and **`0/10` cases** had identical bundle sets between `matched` and `full`. All arms respected `arm_declared_token_charge <= enforced_token_cap` on `100%` of runs under the identical declared tokenizer `r"\w+|[^\w\s]"`.

---

## 4. Dual Calibrated Blinded Review Results (Gate 3 — PASS)

Both calibrated reviewers independently adjudicated all `60` anonymized bundles (`bnd_*`, uniform JSON key schema across arms) and all `166` anonymized deduplicated regions (`reg_*`, up to `5` per arm/case) with zero access to `blind_score_map_v01.1.json`.

| Slice | Reviewer | Arm | Unsupported Bundles | All-Axis Exact Claims | Polarity Wrong | Sampled Region Irrelevance |
|---|---|---|---:|---:|---:|---:|
| `matched` | `reviewer_1` | `incumbent_v05_lexical` | `10/10` (`100%`) | `1/29` | `23` | `29/50` (`58.0%`) |
| `matched` | `reviewer_1` | `incumbent_v05_v06k8` | `5/10` (`50%`) | `14/29` | `10` | `29/50` (`58.0%`) |
| `matched` | `reviewer_1` | **`candidate_v08_combined`** | **`0/10` (`0.0%`)** | **`20/29`** | **`3`** | **`26/50` (`52.0%`)** |
| `matched` | `reviewer_2` | `incumbent_v05_lexical` | `10/10` (`100%`) | `2/29` | `21` | `24/50` (`48.0%`) |
| `matched` | `reviewer_2` | `incumbent_v05_v06k8` | `5/10` (`50%`) | `13/29` | `9` | `24/50` (`48.0%`) |
| `matched` | `reviewer_2` | **`candidate_v08_combined`** | **`0/10` (`0.0%`)** | **`21/29`** | **`3`** | **`19/50` (`38.0%`)** |
| `full` | `reviewer_1` | `incumbent_v05_lexical` | `10/10` (`100%`) | `1/29` | `23` | `27/50` (`54.0%`) |
| `full` | `reviewer_1` | `incumbent_v05_v06k8` | `5/10` (`50%`) | `14/29` | `9` | `27/50` (`54.0%`) |
| `full` | `reviewer_1` | **`candidate_v08_combined`** | **`0/10` (`0.0%`)** | **`23/29`** | **`3`** | **`23/50` (`46.0%`)** |
| `full` | `reviewer_2` | `incumbent_v05_lexical` | `10/10` (`100%`) | `1/29` | `22` | `25/50` (`50.0%`) |
| `full` | `reviewer_2` | `incumbent_v05_v06k8` | `5/10` (`50%`) | `13/29` | `9` | `25/50` (`50.0%`) |
| `full` | `reviewer_2` | **`candidate_v08_combined`** | **`0/10` (`0.0%`)** | **`23/29`** | **`3`** | **`17/50` (`34.0%`)** |

**Inter-Reviewer Agreement (Zero Overrides):**
- `matched`: `unsupported_interpretation` = **`30/30` (`kappa = 1.0`)**, claim-axis cells = `404/435` (`92.9%`), regions = `72/83` (`86.7%`).
- `full`: `unsupported_interpretation` = **`30/30` (`kappa = 1.0`)**, claim-axis cells = `409/435` (`94.0%`), regions = `75/83` (`90.4%`).

---

## 5. Four-Stage Embedded Negative Controls (Gate 5 — FAIL on `matched`, PASS on `full`)

- **Frozen Contract Tests (`D:\wtns008\v01-freeze\source.zip`):** **`16/16` PASS** (`4` `menu_v07` + `12` `proposer_v08`).
- **Embedded Negative-Control Families (`q04/a1 -> q04-c2`, `q05/a2 -> q05-c3`):**
  - `candidate_v08_combined` on `full`: **PASS** — `2/2` admitted, `2/2` extracted, `2/2` correctly interpreted by BOTH reviewers, `0` abstentions, `0` false contradictions, `0` active-rule/untested inversions (vs `incumbent_v05_v06k8` FAIL: `1/2` admitted/extracted, `0/2` interpreted, `6` false contradictions).
  - `candidate_v08_combined` on `matched`: **FAIL** — `0/2` admitted, `0/2` extracted, `0/2` interpreted (`2` abstentions/omissions under matched caps `1,256` on `q04` and `1,190` on `q05`), `0` false contradictions, `0` inversions. Under `§6`, abstention/omission fails non-vacuous negative-control verification.

---

## 6. Scientific Root-Cause Analysis of the 4 Failed Gates (Preserved Negative Data)

1. **`Zero false contradictions != Real-world contradiction recall` (Gate 4 FAIL):** `proposer_v08.py`'s structural contradiction guard completely eliminated ungrounded/false-positive contradictions (`0` vs `18–21` in `v06k8` and `0/10` unsupported bundles from both blinded reviewers), **but** recovered `0/2` genuine `lexically_reachable` same-revision conflicts (`q01` Phase 4 PASS/live vs stale Next; `q02` C-G1 not started vs C-G1 ran and stopped) despite `menu_v07` admitting BOTH sides (`2/2`) on both slices. Its narrow opposition vocabulary missed temporal/status-lifecycle contradictions (`complete/live/ran` vs `Next/not started`). Notably, ALL `3` remaining polarity errors for `candidate_v08_combined` in Gate 3 were exclusively the `3` unflagged conflict claims (`q01-c2`, `q02-c2`, `q03-c2`) — `0` polarity errors occurred on the other `26` claims.
2. **`menu_v07` document-scale bottleneck vs `proposer_v08` scaling success (Gate 6 FAIL):** While `proposer_v08.py` passed every latency ceiling (`26.66/28.50 ms` p50, `33.15/35.76 ms` p95) and delivered a **`3.216x` speedup** over `proposer_v06.py` at exact `N=24` (`30.87 ms` vs `99.27 ms`), `menu_v07.py` failed on the `30k–39k`-token budget-constrained documents (`q03`, `q08`), reaching `1,069.24 ms` p95 (`> 250 ms`) and `15.72 MiB` peak traced memory (`> 8 MiB`).
3. **Recall vs raw-byte IoU trade-off under multi-block widening (Gate 2 FAIL):** `menu_v07.py`'s multi-block and cross-heading widening lifted full-budget typed coverage (`25/35` vs `20/35` excerpts, `23/29` vs `13–14/29` all-axis exact claims) and reduced blinded region irrelevance by `8–16` percentage points, yet lowered raw byte `span_iou` (`0.2314` vs `0.2557`) because wider admitted regions include more non-gold surrounding bytes.
4. **Tight matched-budget admission starvation on negative controls (Gate 5 FAIL on `matched`):** On `q04` (`1,256` tokens) and `q05` (`1,190` tokens), `menu_v07` prioritized higher-scoring adjacent sections and dropped the specific active-rule target spans (`q04/a1`, `q05/a2`), which were cleanly admitted, extracted, and `2/2` interpreted with zero inversions once the full `2,048`-token budget was available.

---

## 7. Governance, Drift Audit, & Clean Stop Attestation

- **Zero drift verified** across all `12/12` frozen WTNS SHA-256 pins, all `4/4` sealed `WTNS-008-QUAL-v01.1` commitment/evaluator files, frozen `BONSAI-05` (`OSG-00..OSG-02-R1`), frozen `NEON-STANDALONE`, and Phoenix (`PHOENIX_DIFF_COUNT == 0`).
- **Clean STOP enacted:** No candidate code modified, no protocol thresholds adjusted, no production promotion, no live custody contact, no operational keys, no State 4/5 authorization, and no automatic successor experiment started.
