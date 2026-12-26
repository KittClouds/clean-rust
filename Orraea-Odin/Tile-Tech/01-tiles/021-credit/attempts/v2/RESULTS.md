# CREDIT-Ω-v2 — Frontier Hillclimb & Native Odin Verification

- **Campaign:** `ginger-kitsune-odin-lab-v01` / `credit-omega-v2`
- **Parent:** `credit-a001` (preserved unchanged)
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Ocellus ABI slots used:** `0`
- **Hygiene:** `CRD_V2_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0`
- **Binary:** `C:/orraea-odin-target/credit/v2/credit_omega_v2.exe` (`443,904` B, SHA-256 `52765f7e1bef5fe4c3859fe64aa7242fde5d02dd099ce18c4c2a3d4d7372a7d4`)
- **Determinism:** `CRD_V2_DET_OK` (`CRD-V2-RECEIPT.json`, SHA-256 `3bc34d8e45511507510fd0b8ff0ff67422ab7e1ca0c056bdfb0150ba3b6eedd2`)

## Python Hillclimb Lineage (`python_hillclimb/credit_hc.py`, `task-13037.log`)

- **HC1 Ternary `iDFA` (2-layer + Deep 3-layer):**
  - `Base H=48 m=12 th=24/12 n=0%`: `240/256 (93.8%)`, `LastSkip=23.4%`
  - `HC-a H=64 m=16 th=24/12 n=0%`: `222/256 (86.7%)`, `LastSkip=19.1%`
  - `HC-b H=64 m=20 th=28/14 n=0%`: `234/256 (91.4%)`, `LastSkip=19.9%` (`n=10%`: `228/256 (89.1%)`, `LastSkip=15.6%`)
  - `HC-c H=64 m=24 th=32/16 n=0%`: `198/256 (77.3%)`, `LastSkip=0.4%`
  - `DEEP 3-Layer iDFA (12->48->32->4)`: `251/256 (98.0%)`
- **HC2 `iFF` Hard-Negative Mining + Q6->Q3 RMSNorm:**
  - `hard_neg=False`: `Joint=233/256 (91.0%)`, `L2_Dir=236/256 (92.2%)`
  - `hard_neg=True`: `Joint=255/256 (99.6%)`, `L2_Dir=254/256 (99.2%)` (winner)
- **HC3 Gauss-Seidel `iPC` Monotonicity Check:**
  - `GS agg=False T=6`: `9555 -> 5994 (+37.3%)`, `mono_viols=0` (winner)
  - `GS agg=True T=6`: `9531 -> 6015 (+36.9%)`, `mono_viols=21256` (rejected)
  - `GS agg=False T=12`: `9627 -> 6201 (+35.6%)`, `mono_viols=0`
- **HC4 Hard Shared-Input `A->B->C` Metaplasticity (8 seeds, no oracle):**
  - `calm=16 res=26 cap=12`: `A 99.9%->82.9% | B=97.9% | C=94.6%` (winner)
  - `calm=12 res=28 cap=15`: `A 100.0%->79.0% | B=97.6% | C=94.8%`
  - `calm=8 res=30 cap=15`: `A 99.9%->79.0% | B=95.5% | C=94.4%`

## Native Odin Results (`CRD-V2-RECEIPT.json`)

| Suite | Metric | Value |
| --- | --- | --- |
| `omega01_iff_hardneg_256` | `rand_joint / rand_dir` -> `hn_joint / hn_dir` | `215/216` -> `251/247` (`98.0% / 96.5%`) |
| `omega02_deep3_idfa_256` | Deep 3-layer `iDFA` test accuracy | `166/256` (`64.8%`) — **gap vs Python `251/256`** |
| `omega03_lc5_shift_256` | `pre` / `self_new` (classes) / `wit_new` (classes) | `141` / `73` (`1/4` collapse) / `163` (`4/4` preserved) |
| `omega04_ipc_gs_8_16_48` | Deeper `8->16->48` Gauss-Seidel `iPC` error / `mono_viols` | `32121 -> 23832` / `mono_viols=0` |

## Benchmarks (`CRD-V2-BENCH.csv`, single-host wall-time)

- `iff_rand_plus_hardneg`: `172,280,500 ns`
- `deep3_idfa_45ep`: `31,866,600 ns`

## Honest Findings & Open Follow-Up

- **Accepted wins:** Hard-negative mining lifts native `iFF` from `215/216` to `251/247`; witness-anchored LC5 shift avoids 1-class collapse (`1/4 -> 4/4`, `73 -> 163/256`); deeper `8->16->48` Gauss-Seidel `iPC` keeps `mono_viols=0`.
- **Negative / gap preserved:** Native `omega02_deep3_idfa_256` scored `166/256` (`64.8%`) versus Python `credit_hc.py` `251/256` (`98.0%`). Do not claim Python/Odin parity for deep 3-layer `iDFA`; root cause audit (e.g., RNG, initialization, shift/threshold, or epoch count parity) remains open if pursued later.
- Exploratory single-host AI-only self-audit; qualification remains `HOLD`.
