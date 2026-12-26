# HEPAR-Ω-v2 — Frontier Hillclimb, Bandit Rescue & 3-Way Equal-Byte Regeneration

- **Campaign:** `ginger-kitsune-odin-lab-v01` / `hepar-omega-v2`
- **Parent:** `hepar-a001` (preserved unchanged)
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Ocellus ABI slots used:** `0`
- **Hygiene:** `HPR_V2_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`
- **Binary:** `C:/orraea-odin-target/hepar/v2/hepar_omega_v2.exe` (`417,792` B, SHA-256 `0eb7c014065eebbb3bc402c19f2337a56b7c5ba9ed0a03c16b38fe4b76692ff1`)
- **Determinism:** `HPR_V2_DET_OK` (`HPR-V2-RECEIPT.json`, SHA-256 `427b70c5738e453bdf0b75b93d13610eb1bdcb0c9e68b847569320af2b4c6d3e`)

## Python Hillclimb Lineage (`python_hillclimb/hepar_hc.py`, `hepar_hc_results.json`)

- **AST watchdog:** `HeparV2Kernels: zero_float=0 | zero_div=0`.
- **HC1 Bandit (73,728 choices, fee=+1, Python MT RNG):**
  - `p02_fail`: `stable=263.40(0) | slow=250.43(0) | fast=275.01(0) | all8=444.06(0) | wins=0/256`
  - `always_shelf` (fee=0): `236.75 / 237.04 / 237.04 / 430.12 | wins=0/256`
  - `rand_eps_1_16`: `253.08(0) | 248.14(0) | 252.90(0) | 437.92(1) | wins=1/256`
  - `shelf_anchor_mw`: `245.98(0) | 243.09(5) | 245.34(0) | 438.81(2) | wins=7/256`
  - `hedge_disc_int` (rejected): `424.58(0) | 419.51(0) | 419.71(0) | 469.88(0) | wins=0/256`
  - `drift_shelf` (winner): `237.75(0) | 238.04(0) | 238.04(0) | 432.05(10) | wins=10/256`
- **HC2 3-Way Regeneration (`S_8` shifted, 128 trials):**
  - `8 B`: `105/128` unique, `23` ambiguous, `0` silent wrong
  - `12 B`: `126/128` unique, `2` ambiguous, `0` silent wrong
  - `16 B` / `24 B`: `128/128` unique, `0` ambiguous, `0` silent wrong

## Native Odin Results (`HPR-V2-RECEIPT.json`, SplitMix64 RNG)

### `omega01_bandit_73728` (vs `best_fixed_x100=[23690, 23683, 23683, 42739]`)

| Controller | `stable_half` | `slow` | `fast` | `all_eight` | `wins/256` |
| --- | ---: | ---: | ---: | ---: | ---: |
| `p02_fail` | `263.58` | `251.12` | `274.78` | `445.88` | `1/256` |
| `rand_eps_1_16` | `253.79` | `247.22` | `254.04` | `440.77` | `1/256` |
| `shelf_anchor_mw` | `245.95` | `242.28` | `245.81` | `439.01` | `6/256` |
| `hedge_disc_int` (rejected) | `422.54` | `416.73` | `424.35` | `470.85` | `0/256` |
| `always_shelf` (fee=0) | `236.90` | `236.83` | `236.83` | `430.01` | `0/256` |
| **`drift_shelf` (winner)** | **`237.90`** | **`237.83`** | **`237.83`** | **`433.15`** | **`10/256`** |

### `omega02_equal32b_regen` (Equal `32 B` External Archive, `S_8` Coordinate Shift)

- **State Archive (`32 B` LUT, no gauge tag):** `0/8` shifted match (1 organ capacity).
- **Recipe Archive (`8 x 4 B` canonical `(a,b,c)` + gauge tag):** `8/8` shifted match (8x capacity; fails if a dependency edge is severed).
- **Experience Archive (unannounced `S_8` shift, `128` trials each):**
  - `8 B`: `108/128` unique, `20` ambiguous, `0` silent wrong
  - `12 B`: `128/128` unique, `0` ambiguous, `0` silent wrong
  - `16 B`: `128/128` unique, `0` ambiguous, `0` silent wrong
  - `24 B`: `128/128` unique, `0` ambiguous, `0` silent wrong

## Benchmarks (`HPR-V2-BENCH.csv`, single-host wall-time)

- `bandit_5ctrls_73728`: `272,538,300 ns` *(filename label kept from initial 5-controller run; executed all 6 controllers including `drift_shelf`)*
- `regen_3way_equal32b`: `839,500 ns`

## Honest Findings

- `drift_shelf` eliminates the catastrophic exploration tax of `p02_fail` (`-25.68` stable, `-13.29` slow, `-36.95` fast, `-12.73` all8) and wins `10/256` streams in both Python and Odin. It still pays its `+1.00` decision fee on pure twin streams, so no controller is promoted or declared universally superior to retrospective fixed `Shelf`.
- `hedge_disc_int` (rejected) over-sampled the `1066` `cheap` arm without IPS importance weighting.
- Note minor RNG difference: Python used Mersenne Twister (`Random(88000+i)`), Odin used SplitMix64 (`88000+i`).
- Exploratory single-host AI-only self-audit; qualification remains `HOLD`.
