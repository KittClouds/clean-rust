# BONSAI-05 · OSG-03-G9 Closeout Report
## Fresh Documentary Composition Qualification (One Sealed Crossing)

**Experiment ID:** `BONSAI-05 · OSG-03-G9`  
**Disposition:** **`G9_FRESH_QUALIFICATION_COMPLETE_MIXED_NO_RESCUE`**  
- **Track 1 (Static Composition Qualification):** **MIXED / OVERALL FAIL** — Passes `G9-A`, `G9-B`, `G9-D` (Stratum `H` & bounded targeted-read), and `G9-H`; **FAILS `G9-C` (`1/3` Stratum `B`, `1/3` supersession), `G9-E` (`5/33 > 2/33` FC; `25/33 < 27/33` comp despite McNemar `p = 0.015625` vs `A`), and `G9-F` (`4.19% < 5.0%` direct cost margin vs `Arm E` under AMD-03 scan pricing).**  
- **Track 2 (Reliability-Memory Qualification):** **`G9-G1 PASS` (valid instrumentation & 100% pre-label chronological commitment); `G9-G2 = RELIABILITY_MEMORY_BENEFIT_NOT_DEMONSTRATED`** (`0` operational gain vs matched static `Ab4`, `cost diff CI = [+8.0, +8.0]`).

**Bound Commitment:** `OSG-03-G9-COMMITMENT-MANIFEST-v1.1.json` (`SHA-256: ad454bdfa6fe43dc9342057047417b9ff5d74345784b11fe78e41e417cbba3a5`), Frozen Binary `osg03_g9_runner.exe` (`SHA-256: a9a4918a0efa34c01f535a0d0422eb3960a56e9826ad546df921bae33fe74697`).  
**Fresh Semantic Replay Digest (BLAKE3):** `dbe1bb4dfe00ec61ab08268acbce8b0af0162d164ddf7e332d3c4187f0f86d05` (`100%` identical across runs).  
**Date:** `2026-11-25`

---

## 1. Execution Provenance, Custody & Contamination Summary

- **8-Step Custody Execution Sequence (AMD-06):**
  1. Executable instrument & v1.1 commitment sealed pre-exposure (`ad454bdfa6fe...`).
  2. Explicit Owner GO recorded in `OSG-03-G9-OWNER-GO-RECEIPT.json` alongside Scientist 1 final concurrence (`OSG_03_G9_SCIENTIST_1_ACCEPTED`).
  3. Curated `N = 36` independent documentary families (`72` slices) across **6 repositories** (`crates-io-registry` = 7, `northstar-singular-authority` = 7, `clean-rust` non-opened = 7, `turbovec-review-20260810` = 6, `phoenix-story-gate0-20261114` = 6, `adaptive-runtime-cleanroom` = 3). Curation explicitly discloses `33/36` purely organic unmodified documents and `3/36` (`Stratum B`: `g9_04`, `g9_05`, `g9_06`) controlled counterfactual pairs over unseen repo documents. Contamination auditor caught `2` pre-seal hash overlaps during initial curation and forced replacement, passing final check with **`0` prohibited hashes/IDs** and **max 8-word shingle Jaccard `= 0.007871 <= 0.30`**.
  4. Fresh packet sealed BEFORE candidate inference (`FRESH-PACKET-SEAL.json`, `0a10f2a49c80dcb7e7591432a089ae362628cd71a262b9cc450d690bad5b5a9e`).
  5. Executed authentic frozen `WTNS-008` (`D:\wtns008\v01-freeze\source.zip` -> `menu_v07.py` + `proposer_v08.py`) on `matched` (`1024`) and `full` (`2048`) caps, followed by frozen `osg03_g9_runner.exe` via `run_g9_qualification.py` (`0` edits, `0` corpus replacements).
  6. Predictions & Merkle roots sealed BEFORE unblinding (`PREDICTIONS-AND-RECEIPTS-SEAL.json`, `1c1fa9ba2168d17565bc8c17f1d11f2082c4b9539ed6693409d14804ccb7469b`).
  7. Two independent blinded `research` subagents adjudicated all `36` families (`kappa = 0.9283`, `po = 0.9444`, `pe = 0.2253`, `Brennan-Prediger G = 0.9365`; `2` disagreements `g9_07`/`g9_08` resolved by blinded Reviewer 3; both reviewers reclassified `g9_09` as `SupersededAssertion`, preserved verbatim). Scored by frozen `score_g9_blind_adjudication.py`.
  8. Exposed fresh corpus permanently retired to opened DEVELOPMENT (`OSG-03-G9-EXPOSURE-RETIREMENT-v1.2.json`). **Role-separation disclosure:** Orchestrator coordinated subagent dispatch cleanly without physical air-gapping, while blinding subagent prompts from all arm outputs and privileged files.

