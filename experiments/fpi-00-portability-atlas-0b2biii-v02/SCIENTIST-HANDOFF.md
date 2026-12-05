# Scientist Handoff · FPI-00 Camp III (`FPI-00-0B2BIII-GAUGE-V02`)

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`  
**Science Lead:** Scientist 1 | **Operator:** Antigravity  
**Disposition JSON:** [`CAMP-III-PORTABILITY-DISPOSITION.json`](file:///c:/code%20land/clean-rust/experiments/fpi-00-portability-atlas-0b2biii-v02/CAMP-III-PORTABILITY-DISPOSITION.json)  
**Primary Dispositions (Section 32):** **`Decision B + Decision C + Decision E + Decision F`** supported; **`Decision A`** (Orthogonal operator transport) & **`Decision D`** (Raw compatibility) **REFUTED**.  
**Qualification:** `HOLD` | **New Neural Fits:** `0` | **`DEV_CONFIRM` Sealed:** `54 / 54` | **Billed CPU:** `50.6407 s / 1,800.0 s` (`compliant: true`) | **Gate 15 Verifier:** `PASS` (`10 / 10` failure injections detected)

---

## Direct Answers to the Twelve Section 33 Questions

### 1. What did the donor successfully acquire?
- Native frozen `K_M11_u300` P-only execution (`G14`) solves **`0.623264`** (`K_216`) / **`0.606742`** (`G_Novel_89`) on `20261204` (`CLL 0.7276 / 0.7616`) and **`0.557581`** / **`0.542837`** on `20261205` (`CLL 0.8106 / 0.8348`), with full `81`-input affine generalization (`seen-8 = 0.6011 / 0.5534` vs `unseen-73 = 0.6135 / 0.5336` on `G_Novel_89`) and `96/216` (`04 K`), `38/89` (`04 Gn`), `72/216` (`05 K`), `27/89` (`05 Gn`) exact-episode fluency.

### 2. What was actually transferred?
- **`G09_Reader_Bridge` & `G10_Hybrid_Bridge` (`R-P` 1,024 B):** Transfers the donor's exact `10`-dim contrast vector $v = A_D p_D + c_D - c_R$ into the recipient's minimum-norm preimage $p_0 = A_R^+ v$ (`G09`), plus (`G10` only) `90.65%–93.05%` of the gauge-aligned `246`-dim nullspace projection $N_R p_{\text{gauge}}$ inside `||P||_F <= 4.0`. Gate 06/011 proves this is genuine rule-specific acquired functionality (`PK_Incompat` margin `+0.2859 / +0.2108`) rather than static bias offset (`empty_donor_compiled_norm = 0.0914 / 0.0872`, `0.0000` incompat margin).
- **`G13_Portable_Soft` (`60 B` + `36 B`):** Transfers normalized `5x3` `omega_u` probability beliefs directly without recipient matrix installation (`0.6110 / 0.5492` on `Pop_C_Gn`).

### 3. Which recipient interfaces were compatible?
- Both frozen contrast matrices $A_s = D W_{s,P} \in \mathbb{R}^{10\times 256}$ have **exact full row rank `10`** ($\kappa(A_{04}) = 3.6037$, $\kappa(A_{05}) = 3.5883$), yielding **100% linear reachability** (`max reach residual <= 1.27e-14`) in both directions! However, **their `256`-dim maps do NOT agree under any calibrated operator map (`G02..G08`)**, leaving `124%–1583%` reader-matrix Frobenius discrepancy.

### 4. Which transport mechanisms preserved immediate execution?
- **Exact Passing Arms (`Screen S1 + S2 + S3`):**
  - **`G09_Reader_Bridge` (`P2`):** On `04->05 Pop_C_Gn (89)`, `100%` coverage, `0.606742` acc (`0.0000` drop vs donor, `0.0000` TV, `0.9868` cond exact); on `05->04`, `97.7528%` (`87/89`) coverage, `0.528792` intent acc (`0.532328` accepted-only vs `0.542837` donor, `0.007986` TV).
  - **`G10_Hybrid_Bridge` (`P2`):** Identical execution probabilities to `G09` (`max prob diff <= 2.98e-7`).
  - **`G13_Portable_Soft` (`P2`):** `100%` coverage, `0.610955 / 0.549157` (`Pop_C_Gn`).
- **All Operator-Alignment Arms Failed `Screen S2`:** `G05 OrthGauge` (`0.4150 / 0.4150`), `G06 MatrixALS` (`0.4312 / 0.4045`), `G08 VecRidge` (`0.4213 / 0.4326`), `G02 SignedPerm` (`0.3230 / 0.3968`), `G01 Raw` (`0.3209 / 0.3272`).

### 5. Which mechanisms preserved mathematical operator action?
- **None passed `Screen S4 (<= 0.10 rel RMS error)` (No Class P3):**
  - On paired support traces (`1_Align_Fit`, `2_Align_Check`, `3_Dev_Support`), even best `O(16)` Procrustes (`G05`) leaves `0.4808–0.5157` rel RMS action error (`G06` `0.4969–0.5228`, `G08` `0.6283–0.6911`, `G01` `0.8719–0.9608`, `G09` `1.0363–1.0662`).
  - Only `G05` preserves exact invertible roundtrip state cycles (`state_cycle = 0.0`) and algebraic probes where $z_R = G_{\text{in}} z_D$ holds tautologically.

### 6. Which information was necessarily discarded?
- **`G09_Reader_Bridge` discards 100% of the `246`-dimensional reader nullspace $\ker(A_R)$** — which contains **`62.63%` (`20261204`) to `69.82%` (`20261205`) of $P$'s squared Frobenius energy** (`mean ||P_null|| = 2.421 / 2.519` vs `||P_vis|| = 1.819 / 1.591`), confirmed by exact roundtrip loss (`state_cycle = 2.42134 / 2.53743`) even though `P_vis` reproduces native execution to `<= 2.98e-7` and singular truncation rank `2–4` captures `> 98.5%` of native accuracy/predictions.

### 7. Which observed directions remained unidentified?
- Across seeds (`ALIGN_FIT` `5,032` paired steps), **sample-by-sample Gram matrices diverge by `71.38%` (`Z`) and `69.88%` (`E_post`)** (`Z` CKA `0.5201`, `E_post` CKA `0.7960`). Furthermore, `E_post` is sharply anisotropic (`eff_rank = 3.82 / 3.75`, $\kappa = 65,661 / 20,399$), leaving ~`12` weakly excited output directions whose nonorthogonal alignment explodes (`G07 cond_out = 3.47M / 6.42M > 100`), while `G08 Ridge` captures only `~26–27` of `256` matrix directions.

### 8. Which states were unreachable or norm-infeasible?
- **Linear Reachability:** `0` unreachable states (`max ||(I - A_R A_R^+) v|| <= 1.27e-14`).
- **Norm Infeasibility (`||p_0||_2 > P_max = 4.0`):** `0/89` (`100%` cov) on `04->05 Pop_C_Gn`; **`2/89` (`97.75%` cov, rejected `4.389233`, `4.061357`)** on `05->04 Pop_C_Gn`; `7/216` (`96.76%` cov) on `04->05 Pop_C_K`; `1/216` (`99.54%` cov) on `05->04 Pop_C_K`; `2%–5.6%` (`94.4%–98.1%` cov) across `Pop B`; `0%` admitted on `G07` (`cond > 100`).

### 9. What did transportation cost?
- **Camp Execution:** `50.6407` cumulative CPU-s across Phases `00–15` + failed `task-4305` + Gate 15 Verifier (`2.81%` of `1,800.0 s` ceiling), max incremental RSS `158.66 MiB`, min available RAM `6,630.31 MiB`.
- **Per-Arm Machinery & Break-Even:** `G05` pays `3.67 CPU-s` calib + `2,048 B` maps + `19,260 B` `C_omega` for `0.415` acc; `G09` pays `0s` compile + `1,024 B` + `10,280 B` `(A_D, c_D)` + `19,260 B` `C_omega` for `0.607/0.529` acc; `G13` pays `60 B + 36 B` for `0.611/0.549` acc; **`Exact GF(3)` Gaussian elimination achieves `1.0000` acc in `0.078125 s` total (`30 B` RREF) — zero finite neural break-even.**

### 10. What remains necessary to establish adaptive continuity?
- Execute bounded **`III-H1`** (documented read-only in [`PROSPECTIVE-III-H1-CONTINUATION-DESIGN.md`](file:///c:/code%20land/clean-rust/experiments/fpi-00-portability-atlas-0b2biii-v02/PROSPECTIVE-III-H1-CONTINUATION-DESIGN.md)): test same-checkpoint then cross-seed post-transplant plastic learning comparing `G09` vs `G10` (`91–93%` nullspace kept) vs native `P=0` equal-experience baselines, directly addressing the `~0.54` Frobenius step-$t=3$ update commutator.

### 11. Which research hypotheses failed?
1. Cross-seed orthogonal representation correspondence (`O(16)` `G05` & `G06`, `Decision A`).
2. Naive raw matrix cross-seed portability (`G01`, `Decision D`).
3. Condition-bounded nonorthogonal `GL(16)` coordinate rescue (`G07`, rejected `cond > 3M`).
4. Brute-force 66k-param vectorized affine map (`G08`, fails reader compat `15.8x/13.4x`).
5. Rank-1 plastic update commutativity across seeds (`commutator = 0.5389 / 0.5371`).
6. Universal `<= 4.0` norm feasibility (`2/89` `05->04 Gn` & `7/216` `04->05 K` exceed `4.0`).

### 12. What is the strongest defensible scientific claim?
> Between independently trained frozen `K_M11_u300` PlasticCTM seeds (`20261204` and `20261205`), **internal operator representations and plastic update trajectories are non-isometric and non-portable under $O(16)$ or regularized $GL(16)$ coordinate transforms**, yet **immediate $H_0$ computational functionality is cleanly cross-seed portable via exact linear reader preimage compilation (`G09`, verified identically by SVD and normal equations)**—and can simultaneously retain `91%–93%` of gauge-aligned nullspace geometry (`G10`) inside the recipient's norm envelope—establishing **`Class P2` cross-host execution portability (`Decision B + C + E + F`) without `Class P3` operator portability**.
