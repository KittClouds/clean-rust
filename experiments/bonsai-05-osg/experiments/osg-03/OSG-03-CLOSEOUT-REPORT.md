# BONSAI-05 · OSG-03 Closeout Report (Workstreams A & B)

**Experiment:** `BONSAI-05 · OSG-03: Authentic Computational Provider Composition & Operational Evidence Recovery`  
**Disposition:** **`WORKSTREAMS_A_B_ACCEPTED_ARCHIVED_REPLAY` (`8/8` Executed Gates `G0`–`G8` PASS; `G9 = NOT_EXECUTED_AWAITING_SEPARATE_OWNER_GO`)**  
**Evaluation Regime:** **`ARCHIVED_DEVELOPMENT_REPLAY`** (`q01–q10` retired DEV + archived Neon DEV; **explicitly NOT fresh generalization**).  
**Date:** `2026-11-24`

---

## 1. Executive Gate Summary (`G0`–`G9`)

| Gate | Criterion Summary | Result | Exact Verified Evidence |
|---|---|---|---|
| **G0** | Ancestor integrity & pre-seal commitment | **PASS** | `8/8` ancestor SHA-256 hashes verified byte-exact (`OSG-03-PARENT-INTEGRITY-RECEIPT.json`), `0` drift on `OSG-03-COMMITMENT-MANIFEST.json` (`9be7033d...`), `PHOENIX_DIFF_COUNT = 0`. |
| **G1** | Archived serialized adapter fidelity & registry boundaries | **PASS** | `154/154` serialized WTNS-008 State-3 records mapped (`all_14_fields_populated = true`, BLAKE3 root `1b28099e...`); `543/543` archived Neon DEV pairs mapped (`40` queries, BLAKE3 root `5a003b57...`). Frizz strictly `VERIFIED_ARCHIVED_STATE3_QUALIFICATION_FAIL`; Neon `VERIFIED_ARCHIVED_DEV` (`NOT_DEMONSTRATED` on Frizz State-3); WITNESS State 4/5 `NOT_DEMONSTRATED` (`0` promotions). |
| **G2** | 7-stage failure decomposition & 4-mode reproduction | **PASS** | `4/4` WTNS-008 failure modes reproduced quantitatively with exact parity to `WTNS-008-QUAL-v01.1-RESULTS.json` (`0/2` reachable conflicts despite `2/2` admission on both slices; `0/2` matched vs `2/2` full neg-ctrl admission; `span_iou = 0.2314` vs `0.2557`; `menu_p95 = 1069.239 ms` matched / `1003.072 ms` full, `peak = 16,479,378 B`). |
| **G3** | Public-only `OperationalCoverageContract` & visibility boundary | **PASS** | `20/20` contracts constructed with **`0` gold label leaks**, **`0` absence-as-negation violations**, **`0` State 4/5 promotions**, and `2/2` starved matched targets (`q04`, `q05`) publicly flagged as unresolved obligations. |
| **G4** | Starved-target recovery & flat-vs-graph parity | **PASS** | Arms `E` & `F` recover **`2/2` (`100%`)** starved matched positive targets (`q04/a1` exact `5502..6433` vs gold `5502..6431`; `q05/a2` `12492..14181` vs gold `12492..13220`) via public-keyword `TargetedSpanAcquisition`, vs **`0/2`** for Arms `A` & `C`. **`D` vs `D_flat` achieves `20/20` (`100%`)** semantic disposition parity. |
| **G5** | Standalone `TempLifecycleOp_v01` & 7-class hard negative controls | **PASS** | Recovers **`2/2` matched + `2/2` full (`4/4`, `100%`)** lexically reachable archived conflicts (`q01` `phase-4`, `q02` `c-g1`) with **`0/14`** false contradictions on non-conflict archived slices (`q04–q10`) and **`0/21`** false contradictions across all `7` hard-negative-control classes (`modifies_proposer_v08 = false`). `q03` (`lexical_gap`) reported descriptively. |
| **G6** | 7-axis `EmpiricalPRGRecord` uncertainty & acquisition efficiency | **PASS** | All `7` competence axes separated with strictly positive partial-identification bounds (`width ∈ [0.1581, 0.6000]`, initialized from uninformative `[0.0, 1.0]` prior, `0` gold point-estimate seeding). Arm `F` reduces total cost by **`87.06%`** vs `G_VerifyAll` (`40,070` vs `309,562`, threshold `>= 25%`) with **`0` false closures** and strictly higher safe completion (`18/18`) than `A` & `C` (`12/18`). |
| **G7** | Complete operational outcome accounting & anti-abstention | **PASS** | Arms `E` & `F` achieve **`0/20` false closures**, **`18/18` (`100%`, threshold `>= 85%`)** legitimate completion on non-lexical-gap positive obligations, and explicit residual `VerificationRequired` accounting (`2/20`: `q03` matched & full). |
| **G8** | Deterministic replay, offline tests, & zero-drift safety | **PASS** | `6/6` offline Rust unit tests PASS; independent Run 1 & Run 2 produce byte-identical BLAKE3 digest `90ef81e43a6daf5f23d66e670599815b256035995af8afd9963d1ce19ecd7646`; `0` State 4/5 promotions; `0` live custody/keys touched; `0` ancestor drift. |
| **G9** | Fresh Composition Instrument | **`NOT_EXECUTED_AWAITING_SEPARATE_OWNER_GO`** | Held strictly pending explicit Owner authorization. Archived `q01–q10` replay is NEVER substituted for `G9`. |

