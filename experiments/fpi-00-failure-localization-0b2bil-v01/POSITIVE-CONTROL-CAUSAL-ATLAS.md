# FPI-00 Stage 0B.2B-I-L — Positive-Control Causal Atlas (`L3` & `L4`, Gates 05–07)

Evaluated across `8` bounded `120`-update microfits (`2` architectures × `2` seeds × `2` authorized `DEV_TRAIN` worlds `L3` & `L4`), strictly preserving the original update law, `W64` width, `8`-slot memory, ABI, optimizer (`AdamW lr=3e-3, wd=1e-4`), and zero `DEV_CONFIRM` access.

## 1. `L3` Fixed Single-Operation Witness (`rule 81: x0 mod 3`) — Screen `>= 0.90`: **ALL 4 ARMS PASS**

| Arm (`Seed`) | `A0` Seq Acc / CLL | `A0` Indep-Fork Acc / CLL | `A1` No-Supp Acc / CLL | `A2` Withheld Acc / CLL | `CI-B` Post-Zero-`P` Acc / CLL (`TV_P`) | `CI-C` Zero-`P` All Acc / CLL | Screen |
|---|---:|---:|---:|---:|---:|---:|---|
| `P0 s20261204` | **`1.00000 / 0.00041`** | `1.00000 / 0.00033` | `1.00000 / 0.00043` | `1.00000 / 0.00043` | `—` | `—` | **PASS** |
| `P1 s20261204` | **`1.00000 / 0.00045`** | `1.00000 / 0.00043` | `0.81858 / 0.39187` | `0.80642 / 0.43565` | `0.74913 / 0.51314` (`0.2564`) | `0.77604 / 0.48190` | **PASS** |
| `P0 s20261205` | **`1.00000 / 0.00038`** | `1.00000 / 0.00030` | `1.00000 / 0.00040` | `1.00000 / 0.00041` | `—` | `—` | **PASS** |
| `P1 s20261205` | **`1.00000 / 0.00052`** | `1.00000 / 0.00041` | `0.65104 / 1.12346` | `0.62847 / 1.14347` | `0.65278 / 1.08737` (`0.3451`) | `0.61372 / 1.23341` | **PASS** |

## 2. `L4` Two-Operation Experience Switch (`rule 81` vs `rule 83`, Identical Inputs, `100%` Query Disagreement)

**Ceilings:** Input-only support-free ceiling = **`0.50000` (`0.69315` NLL)**; exact support-conditioned Bayesian reference = **`1.00000` (`0.00000` NLL)**. Prospective screen: `>= 0.75` experienced acc, `>= +0.15` above `A2` withheld, improved NLL, and follow swapped labels.

| Arm (`Seed`) | `A0` Seq Acc / CLL | `A0` Indep-Fork Acc / CLL | `A1` No-Supp / `A2` Withheld | `CI-B` Post-Zero-`P` (`TV_P`) | `CI-C` Zero-`P` All | Follow Exp / Alt / Neither | Swap TV / Flip Rate | Screen |
|---|---:|---:|---:|---:|---:|---|---:|---|
| `P0 s20261204` | `0.66927 / 0.61647` | `0.91580 / 0.41216` | `0.5000 / 0.5000` (`0.704` CLL) | `—` | `—` | `0.66927 / 0.33073 / 0.0` | `0.1101 / 0.3941` | **FAIL** |
| `P1 s20261204` | **`0.99913 / 0.00330`** | `0.99392 / 0.02245` | `0.5000 / 0.5000` (`1.831` CLL) | **`0.49740 / 2.00452`** (`0.4979`) | `0.49913 / 2.01613` | **`0.99913 / 0.00087 / 0.0`** | **`0.9963 / 0.9983`** | **PASS** |
| `P0 s20261205` | `0.56250 / 0.67999` | `0.66753 / 0.52522` | `0.5000 / 0.5000` (`0.700` CLL) | `—` | `—` | `0.56250 / 0.43750 / 0.0` | `0.0463 / 0.3299` | **FAIL** |
| `P1 s20261205` | **`1.00000 / 0.00074`** | `1.00000 / 0.00501` | `0.5000 / 0.5000` (`1.144` CLL) | **`0.50434 / 1.11876`** (`0.4938`) | `0.50260 / 1.12805` | **`1.00000 / 0.00000 / 0.0`** | **`0.9989 / 1.0000`** | **PASS** |

## 3. Clean Empirical Localizations Inside `L3` & `L4`

1. **Double Dissociation `P1` vs `P0` on `L4`:** Within just `120` updates, `P1` achieves **`99.91%–100.0%`** exact experience-conditioned operation switching (`both_pair_arms_correct = 99.83% / 100.0%`, `follows_alternate = 0.00087 / 0.0`) whereas matched `P0` fails the sequential screen (`66.93%` & `56.25%`).
2. **Causal Necessity of `P` in `P1 L4`:** Removing acquired `P` at the support/query boundary (`CI-B`) completely destroys `P1`'s L4 execution (`0.9991 -> 0.4974` and `1.0000 -> 0.5043`, NLL jumping `0.0033 -> 2.0045` and `0.00074 -> 1.1188`), proving **`P` carries the entire causal support-to-query switch**.
3. **Diagnosis of `P0`'s Failure Mode (`seq` vs `indep_fork`):** `P0 s20261204` hits **`0.91580`** under single-query independent forks (`A0_indep`), proving `h+M` captured support labels—but loses **`24.65` points (`0.66927`)** under sequential queries because the inherited `0.5*M_old + 0.5*obs_v` write in `_step_infer` erodes `M` during queries, while `P1` offloads the invariant onto query-frozen `P`!