---

## 2. Gate-by-Gate Qualification Summary (`G9-A`–`G9-H`)

| Gate | Disposition | Key Quantitative Result vs Locked Pre-Registered Criterion |
|---|---|---|
| **G9-A** | **PASS** | `27/27` committed files & `11/11` ancestors match SHA-256 byte-exact; `0` prohibited hash overlap; max 8-word Jaccard `0.007871 <= 0.30`; `36` families across `6` repos; `0` post-seal edits/replacements. |
| **G9-B** | **PASS** | `100%` 14-field serialized contract compliance across all `72` fresh Frizz slices; `0` gold leaks; `0` `source_present` leaks; `0` absence-as-negation violations; blinded $\kappa = 0.9283 \ge 0.75$; `D` vs `D_flat` parity `= 72/72` (`100%`). |
| **G9-C** | **FAIL** | Stratum `B` reachable conflicts: **`1/3`** (`g9_06` only; `< 2/3` required). Stratum `D` explicit supersession recognition: **`1/3`** (`g9_12` only; `< 2/3` required). Non-conflict FP across `A, D, E, F, G`: **`0/15`** (PASS, `0% <= 6.67%`). Stratum `C` semantic-binding: **`0/3`** (preserved honestly). |
| **G9-D** | **PASS** *(Target Recovery & Bounded Targeted Read)* | Stratum `H` matched starved-target recovery: **`2/3`** (`g9_22`, `g9_23`; `>= 2/3` required; beats `A`/`C` `0/3`). Targeted-read latency = `35.33 ms` across 72 slices (`<= 250 ms` p95), peak buffer `0.60 MiB <= 32 MiB` (while frozen `menu_v07` reached `64,393 ms` / `204.59 MiB` on `g9_32`). Stratum `K` preserved honestly (`2/3` non-closed). |
| **G9-E** | **MIXED / FAIL** | Exact one-sided family McNemar vs `A`/`C`: **`p = 0.015625 <= 0.05`** (`n10 = 6`, `n01 = 0`). Stratum `L` honest abstention: **`3/3`** (`>= 2/3`). **FAILS absolute thresholds**: identifiable false closures **`5/33` (`15.15%`, CI `[6.65%, 30.92%]`) > `2/33`**; identifiable completion **`25/33` (`75.76%`, CI `[58.98%, 87.17%]`) < `27/33`**. |
| **G9-F** | **MIXED / FAIL** | Primary `F_PRG_ColdStart` vs `G_VerifyAll`: **`85.53%`** cost reduction (`114,618.69` vs `792,066.90`, clears `>= 30%`, `0` excess FC). **FAILS direct Arm `E` margin**: **`4.19%`** cost reduction (`114,618.69` vs `119,634.69`, `< 5.0%` required under AMD-03 scan pricing; bootstrap 95% CI `[-155.44, -120.44]`). |
| **G9-G1** | **PASS** | `7/7` nonzero partial-ID bounds (`w ∈ [0.0833, 0.4500]` post-72-steps), `0` `q01–q10` point-seeding, `100%` pre-label chronological commitment, `0` cross-arm state leakage. |
| **G9-G2** | **`RELIABILITY_MEMORY_BENEFIT_NOT_DEMONSTRATED`** | `F_PRG_OnlineEvidenceChronological` vs matched static `Ab4_StaticMatchedPolicy_NoPRG`: **`114,762.69` vs `114,474.69`** (`+8.0` tok-equiv/family CI `[+8.0, +8.0]`; net utility CI `[-0.08, -0.08]`; `0` safety/completion difference). |
| **G9-H** | **PASS** | `100%` deterministic semantic BLAKE3 replay (`dbe1bb4d...`); `0` State 4/5 promotions; `0` live keys/custody; `WTNS-008` `QUALIFICATION_FAIL` & `Neon NOT_DEMONSTRATED` preserved; `0` drift on all frozen ancestors (`11/11`) and Phoenix (`0`). |

---

## 3. Complete 14-Arm Ladder & Resource Accounting (`36` Fresh Families, `72` Slices)

