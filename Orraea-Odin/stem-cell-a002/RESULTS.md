# STEM-CELL-A002 · Morphogenesis: Raw Inputs, Shared Material — Results

- **Campaign / Attempt:** `stem-cell-v01` / `stem-cell-a002`
- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **TwinTsugi Used:** **NO** (`twintsugi_hits = 0`)
- **Donor Custody Verified:** `gmn-a001` (`16/16` unchanged) · `stem-cell-a001` (`14/14` unchanged) · `granularia-a001` read-only
- **Runtime, Hygiene & Oracle:** `1,856 ms` / `2,133 ms`, `908,091,576` ops, `STATIC_SCAN`: `float_hits=0 do_hits=0 src_div_hits=0 src_mod_hits=0 twintsugi_hits=0`, `odin test`: **1/1 PASS** (`8.80 s`, `0` leaks), `max_lerr = 0`, `total_neg_clamps = 0`, `total_eval_scars = 0`, `total_wave_leaks = 0`, dual-pass byte-identical `origin_root = 0x1ff12120733956d0`, Python 3 oracle **`STEM_CELL_A002_ORACLE_OK = true` (6/6)** (including exact `fractions.Fraction` rational proof `Gamma_rat = 0` vs `Gamma_int = -8`).

---

## Locked Predictions Scoreboard (`P1`–`P4`)

| ID | Lacey's Prediction | Verdict | Measured Witness |
|---|---|---|---|
| **P1** | Nonlinearity before individual memory (frozen integer raw-port expresses `XOR` with `b = 0` while linear ref fails) | **CONFIRMED** | `M0_LINEAR`: `Gamma_rat = 0`, `0/2048` `XOR`; `M3_FRZ_INT`: `K_WIT_XOR` gives `z = [0, 4, 4, 0]`, `Gamma_int = -8`, **`XOR = true` at `b = 0`**! |
| **P2** | Material differentiation (`0`-bit cells at different locations in shared adaptive tissue acquire ≥ 2 distinct concurrent functions without pre-decoded lanes) | **CONFIRMED** | `H1 (OR, AND)` in ONE continuous `5×5` sheet (`9` shared edges, `0` minterm lanes, `0` banks): **`4/4, 4/4` (`dist = 2`) in `118` rounds**, `mirror_K = (4/4, 4/4)`! |
| **P3** | The consolidation ceiling (every irreversible finite-streak mechanism has an adversarial counterexample) | **CONFIRMED** | ALL 3 irreversible finite-streak rules (`S = 1, 3, 7`) fail `adv_rep` (`5/8`) and `delayed_rare` (`7/8`); `REV_CONF` (`2`b) & `COV_8B` (`8`b) reach `8/8`. |
| **P4** | Volatile material memory (persistent wave enables ≥ 1 zero-bit temporal faculty that vanishes when flushed) | **CONFIRMED** | Causal light-cone 1D GMN (`dt = 1`): `delay` **`15/15`** pers vs `8/15` flushed; `coinc` **`15/15` (`3/3` hits vs `0/3` flushed)**; `seq10` `13/15` (`3/3` hits vs `0/3` flushed); running parity honestly needs `b = 1` (`15/15` vs `6/15` `b = 0`). |

---

## Unexpected Discovery: The `M5_TERO` Nonlinearity Explosion (`SC2-G1`)

Matched `2,048`-config substrate elimination sweep on raw-electrode `3×3` grids (2-input `A = 64, t = 32`; 3-input `A = 48, t = 28`):

