# NEON-STANDALONE · S02-A-F01 Discovery Freeze & S02-B Fixed-Inventory Ranking Closeout Report

**Stages Covered:**
1. **`NEON-S02-A-F01`** — Integrated Channel-Scoped CPU Discovery Composition Verification & Discovery Freeze (**PASSED — `F01_MultiEnt_B20` FROZEN**)
2. **`NEON-S02-B`** — Fixed-Inventory Ranking & Cross-Channel Score Calibration (**PASSED — `1/3 H_R` TARGET EXCEEDED BY 4 ZERO-TRAINING CPU FUSION ARMS**)

**Authorization:** Owner Directive `2026-11-24` (`NEON_S02_A_ACCEPTED / S02_A_F01_COMPOSITION_VERIFICATION_GO / S02_B_DEV_CONDITIONAL_GO / S02_C_D_HOLD / NEURAL_TRAINING_HOLD / FRESH_QUALIFICATION_HOLD / PHOENIX_INDEPENDENT`)  
**Proposed Next Disposition:** **`NEON_S02_A_F01_DISCOVERY_FROZEN / NEON_S02_B_ACCEPTED / RANKING_TARGET_EXCEEDED_CPU_ONLY / S02_D_RELATIONAL_DISCRIMINATION_TRIGGER_MET_PENDING_AUTHORIZATION / S02_C_HOLD`**  
**Custody Invariants:** Strictly opened `DEVELOPMENT` material only; `0` Phoenix modifications; `0` S00/S01/S02-A modifications; `0` model training or learned rankers; `0` fresh-source contact; stopped cleanly at `S02-B` closeout.

---

## PART I · `NEON-S02-A-F01` Channel-Scoped Discovery Composition Verification

**Protocol & Pre-Execution Commitment:** [NEON-S02-A-F01-PROTOCOL.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-A-F01-PROTOCOL.md) · [NEON-S02-A-F01-COMMITMENT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-A-F01-COMMITMENT-MANIFEST.json) (`SHA-256: dc979b401b76307360400443707a5fdf544edcd28218409051d3c6fd959207a9`)  
**Results & Frozen Discovery Manifest:** [s02a_f01_composition_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02a_f01_composition_results.json) · [NEON-S02-A-F01-FROZEN-DISCOVERY-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-A-F01-FROZEN-DISCOVERY-MANIFEST.json) (`SHA-256: 9cc21f541aa8b136895c49c30c85973c3700a0b6dcc387488c2e0d30d30ae16c`)

### 1.1 S02-A Reference Parity & Direct Paired Bootstrap 95% CI on Admission $\times$ Discovery Interaction
- **S02-A Reference Parity (`all_parity_checks_passed = true`):** Bit-exact reproduction of `Cell A = 81.5220%`, `S02-A CharNgram + HardId k10 = 91.5461%`, `CharNgram + MultiEnt k10 = 93.5465%`, and `CharNgram + MultiEnt k20 = 93.9907%`.
- **Direct Paired Bootstrap 95% CI on $\Delta_{\text{interaction}}(q) = D(q) - C(q) - B(q) + A(q)$ (`2,000` splitmix64 resamples):**

| S02-A Factorial Interaction (`CharNgram` $\times$ Admission) | Point Estimate | 95% Paired Bootstrap CI | Verdict |
| :--- | ---: | :--- | :--- |
| `HardIdentity_NoOrigCov` (`k_add = 10`) | **`+4.05 pp`** | `[+0.96 pp, +9.10 pp]` | Strictly positive (excludes 0) |
| `HardIdentity_NoOrigCov` (`k_add = 20`) | **`+4.50 pp`** | `[+1.18 pp, +9.82 pp]` | Strictly positive (excludes 0) |
| `MultiEntity_AnchorInspectable` (`k_add = 10`) | **`+4.20 pp`** | `[+1.10 pp, +9.17 pp]` | Strictly positive (excludes 0) |
| `MultiEntity_AnchorInspectable` (`k_add = 20`) | **`+4.64 pp`** | `[+1.27 pp, +9.91 pp]` | Strictly positive (excludes 0) |

