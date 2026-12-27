# STEM-CELL-A004 · Reversible Morphogenesis — Experimental Results

- **Campaign / Attempt:** `stem-cell-v01` / `stem-cell-a004`
- **Authority / Qualification / Review:** `proposed` · **`HOLD`** · `ai_only_self_audit`
- **Source Root:** `C:\code land\clean-rust\Orraea-Odin\stem-cell-a004\`
- **Target Root:** `C:\orraea-odin-target\stem-cell-a004\` (zero writes to `G:`, zero donor modifications)
- **Origin Root:** `0xdb0d1862c6bb962a` | **Dual-Pass SHA-256 (`run1 == run2`):** `e04011b910fca4e2469e5ca87010bc3f6d6a6df4dc3bf4a778cca283f0c90174`
- **Global Invariants:** `max_lerr = 0` · `total_neg_clamps = 0` · `total_stress_ovf = 0` · `total_eval_scars = 0` · `total_wave_leaks = 0` · `g0_all_clean = true`
- **Total Operations:** `245,770,624` (`elapsed = 30.76 s` run1, `34.15 s` run2; `odin test -o:speed`: `2/2` tests passed in `38.97 s` with `0` leaks)

---

## 1. Locked Predictions Scoreboard

| Prediction | Hypothesis | Observed Verdict | Evidence & Scope Boundary |
| :--- | :--- | :---: | :--- |
| **P1** | Irreversible boundaries (`M2`, `M3`) hurt in changing environments (`H2`, `H4`) | **TRUE** | `M2`: `H2=2/4`, `H4 A2=3/4` (censored); `M3`: `H2=2/4`, `H4 A2=1/4` (censored) |
| **P2** | Reversible boundaries beat permanent boundaries under matched resources | **TRUE** *(see nuance)* | `G9` held-out `64`-seed `A->B->A` cycle: `M6 = 362/400` vs `M2 = 196/400`; `G3 H2`: `M7 = 4/4` vs `M1/M2/M3 = 2/4` *(Note: raw `M6` hit `3/4` on `H2` — see `NEGATIVE-RESULTS.md`)* |
| **P3** | Retained-`K` developmental memory yields savings destroyed by `K` ablation | **TRUE** | `256`-seed Crucible: `C1 = 31.2` samples (`D = +0.362`) vs `C0 = 48.9`, `C6 = 36.6`, **`C3 (ablate K) = 52.4` (`D = -0.071`)**, `M4/M5 = 256/256` censored |
| **P4** | Asymmetric Schmitt hysteresis (`form>=11, diss<=3`) reduces noise oscillations/false flips vs symmetric (`8`) | **TRUE** | `4,096`-seed `30%` noise stress: `asym osc=0.0, false=0.0` vs `sym osc=4.4, false=2.3` *(trading `-68‰` tracking lag accuracy)* |

---

## 2. Gate-by-Gate Quantitative Summary

### G0 · Inherited A003 Baseline & Conservation
- `N4_open = 3/4` · `N4_sel = 4/4` · `N8_sel = 8/8` · `Coop_sel (u=160 >= THETA_PORE) = 4/4` · `g0_all_clean = true`.

### G1 · Reversible Transition Verification (`0 -> formed -> dissolved -> reformed`)
| Arm | Phase A (`mem`) | Phase B (`mem`) | Phase C (`mem`) | Formations | Dissolutions | Verified Cycle |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `M3_A003_SELECT` | `26` | `26` | `26` | `26` | `0` | `false` |
| `M4_REV_SYM` | `34` | `32` | `35` | `37` | `2` | `true` |
| `M5_REV_ASYM` | `26` | `25` | `25` | `26` | `1` | `false` |
| `M6_RETAIN_K` | `26` | `25` | `35` | `36` | `1` | **`true`** |

### G2 · Stationary Scaling (`N = 2, 4, 8, 16`) & Identical Epithelium (`H1`)
- **`N = 2`:** `M0..M7, M9 = 2/2`; `M8 = 1/2`.
- **`N = 4`:** `M1..M7, M9 = 4/4` (`k_displacement`: `M6 = 1076`, `M7 = 1051` vs `M3 = 2610`, `M2 = 2450`); `M0 = 3/4`; `M8 = 3/4`.
- **`N = 8`:** `M0 = 5/8`, `M3 = 8/8`, `M6 = 8/8`, `M8 = 5/8`.
- **`N = 16` (`8x32 = 256` nodes, `472` edges):** `M0_OPEN = 8/16 (55/64)` vs **`M6_RETAIN_K = 16/16 (64/64, 161 membranes, lerr=0)`**.
- **`H1` Identical (`OR x 4`):** `M0 = 1/4`, `M3 = 4/4`, `M6 = 4/4`, `M8 = 1/4`.

### G3 & G4 · Compete↔Cooperate (`H2`, `H3`) & Recurrent Environments (`H4`, `H5`, `H7`, `H8`)
| Arm | `H2` (`-> after`) | Seam `mem` | `H2` Novel | `H3` Return | `H4` (`A1 -> B -> A2`) | `T_v -> T_r` | `H5` | `H7` Grad | `H8` Abrupt |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `M0_OPEN` | `3 -> 3/4` | `0` | `3/4` | `1/3` | `3 -> 2 -> 3` | `cen / cen` | `3/4` | `1/4` | `3/4` |
| `M1_PREDEF` | `2 -> 2/4` | `2` | `3/4` | `3/3` | `4 -> 0 -> 0` | `44 / cen` | `0/4` | `2/4` | `4/4` |
| `M2_A003_WALL` | `2 -> 2/4` | `1` | `3/4` | `3/3` | `4 -> 2 -> 3` | `44 / cen` | `3/4` | `1/4` | `4/4` |
| `M3_A003_SELECT` | `2 -> 2/4` | `1` | `3/4` | `3/3` | `4 -> 1 -> 1` | `48 / cen` | `1/4` | `3/4` | `4/4` |
| `M4_REV_SYM` | `2 -> 4/4` | `0` | `4/4` | `3/3` | `4 -> 1 -> 1` | `36 / cen` | `1/4` | `2/4` | `4/4` |
| `M5_REV_ASYM` | `2 -> 4/4` | `0` | `4/4` | `3/3` | `4 -> 1 -> 1` | `48 / cen` | `1/4` | `2/4` | `4/4` |
| `M6_RETAIN_K` | `2 -> 3/4` | `0` | **`4/4`** | `3/3` | **`4 -> 1 -> 4`** | **`48 -> 24`** | **`4/4`** | **`4/4`** | **`4/4`** |
| `M7_BOUNDED_REL` | **`2 -> 4/4`** | `0` | **`4/4`** | `3/3` | **`4 -> 1 -> 4`** | `76 -> 28` | **`4/4`** | `1/4` | **`4/4`** |
| `M8_K_ONLY_MATCH` | `3 -> 4/4` | `0` | `3/4` | `3/3` | `3 -> 0 -> 2` | `cen / cen` | `3/4` | `1/4` | `3/4` |
| `M9_ORACLE_BOUND` | `2 -> 4/4` | `0` | `4/4` | `3/3` | `4 -> 0 -> 3` | `40 / cen` | `3/4` | `2/4` | `4/4` |

### G5 · Developmental Memory Crucible (`256` Seeds per Condition, `A -> B -> A`)
| Condition | Censored | `comp_before` (`/16`) | Mean Samples (uncensored) | Savings `D_A` | Interpretation |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `C0_VIRGIN_M6` | `0/256` | `10.0` | `48.9` | `0.000` | Virgin acquisition baseline |
| `C1_REACQ_M6` | `1/256` | `12.6` | **`31.2`** | **`+0.362`** | **36.2% reacquisition savings from suppressed `K_A`** |
| `C2_DISS_ONLY` | `1/256` | `12.1` | `28.5` | `+0.418` | Forced boundary dissolution isolates retained-`K` speedup |
| `C3_ABLATE_K` | `0/256` | `10.0` | **`52.4`** | **`-0.071`** | Erasing `K -> K_INIT` destroys all reacquisition advantage |
| `C4_ABLATE_S` | `1/256` | `12.6` | `34.5` | `+0.295` | Extreme `S` still leaves intact `K_A` (`-0.067` slower re-dissolution vs `C1`) |
| `C5_SCRAMBLE_K` | `92/256` | `10.0` | `91.4` | `-0.869` | Spatial geometry of `K_A` is causally essential |
| `C6_UNRELATED_M6` | `0/256` | `10.3` | `36.6` | `+0.252` | Unrelated history transfers shared row-gradient boost, still slower than `C1` |
| `C7_POS_CTRL` | `0/256` | `15.8` | `0.0` | `+1.000` | Control before `B` |
| `M5_C1_DESTR_K` | `256/256` | `12.6` | `censored` | `-1.000` | Asymmetric destructive `K:=2` destroys latent memory |
| `M4_C1_SYM_DESTR` | `256/256` | `12.4` | `censored` | `-1.000` | Symmetric destructive `K:=2` destroys latent memory |

### G6 · Three Clocks Response Surface (`tau_E = 4..1024`, `32` Seeds/Point, `fast_wins = 4/9`)
- Short environmental regimes (`tau_E = 4..64`): `slow-M / fast-K` (`k_rate = 8`) leads (`541‰..937‰`) via direct `K` adaptation without `M` chatter (`fast` incurs `8.0..36.5` flips).
- Long environmental regimes (`tau_E = 128..1024`): **`matched M/K` dominates** (`972‰, 972‰, 976‰, 966‰`), and `fast-M` outperforms `slow-M` (`935 vs 933`, `935 vs 919`, `935 vs 918`, `937 vs 937`).

### G7 · Noise Stability & `4,096`-Seed Stress Campaign
- `256`-seed sweep (`0% -> 40%` noise): `asym` (`11/3`) produces **`0.0` unwanted oscillations** at all levels `0..40%` and `0.0` false transitions through `30%` (`0.1` at `40%`), while `sym` (`8`) escalates from `0.0` (`0%`) to `9.1` oscillations and `5.3` false flips at `40%`.
- `4,096`-seed stress (`20%`): `sym` `acc=872‰, osc=2.0, false=1.0` vs `asym` `acc=818‰, osc=0.0, false=0.0`.
- `4,096`-seed stress (`30%`): `sym` `acc=809‰, osc=4.4, false=2.3` vs `asym` `acc=741‰, osc=0.0, false=0.0`.

### G8, G9 & G10 · Damage, Held-Out Generalization & Pareto Accounting
- **`G8` (`H6` 25% damage):** All 5 tested arms dropped from `4/4` (`M8=3/4`) to `10/16` hits and remained at `10/16` (`regen_exact=0/4`, `160` samples) — documented in `NEGATIVE-RESULTS.md` (`act == 0` integer truncation lesion).
- **`G9` Held-Out:** `256`-seed stationary: `M2 = 400/400`, `M6 = 400/400`, `M8 = 232/400`; `64`-seed changing cycle (`A->B->A`): **`M6 = 362/400` vs `M2 = 196/400`, `M8 = 175/400`**; Rotated `N = 2` (`col_rec = 4`): `M6 = 2/2`.
- **`G10` Memory Footprint (`N = 4`, `8x8`):** `cell_bits = 0`, `k_bits_pack = 784` (`112 * 7`), `mem_bits = 112` (`0` for `M0, M8`), `stress_bits = 448` (`0` for `M0, M1, M8, M9`), `wave_bits = 2048` (`64 * 32`), `struct_bytes = 9352`.
- **Independent Python 3 Oracle (`verify_sc4.py`):** `ORACLE_PASS = True`, `dual_pass_sha256` identical, `py_M3 = (2, 1)`, `py_M6 = (3, 0)`, `py_M7 = (4, 0)`, `G7` noise checks bit-identical.
