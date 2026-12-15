# Cross-Seed Transport Execution Contract

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`  
**Qualification:** `HOLD`

## 1. Bidirectional Spec

Every transport mechanism is evaluated identically in both ordered seed pairs:
- **Forward:** `20261204 -> 20261205` (`K_M11_s20261204_u300` donor $\to$ `K_M11_s20261205_u300` recipient)
- **Reverse:** `20261205 -> 20261204` (`K_M11_s20261205_u300` donor $\to$ `K_M11_s20261204_u300` recipient)

## 2. Sixteen-Arm Experimental Roster (`G00..G15`)

| Arm | Class | Transformation / Control Contract |
| :--- | :--- | :--- |
| `G00_Empty` | Negative baseline | Zero matrix $P = 0 \in \mathbb{R}^{16\times 16}$; establishes recipient-bias prior alone. |
| `G01_Raw_Donor_P` | Naive identity | Unaligned $P_D$ written directly into recipient core. |
| `G02_Signed_Perm` | Discrete frame map | $P_R = S_{\text{out}} P_D S_{\text{in}}^T$ fitted on `Pop A ALIGN_FIT` via linear sum assignment. |
| `G03_Orth_In_Only` | Ablation | Input-only orthogonal Procrustes $P_D G_{\text{in}}^T$. |
| `G04_Orth_Out_Only` | Ablation | Output-only orthogonal Procrustes $G_{\text{out}} P_D$. |
| `G05_Orth_Gauge_Both` | Principal operator hypothesis | Two-sided orthogonal Procrustes $G_{\text{out}} P_D G_{\text{in}}^T$ fitted on uncentered `Z` and `E_post` (`ALIGN_FIT`). |
| `G06_Matrix_ALS` | Matrix-level orthogonal fit | 20-sweep alternating orthogonal Procrustes minimizing $\|P_R - U P_D V^T\|_F^2$ on `ALIGN_FIT`. |
| `G07_Nonorth_GL` | Invertible GL check | Unconstrained / ridge GL fit subject to hard pre-gate `cond <= 100.0` (rejected when exceeded). |
| `G08_Vec_Ridge` | Empirical 256-dim affine map | $\text{vec}(P_R) = L \text{vec}(P_D) + d$ (66,048 params), ridge $\lambda = 10^{-3}\text{tr}(X_c^T X_c)/256$, `P_max=4.0`. |
| `G09_Reader_Bridge` | Principal constructive compilation | Exact min-norm preimage $p_0 = A_R^+ (A_D p_D + c_D - c_R)$, reachability $\le 10^{-7}$, norm ceiling `4.0`. |
| `G10_Hybrid_Bridge` | Joint geometry + execution | $p_{\text{hyb}} = p_0 + \min(1, R_N / \|n_g\|) N_R p_{\text{gauge}}$, preserving nullspace inside $\|p\|\le 4.0$. |
| `G11_Sham_P` | Unrelated donor control | Norm-eligible unrelated-rule donor matrix via cohort sham control. |
| `G12_Shuffled_Gauge` | Correspondence negative | Orthogonal Procrustes fitted on episode-shuffled `Pop A ALIGN_FIT` (`seed=20261499`). |
| `G13_Portable_Soft` | Portable representation control | Direct `60 B` (`R-Soft`) + `36 B` (`G1`) frame payload bypassing recipient `P` & reader core. |
| `G14_Same_Ckpt_Donor_Ref` | Ceiling reference | True donor `P-only` snapshot executed natively on donor checkpoint. |
| `G15_Recip_Self_Acq_Ref` | Recipient reference | Recipient checkpoint's own self-acquired `P-only` snapshot on recipient episodes. |

## 3. Evaluation Firewall

All calibration (`G02..G08, G12`) runs strictly on `Pop A ALIGN_FIT` (`629` episodes, `108` TRAIN rules), checked on `Pop A ALIGN_CHECK` (`120` episodes, `27` TRAIN rules), and never touches `Pop B`, `Pop C`, or `DEV_CONFIRM`. Non-admissible compiled transfers (`||p_0||_2 > 4.0` or `cond > 100`) are explicitly rejected without norm clipping (`P_installed = 0`) and reported both via intent-to-transfer denominators and accepted-only accuracy.