### 1.2 Full `104`-Case Safety Audit Over the Entire Integrated Output Surface
Integrated route contract verified: **`L0`** (unchanged QPS V2.01) + **`A123`** (ALL `A1/A2/A3` routes retain frozen `StrictRevB + OrigCovMode::RewriteCredit`) + **`CharNgram_3_5_TFIDF`** (`StrictRevB` or `MultiEntity_AnchorInspectable`, **no `OrigCov`**, pre-deduplication route provenance preserved).

| Safety Suite (`n`) | Pos Admitted | Explicit-ID Negatives (`n`) | New Explicit-ID Violations (`Hard` / `Partial`) | Reintroduced `A2` Drift (`A123`) | Pre-Existing `L0` Neg Hits | `CharNgram` Plain-English Non-ID Surface Hits *(Inspection Pool)* |
| :--- | :--- | ---: | :--- | ---: | ---: | :--- |
| `revc_20case_compound_id_suite` (`20`) | `12/12` | `8` | **`0 / 0`** | **`0`** | `8` *(all 8 direct L0)* | `0` |
| `sealed_48case_it3_suite` (`48`) | `10/10` | `27` | **`0 / 0`** | **`0`** | `24` | `9` (`it3_cov_01..08`, `it3_sem_03` — zero identifiers) |
| `legacy_36case_it0_suite` (`36`) | `8/8` | `12` | **`0 / 0`** | **`0`** | `15` | `2` (`phx_dev_10`, `phx_dev_13` — wrong-sense homonyms) |
| **Total (`104` cases)** | **`30/30`** | **`47`** | **`0 / 0`** | **`0`** | `47` | `11` *(plain-English non-ID inspection hits, logged transparently)* |

- **Audit transparency:** On the sealed `150 × 40` corpus, unmodified `L0` itself contains `170` doc hits failing `StrictRevB` (`l0_docs_failing_strict_revb_audit = 170`). Retaining `OrigCovMode::RewriteCredit` on all `A123` routes eliminated `100%` of reintroduced `A2` shortening drift (`0/8` on `it3_cov_*`), while `CharNgram` (having no `OrigCov` by design) still surfaces plain-English non-identifier distractors (`9` on the 48-doc It3 suite, `2` homonyms on the 36-doc It0 suite) into the inspection pool with **`0` explicit identity violations**.

### 1.3 Integrated Channel-Scoped Discovery Configurations (`150 × 40` DEV Instrument)

| Config ID | Norm Oracle DCG@10 `[95% CI]` | Hard-Only Oracle@10 | $\Delta$ vs Cell A (`81.52%`) | $\Delta$ vs S02-A `93.99%` | Mean Pool (`Min/Med/Max`, `40q Tot`) | Partial Tier (`40q`) | Underfill Queries | New Rel (`Guard`/`Post`, `CharOverA123Rej`) | New Sem Dist (`R/C/M/S`) | Status |
| :--- | :--- | ---: | ---: | ---: | :--- | ---: | ---: | :--- | :--- | :--- |
| `F01_HardId_k10` | `90.93% [86.42, 94.55]` | `90.93%` | `+9.41 pp` | `-3.06 pp` | `14.47` (`3/15/28`, `579`) | `0` | `22` | `17` (`5/12`, `5`) | `1/0/0/4` | Diagnostic |
| `F01_HardId_k20` | `91.99% [87.82, 95.40]` | `91.99%` | `+10.47 pp` | `-2.00 pp` | `18.35` (`3/19/38`, `734`) | `0` | `25` | `23` (`6/17`, `6`) | `1/0/0/7` | Diagnostic |
| `F01_MultiEnt_k10` | `92.93% [90.02, 95.67]` | `90.93%` | `+11.41 pp` | `-1.06 pp` | `15.40` (`3/15/28`, `616`) | `37` | `21` | `31` (`18/13`, `18`) | `1/0/0/9` | Diagnostic |
| `F01_MultiEnt_k20` | `93.99% [91.40, 96.41]` | `91.99%` | `+12.47 pp` | **`0.00 pp`** | `19.27` (`3/20/38`, `771`) | `37` | `25` | `37` (`19/18`, `19`) | `1/0/0/12` | Diagnostic |
| `F01_HardId_B20` | `90.77% [86.25, 94.56]` | `90.77%` | `+9.25 pp` | `-3.22 pp` | `12.68` (`3/13/20`, `507`) | `0` | `30` | `17` (`5/12`, `5`) | `1/0/0/5` | Diagnostic |
| **`F01_MultiEnt_B20`** | **`92.77% [89.74, 95.63]`** | **`90.77%`** | **`+11.25 pp`** | **`-1.22 pp`** | **`13.58` (`3/13/20`, `543`)** | **`37`** | **`30`** | **`31` (`18/13`, `18`)** | **`1/0/0/10`** | **FROZEN PRIMARY** |

