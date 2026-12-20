# FPI-00 Stage 0B.2B-III-T0 — Compact Execution-Transfer Atlas (`Gate 09`)

Serialized and independently deserialized `R-P` (`1,024 B` FP32 `P_ctx0`), `R-Soft` (`60 B` `5×3` FP32 `omega_probs`), and `R-Hard` (`5 B` modal uint8 coeffs) + `36 B` `G1` frame (`Pair_G_*`), executing `R-Soft` and `R-Hard` through the deterministic `compose_modular_probs` evaluator with **`0 B` neural weights**.

| Specimen | Cohort | `R-Soft` Readback Parity vs `T2/T3` | `R-Soft` Acc / CLL | `R-Hard` Acc / CLL (`CLL Collapse!`) | `R-Soft` Disagree Donor Acc / Margin (`Incompat`) | `R-Hard` Disagree Donor Acc / CLL |
|---|---|---|---|---|---|---|
| **`s20261204`** | `PK_Compat` (`864 q`) | **`0.0`** | `0.6551 / 0.6960` | `0.6458 / 9.7860` | `—` | `—` |
| **`s20261204`** | `PK_Incompat` (`598 dis`) | **`0.0`** | `0.6435 / 0.7167` | `0.6400 / 9.9459` | **`0.6405 / +0.3123`** (`0.725`) | `0.6405 / 9.9342` |
| **`s20261204`** | `PG_Compat` (`864 q`) | **`0.0`** | `0.6377 / 0.7031` | `0.6308 / 10.2017` | `—` | `—` |
| **`s20261204`** | `PG_Incompat` (`592 dis`) | **`0.0`** | `0.5382 / 0.8322` | `0.5255 / 13.1119` | **`0.5574 / +0.2456`** (`0.805`) | `0.5422 / 12.6487` |
| **`s20261205`** | `PK_Compat` (`864 q`) | **`0.0`** | `0.5683 / 0.8214` | `0.5405 / 12.6962` | `—` | `—` |
| **`s20261205`** | `PK_Incompat` (`598 dis`) | **`0.0`** | `0.5532 / 0.8242` | `0.5475 / 12.5043` | **`0.5518 / +0.2237`** (`0.829`) | `0.5452 / 12.5680` |
| **`s20261205`** | `PG_Compat` (`864 q`) | **`0.0`** | `0.5648 / 0.7951` | `0.5613 / 12.1206` | `—` | `—` |
| **`s20261205`** | `PG_Incompat` (`592 dis`) | **`0.0`** | `0.5602 / 0.8289` | `0.5660 / 11.9926` | **`0.5507 / +0.2246`** (`0.834`) | `0.5557 / 12.2753` |

## Scientific Scope Boundary (`Decision D`)

- **`R-Soft` (`60 B` + `36 B` frame) executes `H0` queries identically (`0.0` diff) to `1,024 B` `R-P` without resident `C_omega` weights.**
- **`R-Hard` (`5 B`) destroys probabilistic uncertainty**, inflating log-loss by `~10–12` nats on partially identified / imperfect episodes.
- **Not Adaptive Transfer:** Neither `R-Soft` nor `R-Hard` supports subsequent `H1+` plastic learning, evidence revision, or retraction; `R-P` (`1,024 B` fast-weight state) remains the unique state-level substrate tested for true functional state transplantation.