| Arm | Mechanism | `K_WIT` $\Gamma$ / `XOR` | 2-in Fixed / Enum | `XOR` (Fix / Enm) | 3-in Enum (`/256`) | `PAR` / `MAJ` / `MUX` |
|---|---|---:|---:|---:|---:|---:|
| `M0_LINEAR` | Exact Q16 linear ref | `0` / `false` | `4` / `11` | `0` / `0` | `59` | `0` / `70` / `0` |
| `M1_FLUX_Q` | Integer flux quant only | `-32` (Q4) / `false` | `4` / `12` | `0` / `0` | **`106`** | `0` / `71` / **`2`** |
| `M2_FLR_DM` | Nonlinear floor damp only | `+2` (Q4) / `false` | `6` / `11` | `0` / `0` | `65` | `0` / `100` / `0` |
| `M3_FRZ_INT` | Both `M1 + M2`, frozen | **`-8` / `true`** | `6` / `13` | `0` / `1` | `81` | `0` / `100` / `0` |
| `M4_PHYSIS` | Living gradient PHYSIS | `-4` / `false` | `1` / `6` | `0` / `0` | `20` | `0` / `0` / `0` |
| **`M5_TERO`** | **Living flux-driven TERO** | `-1` / `false` | **`7` / `16`** | **`15` / `39`** | **`159`** | `0` / `86` / **`5`** |
| `M6_HYBRID` | Living HYBRID | `-3` / `false` | `3` / `9` | `0` / `0` | `32` | `0` / `0` / `0` |
| `M7_A001` | A001 16×16 minterm comp. | — | `16` / `16` | — | `256` (Ref) / `8/8` PAR | `8/8` exact |

- **Two major surprises:** (1) Integer flux quantization (`M1`: `106/256`, `2` random `MUX`) delivers nearly `2×` more 3-input nonlinear expressivity than floor damping alone (`M2`: `65/256`, `0` `MUX`), even though both together (`M3`) produce the cleanest frozen `XOR` witness (`z = [0, 4, 4, 0]`); (2) **Living flux-driven `M5_TERO` explodes randomly to `16/16` two-input (`39` `XOR`s, `39×` higher than `M3`!) and `159/256` three-input (`5` `MUX`)**, whereas `M4_PHYSIS` collapses to `6/16` and `20/256` because gradient threshold `ad >= 16` floods the grid to saturation!

---

## Gate Summary (`SC2-G0`, `SC2-G2`–`SC2-G9`)

- **SC2-G0 (A001 Controls):** Exact parity: `ep1 = [1412, 2424, 260, 0, 0]`, `ep2/4 = [1332, 2584, 180, 0, 0]`, 2-bit `1016/1016`, `M7` live GMN `16/16` 2-in + `8/8` `PARITY` (`eval_scars = 0`, `lerr = 0`).
- **SC2-G2 (Expressivity vs Autonomous Acquisition vs Retention):**
  - Expressivity control (`f(00)=0`): `M0_LINEAR = 6/8` (`XOR` impossible) vs `M3 = 8/8` (`b = 1` polarity: `16/16`).
  - Autonomous local acquisition from uniform `K = 32`: `A0_HEBBIAN = 4/8` vs **`A1_LOCAL_3FACTOR = 8/8`** (`XOR` acquired in `1,103` steps; `b = 1`: `16/16`); 3-input `3×3` raw-port: `MAJORITY = true`, `PARITY/MUX = false`.
  - Retention of acquired `M3` functions: `1/8` survive 8 living `.PHYSIS` queries, `1/8` survive 8 living `.HYBRID` queries, `3/8` survive 16 quiet decay ticks.
- **SC2-G3 (Shared Continuous `5×5` Tissue Morphogenesis, `M5_TERO` dynamics, `0` minterm lanes, `0` banks, `0` task IDs):**
  - `N = 1` (`XOR`, `b = 0`): **`true` (`854` rd)** · `H0 (OR, OR)`: **`true` (`2` rd)**
  - **`H1 (OR, AND, b = 0)`**: **`true` (`dist = 2`, `118` rd, `9` shared edges)**
  - **`H2 (XOR, XNOR)` (co-localized at `(1, 2)`)**: `b = 0` → `false` (`[2, 2]`) · **`b = 1` (`REG_1B_POL`) → `true` (`dist = 2`, `619` rd, spontaneous `m0 = 0, m1 = 1`!)**
  - `H3 (PAR, MAJ, b = 0)`: `false` (`[4/8, 6/8]`) · `H4 (MUX, PAR, b = 0)`: `false` (`[7/8, 5/8]`) · `H5 (4-cell, b = 0)`: `false` (`[3, 3, 2, 2]`) · `N = 8`: `0/8` simultaneous exact (honest 40-edge continuous crowding wall!).