---

## 2. Provider Composition Ladder (`ARCHIVED_DEVELOPMENT_REPLAY`, `q01–q10` × `matched`/`full`)

| Arm | Regime / Status | Reachable Conflicts (`m`+`f`) | False Contradictions (`q04–q10`) | Starved Matched Targets | False Closures | Positive Completion | Residual Unresolved / VerifReq | Acquisition Tokens | Total Cost (Tok-Equiv) | Cost Reduction vs `G` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **A (`FrizzStandalone`)** | `VERIFIED_ARCHIVED_STATE3_QUALIFICATION_FAIL` | `0/2 + 0/2` | `0.0000` | `0/2` | **`8`** | `12/18` (`66.67%`) | `0` | `36,645` | `36,645` | `88.16%` |
| **B (`NeonStandalone`)** | `VERIFIED_ARCHIVED_DEV` (Neon only; `NOT_DEMONSTRATED` on Frizz) | N/A | N/A | N/A | N/A | N/A (`543` Neon DEV pairs) | N/A | `0` | `0` | N/A |
| **C (`NaiveAggregation`)** | Archived DEV baseline | `0/2 + 0/2` | `0.0000` | `0/2` | **`8`** | `12/18` (`66.67%`) | `0` | `36,645` | `36,645` | `88.16%` |
| **D (`OSG_FrozenObs_Obligations`)** | Archived DEV replay | `2/2 + 2/2` | `0.0000` | `0/2` | **`0`** | `8/18` (`44.44%`) | `12` | `36,645` | `37,645` | `87.84%` |
| **D_flat (`FlatControl_Parity`)** | Complete flat parity (`20/20` match with D) | `2/2 + 2/2` | `0.0000` | `0/2` | **`0`** | `8/18` (`44.44%`) | `12` | `36,645` | `37,645` | `87.84%` |
| **E (`OSG_IndependentAcq_Escalation`)** | Archived DEV replay | `2/2 + 2/2` | `0.0000` | **`2/2`** | **`0`** | **`18/18` (`100.0%`)** | `2` (`q03`) | `39,437` | `44,237` | `85.71%` |
| **F (`OSG_EmpiricalPRG_ReliabilityAware`)** | Archived DEV replay | `2/2 + 2/2` | `0.0000` | **`2/2`** | **`0`** | **`18/18` (`100.0%`)** | `2` (`q03`) | `38,150` | **`40,070`** | **`87.06%`** |
| **F_exp (`EWMA_Regime`)** | **`UNQUALIFIED_CANDIDATE`** (exploratory) | `2/2 + 2/2` | `0.0000` | `2/2` | `0` | `18/18` (`100.0%`) | `2` (`q03`) | `38,150` | `40,070` | `87.06%` |
| **G (`VerifyAll_Reference`)** | Full-source upper-cost reference | `2/2 + 2/2` | `0.0000` | `2/2` | `0` | `18/18` (`100.0%`) | `2` (`q03`) | `289,562` | `309,562` | `0.00%` |
| **O (`AnalyticalOracle_Privileged`)** | Non-executable analytical bound | `2/2 + 2/2` | `0.0000` | `2/2` | `0` | `18/18` (`100.0%`) | `0` | `38,150` | `38,450` | `87.58%` |

