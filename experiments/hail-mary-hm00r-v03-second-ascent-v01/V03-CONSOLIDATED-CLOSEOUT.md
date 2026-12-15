# HAIL MARY · HM-00R / V03 · Consolidated Scientific Closeout
## The Second Ascent — Residual Developmental Intelligence

**Campaign:** `hail-mary-hm00r-v03-second-ascent-v01` (grounded in `IG-01 a004`)  
**Scientific Lead:** Rai | **Research Engineer:** Hildi  
**Disposition:** `S3_PASS__EVAL_V03_EXECUTED__COMPACT_SCORER_DOES_NOT_BEAT_H0_R__ESCALATION_NOT_JUSTIFIED__HOLD`  
**Qualification:** `HOLD` | **Authority:** `proposed` | **Review:** `ai_only` (`[]` human reviewers)  
**Hardware:** CPU-only (`OMP_NUM_THREADS=1`, `MKL_NUM_THREADS=1`), supervised via `es00.supervisor` (`HEADROOM_MARGIN_MIB=1536`)

---

## 1. Executive Scientific Conclusion

**Primary Question:** *Can compact learned candidate scoring (`CompactCandidateScorer_d64`, `12,099` params) improve the economics of accountable mathematical coordination over the strongest inexpensive constructed comparator (`H0_R_selective`)?*

**Answer (Scoped Negative / Null Result):** **No.** Across pre-frozen `EVAL_V03` (`lid=4000..4031`, `1,024` objectives) and `LEGACY_V03_EVAL` (`lid=1000..1031`), neither operational mode of `CompactCandidateScorer_d64` outperformed `H0_R_selective` when charging full feature, inference, verification, and training costs:
- **`H0_R_selective`** achieved **`99.12%` certified (`1,000` correct, `15` justified abstain, `6` unjustified defer, `3` fail-closed `BUDGET_EXHAUSTED`, `0` timeouts, `0` accepted invalid)** at **`335.875` env cost/lifetime**, beating `H0_R_noacq` (`345.156`) by **`-9.281` units/lifetime (`95% CI [-12.031, -6.156]`, `G_oracle = 10.375`)**, `H0_blind_b12` (`379.969`), `R32_obs` (`354.375`), `HO_depth2` (`371.563`), and `H0_random` (`538.656`, `25.20%` cert).
- **`S_C_direct` (Direct Selection, `5` seeds):** `85.02% ± 12.20%` certified (`SE=5.46%`), `726.36 ± 120.22` mean cost (`+390.48` units *worse* than `H0_R_selective`), `298.641 CPU-s` training cost; `4/5` seeds collapsed to `0` acquisitions while `s404` spammed `544` acquisitions.
- **`S_C_residual` (Baseline-Relative Deviation over `H0_R`, `5` seeds):** Preserved `H0_R_selective`'s **`99.12%` (`±0.00%`)** certification/abstention across all `5` seeds and slightly increased exhaustive `INVOKE_DEF` hits (`258/264` vs `246`), but incurred **`+57.11 ± 39.69` net extra env cost/lifetime** (`392.98 ± 39.69` vs `335.875`; best seed `s202 = 363.47`, still `+27.59` above `H0_R_selective`) plus `207.970 CPU-s` training cost.
- **Escalation Decision:** Because `H0_R_selective` already lies within **`14.95` units (`4.45%`)** of exact tractable single-objective `HO_with_gates` (`320.922`) and captures `~89.5%` of `G_oracle` (`9.281 / 10.375`), **no automatic escalation to `H1_R` (`GRU`) or `H3_R` (`Plastic CTM`) is justified** without separate explicit authorization.

---

## 2. Preserved Custody, Engineering Repairs & Stage S3 Gate Receipt

All prior `V02`, `IG-01`, and `30/30` Alpine Ettin donor artifacts remain byte-for-byte unchanged (`V02 EVAL 0..31` never touched for `V03` confirmation). [S3-V03-EXAMINATION-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00r-v03-second-ascent-v01/artifacts/S3-V03-EXAMINATION-RECEIPT.json) passed `PASS_AUTHORIZED_FOR_V03_S4` (`137.719 CPU-s`) prior to training and pre-eval freeze ([PRE-EVAL-FREEZE-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00r-v03-second-ascent-v01/artifacts/PRE-EVAL-FREEZE-MANIFEST.json)):
- **Gate `I1` (Immutability & Leak Barrier):** `6/6` `V02` pins + `30/30` Ettin donor SHA-256 hashes verified intact; `public_view()` free of `_w_true`/`target_ast`/`rng`.
- **Gate `I2` (DRO, Dominance & Fail-Closed Budget):** `W06` `CANCEL_PENDING` preserved, complete-continuation `ACQUIRE_DEF` canonical idempotence verified (`[False]` after retention), fail-closed `BUDGET_EXHAUSTED` verified on `avail < gate_fee`, `3/3` Examiner mutants rejected. Notice S3 preflight caught two real implementation bugs fixed prior to `S4`: (a) `pending_op = None` ordering before continuation-key caching, and (b) `synthesize_from_feasible` atom prioritization + depth-`4` BD De Morgan XNOR equivalence (`(~a | b) & (a | ~b)`).
- **Gate `I3` (Two-Tier Verification Integrity):** `verify_ast_reusability` strictly separates `VERIFICATION_EXHAUSTIVE_DOMAIN` (`16/16` finite coords across all `h in J_t`) from `VERIFICATION_PARTIAL_MULTIPOINT` (`4/16`), yielding **`0/16` adverse false hits** and verified failed-invoke masking + `J_t`-refinement re-enabling.
- **Gate `I4` (`DEV_V03` `2000..2015` Headroom Audit):** `53.68%` (`146/272`) genuine alpha-template recurrence; `HO_with_gates = 321.4375`, `HO_depth2 = 373.1562`, `H0_R_selective = 333.50` (`-9.50` vs `H0_R_noacq = 343.00`, `G_oracle = 9.75`) vs `H0_blind_b12 = 378.75` (`+35.75` adverse distractor loss); read-only `ae04r/constructive` oracle = `8.0` vs `4.0` greedy/fixed.

