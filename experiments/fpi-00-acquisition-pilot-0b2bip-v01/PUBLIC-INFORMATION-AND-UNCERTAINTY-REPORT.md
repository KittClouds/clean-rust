# FPI-00 Stage 0B.2B-I-P — Public Information and Uncertainty Report

Joint assessment of **public twins** (`24` pairs with identical support prefix over `k=8` and different hidden completions until step `k=9`), **Bayesian KL distance**, and **unresolved query behavior** on `DEV_TUNE_0B2B`.

## 1. Public Twin Leakage & Resolving-Step Verification (`24` Pairs)

| Arm | `max_prob_diff` (Identical `k=8` Prefix) | Pre-Resolution Twin Acc (`n=768`) | Post-Resolve `A` Acc / CLL (`n=384`) | Post-Resolve `B` Acc / CLL (`n=384`) |
|---|---:|---:|---:|---:|
| `P0 s20261204` | `0.0` (exact parity) | `0.31380` | `0.29167 / 1.10277` | `0.32812 / 1.09715` |
| `P1 s20261204` | `0.0` (exact parity) | `0.31120` | `0.30208 / 1.10727` | `0.31510 / 1.10509` |
| `P0 s20261205` | `0.0` (exact parity) | `0.32422` | `0.32292 / 1.10102` | `0.31771 / 1.10089` |
| `P1 s20261205` | `0.0` (exact parity) | `0.32682` | `0.31771 / 1.10162` | `0.32812 / 1.09904` |

- **Zero hidden-label / rule-ID leakage confirmed:** Across all four trained models, identical support observations produce bitwise identical query distributions (`max_prob_diff_identical_prefix = 0.0 <= 1e-6`).
- **Missing resolving transition:** Adding the `k=9` resolving support point fails to transition either `P0` or `P1` toward Bayes-optimal answers (`~0.292–0.328` acc vs `1.000` for `ExactBayes`).

## 2. Exact Bayesian Prior KL & Calibration (`DEV_TUNE_0B2B`, `A0` Native)

Because an exact `GF(3)` solver outputs uniform `(1/3, 1/3, 1/3)` (`log 3 = 1.09861 nat`) on unresolved queries (`50.86%` of `TUNE`) and point-mass `1.0` (`0.0 nat`) on identifiable queries (`49.14%` of `TUNE`), a model hovering at `(1/3, 1/3, 1/3)` incurs `~0.06 KL` on rank-3, `~0.22 KL` on rank-4, and `~1.10 KL` on rank-5:

| Arm | All Queries Mean KL | Rank-3 KL (`n=768`) | Rank-4 KL (`n=1,536`) | Rank-5 KL (`n=1,536`) | Unresolved Acc / CLL | Identifiable Acc / CLL |
|---|---:|---:|---:|---:|---:|---:|
| `P0 s20261204` | `0.54147` | `0.06000` | `0.22318` | `1.10049` | `0.32924 / 1.09994` | `0.32856 / 1.10099` |
| `P1 s20261204` | `0.54602` | `0.06162` | `0.22620` | `1.10803` | `0.32668 / 1.10255` | `0.30790 / 1.10871` |
| `P0 s20261205` | `0.54357` | `0.06153` | `0.22536` | `1.10280` | `0.33999 / 1.09957` | `0.31744 / 1.10386` |
| `P1 s20261205` | `0.54335` | `0.06132` | `0.22506` | `1.10266` | `0.34460 / 1.09979` | `0.30048 / 1.10372` |

Both `P0` and `P1` match uniform uncertainty behavior on unresolved queries merely because they remain globally uncertain near uniform across *both* identifiable and unidentifiable queries (`overall Brier ~0.668–0.671`).
