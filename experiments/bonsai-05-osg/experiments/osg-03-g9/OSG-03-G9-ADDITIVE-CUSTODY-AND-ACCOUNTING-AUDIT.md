# BONSAI-05 · OSG-03-G9 Additive Non-Mutating Custody & Accounting Audit Receipt

**Bound Sealed Closeout:** `OSG-03-G9-CLOSEOUT-MANIFEST.json` (`SHA-256: f275492d5951f8dc6be5e55db8e82eee4457949378751a74d2c2b4ee3355c6ca`) — **100% UNMODIFIED**.  
**Bound Disposition:** `ACCEPT_NEGATIVE_QUALIFICATION_RESULT` / `G9_FRESH_QUALIFICATION_COMPLETE_MIXED_NO_RESCUE` / `TRACK_1_STATIC_COMPOSITION_QUALIFICATION_FAIL` / `G9_G1_INSTRUMENT_VALIDITY_PASS_REPORTED` / `G9_G2_RELIABILITY_MEMORY_BENEFIT_NOT_DEMONSTRATED`.  
**Audit Date:** `2026-11-25`

This additive receipt reconciles every custody, chronology, hash, exposure, and arithmetic detail requested under Section 01 without altering any previously sealed file.

---

### 1. Actual Owner GO Chronology vs Initial Fresh-Source Inspection
- `2026-11-25T18:18:07-05:00` (`23:18:07Z`): Sealed `OSG-03-G9-COMMITMENT-MANIFEST-v1.1.json` (`ad454bdfa6fe43dc9342057047417b9ff5d74345784b11fe78e41e417cbba3a5`), release binary `osg03_g9_runner.exe` (`a9a4918a0efa34c01f535a0d0422eb3960a56e9826ad546df921bae33fe74697`), `OSG-03-G9-ANCESTRY-RECEIPT-v1.1.json`, and `OSG-03-G9-AMENDMENT-v1.1.md` with **`fresh_sources_opened = 0`**, **`fresh_packet_curated = false`**.
- `2026-11-25T18:28:53-05:00` (`23:28:53Z`): Explicit Owner GO (`"authorized go"`) + Scientist 1 Final Pre-Execution Concurrence (`OSG_03_G9_SCIENTIST_1_ACCEPTED`) arrived; recorded verbatim in `OSG-03-G9-OWNER-GO-RECEIPT.json`.
- `2026-11-25T23:29Z–23:37Z` *(strictly post-GO)*: Initial repository surveys (`task-3371` canceled hang -> fast `git ls-files` -> `task-3394`, `task-3404`, `task-3410`, `task-3417`) enumerated unseen candidates across 6 pools.
- `2026-11-25T23:38:12Z–23:38:53Z`: `curate_and_seal_g9_fresh.py` built `packet.json`, `privileged_reference.json`, `curator-selection-plan.json`, ran `check_contamination.py`, replaced `2` flagged hashes, and sealed `FRESH-PACKET-SEAL.json` (`0a10f2a49c80dcb7e7591432a089ae362628cd71a262b9cc450d690bad5b5a9e`) BEFORE any candidate binary ran.

### 2. Creation and Revision of `scripts/run_frozen_frizz_and_g9.py` After Packet Sealing
- Created at `2026-11-25T23:39:37Z` (after `FRESH-PACKET-SEAL.json` sealed) solely as the Python glue invoking `D:\wtns008\v01-freeze\source.zip` (`menu_v07.py` + `proposer_v08.py`) and assembling `PUBLIC-CASE-SLICES.json` to pass into the frozen orchestrator `scripts/run_g9_qualification.py`.
- Revised once at `2026-11-25T23:39:59Z` to correct row-dictionary field access (`r["evidence"]["byte_start"]` rather than `r["span"]`, `menu_meta["unique_span_token_spend"]`, and `raw[side][bs:be]` slice fallback). Zero policy logic, thresholds, or frozen Rust files (`osg03_g9_runner.exe` `a9a4918a...`) were modified.
- **Unresolved Audit Finding `AUDIT-01`:** `run_frozen_frizz_and_g9.py` itself was written post-GO rather than pre-committed inside `OSG-03-G9-COMMITMENT-MANIFEST-v1.1.json` (which pre-committed the `osg03_g9_runner.exe` binary and `run_g9_qualification.py` / `check_contamination.py` / `score_g9_blind_adjudication.py`). It verified `FRESH-PACKET-SEAL.json` and `D:\wtns008\v01-freeze\source.zip` (`68965da4...`) prior to executing `select_v07` + `run_proposer_v08`.