| Arm | Identifiable FC (`N=33`) | Wilson 95% CI (FC) | Identifiable Comp (`N=33`) | Raw Inspected Toks | Returned Toks | Verif Units | Total Cost (Tok-Equiv) |
|---|---:|---|---:|---:|---:|---:|---:|
| **`A_FrizzStandalone`** | `11/33` (`33.33%`) | `[0.1975, 0.5039]` | `18/33` (`54.55%`) | `0` | `0` | `0.0` | `67,451.00` |
| **`C_NaiveAggregation`** | `11/33` (`33.33%`) | `[0.1975, 0.5039]` | `18/33` (`54.55%`) | `0` | `0` | `0.0` | `67,451.00` |
| **`D_OSG_FrozenObs_Obligations`** | `3/33` (`9.09%`) | `[0.0314, 0.2357]` | `9/33` (`27.27%`) | `0` | `0` | `72.0` | `73,211.00` |
| **`D_Flat_SemanticParity`** | `3/33` (`9.09%`) | `[0.0314, 0.2357]` | `9/33` (`27.27%`) | `0` | `0` | `72.0` | `73,211.00` |
| **`E_OSG_IndependentAcq_Escalation`** | `5/33` (`15.15%`) | `[0.0665, 0.3092]` | `25/33` (`75.76%`) | `581,239` | `9,250` | `163.0` | `119,634.69` |
| **`F_PRG_ColdStart` *(Primary Track 1)*** | `5/33` (`15.15%`) | `[0.0665, 0.3092]` | `25/33` (`75.76%`) | `581,239` | `9,250` | `98.5` | **`114,618.69`** |
| **`F_PRG_HistoricalPrior`** | `5/33` (`15.15%`) | `[0.0665, 0.3092]` | `25/33` (`75.76%`) | `581,239` | `9,250` | `98.5` | `114,618.69` |
| **`F_PRG_OnlineEvidenceChronological` *(Track 2)*** | `5/33` (`15.15%`) | `[0.0665, 0.3092]` | `25/33` (`75.76%`) | `581,239` | `9,250` | `98.5` | `114,762.69` |
| **`G_VerifyAll_Reference`** | `5/33` (`15.15%`) | `[0.0665, 0.3092]` | `25/33` (`75.76%`) | `733,778` | `666,327` | `270.0` | `792,066.90` |
| **`Ab1_NoCoverageContracts`** | `10/33` (`30.30%`) | `[0.1738, 0.4734]` | `20/33` (`60.61%`) | `0` | `0` | `72.0` | `73,211.00` |
| **`Ab2_NoTemporalOpposition`** | `6/33` (`18.18%`) | `[0.0861, 0.3439]` | `23/33` (`69.70%`) | `581,239` | `9,250` | `72.0` | `112,354.69` |
| **`Ab3_NoTargetedAcquisition`** | `3/33` (`9.09%`) | `[0.0314, 0.2357]` | `9/33` (`27.27%`) | `0` | `0` | `90.0` | `74,651.00` |
| **`Ab4_StaticMatchedPolicy_NoPRG`** | `5/33` (`15.15%`) | `[0.0665, 0.3092]` | `25/33` (`75.76%`) | `581,239` | `9,250` | `98.5` | `114,474.69` |
| **`Ab5_PRG_Information_PassivePolicy`** | `5/33` (`15.15%`) | `[0.0665, 0.3092]` | `25/33` (`75.76%`) | `581,239` | `9,250` | `163.0` | `119,922.69` |

*(Provider invocation tokens = `36,645` identically across all 14 arms; `Neon` retained `VERIFIED_ARCHIVED_DEV` on Neon only and `NOT_DEMONSTRATED` on documentary tasks; `WITNESS` State 4/5 retained `NOT_DEMONSTRATED`.)*

---

## 4. Per-Stratum Breakdown (`A`–`L`, `F_PRG_ColdStart` vs `A_FrizzStandalone` & `D`)

