# FPI-00 Stage 0B.2B-I-G — Basis and Presentation Sensitivity (`Gate 09`)

## 1. Fixed-Frame Support Order Permutation (`Cohort_G1_79`)

Fixing the frame `(t, B, B^-1)` selected by `G1_lex_canonical` and permuting support step order (`[8]` rows):

| Specimen | `G1` Orig Order Acc (`CLL`) | `G1` Permuted Order Acc (`CLL`) | Permuted `P_cll` | Joint `omega_x` (Orig -> Perm) | Query `TV` Diff (`Orig vs Perm`) | Hard Prediction Agreement |
|---|---:|---:|---:|---:|---:|---:|
| `K_M11_s20261204` | `0.5752` (`0.7621`) | `0.5704` (`0.7583`) | `+0.3402` | `0.3797 -> 0.3797` | `0.0691` | **`67.56%`** |
| `K_M11_s20261205` | `0.5696` (`0.7897`) | `0.5498` (`0.7959`) | `+0.3025` | `0.3418 -> 0.3291` | `0.0703` | **`60.52%`** |

## 2. Alternative Lawful Public Basis (`G1_lex` vs `G3_pres_order` on `Cohort_G13_55`, `55` eps / `880 q`)

| Specimen | `G1` Acc (`CLL`) | **`G3` Acc (`CLL`)** | `G3` Joint `omega_x` | Cross-Frame `TV` Diff (`G1 vs G3`) | Cross-Frame Hard Agreement |
|---|---:|---:|---:|---:|---:|
| `K_M11_s20261204` | `0.5898` (`0.7433`) | **`0.6341`** (`0.6534`) | `0.4727` (`b'=1.0`) | **`0.2972`** | **`44.43%`** |
| `K_M11_s20261205` | **`0.5739`** (`0.7756`) | `0.5114` (`0.8208`) | `0.2909` (`b'=1.0`) | **`0.2404`** | **`40.34%`** |

- **Empirical Takeaway (`Decision C`):** Although mathematical affine equivalence is exact (`0` error between `G1` and `G3` in `GF(3)`), learned frozen `K_M11` predictions agree on only **`40.3%–44.4%`** of queries across two lawful label-free frames (`TV = 0.240–0.297`), with seed `20261204` performing better under `G3` (`0.6341` vs `0.5898`) and seed `20261205` better under `G1` (`0.5739` vs `0.5114`)! Notice why: changing `(t, s1..s4)` permutes WHICH positions inside the 8-step sequence carry the canonical anchor `0` and basis vectors `e0..e3` (and in `G3`, `t` is always step `0`!), directly interacting with recurrent `h`/exponential `P` decay (`0.98^(n-j)`).
