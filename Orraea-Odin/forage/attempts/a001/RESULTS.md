# FORAGE-a001 — Foundational Zero-Float / Zero-Div-Core Active Verification Tile

- **Campaign:** `ginger-kitsune-odin-lab-v01` / `forage-a001`
- **Tile:** Tile 10 · `FORAGE`
- **Authority:** `proposed` · **Scientific qualification:** `HOLD` · **Review:** `ai_only_self_audit`
- **Ocellus ABI slots used:** `0`
- **Hygiene:** `FRG_HYGIENE float_hits=0 do_hits=0 bright_eye_hits=0 core_divmod=0`
- **Unit tests:** `Finished 4 tests in 2.4108ms. All tests were successful.` (`src/frg_test.odin`)
- **Binary:** `C:/orraea-odin-target/forage/a001/forage_a001.exe` (`545,792` B, SHA-256 `3e3c33fe507940d9690fe85718cb66adb6b1a67411d517f2f325c3ff689dcd6f`)
- **Determinism:** `FRG_DET_OK` (`FRG-A001-RECEIPT.json`, SHA-256 `6f948fd57cf27bbfbc303ff94a86b100ef815030ac88f35d71d4631f037630d6`)
- **Cold-H Verification (`abi=0x00020500`, `reopen_bytes=0 sha_checks=0 handles=0`):**
  - `H=0`: write `inc_w=1`, verify `inc_r=2`, tamper `snap_ok=false`, digest `54bda0430f46d80f`
  - `H=1`: write `inc_w=2`, verify `inc_r=3`, tamper `snap_ok=false`, digest `54bda0430f46d80f`
  - `H=32`: write `inc_w=33`, verify `inc_r=34`, tamper `snap_ok=false`, digest `54bda0430f46d80f`
  - Byte-flip refusal: `FRG_COLD_BYTEFLIP_REFUSED exit=4`

## 64 B Aligned Structs (`ocellus_slots=0`)

`Frg_Mother_64`, `Frg_Receipt_64`, `Frg_State_64`, `Frg_Cusum_64` — all `#align(64)` with compile-time `#assert(size_of(...) == 64)` and `test_frg_structs_64b_and_zero_ocellus`.
Core ROM: `POW2_BASE_Q16` / `POW2_NSLOPE_Q16` (128 B total) and `frg_pow2_neg_q16`.

## Native Odin Bug-vs-Fix Results (`FRG-A001-RECEIPT.json`)

| Pitfall / Suite | Bug / Baseline | Fix / Winner |
| --- | --- | --- |
| **Bug 5 · Dual-Huber Frozen-Baseline CUSUM** (`huber_f=28, h_fast=64, slack_f=8, huber_s=16, h_slow=72, slack_s=3.5` bits Q8) | Fixed-low (`k=5, h=36`): `120/120` FP on 2-tick 100% blackouts (`30/30` calm 18% FP). Fixed-high (`k=16, h=36`): `120/120` blackout FP, **`0/30`** on `2%->12%` drift. | Dual-Huber Adaptive: **`0/120`** FP (`[0,0,0,0]` across `0%, 2%, 10%, 18%` bases), **`30/30`** drift detection, **`30/30`** 512t linear ramp detection (`post34_fp=16/30` with immediate re-lock — addressed in `v2` HC1). |
| **Bug 6 · Excursion-Scoped Mirror** (`sf_q8 > 0`, `al == 3`, 50 trials) | Lag-1 `recent4` (pre-shock calm tick inside window at first alarm): **`9/50`** abrupt inversion catch (`0/50` FP on 50% shift). Note: post-update `recent4` at `h_fast=64` coincided with `exc_cnt=4` (`50/50`). | Excursion-scoped `sf_q8 > 0` mean: **`50/50`** abrupt inversion catch, **`0/50`** FP on 50% shift. |
| **Bug 7 · `AF2` Soft-Minimax V2** (`K=16, A=32, 120` trials, `pen_q12=24576/14336/10240`) | `n=0%` (`B=8/12/16/20`): Hard `[120,120,120,120]`, Rand `[115,118,120,120]`. `n=15%`: Hard `[76,76,82,77]`, Rand `[74,84,106,108]`. | Soft-Minimax V2 + visit-diversity: `n=0%` **`[120,120,120,120]`**, `n=15%` **`[90,102,113,116]`** (`+14/+26/+31/+39` over Hard). |
| **Bug 7 · `AF3` Split-Sample 64-bit Verification** (`(err<<8) > mu_q8 + 3072`, 120 trials) | `min(miss)>=3` true-pick FP: `n=0%`: `0/120`, `n=10%`: **`39/120`**, `n=15%`: **`71/116`** (`wrong_caught=4/4`). | Disjoint 64-bit word check: true-pick FP **`0/120` (`n=0%`), `0/120` (`n=10%`), `0/116` (`n=15%`)**; wrong-pick caught **`4/4`**; novel caught **`120/120` (`0%`), `120/120` (`10%`), `119/120` (`15%`)**. |
| **Bug 8 · Single Stuck-Pin Fault** (`K=16, A=32, B=20, n=10%, 120` trials) | Hard: **`9/120`**; Soft without diversity: `94/120`. | Soft-Minimax V2 + visit-diversity: **`111/120`** (extended to 1/2/4 pins + quarantine in `v2` HC2). |
| **`AF4` Economy** (`512t × 20 seeds`, `5%` noise, mirror-aware baselines) | Always: `9712 bp`, `6144` q/seed. Periodic-32: `9593 bp`, `192` q/seed. | Tile 10: **`9875 bp`**, **`536` q/seed** (`11.5×` fewer queries than Always and `+163 bp` higher CleanAcc). |

## Benchmarks (`FRG-A001-BENCH.csv`, single-host wall-time)

| Suite | Elapsed |
| --- | --- |
| `bug5_cusum_blackout_drift_ramp` | `14.97 ms` (`14,967,400` ns) |
| `af2_soft_minimax_sweep` | `12.21 ms` (`12,212,100` ns) |
| `af4_economy_512t_20s` | `63.41 ms` (`63,414,400` ns) |

## Python <-> Odin Parity

Exact match on every single `forage-a001` counter (`Bug 5`, `Bug 6`, `AF2`, `AF3`, `Bug 8`, `AF4`).
