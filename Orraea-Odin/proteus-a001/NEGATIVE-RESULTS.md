# PROTEUS-A001 · Negative Results & Failure Boundaries

**Campaign:** `ginger-kitsune-odin-lab-v01`  
**Attempt:** `proteus-a001`  
**Authority:** `proposed` / `HOLD` / `ai_only_self_audit`

Every negative outcome, failed early configuration, cost overhead, and boundary discovered during `PROTEUS-A001` is preserved here verbatim.

---

## 1. Ungated APORIA Docking Thrashing (Initial Prototype Failure)

- **Observed Failure:** In the initial implementation prior to Echo Arena shadow gating, `A4_FULL_DEVELOPMENTAL` accepted raw APORIA residual-hunger docks immediately (`347.1` docks/ep) and `A2_RELATIONAL_DOCKING` accepted `415+` docks/ep. This caused severe structural thrashing: `A4` collapsed to **`66.34%`** (losing by `> 10 pp` to `A3_MORPHOGENIC_KNOBS` at `77.01%`) and `A2` collapsed to **`45.23%`**.
- **Mechanism:** Residual hunger alone cannot distinguish genuine complementary algebraic synergy from transient burst noise or uncalibrated partner states.
- **Resolution & Boundary:** Routing docks through a 4-tick disposable L2 Echo Arena (`dock_d > inc_d && dock_d >= 3`) plus `warper-lab` commuting seam verification reduced `A4` docks to `2.2/ep` (`0.6/ep` vetoes) and raised `A4` to `79.97%` (`+13.63 pp`).

## 2. Differentiation Must Precede Morphogenesis (`A2 < A1`)

- **Observed Failure:** Even after shadow-gating was added, `A2_RELATIONAL_DOCKING` (`54.72%` ALL-14, `44.20%` post-switch, `189.7` docks/ep) still **underperformed** plain selection `A1_ADAPTIVE` (`57.92%` ALL-14, `48.78%` post-switch) by **`-3.20 pp`**.
- **Mechanism:** Without internal morphogenic knob differentiation (`A2` freezes all 8 slabs at `lag = 0` default faculties), docking combines homogeneous slabs with near-identical blind spots, diluting selection credit without adding missing temporal or spectral basis functions.
- **Boundary:** Relational docking is **net-negative** on homogeneous blank slabs and only becomes strongly positive (`+2.96 pp` overall, `+14.8 pp` on `H4_OOD`) after internal morphogenic differentiation (`A3 → A4`).

## 3. Stationary Convex Oracle Inversion (`A5_RANDOM` Beats `A4` on Crucible 2)

- **Observed Failure / Boundary:** In Crucible 2 (Fang's 4D coupled integer quadratic valley descent, `160` black-box queries, zero noise, stationary convex landscape), **`A5_RANDOM_DEV_CONTROL` beat `A4_FULL_DEVELOPMENTAL` decisively**:
  - `A5_RANDOM_DEV_CONTROL`: mean final loss **`464.2`** (`99.77%` loss cut, `4/64` exact solves `<= 4`, `3,349` morphs, `846` chimeras).
  - `EXT_FD_GRADIENT_YARDSTICK`: mean final loss `891.0` (`0/64` solved, `181` queries).
  - `A4_FULL_DEVELOPMENTAL`: mean final loss **`1,081.3`** (`99.47%` loss cut, `3/64` solved, `237` docks, `1,281` morphs, `778` chimeras).
- **Mechanism:** On a strictly stationary, noiseless convex bowl, every single query is an exact monotonic oracle; `A5`'s 1-query accept-if-better stochastic walk spends 100% of its `160`-query budget moving downhill, whereas `A4`'s 3-probe Echo Arena shadow evaluations consume ~3× as many queries per committed move.
- **Regime Contrast:** The exact opposite occurs in Crucible 1 (non-stationary, noisy, multi-regime continual learning), where `A5_RANDOM` collapses catastrophically to **`44.11%`** (`34.53%` under 20% noise, `293.91` morphs/ep in white noise) while `A4` leads at **`79.97%`** (`+35.86 pp`). Shadow verification is a **non-stationarity and noise shield**, not a free lunch on noiseless convex optimization.

## 4. Residual White-Noise Morph Leakage (`H5` Pre-Gate Window & False Peaks)

- **Observed Defect (Unresolved):** Although `WALSHVEIL` quiescence reduced `H5` white-noise morphing by **6.2×–10.2×** relative to `A5_RANDOM` (`293.91` morphs/ep), both `A3` (**`28.71`** morphs/ep) and `A4` (**`47.53`** morphs/ep) still fired non-zero morphs during pure white noise (`H5`).
- **Root Cause:** (a) The `WALSHVEIL` spectral window requires `t >= 16` observations to populate before gating, leaving ticks `4..15` unshielded; (b) finite-sample 16-tick Walsh transforms on uniform random streams occasionally cross the integer peak threshold by chance.
- **Impact:** Accuracy on `H5` remains exactly at theoretical chance (`12.5%`), so it does not corrupt structured habitats, but it wastes developmental compute (`~270M` ops across `4,096` `H5` episodes in `A4`).

## 5. Early Fang Axis Starvation Defect (Repaired, Preserved in Ledger)

- **Observed Failure (Initial Run):** Selecting active axes via greedy `argmax(weight)` starved 3 of 4 coordinates whenever one axis accumulated early weight, stalling `A4` at mean final loss `22,370`. Furthermore, an off-by-one acceptance guard (`best_el < cur_l + 1`) accepted equal-loss morphs.
- **Repair:** Replaced greedy axis dominance with fair axis-pair rotation and strict `cur_l < orig_l` acceptance, cutting `A4` loss by `20.7×` to `1,081.3`.

## 6. Compute Overhead & Single-Regime Slight Tradeoff

- **Compute Cost:** `A4_FULL_DEVELOPMENTAL` consumes **`47,441` ops/ep** (`3.96×` `A1_ADAPTIVE`'s `11,966` ops/ep, `1.56×` `A3`'s `30,415` ops/ep) due to Echo Arena shadow replays and seam legality checks.
- **Simple-Habitat Slight Cost:** On single-law stationary or simple lag habitats (`H0`, `H1`, `H2`, `H6`), `A3_MORPHOGENIC_KNOBS` slightly outperforms `A4` by `1.3–1.8 pp` (`H0: 94.7% vs 92.9%`, `H6: 92.6% vs 91.0%`) because occasional exploratory docks add tiny variance when a single un-docked slab already spans the target law. `A4`'s decisive win comes from multi-regime and compositional habitats (`H3: +9.3 pp`, `H4: +14.8 pp`, `H7: +3.0 pp`, overall `+2.96 pp`).
