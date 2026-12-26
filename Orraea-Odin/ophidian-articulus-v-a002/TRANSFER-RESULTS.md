# TRANSFER RESULTS · FRESH SEALED `H8R_EXILE_RECON` (`REC-12`)

Executed **once** after `CANDIDATE-FREEZE.json` + `HOLDOUT-CUSTODY-RECEIPT.json` using the frozen binary (`c1749ff8c46017a5...`, `V_ASYM`, `S=16` `Q4`, `L=8`, `sustain_dwell=64`, dev-selected `best_v5_tau = 256`). **Zero post-reveal tuning performed.**

| Arm | `H8R_R1` (`n=256`, `sus%`) | **`H8R_N1` (`n=128`, `sus%`)** | `H8_HIST_N1` (`n=128`) |
| --- | ---: | ---: | ---: |
| `V0_FIXED` | 249,582 (0%) | 249,900 (0%) | 263,863 |
| `V1_FIXED_RATE` | 276,171 (60%) | 280,671 (**57%**) | 293,828 |
| `V2_COMPETENCE` | 287,835 (38%) | 292,772 (43%) | 305,432 |
| `V3_CUM_UCB` | 280,255 (5%) | 286,758 (6%) | 298,537 |
| **`V4_FRESH_UCB`** | **292,337** (27%) | **296,888** (12%) | **307,809** |
| `V5_FIXED_VISC` (`tau=256`) | 283,925 (49%) | 286,339 (53%) | 299,167 |
| `V6_ACQ_VISC` (`V_ASYM`) | 286,820 (50%) | 288,504 (34%) | 299,205 |
| `V7_REL_CREDIT` | 285,640 (45%) | 288,089 (37%) | 296,194 |
| `V8_DISC_UCB` (`γ=15/16`) | 271,360 (26%) | 275,289 (50%) | 283,512 |

## Findings

- **Winner (net utility):** **`V4_FRESH_UCB`** wins outright on `H8R_R1`, `H8R_N1` (`+8,384` over `V6`, `+10,549` over `V5*`), and historical `H8_HIST_N1` (`307,809`, reversing A001's confounded `V3 > V4` order).
- **Nuance (`V6` vs `V5*`):** Unlike nonstationary `E0..E6` where `V5*` beat `V6`, on mixed unseen `H8R` **`V6` narrowly beat `V5*` (`tau=256`)** by `+2,895` (`R1`) and `+2,165` (`N1`), and also beat `V1`, `V3`, and `V8`.
- **Utility vs sustained silent-bloom discovery tradeoff:** `V4_FRESH_UCB` achieved top net utility while sustaining only **`12%`** of `H8R` silent `COOP` blooms (`V3`: `6%`), compared to `V1` (`57%`), `V5*` (`53%`), `V8` (`50%`), and `V6` (`34%`).
- **Custody limit (honest):** `H8R_EXILE_RECON` was authored in this same workspace by the same agent prior to execution (not an external owner-enclave holdout), gated strictly by freeze-before-reveal receipts and `--with-h8r`.