- **100% survival of experimental ceiling:** `F01_MultiEnt_k20` preserved **100.00%** of S02-A's `93.99%` experimental ceiling (`0.00 pp` loss) while cutting `1.50` docs/query and eliminating all `A2` shortening drift, because `CharNgram` independently recovered all `19/19` relevant docs rejected by `A123` (`OrigCov` or multi-entity `ProtId`).
- **Freeze Selection (`F01_MultiEnt_B20`):** Selected strictly by the preregistered rule (all safety gates passed, `>= 86.14%` exceeded at `92.77%`, two-tier `hard_identity_eligible` [`506`] + `partial_entity_inspectable` [`37`] preserved separately, smallest realized workload `543` total candidates / `13.58` mean docs per query within `2.0 pp` of `93.99%`, recovering `60.87%` of S01's `18.48 pp` headroom; authentic `80`: `73.44%`, controlled `70`: `95.51%`, micro $\eta = 14.49\%$).

---

## PART II · `NEON-S02-B` Fixed-Inventory Ranking & Cross-Channel Calibration

**Protocol & Pre-Execution Commitment:** [NEON-S02-B-PROTOCOL.md](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-B-PROTOCOL.md) · [NEON-S02-B-COMMITMENT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-B-COMMITMENT-MANIFEST.json) (`SHA-256: a55285599cab7cf7e53698758ee3521100fa147884357cfab3c40f645e6d5465`)  
**Frozen Inventory & Results:** [s02a_f01_frozen_discovery_inventory.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02a_f01_frozen_discovery_inventory.json) · [s02b_ranking_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02b_ranking_results.json) · [s02b_semantic_failure_ledger.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02b_semantic_failure_ledger.json)

### 2.1 Recomputed Preregistered Target & Fixed-Inventory Parity Receipt
- **Frozen-Pool Oracle (`Oracle_FixedPool`):** `92.7691%` (`raw mean DCG@10 = 8.4487`, denominator `raw mean G@10 = 9.1091`)
- **Historical Realized Reference (`B0_Orig_S01_Realized`):** `69.4233%` (`raw mean DCG@10 = 6.3811`)
- **Fixed-Pool Ranking Headroom ($H_R$):** `23.3458 pp` $\Rightarrow$ **Target (`1/3` of $H_R$):** **`>= +7.7819 pp` (`>= 77.2052%`)**
- **Fixed-Inventory Parity Receipt:** **`0` candidate-set mismatches across all `11` fixed-pool arms $\times$ `40` queries (`440/440` exact set equality)**.

### 2.2 Per-Arm Fixed-Inventory Ranking Results (`150 × 40` Exhaustive DEV Instrument)

| Arm | Norm DCG@10 `[95% CI]` | $\Delta$ vs `B0_Orig` `[95% CI]` | % $H_R$ Rec. | Raw DCG@10 | `G>=2` / `G1` nDCG@10 | Hit@1/5/10 | W/T/L vs `B0` | Irr. Sem. Dist. Top-10 (`R/C/M/S`) | Partial Top-10 (`Rel/Irr`) | Rank Lat (`µs`) |
| :--- | :--- | :--- | ---: | ---: | :--- | :--- | :--- | :--- | :--- | ---: |
| `B0_Orig_S01_Realized` *(S01 pool)* | `69.42% [60.59, 77.66]` | `0.00 pp` | `0.0%` | `6.3811` | `72.17% / 20.23%` | `.72/.95/.95` | `0/40/0` | `24` (`5/5/2/12`) | `0` (`0/0`) | `0.0` |
| `B0_FixedPool_S01_Tail` | `72.65% [65.35, 79.67]` | `+3.23 pp [+0.85, +6.32]` | `13.8%` | `6.6454` | `75.20% / 25.59%` | `.72/.97/1.00` | `8/32/0` | `29` (`5/5/2/17`) | `17` (`2/15`) | `3.8` |
| `B1_CharNgram` | `75.68% [69.38, 81.87]` | `+6.26 pp [-0.75, +14.24]` | `26.8%` | `6.8804` | `78.49% / 26.52%` | `.75/.97/1.00` | `17/14/9` | `32` (`6/5/2/19`) | `27` (`9/18`) | `5.7` |
| `B2_BM25F_FullPool` | `74.67% [67.22, 81.96]` | `+5.24 pp [+0.42, +11.75]` | `22.4%` | `6.7764` | `76.54% / 27.97%` | `.72/.95/1.00` | `14/23/3` | `27` (`5/5/1/16`) | `18` (`6/12`) | `5.8` |
| `B2b_BM25F_DefaultFloor` | `73.02% [66.00, 80.02]` | `+3.60 pp [-0.03, +7.50]` | `15.4%` | `6.6808` | `75.47% / 25.94%` | `.72/.97/1.00` | `12/26/2` | `28` (`5/5/1/17`) | `16` (`4/12`) | `5.7` |
| **`B3_RRF_3Way`** *(Best Norm@10)* | **`78.36% [71.63, 84.96]`** | **`+8.93 pp [+2.63, +16.75]`** | **`38.3%`** | `6.9843` | **`80.52%` / `25.97%`** | **`.85/.97/1.00`** | **`21/13/6`** | **`29` (`5/5/2/17`)** | `18` (`4/14`) | **`17.7`** |
| `B3b_RRF_E_Char` | `74.15% [67.44, 80.74]` | `+4.73 pp [-0.19, +11.35]` | `20.3%` | `6.7590` | `76.59% / 25.39%` | `.78/.97/1.00` | `17/18/5` | `29` (`5/5/2/17`) | `17` (`4/13`) | `10.3` |
| **`B4_MinMax_Equal`** | **`77.58% [71.09, 83.75]`** | **`+8.16 pp [+2.78, +15.21]`** | **`34.9%`** | `7.0250` | `79.98% / 28.06%` | `.80/.97/1.00` | `17/17/6` | `32` (`6/5/2/19`) | `27` (`10/17`) | `15.6` |
| **`B4b_ZScore_Equal`** | **`77.41% [70.87, 83.71]`** | **`+7.98 pp [+2.54, +15.12]`** | **`34.2%`** | `7.0185` | `79.92% / 27.66%` | `.80/.97/1.00` | `17/17/6` | `32` (`6/5/2/19`) | `27` (`10/17`) | `17.3` |
| **`B5_DetLexStruct`** *(Best Raw@10)* | **`77.96% [71.48, 84.35]`** | **`+8.54 pp [+3.35, +15.59]`** | **`36.6%`** | **`7.0778`** | `79.88% / 31.47%` | `.80/.97/1.00` | **`20/17/3`** | **`28` (`6/5/1/16`)** | `18` (`6/12`) | `337.0` |
| `B6_Random_100TrialMean` | `39.96% [35.90, 44.59]` | `-29.46 pp` | `-126.2%` | `—` | `—` | `—` | `—` | `—` | `—` | `—` |
| `B6_Random_SingleSeed` | `44.26% [38.03, 51.03]` | `-25.17 pp [-35.89, -14.04]` | `-107.8%` | `4.0752` | `44.49% / 20.19%` | `.23/.70/.97` | `8/1/31` | `25` (`4/4/1/16`) | `28` (`11/17`) | `9.5` |
| `Oracle_FixedPool` | `92.77% [89.74, 95.63]` | `+23.35 pp [+15.82, +32.34]` | `100.0%` | `8.4487` | `95.74% / 39.27%` | `1.00/1.00/1.00` | `30/10/0` | `19` (`1/3/0/15`) | `26` (`12/14`) | `0.0` |

**Key Ranking Findings:**
- **Zero new hard-identity violations in top-10 (`0` across every arm).**
- **Single channels are insufficient:** Neither `B1_CharNgram` (`75.68%`, CI crosses 0, `9` losses) nor `B2_BM25F_FullPool` (`74.67%`) reaches the `77.21%` target alone — **cross-channel fusion/calibration is genuinely required**.
- **`B3_RRF_3Way` vs `B5_DetLexStruct` trade-off:**
  - `B3_RRF_3Way` leads on **primary normalized realized DCG@10 (`78.36%`, `+8.93 pp`, `38.3%` of $H_R$)**, **high-relevance `G>=2` (`80.52%`)**, **`Hit@1` (`0.85`)**, **`high_overlap_distractor` (`78.33%` vs `61.31%`)**, **`identifier_cross_notation` (`82.37%` vs `75.47%`)**, and achieves **ZERO ranking-induced semantic regression across EVERY family relative to `B0_FixedPool`** (`role=5`, `contr_irr=5`, `modality=2`, `scope=17`), at `17.7 µs` ranking latency (`0.514 ms` end-to-end).
  - `B5_DetLexStruct` leads on **raw DCG@10 (`7.0778`)**, **authentic `80` contribution (`38.39%` vs `B3` `34.82%`)**, **fewest pairwise losses (`20W/17T/3L`)**, **`low_zero_lexical_overlap` (`78.74%`)**, **`polarity_modality` (`92.80%`)**, **`reversed_relational_role` (`86.28%`)**, and **lower aggregate semantic distractors (`28` vs `29`)**, though it introduces a `+1` family-level `role_reversal` intrusion (`5 -> 6`, reported explicitly rather than concealed).
- **Operation-aware contradiction accounting:** Across all executable arms, `4` `contradiction`-tagged docs in top-10 are **relevant (`grade > 0`)** for refutation/failure-identification operations, while `5` are **irrelevant (`grade == 0`)** — confirming `contradiction` cannot be penalized unconditionally.
- **Complementary evidence (`Q37–Q40`):** Unchanged at `3/4` joint full sufficiency (`0.875` mean component coverage) across all deterministic arms (`S02-C` remains HOLD).

### 2.3 Stratum & Authentic-vs-Controlled Breakdown (`Norm Realized DCG@10 %`)

| Stratum / Subset | `B0_Orig` | `B0_FixedPool` | `B1_Char` | `B2_BM25F` | `B3_RRF_3Way` | `B5_DetLex` | `Oracle_FixedPool` |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `low_zero_lexical_overlap` (8) | `53.92%` | `66.34%` | `73.90%` | `67.20%` | `73.95%` | **`78.74%`** | `95.87%` |
| `high_overlap_distractor` (6) | `61.31%` | `61.31%` | `62.96%` | `62.68%` | **`78.33%`** | `64.57%` | `88.36%` |
| `reversed_relational_role` (6) | `82.26%` | `83.46%` | `79.12%` | `85.60%` | `83.17%` | **`86.28%`** | `95.59%` |
| `polarity_modality` (6) | `81.98%` | `82.66%` | `92.40%` | `90.14%` | `85.03%` | **`92.80%`** | `96.30%` |
| `identifier_cross_notation` (6) | `75.47%` | `75.73%` | `78.48%` | `75.46%` | **`82.37%`** | `76.08%` | `97.42%` |
| `ordinary_lexical` (4) | `56.67%` | `60.91%` | `65.95%` | `62.53%` | `64.32%` | `64.84%` | `81.66%` |
| `complementary_evidence` (4) | `78.19%` | `78.19%` | `73.67%` | **`78.91%`** | `78.01%` | `77.70%` | `87.78%` |
| **Authentic `80` top-10 contrib.** | `31.76%` | `37.56%` | `33.78%` | `37.27%` | `34.82%` | **`38.39%`** | `59.00%` |
| **Controlled `70` top-10 contrib.** | `70.45%` | `72.98%` | `78.27%` | `74.64%` | `78.72%` | **`78.91%`** | `86.65%` |

---

## 3. Residual Semantic Failure Ledger & Conditional `S02-D` Trigger Assessment

Full ledger: [s02b_semantic_failure_ledger.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02b_semantic_failure_ledger.json).  
Even after `B3_RRF_3Way` reaches `78.36%`, **`14.41 pp` of fixed-pool ranking headroom remains** (`92.77% - 78.36%`). Auditing every query where BOTH a relevant doc (`grade > 0`) and an irrelevant semantic distractor (`grade == 0`) are simultaneously visible in the frozen pool isolated **`11` queries with `22` visible semantic inversions in top-10**:

| Residual Failure Axis | Visible Inversions (`/ 22`) | Exemplar Queries & Exact Visible Inversions (`B3_RRF_3Way`) |
| :--- | ---: | :--- |
| **`predicate_direction`** | **`8`** | `Q16` (`46.41 pp` gap): `DOC-114` (`role_reversal`) at **#1** beats Grade-3 `DOC-113` (#2); `Q17/DOC-116` (#2), `Q18/DOC-118` (#2), `Q20/DOC-122` (#2) |
| **`temporal_or_operational_scope`** | **`5`** | `Q27` (`50.00 pp` gap): `DOC-133` (#1) & `DOC-035` (#2) (`scope_difference`) beat Grade-3 `DOC-135` (#3); `Q10/DOC-028` (#2 beats G3 `DOC-140` #3); `Q11/DOC-144` (#3 beats G3 `DOC-099` #4); `Q32/DOC-032` (#2 beats G2 `DOC-020` #3) |
| **`missing_decision_surface_information`** | **`4`** | `Q13` (`32.89 pp` gap): 4 high-overlap unrelated workspace excerpts (`DOC-027,023,057,050`) outrank visible G2 `DOC-102` (#10), `DOC-025` (#12), `DOC-018` (#13) |
| **`negation_scope`** | **`3`** | `Q24` (`21.68 pp` gap): 3 irrelevant `contradiction` docs (`DOC-131` #3, `DOC-070` #5, `DOC-066` #6) beat Grade-3 `DOC-067` (#7) |
| **`modality`** | **`2`** | `Q05` (`35.31 pp` gap): `DOC-088` (`modality_difference`) at **#1** beats Grade-3 `DOC-087` (#5); `DOC-134` (#6) beats G2 `DOC-009` (#15) |
| **`entity_or_identifier_binding`** | `0` | Resolved cleanly by `S02-A-F01` hard-identity protection + `B3_RRF_3Way` |

**Conditional `S02-D` Trigger Assessment:** **MET.** Ordinary deterministic ranking (`B3_RRF_3Way` / `B5_DetLexStruct`) recovered `36.6%–38.3%` of fixed-pool headroom at sub-millisecond CPU cost, and the remaining `14.41 pp` fixed-pool gap is concentrated directly in **visible pairwise semantic inversions** (`predicate_direction`, `temporal_or_operational_scope`, `negation_scope`, `modality`) that bag-of-words and character n-grams cannot observe by construction.

---

## 4. Resource Frontier & Updated Headroom Decomposition

### 4.1 CPU-Only End-to-End Resource Frontier (Fixed Windows RSS Verified)
- **Discovery (`F01_MultiEnt_B20`):** QPS `L0` median **`0.011 ms`** (`p99 = 0.054 ms`) + `CharNgram_3_5_TFIDF` median **`0.486 ms`** (`p99 = 2.796 ms`, sparse index `1.42 MB`, `33,921` n-grams); `F01` process peak RSS = **`111.750 MiB`** (`before 30.262 MiB`, `after 46.281 MiB`), **`0.0 MiB` GPU VRAM**.
- **Ranking (`S02-B`):**
  - `B3_RRF_3Way`: **`17.7 µs`** median ranking latency $\Rightarrow$ **`0.514 ms`** end-to-end discovery + ranking (`S02-B` process peak RSS = **`25.699 MiB`**, `0.0 MiB` GPU VRAM).
  - `B5_DetLexStruct`: **`337.0 µs`** median ranking latency $\Rightarrow$ **`0.833 ms`** end-to-end discovery + ranking (`0.0 MiB` GPU VRAM).
- *(Previous S02-A uncaptured host RSS entries remain preserved untouched as `0.0` / uncaptured — zero retrospective estimation.)*

### 4.2 Complete Capability Budget Progression (`150 × 40` Exhaustive DEV, `@10`)

| Stage / System | Realized Norm DCG@10 | Remaining Ranking / Semantic Headroom | Remaining Discovery Headroom ($H_D$) | Total Cost |
| :--- | ---: | ---: | ---: | :--- |
| `NEON-S01` (`E`) | `69.42%` | `12.10 pp` (to `81.52%`) | `18.48 pp` | CPU lexical only |
| `NEON-S02-A-F01` (`F01_MultiEnt_B20` frozen pool) | `69.42%` *(unreranked)* | `23.35 pp` (to `92.77%`) | **`7.23 pp`** | `~0.50 ms` CPU, `0 MiB` VRAM |
| **`NEON-S02-B` (`F01_MultiEnt_B20` + `B3_RRF_3Way`)** | **`78.36%`** (`+8.93 pp`) | **`14.41 pp`** (to `92.77%`) | **`7.23 pp`** | **`0.514 ms` CPU, `0 MiB` VRAM** |

---

## 5. Recommended Next Branch (STOPPED at `S02-B` Closeout — Pending Owner Authorization)

1. **FREEZE `B3_RRF_3Way` (`78.36%`, `0.514 ms` end-to-end, `0` semantic regressions vs `B0_FixedPool`) alongside `B5_DetLexStruct` (`77.96%`, `20W/17T/3L`, `38.39%` authentic `80`) as the strong deterministic non-neural ranking baselines** over frozen discovery inventory `F01_MultiEnt_B20`.
2. **Recommend authorizing `NEON-S02-D` (Selective Relational Semantic Discrimination over the Frozen `13.58`-Doc Pool):**
   - Test whether a **query-document relational observer** (reconsidering frozen `UltraBERT-150M` and `LFM3-1.7B-Base` strictly as pairwise/cross-interaction semantic observers, NOT bi-encoder recall channels — preserving all S02-A negative data untouched!) can selectively resolve the `11`-query / `22`-inversion semantic wall (`predicate_direction`, `negation_scope`, `modality`, `temporal_or_operational_scope`) **above the strong `78.36%` `B3_RRF_3Way` CPU baseline** while preserving `0` explicit identity regressions and `contradiction` operation-awareness.
3. Keep `S02-C` (complementary evidence assembly), neural weight training, fresh qualification, and Phoenix integration on **HOLD**.
