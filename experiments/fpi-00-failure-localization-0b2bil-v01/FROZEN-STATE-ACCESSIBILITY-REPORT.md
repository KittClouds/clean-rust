# FPI-00 Stage 0B.2B-I-L — Frozen-State Accessibility Report (`Gate 03`)

Read-only L2-regularized multinomial Ridge probes (`lambda = 1.0`, predicting `15` one-hot targets `[w0, w1, w2, w3, b] in GF(3)^5`) trained **strictly on authorized `DEV_TRAIN_0B2B`** (`1,080` eps / `135` rules, evaluated via `5`-fold rule-held-out CV and evaluated frozen on opened `DEV_TUNE_0B2B` `240` eps / `27` disjoint rules alongside label-withheld and shuffled-rule controls). Zero native model weights or execution paths modified.

## 1. Cross-Subset Linear Coefficient & Derived Query Recovery

| Checkpoint | Subset (`Dim / Bytes / Params`) | 5-Fold Rule CV Coef / All5 | `TUNE` Mean Coef (`w0..b`) / All5 | `TUNE` Derived Q Acc (`Rank-5`) | Withheld Ctrl Q Acc | Shuffled Ctrl Q Acc |
|---|---|---:|---:|---:|---:|---:|
| Zero-state baseline | `—` | `0.3333 / 0.0041` | `0.3333 / 0.0041` | `0.3333` | `—` | `—` |
| `P0 s20261204 best` | `h+M` (`128 / 512 / 1,935`) | `0.30963 / 0.00093` | `0.32500 / 0.00000` | `0.33516 (0.35417)` | `0.33620` | `0.32500` |
| `P0 s20261204 ep8` | `h+M` (`128 / 512 / 1,935`) | `0.32370 / 0.00370` | `0.30500 / 0.00417` | `0.33932 (0.33008)` | `0.34036` | `0.33490` |
| `P1 s20261204 best` | `P_only` (`256 / 1024 / 3,855`) | `0.32333 / 0.00093` | `0.35417 / 0.00417` | `0.33073 (0.32552)` | `0.33125` | `0.32917` |
| `P1 s20261204 best` | `complete` (`384 / 1536 / 5,775`) | `0.32981 / 0.00185` | `0.33083 / 0.00417` | `0.32708 (0.33138)` | `0.33411` | `0.34036` |
| `P1 s20261204 ep8` | `complete` (`384 / 1536 / 5,775`) | `0.32444 / 0.00278` | `0.31750 / 0.00417` | `0.34505 (0.36784)` | `0.33568` | `0.31979` |
| `P0 s20261205 best` | `h+M` (`128 / 512 / 1,935`) | `0.32278 / 0.00370` | `0.33583 / 0.00417` | `0.34036 (0.35612)` | `0.33906` | `0.32370` |
| `P0 s20261205 ep8` | `h+M` (`128 / 512 / 1,935`) | `0.31481 / 0.00000` | `0.31750 / 0.00417` | `0.34141 (0.32878)` | `0.34948` | `0.33359` |
| `P1 s20261205 best` | `P_only` (`256 / 1024 / 3,855`) | `0.30444 / 0.00185` | `0.31167 / 0.00000` | `0.31901 (0.31445)` | `0.32552` | `0.32630` |
| `P1 s20261205 best` | `complete` (`384 / 1536 / 5,775`) | `0.32259 / 0.00185` | `0.31583 / 0.00417` | `0.33333 (0.34831)` | `0.33151` | `0.32630` |
| `P1 s20261205 ep8` | `P_only` (`256 / 1024 / 3,855`) | `0.31389 / 0.00093` | `0.33500 / 0.01250` | `0.33672 (0.34505)` | `0.32995` | `0.34740` |
| `P1 s20261205 ep8` | `complete` (`384 / 1536 / 5,775`) | `0.32981 / 0.00833` | `0.32167 / 0.00833` | `0.33802 (0.34570)` | `0.32812` | `0.34141` |

*(Single-state `h_only`, `M_only`, and pairwise `h+P`, `M+P` subsets all similarly fell in `0.302–0.338` CV / `0.292–0.357` TUNE mean coef acc and `0.319–0.355` derived query acc; see `gate00_04_loc_receipt.json`.)*

## 2. Rank/Support Stratification & Interpretation

- Stratification across `rank in {3,4,5}` (`0.299–0.368`) and `k_supp in {4,8,16,24,32}` (`0.309–0.370`) showed no systematic rise with support rank or length over withheld/shuffled baselines.
- **Boundary of Inference:** Linear Ridge probes cannot recover held-out affine coefficients `[w0..w3, b]` from frozen `h`, `M`, or `P` above chance controls. This rules out a trivial failure where native `out_head` merely ignored linearly separable coefficients sitting inside `h/M/P`. Combined with Gate 01 (showing strong label-swap state shifts), support information entered `h/M/P` in non-rule-structured (or non-linearly entangled / rule-memorizing) form on the `135`-rule `TRAIN` set.
