# `SYMBIOGENESIS-P2` — Results (Phase II: Fano `PG(2,2)` vs Random Configs & LIVE Coupled `CAP × SYNAPTOGENESIS`)

- **Campaign / Run / Attempt:** `ginger-kitsune-odin-lab-v01` · `symbiogenesis-p2` · `a001`
- **Status:** `completed` (`proposed` / **`HOLD`** / `ai_only_self_audit`)
- **Live Frozen Donors (100% untouched):** `cap-frozen` (`080-cap-frozen`), `synaptogenesis-frozen` (`081-synaptogenesis-frozen`), `credit/src.crd_clamp`.
- **Verification:** `STATIC_SCAN float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0` · `odin test src` **`3/3` (`204.8587ms`, `0` leaks, `0` warm allocs)** · `run1 == run2` SHA-256 `74b06007748df040fcdbc6487f755cfedb995146e1a19618f4a98dbbbdd683c1` (`FINAL_RECEIPT_ROOT=0x484bfa7a7d25277e`, `29` configs) · **`P2_ORACLE_OK=True`** (`10/10` checks).

## 1. Experiment A — `PG(2,2)` Fano Plane vs `24` Random `7`-Node Configs

| Config | Edges | Diam | Pairs | `PG(2,2)` | `Static / 21` | `Plastic / 21` | Rewires | `NL_Bit` | **`MsgB`** |
| --- | ---: | ---: | ---: | :---: | ---: | ---: | ---: | ---: | ---: |
| **`FANO_HYPER`** | 21 | 1 | **21/21** | **`true`** | **21/21** | **21/21** | **0** | 60.12% | **56 B** |
| `FANO_DRAWING` | 15 | 2 | 21/21 | `false` | 21/21 | 21/21 | 0 | **100.00%** | 98 B |
| `WHEEL_7` | 12 | 2 | 21/21 | `false` | 21/21 | 21/21 | 0 | **100.00%** | 82 B |
| `RING_7` | 7 | 3 | 14/21 | `false` | 14/21 | 21/21 | 45 | 70.83% | 72 B |
| `K7_CEILING` | 21 | 1 | 21/21 | `false` | 21/21 | 21/21 | 0 | **100.00%** | 129 B |
| `RANDOM_HYP3` (×12 avg) | ~14 | 2 | **14.25/21** | `false` | **14.25/21** | **20.92/21** | 37.5 | ~60% | ~70 B |
| `FANO_MUTANT` (1–4 muts) | 14–18 | 2 | **16.50/21** | `false` | **16.50/21** | **21.00/21** | 6–24 | 55–61% | 58–65 B |
| `RANDOM_REG4` (×8 avg) | 14 | 2 | 21.00/21 *(full nbrhd)* | `false` | — | — | — | — | — |

- **`FANO_HYPER` (`PG(2,2)`) achieves `21/21` (`100.00%`) static pairwise coverage in the minimum `56 B` (`2.30×` smaller than `K_7` `129 B`, `1.75×` smaller than `FANO_DRAWING` `98 B`).**
- **Plastic rewiring closes the random gap:** `RANDOM_HYP3` jumps `14.25 → 20.92 / 21` (`99.6%`) across `37.5` mean rewires; `FANO_MUTANT` jumps `16.50 → 21/21`.

## 2. Experiment B — LIVE Coupled `cap-frozen` × `synaptogenesis-frozen` (`8` Paired Seeds)

| Arm | `A1_End` | **`B1_10%`** | `Ret1_A` | `Ret_B2` | `Ret2_A` | **`CAP_P1`** | **`CAP_P2`** | **`CAP_P3`** | `PackB` | `Rev/Wak` | `Drft` | `StructB` |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `PLAIN_UNREG` | 100.00% | 93.75% | **83.59%** | **76.56%** | **83.85%** | — | — | — | 0.0 | 0/0 | 0 | 712 B |
| `SYNAPTO_ONLY` | 100.00% | **98.63%** | 77.34% | 74.22% | 80.21% | — | — | — | 0.0 | 0/0 | 0 | 4,416 B |
| `CAP_ONLY` | 100.00% | 93.75% | **83.59%** | **76.56%** | **83.85%** | **0.000** | **0.773** | **0.000** | **52.0 B** | 29/16 | **0** | 1,752 B |
| **`COUPLED_CAP_SYNAPTO`** | 100.00% | **98.63%** | 77.34% | 74.22% | 80.21% | **0.000** | **0.773** | **0.000** | **52.0 B** | **29/16** | **0** | **5,456 B** |

- **Dual competence preserved cleanly with ZERO interference:** `COUPLED_CAP_SYNAPTO` keeps **`98.63%`** noise immunity (`+4.88 pp` vs `PLAIN_UNREG`), **`80.21%`** second return accuracy, **`CAP` unseen MAE `0.000 / 0.773 / 0.000`** (`PackB = 52.0 B`, `29` reversals, `16` wakes), and **`0` conservation drift** in **`5,456 B`** exact combined static struct footprint (`4,416 B` `Ctx_Bank` + `1,040 B` `Cap_Model`).
