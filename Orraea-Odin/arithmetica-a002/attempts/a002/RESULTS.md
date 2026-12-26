# ARITHMETICA-a002 — Results (Final Unified Charter + `AR2-ADDENDUM-X`)

- **Campaign:** `ginger-kitsune-odin-lab-v01` · **Attempt:** `arithmetica-a002` (`a002`)
- **Authority / Qualification / Review:** `proposed` · `HOLD` · `ai_only_self_audit` · **Behavioral Passing Gates:** `0`
- **Vessels:** `Uni`/`Victy` (`4 KiB`) + `Ophione-R1`/`Tenaea-R1`/`Zenia-R1` (strictly frozen `16,384 B` Rung 1 — **ZERO 32 KiB expansion**)
- **Total Corpus:** `115,712` episodes (`7,405,568` B = `7.0625 MiB`, `AR2_Episode_Rec_64` = `64 B`)
- **Throughput (16T, `-o:speed -microarch:native`, bounds checks ON):** `run1 = 154.771 ms` (`185.36 ms` wall), `run2 = 136.199 ms` (`165.16 ms` wall, **`849.6k eps/s`**)
- **Gates (`AR2-G0`–`AR2-G4`):** `float=0 do=0 ocellus=0 hot_divmod=0`; `3/3` Odin tests (`242.9–268.2 µs`); `MEM leaks=0 bad_frees=0`; `1T==16T` (`6/6`); `RUN-01==RUN-02` (`7/7` SHA-256); `mother_ok = 115,712/115,712` (`e1adacbf…`); quad-boot (`ophione-r1`, `tenaea-r1`, `zenia-r1`, `arithmetica-a001` pack) `rb=0 sc=0 hd=0`; `ORACLE_OK=True` (`b1_fa=0 b2_nq_bad=0 b3_mm=0 b4_mm=0 b4_tors=4096 b5_bad=0 b6_corrupt=0/3072`); Cold-H `H=0/1/32` (`rb=0 sc=0 hd=0`), tamper `3/3`, byte-flip `exit=4`; custody `907/907` across `246` exact dirs (`added=0 removed=0 changed=0`), `G:` untouched.

## Wave I · Hidden Algebra (`57,344` eps · `3.50 MiB` · 100% Zero-Float Even in Fixtures)

### B1 · `LATENTIA` — Dormant-Mode Accumulation (`16,384` eps)

| World | `Single_Traj_BM` (cert, deg/true) | `PolyLCM_Accum` (cert, deg, fa) | `NOESIS_Pullback_Closure` (cert, deg, qs) | `Oracle` (cert, deg) |
| --- | --- | --- | --- | --- |
| `Tribonacci_2Mode_LCM` | `0/1024` (`2/3`) | **`1024/1024`** (`3`, `0`) | **`1024/1024`** (`3`, `0`) | `1024/1024` (`3`) |
| `Quad_4Mode_Split_LCM` | `0/1024` (`2/4`) | **`1024/1024`** (`4`, `0`) | **`1024/1024`** (`4`, `0`) | `1024/1024` (`4`) |
| `RepeatedRoot_Jordan_Ctrl` | `0/1024` (`2/3`) | **`1024/1024`** (`3`, `0`) | **`1024/1024`** (`3`, `0`) | `1024/1024` (`3`) |
| `Permanent_KerC_Invisible_Trap` | `0/1024` (refused) | `0/1024` (refused, `0` fa, `1024` qs) | `0/1024` (refused, `0` fa, `1024` qs) | `0/1024` (refused) |

### B2 · `PALINODE + POLYPHASE` — Exact `isqrt` Ground Truth & Per-Fiber Accounting (`20,480` eps)

- Exact `isqrt` inequality verified for `c ∈ {1, 2, 3}`, `n ∈ [1..255]`; adjacent-convergent bracket verified for `[0;1,2,3,4,...]`.
- `NonQuad_Explicit_ak`: **`5,120/5,120` `REFUSED_UNSUPPORTED_LOCK` + `Question_Seed_16`** (`0` violations, zero universal-impossibility claims).
- Mean heldout hits (`/48`): `Golden_c1`: `Raw_BM=42.83`, `Polyphase/IntervalEye=25.70`, `Unknown_Intercept=24.86`, `Sham=25.34`. `Silver_c2_m2`: **`Polyphase/IntervalEye=25.00`**, `Unknown_Intercept=24.19`, `Raw_BM=20.36`, `Sham=15.07`. `Bronze_c3_m3`: `Raw_BM=31.66`, `Polyphase/IntervalEye=28.41`, `Unknown_Intercept=26.86`, `Sham=30.33`.
- **Per-fiber reference (`AR2-SUMMARY.json`):** `Golden_c1` `[(48, 48, 24)]`, `Silver_c2_m2` `[(24, 24, 13), (24, 24, 11)]`, `Bronze_c3_m3` `[(16, 16, 9), (16, 16, 5), (16, 16, 7)]`.

### B3 · `DIOPHANTIA` — Failed-Order Group Structure (`20,480` eps)

| `N = p·q` | `(a, b)` gap | `φ(N)` | `fails` | `Λ_fail` | `λ` | `λ/Λ_fail` | `Pr(fail)` Exact | `Exhaustive` | `Sampled_16` ok | `Sampled_64` ok | `Sat_Guard` |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `21 = 3·7` | `(1,1)` `0` | `12` | `6` | `6` | `6` | `1` | `0.500000` | **`1024/1024`** | `858` | `1023` | `1024` ref |
| `15 = 3·5` | `(1,2)` `1` | `8` | `2` | `2` | `4` | `2` | `0.250000` | **`1024/1024`** | `0` | `0` | `1024` ref |
| `85 = 5·17` | `(2,4)` `2` | `64` | `6` | `4` | `16` | `4` | `0.093750` | **`1024/1024`** | `597` | `982` | `1024` ref |
| `51 = 3·17` | `(1,4)` `3` | `32` | `2` | `2` | `16` | `8` | `0.062500` | **`1024/1024`** | `0` | `0` | `1024` ref |
| `291 = 3·97` | `(1,5)` `4` | `192` | `6` | `6` | `96` | `16` | `0.031250` | **`1024/1024`** | `107` | `368` | `1024` ref |