- **SC2-G4 (Critical 5-Way Transplantation Matrix):**
  - **`H1 (OR, AND, b = 0)` — Pure Material Differentiation:** `base = (4,4)`, `swap_state = (4,4)` (unchanged), **`swap_pos = (4,4)` (SWAPS)**, `reset_K = (3,3)` (destroys!), `transp_K = (4,4)` (transfers to virgin cells!), **`mirror_K = (4,4)` (SWAPS functions without moving cells!)**.
  - **`H2 (XOR, XNOR, b = 1)` — Pure Individual × Material Interaction:** `base = (4,4)`, **`swap_state_c0_f1 = 4/4` (SWAPS `XOR ↔ XNOR` via `m0 ↔ m1`!)**, `swap_pos = (0,0)`, `reset_K = (3,3)` (destroys `XOR`!).
- **SC2-G5 (Regulatory Algebra Orbits $\mathcal{O}_T(f)$):**
  - `T_POL` (`1`b, inv): `2.0` (`max 2`) 2-in / `2.0` (`max 2`) 3-in
  - `T_PERM` (`1`b, inv): `1.5` (`max 2`) 2-in / `2.8` (`max 3`) 3-in
  - `T_INHIB` (`1`b, non-inv): `1.9` (`max 2`) 2-in / `1.9` (`max 2`) 3-in
  - `T_THR` (`2`b, non-inv): `2.1` (`max 3`) 2-in / `2.4` (`max 4`) 3-in
  - `T_TGATE` (`2`b, non-inv): `1.3` (`max 3`) 2-in / `2.0` (`max 4`) 3-in
  - **`T_POL × T_PERM` (`2`b, inv): `3.0` (`max 4`) 2-in / `5.7` (`max 6`) 3-in** (beats polarity alone by `~2.85×` on 3-in!)
  - `T_BANK` (`1`b A001 control, inv): `2.0` (`max 2`).
- **SC2-G6 (Adversarial Consolidation):** `NO_LOCK` (`0`b): fails `noise = 6/8`; `FIRST_S1` (`1`b), `SAT_S3` (`2`b), `SAT_S7` (`3`b): ALL broken by `adv_rep = 5/8`, `rare = 7/8`, `flip = 0/8`; **`REV_CONF` (`2`b reversible)**: `norm = 8/8`, `adv_rep = 8/8`, `noise = 8/8`, `flip = 8/8`, `rare = 7/8` (1-tick hysteresis); `COV_8B` (`8`b): `8/8` on `adv_rep/rare/noise`, `0/8` on `flip`; `MAT_HYB` (`0`b material-mediated): `8/8` across brief 1-pulse noise and full flips!
- **SC2-G7 (Temporal Memory):** `delay` **`15/15` vs `8/15`** flushed · `coinc` **`15/15` (`3/3` hits vs `0/3` flushed)** · `seq10` `13/15` (`3/3` hits vs `0/3` flushed) · `running parity`: `b = 0` `6/15` vs **`b = 1` `15/15`**.
- **SC2-G8 (Reversal & Disturbance on `H1`):** `H6` niche reversal (`C0: OR→AND`, `C1: AND→OR`): **`(4/4, 4/4)` in `986` rounds** · `H7` living `.PHYSIS` drift: `(4/4, 2/4)` · `H7` `±2` structural perturbation stability: **`22/24` (`91.7%`)**.
- **SC2-G9 (Pareto Frontier):** Full 9-architecture accounting (cell bits, packed/raw permeability bits, volatile wave bits, inherited program footprint, diversity, concurrency, ops, comm energy, teacher bits, acquisition latency) emitted in `sc2_a002_results.json`.