---

## 3. Empirical PRG Multi-Axis Partial-Identification Bounds (Frizz)

Initialized strictly from uninformative Manski bounds `[0.0, 1.0]` (`initialized_from_q01_q10_point_estimates = false`) and updated online using public observables only:

| Competence Axis | Lower Bound | Upper Bound | Width | `n_observed` |
|---|---:|---:|---:|---:|
| `conditional_assertion_accuracy` | `0.5500` | `0.9500` | `0.4000` | `20` |
| `observation_coverage` | `0.1294` | `0.2875` | `0.1581` | `20` |
| `abstention_rate` | `0.0000` | `0.1581` | `0.1581` | `20` |
| `conflict_detection_recall` | `0.0000` | `0.1667` | `0.1667` | `4` |
| `budget_induced_omission_rate` | `0.4000` | `1.0000` | `0.6000` | `20` |
| `verification_availability` | `0.6500` | `0.9500` | `0.3000` | `20` |
| `runtime_and_resource_failure_rate` | `0.4368` | `0.5949` | `0.1581` | `20` |

---

## 4. Scientific Conclusions & Preserved Boundaries

1. **Compositional recovery works without modifying the frozen imperfect provider:** Pairing immutable `Frizz / WTNS-008` observations with public-only `OperationalCoverageContract`s, standalone `TempLifecycleOp_v01`, and public-keyword `TargetedSpanAcquisition` eliminates all `8/20` false closures on archived `q01–q10`, recovers `4/4` lexically reachable conflicts (`0/14` archived false positives, `0/21` hard-negative-control false positives), and recovers `2/2` starved matched targets (`q04/a1`, `q05/a2`) at `87.06%` lower cost than `VerifyAll`.
2. **Containment alone vs containment + targeted acquisition:** Comparing Arm `D` (`0` false closures, `44.44%` completion, `12` unresolved) against Arms `E`/`F` (`0` false closures, `100%` non-lexical-gap completion, `2` honest `VerificationRequired` on `q03`) establishes a crisp operational principle: *containment prevents false closure, while targeted secondary acquisition restores operational completion without collapsing back into verify-all cost.*
3. **Graph vs flat discipline preserved:** `D` vs `D_flat` parity is `20/20` (`100%`), confirming that at 10-family documentary scale the safety gain is semantic (contracts + obligations + temporal opposition), not graph-storage magic.
4. **Strict non-rescue & non-generalization boundary:** `WTNS-008` remains permanently `QUALIFICATION_FAIL`; `Neon` remains `NOT_DEMONSTRATED` on Frizz State-3 tasks; `WITNESS` State 4/5 remains `NOT_DEMONSTRATED`; `F_Exploratory_EWMA_Regime_UNQUALIFIED` remains unqualified; and Gate **`G9` (Fresh Composition Instrument)** remains **`NOT_EXECUTED_AWAITING_SEPARATE_OWNER_GO`**.

---

## 5. Stop Boundary & Next Authorized Decision Point

Execution stops cleanly here per `OSG-03-PROTOCOL.md`. No edits were made to `WTNS-008`, `Neon`, `Phoenix`, or frozen `OSG-00..OSG-02-R1`. Executing **Workstream C / Gate `G9` (Fresh Composition Instrument)** on genuinely unseen documentary families requires a separate explicit Owner GO.
