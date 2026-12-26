# ATTENTION · Python Mathematical Crucible R2–R4 Synthesis

- **Campaign:** `ginger-kitsune-odin-lab-v01`
- **Run / Attempt:** `attention-crucible-r2` *(pure Python research & hill-climbing loop; zero Odin edits yet!)*
- **Workspace:** `C:/code land/clean-rust/Orraea-Odin/attention/python_crucible_r2/`
- **Core AST Hygiene (`verify_attn_ast.py`):** **`ATTN_CORE_AST_HYGIENE=PASS float_hits=0 div_hits=0`** on [attn_core.py](attn_core.py)
- **Authority:** `proposed` · **Scientific Qualification:** **`HOLD`** · **Review:** `ai_only_self_audit` (`reviewers: []`)

---

## 1. Zero-Float Outward-Rounded `exp(x)` (`T1` — `16,385` Q8.8 points + `4,000` wide intervals)

| Mode | ROM | Point Fails | Interval Fails | Mean Width (`Q20` ULP) | Max Width (`Q20` ULP) |
| --- | ---: | ---: | ---: | ---: | ---: |
| `taylor3` | `0 B` | **`0`** | **`0`** | `1,259.74` | `57,763` |
| `taylor4` | `0 B` | **`0`** | **`0`** | **`21.39`** | `1,383` |
| `lut8` *(repaired via 60-digit `Decimal` floor/ceil)* | `64 B` | **`0`** | **`0`** | **`3.26`** | `111` |
| **`lut16`** *(repaired via 60-digit `Decimal` floor/ceil)* | **`128 B`** | **`0`** | **`0`** | **`1.88` (`0.00018%`)** | **`18`** |

*Repair logged:* Initial hand-rounded `LUT8_LO[1]` (+1 ULP) and `LUT16_LO[1]` (+4 ULP) caused `1` and `25` point failures in R2; exact 60-digit `ROUND_FLOOR`/`ROUND_CEILING` anchors eliminated every failure across `16,385` points and `4,000` wide intervals in R3.

---

## 2. Division-Free Obligation Engine & Vector Consumer-Directed Attention (`T2`)

- **Exact equivalence with Rational Ratio-Space (zero division, zero float, zero sort!):** **`1,000 / 1,000`** (`100.00%`, incl. all-positive and all-nonpositive cases after adding the **all-same-sign rescue**!)
- **`constant` sanity control rescue:** `zero_skip_False = 85.51%` → **`zero_skip_True = 100.00%` (`0` bitplanes read, `0` errors)**!
- **Vector Consumer-Directed (`d_v = 32`, `z = r^T Y > 0`, zero `Y` materialization):**
  - Sound & `>=` as tight as per-coordinate ratio-space: **`100/100`**, **`10.65×` faster** (`59.4 ms` vs `632.49 ms`).
  - End-to-end progressive `d_v = 32` (`R4`): **`0/40` errors, `56.33%` score bitplane work avoided**.

---

## 3. Factorial & Hill-Climb Winner: Incremental `O(B)` `ratio_sens` + `zskip` (`T3`–`T4`, `R2 → R3 → R4`)