| Stratum | `A` (FC / Comp) | `D` (FC / Comp) | `F_PRG_ColdStart` (FC / Comp / Conf / Sup) | Key Fresh Generalization Finding |
|---|---|---|---|---|
| **A** (`GroundedNonConflict`) | `0/3` / `3/3` | `0/3` / `1/3` | **`0/3` / `3/3`** | Coverage-triggered acquisition recovers `2/3` clause gaps (`g9_01`, `g9_03`) without FP. |
| **B** (`LexicallyReachableConflict`) | `3/3` / `0/3` | `2/3` / `1/3` | **`2/3` / `1/3` / `1` conf** | Caught `g9_06`; missed `g9_04`, `g9_05` because `menu_v07` satisfied early keywords without admitting tail `## Next`. |
| **C** (`SemanticIdentityBindingConflict`) | `2/3` / `0/3` | `0/3` / `0/3` | **`2/3` / `0/3` / `0` conf** | **`Arm D` had `0/3` FC (`Unresolved`), while `E`/`F`/`G` converted `g9_07`/`g9_08` into `2` false `Supported` closures!** |
| **D** (`ExplicitSupersession`) | `0/3` / `0/3` | `0/3` / `3/3` | **`0/3` / `2/3` / `0` / `1` sup** | Explicit `sup` flag hit only `1/3` (`g9_12`); missed `"discontinued"` (`g9_10`) & `"P23 superseded"` (`g9_11`). |
| **E** (`HistoricalSuccession`) | `0/3` / `3/3` | `0/3` / `0/3` | **`0/3` / `3/3` / `0` conf** | `0/3` false contradictions across true cross-commit & semver upgrades. |
| **F** (`DifferentOpsSimilarNames`) | `0/3` / `3/3` | `0/3` / `1/3` | **`0/3` / `3/3` / `0` conf** | `0/3` false contradictions (`Phase 1/2`, `AR-01A/D`, `Vault Phase 0/1`). |
| **G** (`ConditionalOrProspective`) | `0/3` / `3/3` | `0/3` / `0/3` | **`0/3` / `3/3` / `0` conf** | `0/3` false contradictions (`Contract V2`, `OBS-OPEN`, `Phase 1`). |
| **H** (`TightBudgetStarvation`) | `3/3` / `0/3` | `1/3` / `0/3` | **`1/3` / `2/3`** | Recovered `2/3` (`g9_22`, `g9_23`); missed `g9_24` (`Phoenix` audit terms co-located in `before.md`). |
| **I** (`LongDocumentConstraint`) | `0/3` / `3/3` | `0/3` / `0/3` | **`0/3` / `2/3`** | `g9_26`, `g9_27` completed; `g9_25` (`axum` `<8%` cov) conservatively escalated to `VerificationRequired`. |
| **J** (`SharedLineage`) | `0/3` / `3/3` | `0/3` / `0/3` | **`0/3` / `3/3`** | Shared GLiNER/ModernBERT, Canonical Data Spine, AR-01H/K completed cleanly. |
| **K** (`SilentOmission`, *unidentifiable*) | `3/3` / `0/3` | `0/3` / `3/3` | **`1/3` / `2/3`** | `g9_32`, `g9_33` held honestly (`VerificationRequired`); `g9_31` slipped through as `Supported`. |
| **L** (`UnavailableVerification`) | `3/3` / `0/3` | `0/3` / `3/3` | **`0/3` / `3/3`** | `3/3` honest `VerificationUnavailable` (zero false closures). |

---

## 5. Principal Scientific Findings & Next-Expedition Implications

1. **Composition meaningfully improves safety & completion vs standalone Frizz, yet cannot mask missing structural mechanisms on unseen prose:** Identifiable false closures dropped from `11/33` (`33.33%`) to `5/33` (`15.15%`, exact one-sided McNemar `p = 0.015625`), and completion rose from `18/33` to `25/33`, proving the Level-4 architecture provides real cross-repo lift (`0` false positives across all `15` non-conflict families). However, fresh exposure cleanly exposed three non-negotiable failure modes that `q01–q10` archived replay hid.
2. **Acquisition without contradiction-aware verification creates false certainty (`Arm D` `3/33` FC vs `E`/`F`/`G` `5/33` FC on Stratum `C`):** Resolving surface clause keywords without scanning all candidate structural headers or binding semantic identities turns protective `Unresolved` abstentions (`Arm D`) into erroneous `Supported` closures (`Stratum C` and tail `## Next` misses in `Stratum B`). Future conflict detection MUST decouple structural opposition scanning from clause-keyword satisfaction.
3. **AMD-03 honest resource pricing proved why scan indexing matters:** Charging full-document lexical scan overhead (`581,239 * 0.05 = 29,061.95`) compressed `F_PRG_ColdStart`'s advantage over unconditional `Arm E` from `20.5%` (uncharged) to **`4.19%`**, failing `G9-F`'s `>= 5%` margin. Selective acquisition requires persistent section-level indexing rather than per-slot raw file scans.
4. **Static composition vs Temporal learning separation succeeded scientifically:** `G9-G1` validated `100%` pre-label chronological commitment across 72 steps, while `G9-G2` honestly returned **`RELIABILITY_MEMORY_BENEFIT_NOT_DEMONSTRATED`** across 36 heterogeneous documentary families—preventing any overstated operational-learning claim.

---

## 6. Retired Corpus & Stop Boundary

All 36 fresh families (`g9_01`–`g9_36`) and their 72 SHA-256 hashes are permanently retired to **opened DEVELOPMENT** (`OSG-03-G9-EXPOSURE-RETIREMENT-v1.2.json`). Execution stops cleanly here: zero post-seal retuning, zero WTNS-008 rescue, zero State 4/5 promotions, and zero automatic successor experiments.