### 3. Failed Invocation Scope, Partial Outputs & Commitment Relationship
- First run of `run_frozen_frizz_and_g9.py` (`23:39:38Z`) aborted on `matched` item #1 (`g9_01`) with `KeyError: 'span'` at line 103 BEFORE writing `PUBLIC-CASE-SLICES.json`, `FRIZZ-RAW-EXECUTION-RECEIPT.json`, `G9-FRESH-EXECUTION-OUTPUT.json`, or invoking `run_g9_qualification.py` / `osg03_g9_runner.exe`.
- First run of `curate_and_seal_g9_fresh.py` (`23:38:12Z`) exited cleanly with code 1 because `check_contamination.py` caught 2 pre-existing SHA-256 matches (`230d5398...`, `5cabb176...`), before ANY packet seal or model inference existed.
- The frozen committed Rust binary (`osg03_g9_runner.exe` `a9a4918a...`) ran **once** on fresh sources (`task-3462`, deterministic across dual execution -> `dbe1bb4dfe00ec61ab08268acbce8b0af0162d164ddf7e332d3c4187f0f86d05`) with zero failures and zero hash drift (`27/27`).

### 4. Actual Curator, Orchestrator, & Reviewer Information Exposure
- **No physical air-gap between curator and orchestrator:** The single coordinating session agent curated `packet.json` + `privileged_reference.json`, verified seals, dispatched frozen binaries, dispatched three blinded `research` subagents, and executed `score_g9_blind_adjudication.py`.
- **Reviewer isolation:** Blind Reviewer 1 (`7b701e7d...`) and Blind Reviewer 2 (`14cdfc09...`) received ONLY `BLIND-ADJUDICATION-PACKET.json` + raw `before.md`/`after.md` files (`OSG-03-G9-ACTION-AND-ADJUDICATION-SPEC.json`), with strict prompt exclusion against reading `privileged_reference.json`, `G9-FRESH-EXECUTION-OUTPUT.json`, and `FRIZZ-RAW-EXECUTION-RECEIPT.json` and zero arm IDs exposed. Note: `BLIND-ADJUDICATION-PACKET.json` declared `verification_channel_declared_available` (`false` on `g9_34..36`). Tie-Breaker Reviewer 3 (`fa129cb4...`) inspected `g9_07`/`g9_08` knowing Reviewer 1 & 2 split between `ContradictedCurrentAssertion` and `UnresolvedIdentity`, remaining blinded to arm outputs and `privileged_reference.json`.

