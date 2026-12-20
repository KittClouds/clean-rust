# FPI-00 Stage 0B.2B-I-CM — Canonical & Arbitrary Generalization Atlas (`Gate 09`)

All `16` final fixed `u300` checkpoints (`4` arms × `2` seeds × `2` trained branches, zero `DEV_TUNE` checkpoint selection) evaluated across paired opened `DEV_TUNE` testbeds (`TUNE_K` & `TUNE_R`, `108` paired episodes / `1,728` union-disjoint queries per testbed; exact `GF(3)` Bayes = `1.0000` acc / `0.0000` CLL; `243`-rule support-free prior = `0.35069` acc / `1.09861` CLL; `27`-rule `TUNE` prior = `0.4213` acc / `1.05682` CLL).

## 1. Within-Branch & Cross-Branch Performance (`TUNE_K` vs `TUNE_R`)

| Fit (`Train_Arm_Seed`) | `TUNE_K` Acc (`CLL`) | `TUNE_K` Brier (`ECE10`) | `TUNE_R` Acc (`CLL`) | `TUNE_R` Brier (`ECE10`) | Screen (`Self` / `R`) |
|---|---:|---:|---:|---:|---|
| `K_M00_s20261204` | `0.31597` (`1.11541`) | `0.67746` (`0.06072`) | `0.32697` (`1.11936`) | `0.68050` (`0.05221`) | `False / False` |
| `K_M01_s20261204` | `0.39468` (`1.07641`) | `0.65175` (`0.03316`) | `0.33565` (`1.11481`) | `0.67718` (`0.06048`) | `False / False` |
| `K_M10_s20261204` | `0.41493` (`1.06735`) | `0.64509` (`0.04069`) | `0.34549` (`1.10273`) | `0.66968` (`0.01019`) | `False / False` |
| **`K_M11_s20261204`** | **`0.63426`** (**`0.72854`**) | **`0.41435`** (`0.10660`) | `0.33276` (`1.10476`) | `0.67069` (`0.02214`) | **`PASS_K` / `Fail_R`** |
| `K_M00_s20261205` | `0.31597` (`1.11246`) | `0.67537` (`0.04708`) | `0.32928` (`1.10765`) | `0.67233` (`0.03279`) | `False / False` |
| `K_M01_s20261205` | `0.39410` (`1.07376`) | `0.64974` (`0.02738`) | `0.32986` (`1.10398`) | `0.67017` (`0.04938`) | `False / False` |
| `K_M10_s20261205` | `0.32523` (`1.10071`) | `0.66794` (`0.02246`) | `0.33218` (`1.10242`) | `0.66902` (`0.01457`) | `False / False` |
| **`K_M11_s20261205`** | **`0.55151`** (**`0.81193`**) | **`0.47330`** (`0.08892`) | `0.33738` (`1.11116`) | `0.67392` (`0.01892`) | **`PASS_K` / `Fail_R`** |
| `R_M00_s20261204` | `0.30845` (`1.10709`) | `0.67208` (`0.06167`) | `0.32639` (`1.10855`) | `0.67296` (`0.03889`) | `False` |
| `R_M01_s20261204` | `0.32581` (`1.11058`) | `0.67391` (`0.03854`) | `0.33160` (`1.10282`) | `0.66955` (`0.03358`) | `False` |
| `R_M10_s20261204` | `0.33507` (`1.09988`) | `0.66755` (`0.00497`) | `0.32870` (`1.09899`) | `0.66693` (`0.00866`) | `False` |
| `R_M11_s20261204` | `0.33970` (`1.10207`) | `0.66911` (`0.01283`) | `0.33507` (`1.09920`) | `0.66708` (`0.00250`) | `False` |
| `R_M00_s20261205` | `0.33738` (`1.11034`) | `0.67409` (`0.02412`) | `0.33044` (`1.10897`) | `0.67324` (`0.03021`) | `False` |
| `R_M01_s20261205` | `0.30093` (`1.10847`) | `0.67304` (`0.05512`) | `0.32465` (`1.10404`) | `0.67014` (`0.03059`) | `False` |
| `R_M10_s20261205` | `0.33102` (`1.09861`) | `0.66665` (`0.00411`) | `0.34028` (`1.09865`) | `0.66669` (`0.00535`) | `False` |
| `R_M11_s20261205` | `0.33218` (`1.09971`) | `0.66750` (`0.00760`) | `0.32581` (`1.09970`) | `0.66741` (`0.00945`) | `False` |

## 2. Sharp Basis-Generalization Finding (`Decision C` + `Decision F`)

- On **Branch K** (`canonical + 3 redundant, randomized order`), combining explicit `conv3` modular composition with offline coefficient supervision (`K_M11`) drives novel `DEV_TUNE` generalization to **`0.6343` / `0.5515`** (`+0.304 / +0.238` over support-withheld `A2`), cleanly passing both acquisition and `P` causal screens in both seeds.
- **Zero transfer to Branch R (`TUNE_R`):** `K_M11` drops immediately to uniform chance **`0.3328` / `0.3374`** on arbitrary rank-`5` support (`TUNE_R`), and **all `8` models trained directly on Branch R** remain at uniform chance (`0.3009–0.3403`). Canonical basis acquisition did not induce arbitrary linear elimination.
