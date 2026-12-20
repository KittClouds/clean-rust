# Coupled Information Acquisition & Joint-State Atlas (`FPI-SEAM-01R`)

## 1. Audited Row-Span Classification on `Coupled_Witness_AB_54` (`Step 4`, `Rank 4`)
Per Gate 00 row-span verification, `Witness A` (`w0 + w1 == 0 mod 3`) places all `4` `q_corr` queries inside row-span (`A_det_4queries`) and `4` `q_unr` queries outside; `Witness B` (`w0 + b == 0 mod 3`) leaves all `4` `q_corr` queries outside row-span (`B_unr_reported_corr4`, uniform `1/3` mathematically!) while `1` `q_unr` query sits inside row-span (`B_det_1query`):

| Arm (`u600`) | `A_det_4queries` Acc / CLL | `A_unr_4queries` Acc / CLL / KL | `B_unr_reported_corr4` Acc / CLL / KL | `B_det_1query` Acc / CLL |
|---|---|---|---|---|
| `F-P_s20261204` | `0.305556 / 1.151735` | `0.259259 / 1.359580 / 0.209378` | `0.398148 / 1.099321 / 0.002465` | `0.481481 / 1.100818` |
| `F-P_s20261205` | `0.592593 / 1.046068` | `0.212963 / 1.525511 / 0.275399` | `0.333333 / 1.099302 / 0.000327` | `0.296296 / 1.099303` |
| `F-KP_s20261204` | `0.333333 / 2.003387` | `0.351852 / 2.241186 / 1.092541` | `0.407407 / 1.398548 / 0.383583` | `0.333333 / 1.378571` |
| `F-KP_s20261205` | `0.333333 / 1.734160` | `0.351852 / 2.272638 / 1.289694` | `0.398148 / 1.490684 / 0.542136` | `0.370370 / 1.544882` |
| `J-P_s20261204` | `0.314815 / 1.109043` | `0.305556 / 1.159472 / 0.031695` | `0.370370 / 1.094956 / 0.001152` | `0.222222 / 1.101682` |
| `J-P_s20261205` | `0.314815 / 1.111017` | `0.287037 / 1.192742 / 0.045534` | `0.296296 / 1.100930 / 0.001127` | `0.407407 / 1.101044` |

## 2. Joint Family (`J-S, J-D, J-P`) Generalization vs `DEV_TRAIN` Memoization
- On `DEV_TRAIN` held-out histories (`tr_arb`), **`J-P`** began separating (`u300`: `0.371 / 0.371` -> `u600`: `0.414062, cll=1.072003` on `s04` and `0.436632, cll=1.074587` on `s05`).
- Yet on unseen `DEV_TUNE` rules (`Arbitrary_108`, `Canon_Basis_108`, `Hist_tune_K_108`, and `A_det_4queries`), `J-P` stayed flat at **`0.2940–0.3148`**, demonstrating **weak rule memorization on TRAIN without unseen-rule compositional Bayesian generalization**.
- Consequently, `Decision E` (learned joint-posterior acquisition beyond factorized `F`) is **not supported**, whereas the non-learned `Gate 09` deterministic additive comparator (`beta = 8.0`) achieves `1.0000` (`cll = 0.0004–0.0010`) cleanly across every population.
