# FPI-00 Stage 0B.2B-I-S — Prospective Matched Learned Architecture Design (`Gate 09`, `DESIGN_ONLY`)

**Status:** **`PROSPECTIVE_DESIGN_ONLY`** (`Qualification: HOLD`, zero neural training or model fitting executed).

## 1. Two-Factor Matched Experimental Matrix (`2 x 2` + Basis Branch)

To test the exact architectural hypotheses identified in Stages `0B.2B-I-D` & `0B.2B-I-S`, we specify four matched learned architectures sharing `PlasticCTMFastPW64` (`W=64`, `T_within=4`, `8`-slot `M`, `512` `P` floats with `256` active `ctx0`, inherited `apply_P_delta_update` constants unchanged):

- **Factor A — Compositional Execution Readout:**
  - **`A0_OriginalReadout`:** Original `out_head = nn.Linear(104, 3)` (`315` params).
  - **`A1_ModularCharReadout`:** Replaces `out_head` (`-315`) with parameter-belief head `W_omega: nn.Linear(104, 15)` (`1,575` params -> `(5 x 3)` factorized marginal logits) OR joint character-prediction head `W_chi: nn.Linear(104, 2)` (`210` params predicting `[Re(chi(q)), Im(chi(q))]` -> exact inverse DFT `p(y) = clamp((1 + 2*Re(zeta^(-y)*chi))/3, min=eps)`). *Crucial Gate 04 distinction:* Factorized `W_omega(15)` matches exact modular arithmetic on rank-`5` identified rules and factorizable priors, whereas `W_chi(2)` (or a combined product + direct joint head) is needed to represent coupled rank `< 5` hypotheses like `w0 + w1 ≡ 0 mod 3`! We specify `A1_JointCharReadout` (`W_omega(15) + gate_mix + W_chi_res(2)` or `W_chi(2)` + compositional product) AND isolate **ephemeral query reset** (`h_q` forked from `h_supp_end` or `M` read-only during queries, resolving `Gate 01 Q2` without leaking across queries!).
- **Factor B — Offline Developmental Supervision (`TRAIN`-only auxiliary loss):**
  - **`B0_QueryOnlyLoss`:** Standard query cross-entropy loss (`Y_qry` only).
  - **`B1_QueryPlusAuxCoeffChiLoss`:** Adds `aux_head: nn.Linear(320, 15)` (`4,815` params, applied to `[h_supp_end; vec(P_ctx0_end)]`) supervised ONLY during offline `DEV_TRAIN` optimization on true `(w0..w3, b)` cross-entropy (+ optional query-conditioned `chi(q)` cosine MSE). **Strict Boundary:** Auxiliary evaluator labels NEVER enter support or query forward inputs (`X_obs`, `FB_vec`) and `aux_head` is unused at evaluation.

## 2. Exact Per-Arm Parameter, State, ABI & Failure-Mode Specification

| Arm | Fixed Params (`bytes`) | Active Mutable State | Total Allocated State | Input / Output ABI | Acquisition-Time Work | Query-Time Work | Oracle Isolation Control | Expected Failure Modes |
|---|---:|---:|---:|---|---|---|---|---|
| **`Arm00: A0 + B0` (Baseline `P1`)** | `43,457` (`173,828 B`) | `64 + 64 + 256 = 384` floats | `608` floats (`2,432 B`) | `[32]` in, `[20]` fb / `[3]` logits | `4*T_within` GRU + rank-1 `P` update | Same `T=4` loop + `out_head(3)` | Identical public ABI; zero aux labels | Fails novel `GF(3)` OOD acquisition (`Decision E`: cannot learn periodic `mod 3` readout or solve linear system) |
| **`Arm01: A0 + B1` (Aux Coeff only)** | `48,272` (`193,088 B`, excl aux=`43,457`) | `384` floats | `608` floats (`2,432 B`) | Identical eval ABI (`aux_head` train-only) | Identical + offline `aux_head` grad into `h_end, P_end` | Identical (`out_head(3)`) | `aux_head` omitted at test; `A2` no-support / `CI-B` ZeroP ablations required | `P` may encode `omega`, yet `A0` non-periodic `out_head` may still fail to compute `(w.x+b) mod 3` cleanly (**decodes vs executes test**) |
| **`Arm10: A1 + B0` (ModChar + QryOnly)** | `44,717` (`178,868 B`, `W_omega`) | `384` floats | `608` floats (`2,432 B`) | Identical `[32]`/`[20]` / Fourier `p(y)` | Identical + `h_supp_end` fork guard (`Q2`) | Predicts `omega_probs` -> `prod zeta^(wi*xi)` -> DFT probs | Cannot distinguish `omega` identifiability at `r<5` under pure factorization without `W_chi` | Slow/unidentifiable early gradient credit through multi-step `h/P` elimination on arbitrary `B2` support without `B1` aux supervision |
| **`Arm11: A1 + B1` (ModChar + Aux)** | `49,532` (`198,128 B`, excl aux=`44,717`) | `384` floats | `608` floats (`2,432 B`) | Identical public eval ABI; offline `(w,b)` aux | Identical `Arm10` + dense offline `(w,b)`/`chi` grad | Identical `Arm10` | **Mandatory Oracle-Decoder Control:** freeze support-acquisition state vs exact oracle `(w,b)` fed to `A1` head to separate *acquisition* from *execution*! | Canonical support (`B0/B1`) may pass quickly via slot lookup (`R3`-style) while failing arbitrary `B2` basis elimination |

## 3. Canonical vs Arbitrary Support Contrast & Oracle-Decoder Control

- **Canonical (`B0`/`B1`) vs Arbitrary (`B2`) Branch:** Prospective evaluation must test both `B0/B1` (where `5`-slot orthogonal encoding suffices) and `B2` (where genuine `GF(3)` constraint elimination across non-canonical combinations is required). Passing only `B0` does not qualify general acquisition.
- **Explicit Oracle-Decoder Separation Control:** Test an isolated synthetic arm where `A1_ModularCharReadout` receives **exact noiseless ground-truth `omega` tokens** vs **genuinely acquired `PlasticCTM` `(h, M, P)` state**. Any gap between Oracle-`A1` (`~100%`) and Acquired-`A1` (`< 100%`) directly measures **acquisition failure** rather than readout failure—preventing conflation of execution given the operation with identification of the operation.