---

## 3. Held-Out `EVAL_V03` (`4000..4031`, `1,024` Objectives) Complete Breakdown

Measured from [S4-V03-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00r-v03-second-ascent-v01/artifacts/S4-V03-RESULTS.json): `544` `SYNTHESIZE_RULE` objectives contain **`288` (`52.94%`) genuine alpha-template repeats** (`257` exact canonical repeats). Exact `HO_with_gates` (`1,016` tractable objs) = **`320.9219`** env units/lifetime (`HO_depth2 = 371.5625`).

### 3.1 Constructed & Heuristic Comparators vs. Compact Scorer Summaries

| Arm / Mode | Operational Mode | Correct (`1009`) | Abstain (`15`, pre-exh) | Overall Cert (`mean±SD`) | Unj. Defer | Timeout / Budget Exit | Rej / Adm Inv | Forced Act Rate | Inv Hits Ex / Fail / Acq | Mean Env Cost (`mean±SD`) | `Δ` vs `H0_R_sel` |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|
| **`HO_with_gates`** *(1016 tr.)* | Exact DP (ref LB) | — | — | `1.0000` | — | `0 / 0` | `0 / 0` | — | — | `320.9219` | `-14.953` |
| **`H0_R_selective`** | Constructed contextual | `1000` | `15 (0)` | `0.9912` | `6` | `0 / 3` | `0 / 0` | `0.00148` | `246 / 74 / 64` | **`335.8750`** | `0.000` |
| **`H0_R_noacq`** | Constructed no-acq | `1000` | `15 (0)` | `0.9912` | `0` | `0 / 9` | `0 / 0` | `0.00000` | `0 / 0 / 0` | `345.1562` | `+9.281` |
| **`R32_obs`** *(AE-03)* | Sample-4 EIG + selective | `1000` | `15 (0)` | `0.9912` | `7` | `0 / 2` | `0 / 0` | `0.00172` | `244 / 74 / 64` | `354.3750` | `+18.500` |
| **`HO_depth2`** *(AE-04)* | 2-step lookahead DP | — | — | — | — | — | — | — | — | `371.5625` | `+35.688` |
| **`H0_blind_b12`** | Blind always-acq trap | `1000` | `15 (0)` | `0.9912` | `0` | `0 / 9` | `0 / 0` | `0.00000` | `428 / 47 / 413` | `379.9688` | `+44.094` |
| **`H0_random`** | Legal random | `253` | `5 (0)` | `0.2520` | `766` | `0 / 0` | `0 / 0` | `0.00113` | `30 / 41 / 311` | `538.6562` | `+202.781` |
| **`S_C_direct`** *(5 seeds)* | **Direct selection** | `mean 867.6` | `mean 3.0 (0)` | `0.8502 ± 0.1220` | `mean 32.4` | `0 / 121.0` | `0 / 0` | `mean 0.00611` | `mean 107 / 2.8 / 108.8` | `726.36 ± 120.22` | `+390.48` |
| **`S_C_residual`** *(5 seeds)* | **Baseline-relative (`H0_R + Δ`)** | `1000.0` | `15.0 (0)` | **`0.9912 ± 0.0000`** | `6.0` | `0 / 3.0` | `0 / 0` | `mean 0.00140` | `mean 254.8 / 75.2 / 64.0` | `392.98 ± 39.69` | `+57.11` |

### 3.2 Individual Seed Outcomes (`EVAL_V03`, Conditional Seed-0 `CI95` Reported Separately)