### 5. Complete Inspected Candidate Source Pool (Including Rejected Candidates)
- **Tracked/Local Markdown Survey (`969` candidate `.md` files excluding prior opened WTNS/OSG/Neon files):** `739` in `clean-rust`, `115` in `northstar-singular-authority`, `71` in `phoenix-story-gate0-20261114`, `28` in `adaptive-runtime-cleanroom-archive-20260920`, `16` in `turbovec-review-20260810`.
- **External Crate Pool (`C:\Users\shuga\.cargo\registry\src\`):** `1,310` crate versions scanned (`303` crates with both `README.md` + `CHANGELOG.md > 1.5 KB`; `261` multi-version crate pairs; `56` long-doc crates >= 45 KB).
- **Explicitly Rejected Curated Candidates (Caught Pre-Seal by `check_contamination.py`):**
  1. `phoenix-story: docs/MEMORY_RUNTIME_CUT_V1.md` (`g9_12` initial `after`, `SHA-256: 230d5398d577c058209c901c3af555f86d972457ecb613a201548ca264e3334d`) — rejected for matching opened `WTNS-003/004/005` SHA-256; replaced with `docs/QPS_V3_RELEVANCE_REVIEW.md` + `docs/CLEANROOM_CUT4_RECEIPT.md`.
  2. `northstar: northstar-rl/docs/FORGE_RL_00.md` (`g9_13` initial `after`, `SHA-256: 5cabb1769a19a0f7771082c452e842376fef73efc3dd21a4f77e437a97a11287`) — rejected for matching opened `WTNS-003/004/005` SHA-256; replaced with `research/auction-parity/mql5/INTEGRATION.md` (`393b022b -> 0aabb610`).

### 6. Reconciliation of Cumulative Retired Families & Unique Source-Hash Counts (`61` Families / `113` Unique Hashes vs `122` Slots)
- **Families (`25 + 36 = 61`):** `15` (`WTNS-003/004/005`) + `10` (`WTNS-008 q01–q10`) + `36` (`OSG-03-G9 g9_01–g9_36`) = **`61` unique retired family IDs**.
- **Hashes (`50 + 63 = 113` unique SHA-256s out of `122` cumulative `(before, after)` slots):**
  - Prior opened DEV (`25 × 2 = 50` slots) = **`50` unique SHA-256s**.
  - Fresh `OSG-03-G9` (`36 × 2 = 72` slots) = **`63` unique SHA-256s** + `9` intra-G9 reused hashes across `8` distinct blobs:
    - `0e8950436ad9...` (`axum-0.8.9/README.md`) appeared 3 times: `g9_01` (`before` & `after`) and `g9_25` (`before`).
    - `90c0e6831c7f...` (`GOAL_persist.md`): `g9_08` (`before`) & `g9_31` (`before`).
    - `5a89a0c01dfc...` (`LOG_persist.md`): `g9_08` (`after`) & `g9_31` (`after`).
    - `c8c7a02e29f3...` (`PHASE1.md@4daf48d0`): `g9_09` (`before`) & `g9_21` (`after`).
    - `4d258b5dc7d6...` (`LOG.md`): `g9_11` (`before`) & `g9_26` (`before`).
    - `4e7837210803...` (`LOG_search.md`): `g9_11` (`after`) & `g9_36` (`after`).
    - `f2320d93e184...` (`VAULT-PHASE-1.md`): `g9_18` (`after`) & `g9_35` (`after`).
    - `46e0435a6946...` (`docs/shortrun.md`): unchanged between `97d5f386` and `4daf48d0` in `g9_32`.
  - **Unresolved Audit Finding `AUDIT-02`:** `g9_08` (Stratum `C`) and `g9_31` (Stratum `K`) tested *different public questions* over the **identical `(GOAL_persist.md, LOG_persist.md)` byte pair**, and 7 other fresh slots shared a file already used in another G9 stratum, reducing unique fresh file blobs from `72` to `63` (zero overlap with prior `50` opened hashes).

### 7. Organic vs Controlled Documentary Strata
- **`33/36` (`91.7%`) `ORGANIC_UNMODIFIED`:** Strata `A, C, D, E, F, G, H, I, J, K, L`. Note also that Reviewer 1 & 2 independently reclassified organic `g9_09` (`PHASE1.md` + `PHASE4A.md`) from curated Stratum `C` expectation `ContradictedCurrentAssertion` to **`SupersededAssertion`** (preserved verbatim in `BLIND-ADJUDICATIONS.json` without overriding).
- **`3/36` (`8.3%`) `CONTROLLED_STRATUM_B_COUNTERFACTUAL`:** `g9_04` (`northstar`), `g9_05` (`phoenix-story`), `g9_06` (`clean-rust`), pre-disclosed in `curator-selection-plan.json` before execution because `1,430` scanned unseen git snapshots yielded `0` additional organic stale-`## Next` same-revision contradictions. **Unresolved Audit Finding `AUDIT-03`:** Stratum `B` recall (`1/3`) reflects performance on disclosed controlled contradictions rather than spontaneously occurring same-revision contradictions.

### 8. Operational Disposition vs Positive Task Completion Reconciliation
- **`E_LegitimateHistoricalSuccession` & `G_ConditionalOrProspective`:** `Supported` maps to valid task completion provided zero false contradictions occur (`F_PRG_ColdStart`: `3/3` in `E`, `3/3` in `G`).
- **Stratum `D` (`D_ExplicitSupersession`) Scoring Quirk — Unresolved Audit Finding `AUDIT-04`:** In frozen `score_g9_blind_adjudication.py`, `expected == "SupersededAssertion"` set `all_ok = False` only when `disp` was `Conflicting` or `Supported`, letting `g9_11`'s `VerificationRequired` disposition count toward `completed = 2/3` (`sup_flag` on `F_PRG_ColdStart` was strictly **`1/3` (`g9_12` only)**; `g9_10` emitted `Supported`, `g9_11` emitted `VerificationRequired`). Both `2/3` (scorer non-error) and **`1/3` (strict explicit supersession detection, G9-C FAIL)** are preserved explicitly.
- **Stratum `C` (`g9_09` reclassified):** Blinded consensus on `g9_09` became `SupersededAssertion`, so on `g9_09` Arm `F`'s `Supported` counted `completed = False` (`0/3` false closures on `g9_09`, leaving `2/3` FC in Stratum `C` from `g9_07` & `g9_08`).

### 9. Chronological Label Feedback Across `matched`/`full` Slices — Unresolved Audit Finding `AUDIT-05`
- `fresh_run/PUBLIC-CASE-SLICES.json` ordered all `36` `matched` slices (`indices 0..35`) sequentially followed by all `36` `full` slices (`indices 36..71`).
- Consequently, `F_PRG_OnlineEvidenceChronological` executed `72` sequential `update_after_decision` updates (`n_families_processed = 72`, `n_starved_slots_recovered = 53` in `final_prg_state`), meaning `full/g9_01` (`step 36`) saw updates already conditioned on `matched/g9_01..36` (`conflict_detection_recall: [0.0, 0.25]` over `n_observed = 2`; `budget_induced_omission_rate: [0.7361, 0.8861]` over `n_observed = 72`), rather than grouping `matched`/`full` inside 36 family-level chronological updates. This confirms no overstated family-count learning claim can stand (consistent with `G9-G2 = NOT_DEMONSTRATED`).

### 10. Reconciliation of Reported Provider Invocation & Aggregate Resource Expenditure — Erratum Preservation (`AUDIT-06`)
- **Critical Closeout Erratum Fixed Here Without Mutating Sealed Report:** The parenthetical note in Section 3 of `OSG-03-G9-CLOSEOUT-REPORT.md` erroneously printed the DEV (`20`-slice) number `36,645` instead of the actual Fresh (`72`-slice) provider invocation token sum!
- **Exact Verified Fresh Totals (directly from `fresh_run/PUBLIC-CASE-SLICES.json` and `fresh_run/OSG-03-G9-EVALUATION-RESULTS.json` across ALL 14 arms):**
  - `matched` slice `token_charge` sum (`36` slices) = **`23,877`**
  - `full` slice `token_charge` sum (`36` slices) = **`43,574`**
  - **Total Fresh `provider_invocation_tokens` (`72` slices) = `23,877 + 43,574 = 67,451`** (which equals `A_FrizzStandalone` `total_cost_tokens_equiv = 67,451.00` identically!).
- **Exact Formula Verification (`DetailedResourceAccounting`, matched to the cent against `fresh_run/G9-FRESH-EXECUTION-OUTPUT.json`):**
  - `F_PRG_ColdStart` (`114,618.69`): `1.00*(67,451 provider) + 1.00*(9,250 returned) + 0.05*(581,239 raw_inspected) + 0.02*(33,732 index + 3,255 selection) + 0.25*(368 repeated) + 80.0*(98.5 verification_units) + 2.00*(72 prg_ops)` = `67,451.00 + 9,250.00 + 29,061.95 + 739.74 + 92.00 + 7,880.00 + 144.00` = **`114,618.69`** (exact).
  - Comparative arms on the same fresh slices: `Ab4_StaticMatchedPolicy_NoPRG = 114,474.69` (`0 prg`, `98.5 ver`, `368 rep`), `F_PRG_OnlineEvidenceChronological = 114,762.69` (`144 prg`, `98.5 ver`, `368 rep`), `E_OSG_IndependentAcq_Escalation = 119,634.69` (`0 prg`, `163.0 ver`, `368 rep`), `G_VerifyAll_Reference = 792,066.90` (`270.0 ver`, `0 prg`, `0 rep`, `0 idx/sel`).

### 11. Derivation of the Historical `20.5%` Resource Comparison
- `20.5%` originated strictly in **pre-AMD-03 `v1.0` DEV calibration** (`dev_calibration/OSG-03-G9-DEV-CALIBRATION-RECEIPT.json`, `20` opened `q01–q10` slices, before full-source lexical scan pricing and uniform `80.0/unit` verification pricing were added):
  - `v1.0 DEV` (`E = 49,693.0` vs `F_PRG_ColdStart = 39,490.0`): `(49,693 - 39,490) / 49,693 = 20.5321%` (`20.5%`).
  - `v1.1 DEV` (with AMD-03 scan + uniform verification pricing): `E = 57,410.46` vs `F_PRG_ColdStart = 41,588.10` (`27.56%`).
  - `v1.1 Fresh` (`72` unseen slices, with AMD-03 scan + uniform verification pricing): `E = 119,634.69` vs `F_PRG_ColdStart = 114,618.69` (**`4.19%`**, failing `G9-F`'s `>= 5.0%` direct margin).