| Scale | Config | Avg Saved % | Diffuse | Peaked | Adversarial | Near-Boundary | Errors | Wall (`ms`) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `N=128, D=32` fresh (`160`) | `uniform_lut16` | `32.19%` | `17.50%` | `40.00%` | `70.00%` | `1.25%` | `0` | `1,589.8` |
| `N=128, D=32` fresh (`160`) | `ratio_sens_B8_t4_z` | **`67.99%`** | `55.68%` | **`87.44%`** | **`84.28%`** | **`44.55%`** | **`0`** | `2,912.4` |
| `N=128, D=32` fresh (`160`) | `ratio_sens_B32_l16_z` | **`67.39%`** | `54.77%` | **`87.44%`** | `83.67%` | `43.67%` | **`0`** | `1,790.9` |
| `N=128, D=32` fresh (`160`) | `ratio_sens_B64_t4_z` | `64.79%` | `49.06%` | **`87.44%`** | `82.50%` | `40.16%` | **`0`** | `1,641.5` |
| `N=256, D=64` fresh (`120`) | `uniform_lut16` | `26.56%` | `12.50%` | `30.00%` | `62.08%` | `1.67%` | `0` | `3,046.4` |
| `N=256, D=64` fresh (`120`) | **`ratio_sens_B64_t4_z`** | **`66.71%` (`2.51×`)** | **`54.69%`** | **`87.69%`** | **`76.77%`** | **`47.71%` (`28.6×`!)** | **`0`** | **`2,730.6` (`-10.4%`!)** |
| `N=256, D=64` fresh (`120`) | **`ratio_sens_B32_l16_z`** | **`67.30%`** | **`55.73%`** | **`87.69%`** | **`77.14%`** | **`48.65%`** | **`0`** | `3,252.4` |
| `N=256, D=64` fresh (`120`) | **`ratio_sens_B8_t4_z`** | **`67.64%`** | **`56.12%`** | **`87.69%`** | **`77.58%`** | **`49.17%`** | **`0`** | `5,930.4` |

*(R3 also recorded `inc_ratio_sens_B32` at `N=128`: `62.01%` saved, `1,303.8 ms` vs `uniform_lut16 = 1,480.7 ms` — beating uniform in raw Python wall-clock while nearly doubling savings!)*

---

## 4. `BCA` Rebased Prefix Folding (`P_t = R_e + ΔP_t`) & `GDA-2` Canonical Delta State (`T5`–`T6`)

- **`BCA` (`T = 64..4,096`, `E = 16..64`):** **`0` mismatches across all tested pairs** (`512/512` at `T=4,096, E=16`). At **`T=4,096, E=16`**: `naive_max_abs = 784` (**`11` signed bits**) → **`rebased_same_max = 57` (`7` bits) · `rebased_cross_max = 37` (`7` bits) — `-4` signed bits (`16×` smaller dynamic range!)**
- **`GDA-2` (`source_math_status = EXTERNAL_GDA2_EQUATIONS_NOT_ON_DISK__CANONICAL_DELTA_TESTED`):** Canonical gated delta-rule (`T=128`, `init_perturb_lsb = 4`):
  - Contractive (`alpha = 224/256`): `max_state_err = 3`, `end_state_err = 0`, `readout_err_steps = 5`
  - Non-contractive (`alpha = 256/256`): `max_state_err = 3`, `end_state_err = 1`, `readout_err_steps = 53`
  - **Architectural recommendation for Odin mint:** Share `Score` + `Obligation` contracts (`VALUE / BOUND / OBLIGATION`); keep `STATE` separate (do NOT force softmax ratio-space onto delta-rule recurrence!).

---

## 5. Recommended Odin Blueprint (`attention-a001` + `attention-omega-v2`)

1. Default **`exp`**: **`lut16` (`128 B`, `1.88 Q20 ULP`, `0` fails)** + `taylor4` (`0 B` ROM option).
2. Default stopping engine: **`obligation_divfree` + all-same-sign rescue** (zero division, zero sort, `1,000/1,000` equivalent to rational ratio-space!) alongside `ratio_rational` for `BOUND`/`VALUE` tolerance contracts.
3. Default progressive refinement: **Incremental `O(B)` `ratio_sens` + `zskip`** (`B=32` / `B=64` Pareto speed-and-savings winner, `B=4/8` maximum pruning mode).
4. Consumer-directed vector projection (`v_i^* = r^T v_i`) first-class contract.
5. **`BCA`** rebased epoch prefix (`P_t = R_e + ΔP_t`, `E=16`), keeping **`GDA-2`** isolated under a separate `STATE` contract pending exact external source equations.