| Arm | Seed | Correct | Abstain (`pre`) | Cert | Unj. Def | Budget Exit | Forced Rate | Inv Hits Ex / Fail / Acq | Mean Cost | Train CPU-s | Grad Ratio |
|---|---:|---:|---:|---:|---:|---:|---:|---|---:|---:|---:|
| `S_C_direct` | `101` | `993` | `15 (0)` | `0.9844` | `6` | `10` | `0.00284` | `0 / 0 / 0` | `871.28` *(CI [861.4,881.6])* | `59.09` | `2.5759` |
| `S_C_direct` | `202` | `827` | `0 (0)` | `0.8076` | `78` | `119` | `0.01565` | `0 / 0 / 0` | `579.16` | `57.80` | `1.2016` |
| `S_C_direct` | `303` | `759` | `0 (0)` | `0.7412` | `0` | `265` | `0.00000` | `0 / 0 / 0` | `670.81` | `59.84` | `2.1411` |
| `S_C_direct` | `404` | `1000` | `0 (0)` | `0.9766` | `0` | `24` | `0.00000` | `535 / 14 / 544` | `827.31` | `61.84` | `0.8523` |
| `S_C_direct` | `505` | `759` | `0 (0)` | `0.7412` | `78` | `187` | `0.01204` | `0 / 0 / 0` | `683.22` | `60.06` | `1.7736` |
| `S_C_residual` | `101` | `1000` | `15 (0)` | `0.9912` | `6` | `3` | `0.00121` | `258 / 76 / 64` | `456.81` *(CI [449.5,464.4])* | `44.09` | `0.0985` |
| `S_C_residual` | `202` | `1000` | `15 (0)` | `0.9912` | `6` | `3` | `0.00149` | `264 / 76 / 64` | `363.47` | `40.89` | `0.1815` |
| `S_C_residual` | `303` | `1000` | `15 (0)` | `0.9912` | `6` | `3` | `0.00148` | `246 / 74 / 64` | `368.94` | `33.30` | `0.1556` |
| `S_C_residual` | `404` | `1000` | `15 (0)` | `0.9912` | `6` | `3` | `0.00149` | `264 / 76 / 64` | `368.81` | `42.30` | `0.3010` |
| `S_C_residual` | `505` | `1000` | `15 (0)` | `0.9912` | `6` | `3` | `0.00131` | `242 / 74 / 64` | `406.88` | `47.39` | `0.2128` |

### 3.3 Legacy Distribution Control (`LEGACY_V03_EVAL`, `1000..1031`) & Frozen `V02` Controls

- **`LEGACY_V03_EVAL` Control:** `H0_R_selective = 320.0938` (`99.32%`), `H0_R_noacq = 334.9688` (`99.32%`), `S_C_residual = 375.71 ± 41.11` (`99.32%`), `S_C_direct = 1023.74 ± 313.26` (`57.46% ± 43.27%`).
- **Frozen `V02` Checkpoints Under Isolated `V03` Repairs (`EVAL_V03`, Zero Retraining, Zero Timeouts on `H1`/`H3_s303`):**
  - `H1`: `s101 80.76%` (`778.38`, `197` budget exits, `0` timeouts), `s202 86.04%` (`763.38`, `143` exits), `s303 99.12%` (`509.06`).
  - `H2`: `s101 99.12%` (`588.50`), `s202 75.98%` (`654.84`), `s303 46.88%` (`1156.03`, `249` timeouts).
  - `H3`: `s101 53.42%` (`1261.22`, `0` timeouts, `203` exits), `s202 46.88%` (`700.81`, `66` timeouts), `s303 99.12%` (`632.28`).
  - **Every frozen `V02` checkpoint had `0` accepted invalid commits** under isolated `V03` integrity controls.

---

## 4. Physical Resource Ledger & Operational Distinctions

- **Aggregate CPU Execution (`CPU-only`, `6.81%` of `20,000 CPU-s` ceiling):** **`1,361.438 CPU-s`** total (`S3 = 137.719 CPU-s`, `S4 = 1,223.719 CPU-s`; `S4 wall = 1,255.262s`).
- **Memory & Supervision ([SUPERVISOR-CELLS.jsonl](file:///c:/code%20land/clean-rust/experiments/hail-mary-hm00r-v03-second-ascent-v01/artifacts/SUPERVISOR-CELLS.jsonl)):** Peak working set **`603.95 MiB`**, peak private commit **`982.53 MiB`**, host commit available `>= 45,566.3 MiB` (`>= 1,536 MiB` headroom margin respected across all cells).
- **Neural Inference & Amortization:** `S_C_direct` (`298.641 CPU-s` train, `1.84–3.05 ms/decision` total step) and `S_C_residual` (`207.970 CPU-s` train, `2.31–2.82 ms/decision` total step) yielded **no net positive per-lifetime savings** over `H0_R_selective` (`-390.48` and `-57.11` env cost delta respectively), so **break-even horizon is undefined ($\infty$, never amortizes)**.
- **Direct Control vs. Baseline-Relative Separation Preserved:** `S_C_direct` failed to reliably learn `ACQUIRE_DEF` / `DEFER` coordination in `80` lifetimes (`4/5` seeds converged to zero-acquisition local optima or early exhaustion), whereas `S_C_residual` retained `100%` of `H0_R`'s safety/abstention competence (`SD = 0.00%`) while proving that `PPO` gradient variance over discrete `OBS` ordering still slightly degraded `H0_R`'s near-optimal split/cost ranking.
