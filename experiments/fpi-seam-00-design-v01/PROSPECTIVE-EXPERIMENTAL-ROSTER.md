# Prospective Experimental Comparator Roster (`FPI-SEAM-00`)

> [!IMPORTANT]
> **Status:** `ARCHITECTURE_DESIGN_ONLY` · `execution_authorized: false` · `Qualification: HOLD`.

Every prospective experiment (`SEAM-01..05`) MUST evaluate the complete matched comparator matrix below to separate architectural benefit from extra capacity, shared operators, or privileged runtime persistence:

| ID | Comparator Arm | State & Mechanism Description | Specific Causal / Control Role |
|---|---|---|---|
| **C00** | `Empty_NoPrefix` (`S = 0`) | Suffix-only / cold initialization | Lower bound establishing value of retained acquired prefix state `(e, d)` |
| **C01** | `SingleMatrix_PlasticCTM` (`W=64`) | Inherited `PlasticCTMFastPW64` (`1,024 B` `P`) | Legacy baseline establishing baseline acquisition & clipping limits |
| **C02** | `VisOnly_Compressed` (`40 B`) | Reader-visible state alone (`k=0` in `III-C`) | Execution-only minimum state without developmental dimensions |
| **C03** | `III-C_PCA_k16_DormantRef` | Frozen host `P` compressed/decoded (`104 B` dormant -> `1,024 B` active) | Reference frontier achieved without modifying legacy architecture |
| **C04** | `SEAM_Full` `(e, d)` | Proposed separated execution `e` + developmental `d` (`d_dim in {4, 8, 16, 32}`) | Primary candidate testing decoupled seam & separate budgets |
| **C05** | `SEAM_NoDev_Ablation` `(e, 0)` | Identical `SEAM` architecture with `d_dim = 0` (`d` disabled) | Isolates causal necessity of explicit developmental state `d` |
| **C06** | `SEAM_ShuffledRandom_d` | Identical `SEAM` architecture with `d` replaced at `H0` by norm-matched random or cross-rule `d` | Separates **structured** information in `d` from mere norm/magnitude effects |
| **C07** | `SEAM_SharedU_HostSwap` (`SEAM-B`) | Host `H_R` runs frozen canonical `U_shared` on `(e_D, d_D)` mapped via `(B, t)` | Tests host-adapter decoupling (`SEAM-03`) cleanly without claiming seed convergence |
| **C08** | `SEAM_IndependentU_HostSwap` (`SEAM-A/B`) | Recipient host `H_R` runs independently trained `U_R != U_D` on compiled `(e_D, d_D)` | Strict cross-seed adaptive convergence test (`SEAM-04`) |
| **C09** | `Donor_Runtime_Capsule` | Transports BOTH `(e_D, d_D)` AND donor's frozen `(U_D, Q_D)` executable module | Honest engineering baseline (~complete donor-organ portability); contrasted strictly against C08 native recipient uptake |
| **C10** | `Withheld_And_Frozen_Controls` | Updates disabled (`U` blocked / `authority=WITHHELD`) on `(e, d)` | Verifies lawful feedback causality (`>= +5pp / -0.02 nat` over passive memory) |
| **C11** | `Exact_GF3_RREF_And_JointBayes` | Deterministic `GF(3)` Gauss-Jordan (`30 B`) + full `243`-rule Bayesian posterior (`972 B`) | Ordinary mathematical gold standard (and Witnesses A/B testbed for `SEAM-C`) |

## Required Ablation Controls (`SEAM-01/02`)
1. **Tied vs Split Read/Write Addressing** (isolating `read_M` vs `U` benefits).
2. **Global Clip vs Independent `||e|| <= C_e, ||d|| <= C_d`** (directly isolating the `III-DYN` clipping bottleneck).
3. **Equal Active Parameter Count (`<= +-5%` vs `PlasticCTM`)** and **Equal Total Support Count (`prefix + suffix`)**.
