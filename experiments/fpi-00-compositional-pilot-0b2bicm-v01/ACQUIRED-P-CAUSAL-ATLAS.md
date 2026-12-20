# FPI-00 Stage 0B.2B-I-CM — Acquired-P Causal Atlas (`Gate 11`)

Evaluated across `A0` (native), `A1` (no support), `A2` (labels withheld), `A3` (alternate operation), `CI-B` (matched post-support `ZeroP` preserving `h_supp_end` and `M_supp_end`, explicitly recomputing `C_omega` after zeroing `P`), and `CI-C` (`ZeroP` throughout).

## 1. Branch K Causal Table (`TUNE_K`, `1,728` queries)

| Fit | `A0` Acc (`CLL`) | `A2` Acc | `CI-B` Acc (`CLL`) | **`P` Contrib `CIB-A0` (`nat`)** | `A0 vs CIB` TV | Joint `omega` Drop (`A0 -> CIB`) | `A3` Disagree Alt-Follow (`Both Exact Ep`) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `K_M00_s20261204` | `0.3160` (`1.1154`) | `0.3085` | `0.3177` (`1.1050`) | `-0.0104` | — | N/A | `0.3162` (`0.0000`) |
| `K_M01_s20261204` | `0.3947` (`1.0764`) | `0.3079` | `0.3206` (`1.1080`) | **`+0.0316`** | — | `0.009 -> 0.000` (`mean drop 0.139`) | `0.3799` (`0.0000`) |
| `K_M10_s20261204` | `0.4149` (`1.0674`) | `0.3183` | `0.3403` (`1.0984`) | **`+0.0311`** | — | `0.102 -> 0.000` | `0.3799` (`0.0000`) |
| **`K_M11_s20261204`** | **`0.6343`** (`0.7285`) | `0.3304` | **`0.3594`** (`1.0982`) | **`+0.3697`** | **`HIGH`** | **`0.444 -> 0.000` (`mean drop 0.233`)** | **`0.6367`** (**`0.1111`**) |
| `K_M00_s20261205` | `0.3160` (`1.1125`) | `0.3183` | `0.3090` (`1.1023`) | `-0.0101` | — | N/A | `0.3118` (`0.0000`) |
| `K_M01_s20261205` | `0.3941` (`1.0738`) | `0.3137` | `0.3160` (`1.1051`) | **`+0.0313`** | — | `0.009 -> 0.000` (`mean drop 0.161`) | `0.3721` (`0.0000`) |
| `K_M10_s20261205` | `0.3252` (`1.1007`) | `0.3432` | `0.3171` (`1.0988`) | `-0.0019` | — | `0.000 -> 0.000` | `0.3476` (`0.0000`) |
| **`K_M11_s20261205`** | **`0.5515`** (`0.8119`) | `0.3137` | **`0.3403`** (`1.0987`) | **`+0.2868`** | **`HIGH`** | **`0.333 -> 0.000` (`mean drop 0.252`)** | **`0.5756`** (**`0.0370`**) |

## 2. Branch R & Causal Interpretation

- Across ALL `8` models on `TUNE_R` (including `K_M11`), `CI-B` stays within `[-0.0130, +0.0007]` nats of `A0` (`0` causal `P` benefit on arbitrary rank-`5` support).
- On `TUNE_K`, **`K_M11` relies decisively on acquired fast matrix `P`:** zeroing `P` alone at support end (`CI-B`) while keeping `h_supp_end` and `M_supp_end` intact completely collapses `joint_omega_exact` from `0.4444 / 0.3333` down to **`0.0000`** (`P` carries virtually the entire unfamiliar rule representation; `CI-C` matches `CI-B` at `0.3495 / 0.3438`).