## Wave II · Hidden Geometry (`36,864` eps · `2.25 MiB` · External `float64 → Q16` Fixture Labeled)

### B4 · `CHRONOSPECTRA + BINOMIA` (`16,384` eps)
- **`Exact_F257_QuadPhase`:** `AddDiff_BM` collapsed (`1.37/16`, `52/1024`); zero-log **`MultDiff_D2_Binomia`** (`64` billed), **`BoundedError_Guard`** (`48` billed), and **`Demod_RefPhase`** (`128` billed) hit **`1024/1024` exact `16/16`**. Torsion ambiguity (`a ≡ a' mod 128` under `D²`) flagged separately on **`4,096/4,096`** episodes.
- **`Bounded_Q16_ComplexChirp`:** `MultDiff_D2_Binomia` / `BoundedError_Guard` `MAE = 48.21 Q10` (`width=64.21`) vs `AddDiff_BM` `83.39 Q10`.
- **`HardyZ_Complex_vs_Real`:** Complex pair rotation `MAE = 27.59 Q10` vs `AddDiff_BM` `44.16 Q10`.
- **`RealOnly_Aperture_Wall`:** **`4,096/4,096` honest refusals** (`MAE = 227.43 Q10`).

### B5 · `LOGOSPECTRA + GEMINI` — `2×2` Factorial & Spectral Gate (`20,480` eps)
- **Zero-sqrt 4-inequality unit-circle gate (`20,480/20,480`):** `(0, +1)` **AUTHORIZED**, `(-6, +11)` **REFUSED** (`bound_ok=false`), `(0, +3)` **REFUSED** (`disc_ok=false`).
- **`Synthetic_K2_K4_Autonomous`:** `1-step = 0.0000`, `autonomous = 0.0000` Q10 MAE across all 4 arms.
- **Common physical output unit MAE (Q10, `1-step / autonomous`):**
  - `A (x / None)`: `Lag1 = 1701.6 / 4289.0`, `AR4 = 2732.7 / 4844.6`, `GEMINI_K2 = 7218.1 / 5777.0`
  - `B (x / x^{-1/2})`: `Lag1 = 1706.0 / 4292.6`, `AR4 = 2693.3 / 4753.7`, `GEMINI_K2 = 7071.1 / 5651.8`
  - `C (log x / None)`: `Lag1 = 1666.9 / 2758.7`, `AR4 = 1776.8 / 2418.5`, `GEMINI_K2 = 3227.2 / 2806.0`
  - `D (log x / x^{-1/2})`: **`Lag1 = 1654.6 / 2708.3`**, **`AR4 = 1761.3 / 2381.9`**, `GEMINI_K2 = 3191.7 / 2756.6`

## Wave III · Developmental Cooperation (`21,504` eps · `1.3125 MiB`)

### B6 · `CHORUS` & Dependency-Woken `ANASTASIS` (`0 / 3,072` corrupt writes)
- **Three-tier taxonomy (`aux_tag`):** Tier `0` (virgin) `3,072` · Tier `1` (answer-only) `3,072` · Tier `2` (proc/sham/indep/lossy) `9,216` · Tier `3` (reconstruction faculty) `6,144`.
- **`Direct_Zenia_to_Ophione` / `Indirect_2Hop_Z_T_O` (Tier 3):** `16.0` reachable, **`6.0/6.0` awakened**, `0.0` scars (`rent=12` / `20`).
- **`Answer_Only_Transfer` (Tier 1) & `Sham_MatchedFootprint` (Tier 2):** `0.0` reachable, `0.0` awakened, **`16.0` scars**.
- **`Independent_Discovery` (Tier 2, `12.0` reachable, `4.0` aperture scars, `rent=32`):** **`DepWoken_D_cap_C = 6.00/6.00`** vs `Random_Reopen = 4.52/6.00` vs `Periodic_Reopen = 4.00/6.00` under matched budget `6`.
- **`Lossy_Incompat_SYZYGY_Ctrl`:** **`0 / 3,072` corrupt writes**.

## Block SHA-256 Digests (`RUN-01 == RUN-02 == 1T == 16T`)

- `ar2_b1.bin`: `68f9f44da78869f6202d41a495191b40a557d4782e4a26df6854e7f5c1ec11b5`
- `ar2_b2.bin`: `5210daa009e4af9727fce8f2b25b696ebc153cbc9583f165546ba20e0d59ca19`
- `ar2_b3.bin`: `4954bc2c5162dc5c5ba99beb8153506f096c1b165833ed78c7f5f53d47d6c863`
- `ar2_b4.bin`: `d84a90cf4c3e52e4918a271ab46446a2ab183fb0cd61c3c280b27ac450ff2651`
- `ar2_b5.bin`: `894fb9e4195c1ea3e842ca884f1bd1c063a76e2397da746f8ea70e94b4373fd2`
- `ar2_b6.bin`: `70b7aed6b477b16e06af567a62820ae5823fe276b492208799dff6d0b966b207`
- `AR2-SUMMARY.json`: `0eae7f0b48a55ad91f4383d6de9d64f4713082f4cd924ed6789b80aa6086b87a`
